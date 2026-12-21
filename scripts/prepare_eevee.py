"""Generate a private source tree for the pinned upstream, without modifying it."""
import argparse
import hashlib
import re
from pathlib import Path
import shutil
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REV = "85d61ac2efffbdc5e0c5298e692fca74ef797f63"
DIGEST = "73fc75e1df5cb4a039b1df1ea99bccec484bea393fd20e165c405c7bac26e40e"


def replace(path, old, new):
    contents = path.read_text()
    if contents.count(old) != 1:
        raise ValueError(f"Unexpected insertion point in {path.name}: {old}")
    path.write_text(contents.replace(old, new))


def version():
    value = (ROOT / "VERSION").read_text().strip()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-(?:alpha|beta|rc)\.[0-9]+)?", value):
        raise ValueError("Invalid EAC release version")
    return value


def stage(root):
    c = root / "Sources/EeveeSpotifyC"
    k = root / "Sources/EeveeSpotify/Karaoke"
    bridge = c / "EACBridge"
    bridge.mkdir()
    (c / "EAC").mkdir()
    for name in ("EACSync.c", "EACSync.h", "EACCatalog.h", "EACCatalog.m", "EACStorage.h", "EACStorage.m", "EACDecoder.h", "EACDecoder.m", "EACNative.m", "EACQueue.h", "EACQueue.m", "EACOverlay.m", "EACPlayer.h", "EACNative.h", "EACBridge.h"):
        destination = bridge if name == "EACBridge.h" else c / "EAC"
        shutil.copyfile(ROOT / "Sources" / name, destination / name)
    (bridge / "module.modulemap").write_text('module EACBridge { header "EACBridge.h" export * }\n')
    mk = root / "Makefile"
    replace(mk, "REPO_SLUG ?=", "REPO_SLUG := SideloadLabs/EeveeSpotifyReincarnated\nREPO_SLUG ?=")
    replace(mk, "BRANCH_NAME ?=", f"BRANCH_NAME := {REV}\nBRANCH_NAME ?=")
    for flags in ("SWIFTFLAGS", "CFLAGS"):
        marker = f"EeveeSpotify_{flags} = "
        replace(mk, marker, marker + "-ISources/EeveeSpotifyC/EACBridge ")
    # Feather installs the dependencies inside the app. Theos rootless
    # otherwise emits only jailbreak locations in the tweak's LC_RPATH.
    replace(mk, "EeveeSpotify_FRAMEWORKS = AudioToolbox",
            "EeveeSpotify_FRAMEWORKS = AudioToolbox AVFoundation MediaPlayer CoreMedia\n"
            "EeveeSpotify_LDFLAGS += -Xlinker -rpath -Xlinker @executable_path/Frameworks")
    # A standalone metallib next to a dylib is ignored by Feather.
    replace(k / "KaraokeMetalBackgroundView.swift",
            'let metallibPath = "/Library/MobileSubstrate/DynamicLibraries/KaraokeBackgroundShader.metallib"',
            'let metallibPath = Bundle.main.path(forResource: "KaraokeBackgroundShader", '
            'ofType: "metallib", inDirectory: "EeveeSpotify.bundle")\n'
            '            ?? "/Library/MobileSubstrate/DynamicLibraries/KaraokeBackgroundShader.metallib"')
    startup = root / "Sources/EeveeSpotify/Tweak.x.swift"
    replace(startup, "import EeveeSpotifyC", "import EeveeSpotifyC\nimport EACBridge")
    shutil.copyfile(ROOT / "Sources/EACRows.x.swift", startup.with_name("EACRows.x.swift"))
    replace(startup, "        activateLiquidGlass()",
            "        activateLiquidGlass()\n        EACRowsGroup().activate()\n        EACStartUI()")
    settings = root / "Sources/EeveeSpotify/Settings/Views"
    for name in ("EACStatusView.swift", "EACUpdates.swift"):
        shutil.copyfile(ROOT / "Sources" / name, settings / name)
    replace(settings / "EACStatusView.swift", "@EAC_VERSION@", version())
    marker = "            Section {\n                Button {\n                    isPresentingDevNoteSheet = true"
    replace(settings / "EeveeSettingsView.swift", marker, '''            Section {
                SettingsLink(title: "AntiCensor", subtitle: "Подмена звука и каталог",
                             icon: "waveform", color: EeveeTheme.accent) {
                    EACStatusView()
                }
            }

''' + marker)
    observer = k / "KaraokeHooks.x.swift"
    replace(observer, "import Orion", "import Orion\nimport EACBridge")
    replace(observer, "queueDidChange queue: AnyObject) {}",
            "queueDidChange queue: AnyObject) { EACQueueChanged(queue) }\n"
            "    @objc func didChangeQueue(_ queue: AnyObject) { EACQueueChanged(queue) }")
    tracker = k / "KaraokePlaybackTracker.swift"
    replace(tracker, "import Foundation", "import Foundation\nimport EACBridge")
    marker = "func processStateChange(state: AnyObject) {"
    replace(tracker, marker, marker + "\n        EACObserveState(state)")
    replace(tracker, 'obj.responds(to: Selector("URI"))',
            'obj.responds(to: #selector(SPTPlayerTrack.URI))')
    engine = c / "SpeedPitch/SpeedPitchEngine.m"
    marker = '#import "TimePitch.h"'
    replace(engine, marker, marker + '\n#import "../EAC/EACNative.h"')
    replace(engine, "(unit || EqualizerWanted())", "(unit || EqualizerWanted() || EACReady())")
    marker = "    BOOL shifted = unit && EeveeTimePitchProcess(unit, lanes, frames);"
    replace(engine, marker, """    BOOL replaced = !silent && !unit && !atomic_load(&sg_engaged) &&
                    !(*flags & kAudioUnitRenderAction_PostRenderError) &&
                    EACRender(lanes, channels, frames, rate);
""" + marker)
    replace(engine, "if ((!shifted && !equalized) || direct)",
            "if ((!replaced && !shifted && !equalized) || direct)")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("archive", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists() or args.output.is_symlink():
        parser.error("Choose a new output directory")
    if hashlib.sha256(args.archive.read_bytes()).hexdigest() != DIGEST:
        parser.error("The source archive does not match the pinned revision")
    with tempfile.TemporaryDirectory(dir=args.output.parent) as tmp:
        with tarfile.open(args.archive) as source:
            source.extractall(tmp, filter="data")
        tree = Path(tmp) / ("EeveeSpotifyReincarnated-" + REV)
        stage(tree)
        tree.rename(args.output)


if __name__ == "__main__":
    main()

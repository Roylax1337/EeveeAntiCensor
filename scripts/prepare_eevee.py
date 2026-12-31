"""Generate a private source tree for the pinned upstream, without modifying it."""
import argparse
import hashlib
import re
from pathlib import Path
import shutil
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EEVEE_VERSION = "7.6.0"
PIXIE_VERSION = "1.5"
REV = "741d761624f18db948d0f7fff11d8681d6712b31"
DIGEST = "71b324f94fd15cfb034663abfb399fc1e15c6b5c99d9f8d0e857c0546f4e258d"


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


# Only enable the optional adapter for a known typed, implemented interface.
# On API drift normal playback and local saves still build without Pixie.
LIBRARY_METADATA = "void EeveePixieFetchLyricsMetadata(NSString *trackURI, void (^completion)(NSDictionary *_Nullable metadata));"
LIBRARY_API = (
    "dispatch_block_t _Nullable EeveePixieReadDownloadedTrackURIs(void (^completion)(NSArray<NSString *> *_Nullable tracks));",
)


def library_supported(c, signatures=LIBRARY_API):
    header = c / "include/Tweak.h"
    provider = c / "PixieArtistDownloads.m"
    if not header.is_file() or not provider.is_file():
        return False

    def normalized(text):
        text = re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.S)
        return re.sub(r"\s*([^a-zA-Z0-9_\s])\s*|\s+", lambda m: m[1] or " ", text)

    declarations = normalized(header.read_text())
    definitions = normalized(provider.read_text())
    for signature in signatures:
        api = normalized(signature)
        if declarations.count(api) != 1:
            return False
        definition = normalized(re.sub(r"_Nullable( (metadata|tracks))?", "", signature[:-1]) + "{")
        if definitions.count(definition) != 1:
            return False
    return True


def configure_build(root, native):
    mk = root / "Makefile"
    for pattern in ("find Sources/EeveeSpotifyC -name '*.m'", "find Sources/EeveeSpotify -name '*.swift'"):
        if pattern not in mk.read_text():
            raise ValueError(f"Check source discovery in Makefile: {pattern}")
    replace(mk, "REPO_SLUG ?=", "REPO_SLUG := SideloadLabs/EeveeSpotifyReincarnated\nREPO_SLUG ?=")
    replace(mk, "BRANCH_NAME ?=", f"BRANCH_NAME := {REV}\nBRANCH_NAME ?=")
    for flags in ("SWIFTFLAGS", "CFLAGS"):
        marker = f"EeveeSpotify_{flags} = "
        replace(mk, marker, marker + "-ISources/EeveeSpotifyC/EACBridge ")

    # Keep frameworks on their own Makefile line. Only IPA builds load
    # dependencies from inside the app instead of the jailbreak prefix.
    frameworks = "EeveeSpotify_FRAMEWORKS = AudioToolbox AVFoundation MediaPlayer CoreMedia Network"
    if not native:
        frameworks += "\nEeveeSpotify_LDFLAGS += -Xlinker -rpath -Xlinker @executable_path/Frameworks"
    replace(mk, "EeveeSpotify_FRAMEWORKS = AudioToolbox\n", frameworks + "\n")

    if native:
        control = root / "control"
        replace(control, "Package: com.eevee.spotify", "Package: com.roylax1337.eeveeanticensor")
        replace(control, "Name: EeveeSpotify", "Name: EeveeAntiCensor")
        replace(control, f"Version: {EEVEE_VERSION}", f"Version: {version().replace('-', '~')}")
        replace(control, "Maintainer: jaydenjcpy", "Maintainer: Roylax1337")
        replace(control,
                "Description: A tweak to get Spotify Premium for free, just like Spotilife",
                "Description: EeveeSpotify with AntiCensor audio replacement")
        # A blank line starts another stanza, which dpkg-deb rejects.
        control.write_text(control.read_text().rstrip() + "\nConflicts: com.eevee.spotify\n")


def stage(root, native=False):
    c = root / "Sources/EeveeSpotifyC"
    k = root / "Sources/EeveeSpotify/Karaoke"
    bridge = c / "EACBridge"
    bridge.mkdir()
    (c / "EAC").mkdir()
    available = library_supported(c)
    metadata = available and library_supported(c, (LIBRARY_METADATA,))
    (c / "EAC/EACCapabilities.h").write_text(
        f"#define EAC_LIBRARY_BRIDGE {int(available)}\n#define EAC_LIBRARY_METADATA {int(metadata)}\n")
    print("EAC offline library bridge enabled" if metadata else
          "WARNING: Eevee metadata API unavailable. Matching by track ID only." if available else
          "WARNING: Eevee library API missing or changed. Only local saves enabled.", file=sys.stderr)
    for name in ("EACLibrary.h", "EACLibrary.m", "EACOffline.h", "EACOffline.m", "EACOfflineSystem.m",
                 "EACSync.c", "EACSync.h", "EACCatalog.h", "EACCatalog.m", "EACSources.h", "EACSources.m",
                 "EACCatalogFeed.h", "EACCatalogFeed.m", "EACUsage.h", "EACUsage.m",
                 "EACStorage.h", "EACStorage.m",
                 "EACDecoder.h", "EACDecoder.m", "EACNative.m", "EACQueue.h", "EACQueue.m", "EACOverlay.m",
                 "EACPlayer.h", "EACNative.h", "EACBridge.h"):
        destination = bridge if name == "EACBridge.h" else c / "EAC"
        shutil.copyfile(ROOT / "Sources" / name, destination / name)
    (bridge / "module.modulemap").write_text('module EACBridge { header "EACBridge.h" export * }\n')
    configure_build(root, native)
    # Eevee 7.6 compiles its own embedded Metal shader in both layouts.
    startup = root / "Sources/EeveeSpotify/Tweak.x.swift"
    replace(startup, "import EeveeSpotifyC", "import EeveeSpotifyC\nimport EACBridge")
    shutil.copyfile(ROOT / "Sources/EACRows.x.swift", startup.with_name("EACRows.x.swift"))
    launch = "" if native else "\n        DispatchQueue.main.async { EACUpdates.shared.checkOnLaunch() }"
    replace(startup, "        activateLiquidGlass()",
            "        activateLiquidGlass()\n        EACRowsGroup().activate()\n        EACStartUI()" + launch)
    settings = root / "Sources/EeveeSpotify/Settings/Views"
    for name in ("EACStatusView.swift", "EACUpdates.swift"):
        shutil.copyfile(ROOT / "Sources" / name, settings / name)
    replace(settings / "EACUpdates.swift", "@EAC_VERSION@", version())
    replace(settings / "EACUpdates.swift", "@EAC_PACKAGE@", "deb" if native else "ipa")
    replace(c / "EAC/EACNative.m", "@EAC_VERSION@", version())
    marker = "            Section {\n                Button {\n                    isPresentingDevNoteSheet = true"
    replace(settings / "EeveeSettingsView.swift", marker, '''            Section {
                EACSettingsLink()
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


def check_source(path, native=False):
    # Dry-run the real insertion points in a disposable copy. This command
    # never runs the candidate's scripts or produces an unverified build tree.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        shutil.copyfile(path / "Makefile", root / "Makefile")
        if native:
            shutil.copyfile(path / "control", root / "control")
        shutil.copytree(path / "Sources", root / "Sources")
        stage(root, native=native)
        print("Required Eevee integration points passed")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--revision", action="version", version=REV)
    parser.add_argument("--check-source", type=Path, help="Dry-run integration on an unpacked Eevee checkout")
    parser.add_argument("archive", nargs="?", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--native", action="store_true")
    args = parser.parse_args()
    if args.check_source:
        if args.archive or args.output:
            parser.error("--check-source cannot be combined with a build")
        try:
            check_source(args.check_source, args.native)
        except (ValueError, OSError) as exc:
            parser.error(str(exc))
        return
    if not args.archive or not args.output:
        parser.error("Provide an archive and --output for a pinned build")
    if args.output.exists() or args.output.is_symlink():
        parser.error("Choose a new output directory")
    if hashlib.sha256(args.archive.read_bytes()).hexdigest() != DIGEST:
        parser.error("The source archive does not match the pinned revision")
    with tempfile.TemporaryDirectory(dir=args.output.parent) as tmp:
        with tarfile.open(args.archive) as source:
            source.extractall(tmp, filter="data")
        tree = Path(tmp) / ("EeveeSpotifyReincarnated-" + REV)
        stage(tree, native=args.native)
        tree.rename(args.output)


if __name__ == "__main__":
    main()

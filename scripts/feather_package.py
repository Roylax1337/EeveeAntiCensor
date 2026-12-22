"""Pack the verified Eevee build and its sideload dependencies."""
import hashlib
import os
from datetime import datetime, timezone
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

from verify_package import require
from prepare_eevee import EEVEE_VERSION, version

# These are the arm64 Orion 1.0.2 files used by Cyan in upstream IPA builds.
ORION = ("https://raw.githubusercontent.com/asdfzxcvbn/pyzule-rw/"
         "740d3716dcd98c20c000f12cdb88f1f0b2a533a4/cyan/extras/Orion.framework/")
LICENSE = ("https://raw.githubusercontent.com/theos/orion/"
           "f9a1b2d194849da9d4769ed08526d985fdaf1f0c/LICENSE.md")
LIB = Path("var/jb/Library")
DYLIB = LIB / "MobileSubstrate/DynamicLibraries"
FRAMEWORKS = LIB / "Frameworks"
BUNDLE = LIB / "Application Support/EeveeSpotify.bundle"
SHADER = "KaraokeBackgroundShader.metallib"
TWEAKS = ("EeveeSpotify.dylib", "zxPluginsInject.dylib")
FRAMEWORK_NAMES = ("EeveeSwiftProtobuf", "Orion")


def fetch(url, dest, digest):
    subprocess.run(["curl", "-fsSL", "--proto", "=https", "--retry", "3",
                    "--max-time", "50", url, "-o", dest], check=True)
    require(hashlib.sha256(dest.read_bytes()).hexdigest() == digest,
            f"Checksum mismatch for {dest.name}")


def stage(build, tree):
    # Rebuild a data-only deb from an allowlist. Do not copy the jailbreak
    # dependency declaration, maintainer scripts or Swift compiler modules.
    native = build / "verified/EeveeAntiCensor-native.deb"
    staged = build / "staged"
    with tempfile.TemporaryDirectory() as temp:
        src = Path(temp)
        subprocess.run(["dpkg-deb", "-x", native, src], check=True)
        (tree / DYLIB).mkdir(parents=True)
        shutil.copyfile(src / DYLIB / TWEAKS[0], tree / DYLIB / TWEAKS[0])
        shutil.copyfile(staged / "packages" / TWEAKS[1], tree / DYLIB / TWEAKS[1])
        shutil.copytree(src / BUNDLE, tree / BUNDLE)
        shutil.copyfile(src / DYLIB / SHADER, tree / BUNDLE / SHADER)
        proto = FRAMEWORKS / "EeveeSwiftProtobuf.framework"
        (tree / proto).mkdir(parents=True)
        for name in ("EeveeSwiftProtobuf", "Info.plist"):
            shutil.copyfile(src / proto / name, tree / proto / name)

    orion = tree / FRAMEWORKS / "Orion.framework"
    orion.mkdir()
    fetch(ORION + "Orion", orion / "Orion",
          "290889165a4d156a41ed29c88015083e40b5101153e52fa462f2a25d4942a4e8")
    fetch(ORION + "Info.plist", orion / "Info.plist",
          "b3b9ce166f994293d94ed46a81476df2c78db7c25cf076d29571721aaceeb375")
    notices = tree / BUNDLE / "Licenses"
    notices.mkdir(exist_ok=True)
    fetch(LICENSE, notices / "Orion.txt",
          "5afa9b37c934d452ecd7d3c184367657f279149add82a6d62b0ca23490b116a4")
    shutil.copyfile(staged / "LICENSE", notices / "Eevee.txt")
    shutil.copyfile(build / "swift-protobuf/LICENSE.txt", notices / "SwiftProtobuf.txt")
    header = (staged / "modules/fishhook/fishhook.c").read_text().split("#include", 1)[0]
    (notices / "fishhook.txt").write_text(header)
    revision = os.environ.get("GITHUB_SHA", "main")
    source = "https://github.com/Roylax1337/EeveeAntiCensor/tree/" + revision
    (notices / "Sources.txt").write_text(
        f"EeveeAntiCensor {version()}, built {datetime.now(timezone.utc).date()} UTC\n"
        f"Modified EeveeSpotify {EEVEE_VERSION} (GNU GPL v3, see Eevee.txt): "
        "AntiCensor audio processing, queue observer, player UI and settings.\n"
        f"Changes and build scripts: {source}\n"
        f"Upstream sources and build instructions: {source}/docs/BUILD.md\n"
    )

    (tree / "DEBIAN").mkdir()
    (tree / "DEBIAN/control").write_text(f"""Package: com.roylax1337.eeveeanticensor
Name: EeveeAntiCensor
Version: {version().replace("-", "~")}
Architecture: iphoneos-arm64
Maintainer: Roylax1337
Description: Eevee {EEVEE_VERSION} with AntiCensor and sideload dependencies
Homepage: https://github.com/Roylax1337/EeveeAntiCensor
""")
    # Do not let a restrictive build-host umask make the deb unreadable.
    executables = set(binaries(tree))
    tree.chmod(0o755)
    for path in tree.rglob("*"):
        require(not path.is_symlink(), f"Unexpected symlink {path}")
        path.chmod(0o755 if path.is_dir() or path in executables else 0o644)


def binaries(tree):
    return [tree / DYLIB / name for name in TWEAKS] + [
        tree / FRAMEWORKS / (name + ".framework") / name for name in FRAMEWORK_NAMES
    ]


def verify_layout(tree):
    # Check the unpacked product too, including files copied into Eevee's bundle.
    blocked = {".ipa", ".app", ".appex", ".p12", ".pfx", ".mobileprovision", ".provisionprofile",
               ".pem", ".key", ".cer", ".mp3", ".m4a", ".flac", ".wav", ".zip", ".deb"}
    for path in tree.rglob("*"):
        require(path.name.casefold() != "spotifyaudioprobe.dylib", "Unexpected bundled optional module")
        require(not path.is_symlink() and path.suffix.lower() not in blocked, f"Unexpected file: {path}")
    for notice in ("Eevee", "SwiftProtobuf", "Orion", "fishhook", "Sources"):
        path = tree / BUNDLE / "Licenses" / (notice + ".txt")
        require(path.is_file() and path.stat().st_size, f"Missing notice: {notice}")
    # Match the locations Feather's TweakHandler actually enumerates.
    require({p.name for p in (tree / DYLIB).glob("*.dylib")} == set(TWEAKS), "Wrong tweaks")
    require({p.stem for p in (tree / FRAMEWORKS).glob("*.framework")} == set(FRAMEWORK_NAMES),
            "Wrong frameworks")
    for path in binaries(tree) + [tree / BUNDLE / "Info.plist", tree / BUNDLE / SHADER]:
        require(path.is_file() and not path.is_symlink() and path.stat().st_size, f"Missing {path}")
    for name in FRAMEWORK_NAMES:
        plist = tree / FRAMEWORKS / (name + ".framework") / "Info.plist"
        require(plistlib.loads(plist.read_bytes()).get("CFBundleExecutable") == name,
                f"Invalid {name} executable")


def verify_macho(tree):
    for path in binaries(tree):
        subprocess.run(["xcrun", "lipo", path, "-verify_arch", "arm64"], check=True)
        links = subprocess.check_output(["xcrun", "otool", "-arch", "arm64", "-L", path], text=True)
        if path.name == TWEAKS[0]:
            for name in FRAMEWORK_NAMES:
                require(f"@rpath/{name}.framework/{name} " in links, f"Missing {name} link")
            commands = subprocess.check_output(["xcrun", "otool", "-arch", "arm64", "-l", path], text=True)
            require("path @executable_path/Frameworks " in commands, "Missing app framework search path")
        if path.name == "Orion":
            require("@rpath/CydiaSubstrate.framework/CydiaSubstrate" in links, "Unexpected Orion dependency")
        print(links)


def package(build):
    target = build / f"verified/EeveeAntiCensor-{version()}.deb"
    with tempfile.TemporaryDirectory() as temp:
        tree = Path(temp) / "payload"
        stage(build, tree)
        # Feather accepts data.tar.gz but not dpkg's default zstd.
        subprocess.run(["dpkg-deb", "--root-owner-group", "-Zgzip", "-z6", "--build", tree, target],
                       check=True)
        extracted = Path(temp) / "check"
        subprocess.run(["dpkg-deb", "-x", target, extracted], check=True)
        verify_layout(extracted)
        verify_macho(extracted)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    target.with_suffix(".deb.sha256").write_text(f"{digest}  {target.name}\n")
    print(f"Verified EeveeAntiCensor package SHA-256 {digest}")


if __name__ == "__main__":
    package(Path(sys.argv[1]).resolve())

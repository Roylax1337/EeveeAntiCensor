"""Check an integrated Eevee Theos package before handing it to the owner."""
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_tree(root):
    libraries = list(root.rglob("EeveeSpotify.dylib"))
    require(len(libraries) == 1, "Expected one EeveeSpotify.dylib")
    library = libraries[0]
    require(not list(root.rglob("EeveeAntiCensor.framework")), "Legacy EAC module present")
    require(not list(root.rglob("EeveeAntiCensor.dylib")), "Legacy EAC dylib present")
    directory = library.parent
    require(directory.parts[-2:] == ("MobileSubstrate", "DynamicLibraries"), "Unexpected tweak layout")
    base = directory.parent.parent
    framework = base / "Frameworks/EeveeSwiftProtobuf.framework"
    protobuf = framework / "EeveeSwiftProtobuf"
    resources = base / "Application Support/EeveeSpotify.bundle"
    for file in (library, library.with_suffix(".plist"), directory / "KaraokeBackgroundShader.metallib",
                 resources / "Info.plist", framework / "Info.plist", protobuf):
        require(file.is_file() and not file.is_symlink() and file.stat().st_size, f"Missing or invalid {file.name}")
    require(b"com.spotify.client" in library.with_suffix(".plist").read_bytes(), "Unexpected app filter")
    binary = library.read_bytes()
    for marker in (b"EACDecodedTrack", b"EACCatalog", b"EACOverlay", b"EACRowState", b"EACOfflineAutomatic",
                   b"EACOfflineKeepPlayed", b"com.roylax1337.eac.native"):
        require(marker in binary, f"Missing EAC marker {marker!r}")
    for path in (library, protobuf):
        subprocess.run(["xcrun", "lipo", path, "-verify_arch", "arm64"], check=True)
    links = subprocess.check_output(["xcrun", "otool", "-arch", "arm64", "-L", library], text=True)
    require("@rpath/EeveeSwiftProtobuf.framework/EeveeSwiftProtobuf" in links, "Unexpected protobuf linkage")
    require("SpotifyAudioProbe" not in links, "Pixie must remain optional")
    print(links)


def main(package, destination):
    require(not destination.exists(), "Use a fresh destination")
    architecture = subprocess.check_output(["dpkg-deb", "-f", package, "Architecture"], text=True).strip()
    require(architecture == "iphoneos-arm64", f"Unexpected architecture {architecture}")
    with tempfile.TemporaryDirectory() as temp:
        subprocess.run(["dpkg-deb", "-x", package, temp], check=True)
        verify_tree(Path(temp))
    destination.mkdir()
    target = destination / "EeveeAntiCensor-native.deb"
    shutil.copyfile(package, target)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    target.with_suffix(".deb.sha256").write_text(f"{digest}  {target.name}\n")
    print(f"Verified package SHA-256 {digest}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("Usage: verify_package.py PACKAGE.deb NEW_OUTPUT_DIR")
    main(Path(sys.argv[1]), Path(sys.argv[2]))

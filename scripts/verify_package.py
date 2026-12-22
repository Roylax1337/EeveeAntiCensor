
"""Verify integrated EeveeAntiCensor packages."""

import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from prepare_eevee import version


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_tree(root, mode="feather"):
    libraries = list(root.rglob("EeveeSpotify.dylib"))

    require(len(libraries) == 1,
            "Expected one EeveeSpotify.dylib")

    library = libraries[0]

    for name in (
        "EeveeAntiCensor.framework",
        "EeveeAntiCensor.dylib",
        "SpotifyAudioProbe.dylib",
        "zxPluginsInject.dylib",
    ):
        require(not list(root.rglob(name)),
                f"Unexpected bundled module: {name}")

    for path in root.rglob("*"):
        require(
            path.suffix.lower() not in {
                ".ipa", ".app", ".appex", ".p12",
                ".pfx", ".mobileprovision"
            },
            f"Unexpected package entry: {path}"
        )

    directory = library.parent

    require(
        directory.parts[-2:] ==
        ("MobileSubstrate", "DynamicLibraries"),
        "Unexpected tweak layout"
    )

    base = directory.parent.parent

    framework = base / "Frameworks/EeveeSwiftProtobuf.framework"
    protobuf = framework / "EeveeSwiftProtobuf"

    resources = base / "Application Support/EeveeSpotify.bundle"

    for file in (
        library,
        library.with_suffix(".plist"),
        directory / "KaraokeBackgroundShader.metallib",
        resources / "Info.plist",
        framework / "Info.plist",
        protobuf,
    ):
        require(
            file.is_file()
            and not file.is_symlink()
            and file.stat().st_size,
            f"Missing or invalid {file.name}"
        )

    require(
        b"com.spotify.client" in
        library.with_suffix(".plist").read_bytes(),
        "Unexpected app filter"
    )

    binary = library.read_bytes()

    for marker in (
        b"EACDecodedTrack",
        b"EACCatalog",
        b"EACOverlay",
        b"EACRowState",
        b"EACOfflineAutomatic",
        b"EACOfflineKeepPlayed",
        b"com.roylax1337.eac.native",
    ):
        require(marker in binary,
                f"Missing EAC marker {marker!r}")

    for path in (library, protobuf):
        subprocess.run(
            ["xcrun", "lipo", path,
             "-verify_arch", "arm64"],
            check=True
        )

    links = subprocess.check_output(
        ["xcrun", "otool", "-arch", "arm64",
         "-L", library],
        text=True
    )

    if mode == "roothide":
        expected = (
            "@loader_path/.jbroot/Library/Frameworks/"
            "EeveeSwiftProtobuf.framework/EeveeSwiftProtobuf"
        )
    else:
        expected = (
            "@rpath/EeveeSwiftProtobuf.framework/"
            "EeveeSwiftProtobuf"
        )

    require(expected in links,
            "Unexpected protobuf linkage")

    require("SpotifyAudioProbe" not in links,
            "Pixie must remain optional")

    require("zxPluginsInject" not in links,
            "Unexpected ZXP linkage")

    print(links)


def field(package, name):
    return subprocess.check_output(
        ["dpkg-deb", "-f", package, name],
        text=True
    ).strip()


def main(package, destination, mode="feather"):
    require(mode in ("feather", "rootless", "roothide"),
            "Unsupported build mode")

    require(not destination.exists(),
            "Use a fresh destination")

    expected_arch = (
        "iphoneos-arm64e"
        if mode == "roothide"
        else "iphoneos-arm64"
    )

    architecture = field(package, "Architecture")

    require(architecture == expected_arch,
            f"Unexpected architecture {architecture}")

    if mode != "feather":
        require(
            field(package, "Package") ==
            "com.roylax1337.eeveeanticensor",
            "Unexpected package identifier"
        )

        require(
            field(package, "Version") ==
            version().replace("-", "~"),
            "Unexpected package version"
        )

        dependencies = field(package, "Depends")

        require(
            "dev.theos.orion" in dependencies,
            "Missing Orion dependency"
        )

        require(
            "firmware (>= 16.1)" in dependencies,
            "Missing firmware dependency"
        )

    with tempfile.TemporaryDirectory() as temp:
        subprocess.run(
            ["dpkg-deb", "-x", package, temp],
            check=True
        )

        verify_tree(Path(temp), mode)

    destination.mkdir()

    if mode == "feather":
        filename = "EeveeAntiCensor-native.deb"
    else:
        suffix = "-roothide" if mode == "roothide" else ""

        filename = (
            f"com.roylax1337.eeveeanticensor_"
            f"{version()}_{architecture}{suffix}.deb"
        )

    target = destination / filename

    shutil.copyfile(package, target)

    digest = hashlib.sha256(
        target.read_bytes()
    ).hexdigest()

    target.with_suffix(".deb.sha256").write_text(
        f"{digest}  {target.name}\n"
    )

    print(f"PASS: {mode}: {target.name}")
    print(f"SHA-256: {digest}")


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        raise SystemExit(
            "Usage: verify_package.py "
            "PACKAGE.deb NEW_OUTPUT_DIR [MODE]"
        )

    main(
        Path(sys.argv[1]),
        Path(sys.argv[2]),
        sys.argv[3] if len(sys.argv) == 4 else "feather"
    )


"""Validate Spotify 9.2.2 IPA input and final EAC packages."""

import plistlib
import struct
import sys
from collections import Counter
from zipfile import ZipFile

APP = "Payload/Spotify.app/"
FRAMEWORKS = APP + "Frameworks/"
UUID = "bedf0071845d39bbb2d096f9a8095e66"

DYLIB_COMMANDS = {
    0xC, 0x80000018, 0x8000001F,
    0x20, 0x80000023,
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def macho(data):
    require(
        data[:4] == b"\xcf\xfa\xed\xfe",
        "Expected thin 64-bit Mach-O",
    )

    cpu = struct.unpack_from("<I", data, 4)[0]
    require(cpu == 0x100000C, "Expected arm64")

    count, total = struct.unpack_from("<II", data, 16)
    offset = 32
    end = offset + total

    require(end <= len(data), "Invalid command table")

    links = []
    uuid = None
    encrypted = False

    for _ in range(count):
        require(offset + 8 <= end, "Truncated command")
        cmd, size = struct.unpack_from("<II", data, offset)

        require(
            size >= 8 and offset + size <= end,
            "Invalid load command",
        )

        if cmd in DYLIB_COMMANDS:
            name_offset = struct.unpack_from(
                "<I", data, offset + 8
            )[0]

            name = data[
                offset + name_offset:offset + size
            ].split(b"\0", 1)[0].decode()

            links.append(name)

        elif cmd == 0x1B:
            uuid = data[offset + 8:offset + 24].hex()

        elif cmd in (0x21, 0x2C):
            encrypted = encrypted or bool(
                struct.unpack_from("<I", data, offset + 16)[0]
            )

        offset += size

    require(offset == end, "Invalid command table size")

    return uuid, encrypted, links


def verify(path, mode):
    require(
        mode in ("clean", "Patched", "NoPatch"),
        "Unknown build mode",
    )

    with ZipFile(path) as ipa:
        require(ipa.testzip() is None, "Corrupted IPA")

        names = Counter(ipa.namelist())
        info = plistlib.loads(ipa.read(APP + "Info.plist"))

        require(
            info["CFBundleShortVersionString"] == "9.2.2",
            "Expected Spotify 9.2.2",
        )

        require(
            str(info["CFBundleVersion"]) == "920202587",
            "Wrong Spotify build",
        )

        require(
            info["CFBundleIdentifier"] == "com.spotify.client",
            "Unexpected bundle identifier",
        )

        uuid, encrypted, links = macho(
            ipa.read(APP + "Spotify")
        )

        require(uuid == UUID, "Unsupported Spotify UUID")
        require(not encrypted, "Spotify is encrypted")

        links = Counter(
            link.rsplit("/", 1)[-1] for link in links
        )

        eevee = "EeveeSpotify.dylib"
        probe = "SpotifyAudioProbe.dylib"
        zxp = "zxPluginsInject.dylib"

        if mode == "clean":
            for name in (eevee, probe, zxp):
                require(
                    links[name] == 0
                    and not any(
                        n.rsplit("/", 1)[-1] == name
                        for n in names
                    ),
                    f"Input IPA already contains {name}",
                )
        else:
            for name in (eevee, probe):
                require(
                    links[name] == 1,
                    f"Missing or duplicate link: {name}",
                )
                require(
                    names[FRAMEWORKS + name] == 1,
                    f"Missing or duplicate file: {name}",
                )

            expected = int(mode == "Patched")

            require(
                links[zxp] == expected,
                "Unexpected ZXP linkage",
            )

            require(
                names[FRAMEWORKS + zxp] == expected,
                "Unexpected ZXP file",
            )

            if mode == "NoPatch":
                require(
                    not any(
                        n.rsplit("/", 1)[-1] == zxp
                        for n in names
                    ),
                    "ZXP present in NoPatch",
                )

            for relative in (
                "EeveeSwiftProtobuf.framework/EeveeSwiftProtobuf",
                "Orion.framework/Orion",
                "CydiaSubstrate.framework/CydiaSubstrate",
            ):
                require(
                    names[FRAMEWORKS + relative] == 1,
                    f"Missing framework: {relative}",
                )

            library = ipa.read(FRAMEWORKS + eevee)

            for marker in (
                b"EACDecodedTrack",
                b"EACCatalog",
                b"EACOverlay",
                b"EeveePixieUpdateArtistDownloads",
            ):
                require(
                    marker in library,
                    f"Missing marker: {marker!r}",
                )

            require(
                not any(
                    n.startswith(APP + "Watch/")
                    for n in names
                ),
                "Unexpected Watch app",
            )

    print(f"PASS: {mode}: {path}")


if __name__ == "__main__":
    verify(sys.argv[1], sys.argv[2])

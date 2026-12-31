#!/usr/bin/env bash
# Writes a fresh work tree and verified packages under OUT.
set -euo pipefail
umask 022
out=${1:?Usage: bash scripts/macos_package.sh NEW_OUTPUT_DIR}
mode=${2:-feather}

case "$mode" in
    feather|rootless)
        scheme=rootless
        theos_repo="theos/theos"
        theos_rev="bdd2cd1d2fb7b749d43e4bd97df2e36fa2343bdd"
        ;;
    roothide)
        scheme=roothide
        theos_repo="roothide/theos"
        theos_rev="34f8cfeed8276626a5fcc55b205b10c9f0f1b7fc"
        ;;
    *)
        echo "Unsupported build mode: $mode" >&2
        exit 1
        ;;
esac
if [[ $(uname -s) != Darwin ]]; then
    echo "A macOS host with the iPhoneOS SDK and Xcode is required" >&2
    exit 1
fi
project=$(cd "$(dirname "$0")/.." && pwd)
for tool in xcrun python3 git curl gmake dpkg-deb ldid; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
xcrun --sdk iphoneos --show-sdk-path
xcrun --sdk iphoneos metal --version >/dev/null 2>&1 || {
    echo 'Xcode Metal toolchain unavailable' >&2
    exit 1
}
mkdir "$out"
out=$(cd "$out" && pwd)
# Tests use local fixtures exclusively, including the offline-library adapter.
cd "$project"
host_cc=(xcrun --sdk macosx clang -std=c11 -O2 -Wall -Wextra -Werror -I "$project/Sources")
"${host_cc[@]}" "$project/Sources/EACSync.c" "$project/tests/sync.c" -lm -o "$out/check-sync"
"$out/check-sync"
"${host_cc[@]}" "$project/tests/player.c" -lm -o "$out/check-player"
"$out/check-player"
xcrun --sdk macosx clang -O2 -fobjc-arc -framework Foundation -I "$project/Sources" \
    "$project/Sources/EACQueue.m" "$project/Sources/EACCatalog.m" "$project/tests/queue.m" -o "$out/check-queue"
"$out/check-queue"
xcrun --sdk macosx clang -O2 -fobjc-arc -framework Foundation -I "$project/Sources" \
    "$project/Sources/EACStorage.m" "$project/tests/storage.m" -o "$out/check-storage"
"$out/check-storage"
xcrun --sdk macosx clang -O2 -fobjc-arc -framework Foundation -I Sources \
    Sources/EACCatalog.m tests/catalog.m -o "$out/check-catalog"
"$out/check-catalog"
xcrun --sdk macosx clang -O2 -fobjc-arc -fblocks -framework Foundation -I Sources \
    Sources/EACSources.m Sources/EACCatalogFeed.m tests/sources.m -o "$out/check-sources"
"$out/check-sources"
xcrun --sdk macosx clang -O2 -fobjc-arc -framework Foundation -I Sources \
    Sources/EACSources.m Sources/EACUsage.m tests/usage.m -o "$out/check-usage"
"$out/check-usage"
xcrun --sdk macosx swiftc Sources/EACUpdates.swift tests/updates.swift -o "$out/check-updates"
"$out/check-updates"
xcrun --sdk macosx clang -O2 -fobjc-arc -fblocks -framework Foundation -DEAC_LIBRARY_BRIDGE=1 \
    -I "$project/Sources" -I "$project/tests/provider" "$project/Sources/EACLibrary.m" \
    "$project/tests/library.m" -o "$out/check-library"
"$out/check-library"
xcrun --sdk macosx clang -O2 -fobjc-arc -fblocks -framework Foundation -I "$project/Sources" \
    "$project/Sources/EACStorage.m" "$project/Sources/EACQueue.m" "$project/Sources/EACCatalog.m" \
    "$project/tests/offline.m" -o "$out/check-offline"
"$out/check-offline"
python3 "$project/tests/upstream.py"
python3 -m unittest discover -s tests -p 'test_*.py'

export THEOS="$out/theos"
export THEOS_PACKAGE_SCHEME="$scheme"
export SRC_DIR="$out/swift-protobuf"

revision=$(python3 "$project/scripts/prepare_eevee.py" --revision)

curl -fsSL --retry 2 \
    "https://codeload.github.com/SideloadLabs/EeveeSpotifyReincarnated/tar.gz/$revision" \
    -o "$out/source.tar.gz"

# macOS still ships Bash 3.2, where expanding an empty array under
# nounset can fail. Every build has an archive and an output path.
prepare_args=("$out/source.tar.gz" --output "$out/staged")
if [[ "$mode" != feather ]]; then
    prepare_args+=(--native)
fi
python3 "$project/scripts/prepare_eevee.py" "${prepare_args[@]}"
python3 "$project/scripts/prepare_orion.py" "$out"
if [[ "${EAC_REQUIRE_PIXIE:-0}" == 1 ]]; then
    header="$out/staged/Sources/EeveeSpotifyC/EAC/EACCapabilities.h"
    for api in EAC_LIBRARY_BRIDGE EAC_LIBRARY_METADATA; do
        grep -qx "#define $api 1" "$header" || {
            echo "Required Eevee API missing for Pixie: $api" >&2
            exit 1
        }
    done
fi

bash "$project/scripts/check_ios_sources.sh" "$out/staged"
bash "$project/scripts/check_observer.sh" "$out/staged"
(
    # Xcode 26.3's AddressSanitizer can hang before main on macOS 26.4+
    # (llvm/llvm-project#200447). Only the host render test needs newer Clang.
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
        export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
    fi
    xcrun --sdk macosx clang --version
    python3 "$project/tests/render.py" "$out/staged"
)

git init -q "$THEOS"

git -C "$THEOS" remote add origin \
    "https://github.com/$theos_repo.git"

git -C "$THEOS" fetch --quiet --depth=1 origin "$theos_rev"

git -C "$THEOS" checkout -q --detach FETCH_HEAD

git -C "$THEOS" submodule update \
    --init --recursive --depth=1 --jobs 4

cd "$out/staged"

gmake build-eeveeswiftprotobuf

if [[ "$mode" != feather ]]; then
    notices="layout/Library/Application Support/EeveeSpotify.bundle/Licenses"

    mkdir -p "$notices"

    cp LICENSE "$notices/Eevee.txt"
    cp "$out/Orion.txt" "$notices/Orion.txt"

    cp "$SRC_DIR/LICENSE.txt" \
        "$notices/SwiftProtobuf.txt"

    printf '%s\n' \
        "EeveeAntiCensor $(cat "$project/VERSION")" \
        "https://github.com/${GITHUB_REPOSITORY:-Roylax1337/EeveeAntiCensor}/tree/${GITHUB_SHA:-main}" \
        "https://github.com/SideloadLabs/EeveeSpotifyReincarnated/tree/$revision" \
        > "$notices/Sources.txt"
fi

gmake package FINALPACKAGE=1 \
    ORION_FRAMEWORK_SRC="$out/Orion.framework" \
    THEOS_PACKAGE_SCHEME="$scheme"

debs=(packages/*.deb)

[[ ${#debs[@]} == 1 && -s "${debs[0]}" ]] || {
    echo 'Expected exactly one package' >&2
    exit 1
}

python3 "$project/scripts/verify_package.py" \
    "${debs[0]}" "$out/verified" "$mode"

if [[ "$mode" == feather ]]; then
    bash Tools/build-zxpi.sh
    ldid -S packages/zxPluginsInject.dylib
    python3 "$project/scripts/feather_package.py" "$out"
fi

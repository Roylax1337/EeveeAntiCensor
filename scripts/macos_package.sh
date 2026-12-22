#!/usr/bin/env bash
# Writes a fresh work tree and verified packages under OUT.
set -euo pipefail
out=${1:?Usage: bash scripts/macos_package.sh NEW_OUTPUT_DIR}
if [[ $(uname -s) != Darwin ]]; then
    echo "A macOS host with the iPhoneOS SDK and Xcode is required" >&2
    exit 1
fi
project=$(cd "$(dirname "$0")/.." && pwd)
for tool in xcrun python3 git curl gmake dpkg-deb ldid; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
xcrun --sdk iphoneos --show-sdk-path
xcrun --sdk iphoneos metal -v >/dev/null 2>&1 || {
    echo 'Xcode Metal toolchain unavailable' >&2
    exit 1
}
mkdir "$out"
out=$(cd "$out" && pwd)
# Gate packaging on the same sync and player regressions as local testing.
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
xcrun --sdk macosx clang -O2 -fobjc-arc -fblocks -framework Foundation -DEAC_LIBRARY_BRIDGE=1 \
    -I "$project/Sources" -I "$project/tests/provider" "$project/Sources/EACLibrary.m" \
    "$project/tests/library.m" -o "$out/check-library"
"$out/check-library"
xcrun --sdk macosx clang -O2 -fobjc-arc -fblocks -framework Foundation -I "$project/Sources" \
    "$project/Sources/EACStorage.m" "$project/Sources/EACQueue.m" "$project/Sources/EACCatalog.m" \
    "$project/tests/offline.m" -o "$out/check-offline"
"$out/check-offline"
python3 "$project/tests/upstream.py"
export THEOS="$out/theos" THEOS_PACKAGE_SCHEME=rootless SRC_DIR="$out/swift-protobuf"
revision=$(python3 "$project/scripts/prepare_eevee.py" --revision)
curl -fsSL --retry 2 "https://codeload.github.com/SideloadLabs/EeveeSpotifyReincarnated/tar.gz/$revision" -o "$out/source.tar.gz"
python3 "$project/scripts/prepare_eevee.py" "$out/source.tar.gz" --output "$out/staged"
bash "$project/scripts/check_ios_sources.sh" "$out/staged"
bash "$project/scripts/check_observer.sh" "$out/staged"

git init -q "$THEOS"
git -C "$THEOS" remote add origin https://github.com/theos/theos.git
git -C "$THEOS" fetch --quiet --depth=1 origin bdd2cd1d2fb7b749d43e4bd97df2e36fa2343bdd
git -C "$THEOS" checkout -q --detach FETCH_HEAD
git -C "$THEOS" submodule update --init --recursive --depth=1 --jobs 4
cd "$out/staged"
gmake build-eeveeswiftprotobuf
gmake package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
debs=(packages/*.deb)
[[ ${#debs[@]} == 1 && -s "${debs[0]}" ]] || { echo 'Expected exactly one package' >&2; exit 1; }
python3 "$project/scripts/verify_package.py" "${debs[0]}" "$out/verified"

# Build the same compatibility module as the upstream patched IPA target.
# Feather will perform the final app signing with the user's own profile.
bash Tools/build-zxpi.sh
ldid -S packages/zxPluginsInject.dylib
python3 "$project/scripts/feather_package.py" "$out"

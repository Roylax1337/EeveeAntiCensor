
#!/usr/bin/env bash
set -euo pipefail

IPA=${1:?Usage: build_ipa.sh INPUT_IPA WORK_DIR}
WORK=${2:?Missing work directory}

PROJECT=$(cd "$(dirname "$0")/.." && pwd)
IPA=$(python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$IPA")

mkdir "$WORK"
WORK=$(cd "$WORK" && pwd)

VERSION=$(cat "$PROJECT/VERSION")
REV=$(python3 "$PROJECT/scripts/prepare_eevee.py" --revision)

BUILD="$WORK/build"
EXTRACT="$WORK/extracted"
UPSTREAM="$WORK/upstream"
OUTPUT="$WORK/output"

mkdir "$EXTRACT" "$OUTPUT"

# Validate clean input before compilation.
python3 "$PROJECT/scripts/verify_ipa.py" "$IPA" clean

# Build EAC using all existing regression tests.
bash "$PROJECT/scripts/macos_package.sh" "$BUILD"

DEB="$BUILD/verified/EeveeAntiCensor-${VERSION}.deb"
dpkg-deb -x "$DEB" "$EXTRACT"

LIB="$EXTRACT/var/jb/Library"

DYLIB="$LIB/MobileSubstrate/DynamicLibraries/EeveeSpotify.dylib"
ZXP="$LIB/MobileSubstrate/DynamicLibraries/zxPluginsInject.dylib"
PROTO="$LIB/Frameworks/EeveeSwiftProtobuf.framework"
BUNDLE="$LIB/Application Support/EeveeSpotify.bundle"

# Use exactly the same upstream revision as the DEB.
# The Pixie builder requires a real Git checkout
# for its source provenance report.
git init -q "$UPSTREAM"
git -C "$UPSTREAM" remote add origin \
    https://github.com/SideloadLabs/EeveeSpotifyReincarnated.git

git -C "$UPSTREAM" fetch --quiet --depth=1 origin "$REV"
git -C "$UPSTREAM" checkout -q --detach FETCH_HEAD

# Prepare Pixie specifically for Spotify 9.2.2.
export PIXIE_TARGET="targets/spotify-9.2.2.json"

cd "$UPSTREAM"

python3 NativeDownloads/tools/port/regenerate_headers.py
python3 NativeDownloads/tools/validate_eevee_9192.py

# Inject Eevee and AntiCensor exactly once.
BASE_NO="$WORK/base-nopatch.ipa"
BASE_PATCHED="$WORK/base-patched.ipa"

cyan -i "$IPA" \
    -o "$BASE_NO" \
    -f "$DYLIB" "$PROTO" "$BUNDLE" \
    -c 9 -m 16.1 -d -u -w

cp "$BASE_NO" "$BASE_PATCHED"

# ZXP belongs to Patched only.
ipapatch \
    --input "$BASE_PATCHED" \
    --inplace --noconfirm \
    --dylib "$ZXP"

add_pixie() {
    local variant="$1"
    local base="$2"
    local injected="$WORK/${variant}-EeveeSpotify.dylib"

    local target="$OUTPUT/${variant}_EeveeAntiCensor-${VERSION}_Pixie.ipa"

    # Preserve the library prepared by Cyan.
    unzip -p "$base" \
        Payload/Spotify.app/Frameworks/EeveeSpotify.dylib \
        > "$injected"

    test -s "$injected"

    # Official upstream Pixie builder.
    python3 NativeDownloads/tools/build_eevee_9192.py \
        "$base" \
        --eevee-dylib "$injected" \
        --output "$target"

    python3 "$PROJECT/scripts/verify_ipa.py" \
        "$target" "$variant"
}

add_pixie NoPatch "$BASE_NO"
add_pixie Patched "$BASE_PATCHED"

cd "$OUTPUT"

shasum -a 256 ./*.ipa > SHA256SUMS.txt

ls -lh ./*.ipa
echo "Both IPA packages passed verification."

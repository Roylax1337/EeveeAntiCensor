#!/usr/bin/env bash
set -euo pipefail
root=${1:?Usage: bash scripts/check_ios_sources.sh STAGED_EEVEE_ROOT}
src="$root/Sources"
c="$src/EeveeSpotifyC"
k="$src/EeveeSpotify/Karaoke"
sdk=${IOS_SDK:-$(xcrun --sdk iphoneos --show-sdk-path)}
target=arm64-apple-ios14.0
objc=(-target "$target" -isysroot "$sdk" -I"$c/include" -I"$c/EACBridge" -fobjc-arc -fblocks -Wall -fsyntax-only)
clang "${objc[@]}" -Wextra -Werror -Wno-unused-parameter "$c"/EAC/*.m "$c"/EAC/*.c
# Also exercise a future Eevee checkout without the optional library interface.
clang "${objc[@]}" -Wextra -Werror -Wno-unused-parameter -DEAC_LIBRARY_BRIDGE=0 "$c/EAC/EACLibrary.m"
if grep -q '^#define EAC_LIBRARY_BRIDGE 1$' "$c/EAC/EACCapabilities.h"; then
    clang "${objc[@]}" -Wextra -Werror -Wno-unused-parameter -DEAC_LIBRARY_BRIDGE=1 -DEAC_LIBRARY_METADATA=0 "$c/EAC/EACLibrary.m"
fi
clang "${objc[@]}" "$c/SpeedPitch/SpeedPitchEngine.m"
swift=(-target "$target" -sdk "$sdk" -module-cache-path "$root/.eac-cache")
swiftc -frontend -parse "${swift[@]}" "$k/KaraokeHooks.x.swift" "$k/KaraokePlaybackTracker.swift" \
    "$src/EeveeSpotify/EACRows.x.swift" "$src/EeveeSpotify/Settings/Views/EeveeSettingsView.swift"
echo 'Clang syntax and Swift parsing passed'

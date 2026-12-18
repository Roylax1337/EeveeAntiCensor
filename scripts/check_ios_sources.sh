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
clang "${objc[@]}" "$c/SpeedPitch/SpeedPitchEngine.m"
swift=(-target "$target" -sdk "$sdk" -module-cache-path "$root/.eac-cache")
swiftc -frontend -parse "${swift[@]}" "$k/KaraokeHooks.x.swift" "$k/KaraokePlaybackTracker.swift" \
    "$src/EeveeSpotify/EACRows.x.swift" "$src/EeveeSpotify/Settings/Views/EeveeSettingsView.swift"
swiftc -typecheck "${swift[@]}" -I "$c/EACBridge" - <<'SWIFT'
import EACBridge
func checkObserver(_ state: AnyObject, _ queue: AnyObject) {
    EACStartUI()
    EACSetReplacementEnabled(EACReplacementEnabled())
    EACObserveState(state)
    EACQueueChanged(queue)
}
SWIFT
echo 'Clang syntax, Swift parsing and observer bridge type check passed'

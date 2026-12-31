#!/usr/bin/env bash
# Type-check the actual observer and tracker in isolation, without linking an app.
set -euo pipefail
root=$(cd "${1:?Usage: bash scripts/check_observer.sh STAGED_EEVEE_ROOT}" && pwd)
sdk=${IOS_SDK:-$(xcrun --sdk iphoneos --show-sdk-path)}
src="$root/Sources/EeveeSpotify"
c="$root/Sources/EeveeSpotifyC"
out="$root/.eac-observer"
mkdir -p "$out"
flags=(-target arm64-apple-ios14.0 -sdk "$sdk" -module-cache-path "$root/.eac-cache")
if [[ $(uname -s) == Linux ]]; then
    # The Linux toolchain's Dispatch module otherwise shadows the SDK's module.
    # Expose only compiler resources and the official Swift API notes.
    resources="$out/resources"
    mkdir -p "$resources/apinotes"
    swiftlib=$(swiftc -print-target-info | python3 -c 'import json,sys; print(json.load(sys.stdin)["paths"]["runtimeResourcePath"])')
    for dir in clang shims; do
        ln -sfnT "$swiftlib/$dir" "$resources/$dir"
    done
    notes="$resources/apinotes/Dispatch.apinotes"
    if [[ ! -s "$notes" ]]; then
        curl -fsSL --max-time 30 'https://raw.githubusercontent.com/swiftlang/swift/swift-6.2.3-RELEASE/apinotes/Dispatch.apinotes' -o "$notes.tmp"
        mv "$notes.tmp" "$notes"
    fi
    echo "b354c48b4da0c515870e9e1c5280b0cb62e7cdb1302b91957048c17ff657481a  $notes" | sha256sum -c -
    flags+=(-resource-dir "$resources")
fi
# Isolate logging, lyrics, gestures and speed preferences. The observer,
# tracker, metadata capture, Spotify protocols and EAC bridge are real.
cat > "$out/Observer.swift" <<'SWIFT'
import Foundation
import EeveeSpotifyC
import EACBridge
func checkObserver(_ state: AnyObject, _ queue: AnyObject) {
    EACRefreshCatalog { result in
        switch result {
        case EACCatalogChecked, EACCatalogPartial, EACCatalogUnavailable: break
        default: break
        }
    }
    EACReadExclusions { (rows: [[String: String]]) in
        EACRemoveExclusions(rows.compactMap { $0["id"] })
    }
    EACStartUI()
    EACSetReplacementEnabled(EACReplacementEnabled())
    EACObserveState(state)
    EACQueueChanged(queue)
    EACReadOffline { (snapshot: EACOfflineStatus, message: String, sid: String?) in
        let _: Bool = snapshot.available && snapshot.enabled && snapshot.library && !snapshot.running
        let _: UInt32 = snapshot.revision
        EACOfflinePerform(snapshot.wifiOnly ? EACWiFiOnly : EACAnyNetwork, sid)
        EACOfflinePerform(snapshot.automatic ? EACAutoOn : EACAutoOff, nil)
        for action in [EACCheckLibrary, EACKeepPlayedOn, EACKeepPlayedOff, EACScanDownloads, EACSaveCurrent, EACClearSaved, EACStopScan] {
            EACOfflinePerform(action, sid)
        }
    }
    EACReadSavedSize { (bytes: UInt64, tracks: UInt32) in _ = (bytes, tracks) }
}
func publishSavedLyrics(trackId: String) {}
func writeDebugLog(_ message: String) {}
func karaokeDumpClassMethods(_ label: String, of object: AnyObject?) {}
enum SpeedPitch {
    static var speedAvailable: Bool { false }
    static var speed: Double { 1.0 }
}
final class CascadeJobCenter {
    static let shared = CascadeJobCenter()
    func notePlayingTrack(_ trackId: String) {}
}
final class KaraokeLyricsStore {
    static let shared = KaraokeLyricsStore()
    func notify() {}
}
final class KaraokeGestureTrigger {
    static let shared = KaraokeGestureTrigger()
    func attachIfNeeded() {}
}
SWIFT
sed -n '/^@objc final class EeveeKaraokeObserver:/,/^}/p' "$src/Karaoke/KaraokeHooks.x.swift" >> "$out/Observer.swift"
grep -q 'queueDidChange.*EACQueueChanged(queue)' "$out/Observer.swift"
grep -q 'didChangeQueue.*EACQueueChanged(queue)' "$out/Observer.swift"
grep -q 'EACObserveState(state)' "$src/Karaoke/KaraokePlaybackTracker.swift"
swiftc "${flags[@]}" -typecheck -I "$c/EACBridge" -I "$c/include" \
    "$out/Observer.swift" "$src/Karaoke/KaraokePlaybackTracker.swift" \
    "$src/Lyrics/Models/TrackMetadataCapture.swift" \
    "$src/Lyrics/Models/Headers/SPTPlayerTrack.swift" "$src/Shared/Models/Headers/SPTURL.swift"
view="$src/Settings/Views/EACStatusView.swift"
updates="$src/Settings/Views/EACUpdates.swift"
grep -q 'EACSettingsLink()' "$src/Settings/Views/EeveeSettingsView.swift"
# Exercise the same Eevee controls as the settings page, without loading
# the app's preferences or the rest of the navigation stack.
cat > "$out/Style.swift" <<'SWIFT'
import SwiftUI
enum EeveeTheme { static let accent = Color.green }
enum SettingsNavigator {
    static func push<V: View>(_ view: V, title: String) {}
}
struct ChevronRightView: View { var body: some View { EmptyView() } }
SWIFT
sed -n '/^struct EeveeSettingsStyle:/,/^struct SettingsHero:/ { /^struct SettingsHero:/!p; }' \
    "$src/Settings/Shared/Design/EeveeStyle.swift" >> "$out/Style.swift"
sed -n '/^struct SettingsLink</,/^}/p' "$src/Settings/Shared/Design/EeveeStyle.swift" >> "$out/Style.swift"
if [[ $(uname -s) == Darwin ]]; then
    swiftc "${flags[@]}" -typecheck -I "$c/EACBridge" "$updates" "$view" "$out/Style.swift"
    echo "SwiftUI status view type check passed"
else
    # The Linux toolchain cannot import the iOS 16.5 SwiftUI os_log overlay.
    swiftc "${flags[@]}" -typecheck "$updates"
    swiftc -frontend -parse "${flags[@]}" "$view"
    echo "SwiftUI status view parsed (type checking requires Xcode)"
fi
echo "Swift observer and playback tracker type check passed"

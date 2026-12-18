import Combine
import EACBridge
import SwiftUI

struct EACStatusView: View {
    @State private var status = EACStatus(catalogCount: 0, phase: EACWaiting)
    @State private var reading = false
    private let updates = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    private var display: (label: String, icon: String, color: Color) {
        if status.phase == EACConflict {
            return ("Установлена старая версия EAC", "exclamationmark.triangle.fill", .orange)
        }
        if status.phase == EACSpotifyOnly {
            return ("Только звук Spotify", "music.note", .secondary)
        }
        if status.catalogCount < 0 {
            return ("База недоступна", "exclamationmark.triangle.fill", .orange)
        }
        if status.catalogCount == 0 {
            return ("Загрузка базы…", "arrow.down.circle.fill", .blue)
        }
        switch status.phase {
        case EACReplacing: return ("Подмена активна", "waveform", .green)
        case EACSyncing: return ("Поиск совпадения звука", "waveform", .blue)
        case EACDownloading: return ("Загрузка оригинала…", "arrow.down.circle.fill", .blue)
        case EACDownloadFailed: return ("Ошибка загрузки оригинала", "exclamationmark.triangle.fill", .orange)
        case EACDecodeFailed: return ("Не удалось прочитать аудио", "exclamationmark.triangle.fill", .orange)
        case EACUnsupported: return ("Проверь скорость 1× и аудиовыход", "speaker.slash.fill", .orange)
        case EACUnknownTrack: return ("Не удалось определить трек", "questionmark.circle", .secondary)
        case EACPaused: return ("Пауза", "pause.circle.fill", .secondary)
        case EACMissing: return ("Трек не найден в базе", "music.note", .secondary)
        case EACWaitingAudio: return ("Ожидание аудиосигнала", "speaker.wave.2.fill", .secondary)
        default: return ("Ожидание данных плеера", "music.note", .secondary)
        }
    }

    private func refresh() {
        guard !reading else { return }
        reading = true
        EACReadStatus { snapshot in
            status = snapshot
            reading = false
        }
    }

    var body: some View {
        let item = display
        Section {
            HStack(spacing: 12) {
                Image(systemName: item.icon)
                    .font(.headline)
                    .foregroundColor(item.color)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(item.color.opacity(0.14)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("AntiCensor · №6").font(.headline)
                    Text(verbatim: item.label).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    if status.catalogCount > 0 {
                        Text("В базе \(status.catalogCount)").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .onAppear(perform: refresh)
            .onReceive(updates) { _ in refresh() }

            Picker("Источник звука", selection: Binding(
                get: { status.phase != EACSpotifyOnly },
                set: { enabled in
                    EACSetReplacementEnabled(enabled)
                    status.phase = enabled ? EACWaiting : EACSpotifyOnly
                    refresh()
                }
            )) {
                Text("Подмена").tag(true)
                Text("Spotify").tag(false)
            }
            .pickerStyle(SegmentedPickerStyle())
            .disabled(status.phase == EACConflict)
        }
    }
}

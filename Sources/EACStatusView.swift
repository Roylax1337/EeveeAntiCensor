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
        if status.phase == EACExcluded {
            return ("Трек в исключениях", "minus.circle", .secondary)
        }
        if status.phase == EACPaused {
            return ("Пауза", "pause.fill", .secondary)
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

    private var automatic: Binding<Bool> {
        Binding(
            get: { status.phase != EACSpotifyOnly },
            set: { enabled in
                EACSetReplacementEnabled(enabled)
                status.phase = enabled ? EACWaiting : EACSpotifyOnly
                refresh()
            }
        )
    }

    private var catalogLabel: String {
        if status.catalogCount < 0 { return "Недоступен" }
        if status.catalogCount == 0 { return "Загрузка…" }
        return "Записей в базе · \(status.catalogCount)"
    }

    var body: some View {
        let item = display
        List {
            Section(header: Text("Воспроизведение"), footer: Text(
                "Если в каталоге есть версия без цензуры, она включится после синхронизации. Отдельные треки можно исключить в меню AntiCensor на обложке плеера. Для них всегда звучит Spotify."
            )) {
                SettingsToggle(title: "Автоподмена", subtitle: "Кроме исключений",
                               icon: "waveform", color: EeveeTheme.accent, isOn: automatic)
                    .disabled(status.phase == EACConflict)
            }

            Section(header: Text("Состояние"), footer: Text("AntiCensor · 1.0.0-beta.1")) {
                SettingsLabel(title: item.label, icon: item.icon, color: item.color)
                if let catalog = URL(string: "https://github.com/Kochan29k/spotify-anticensor-addons/tree/main/data") {
                    Link(destination: catalog) {
                        SettingsLabel(title: "Каталог", subtitle: catalogLabel,
                                      icon: "music.note.list", color: .purple, chevron: true)
                    }
                    .accessibilityHint("Открыть базу треков на GitHub")
                }
            }
        }
        .eeveeSettingsStyle()
        .onAppear(perform: refresh)
        .onReceive(updates) { _ in refresh() }
    }
}

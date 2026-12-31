import Combine
import EACBridge
import SwiftUI

// Spotify draws its mini-player above Eevee's hosting view. Keep the
// clearance inside the scrollable list so the last action can scroll past it.
private struct EACPlayerClearance: View {
    var body: some View {
        Section {
            Color.clear
                .frame(height: 112)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct EACCatalogMenu: View {
    let subtitle: String
    let sourceStatus: String
    @Environment(\.openURL) private var openURL

    private func source(_ title: String, icon: String, path: String) -> some View {
        Button {
            if let url = URL(string: "https://github.com/" + path) { openURL(url) }
        } label: {
            Label(title, systemImage: icon)
        }
    }

    var body: some View {
        Menu {
            Section(header: Text(sourceStatus)) {
                source("Резерв каталога", icon: "externaldrive", path: "Roylax1337/EeveeAntiCensor/tree/main/catalog")
            }
            Section(header: Text("Исходные проекты")) {
                source("Spotify · AntiCensor Add-ons", icon: "music.note.list",
                       path: "Kochan29k/spotify-anticensor-addons/tree/main/data")
                source("Яндекс Музыка · FkCensorData", icon: "music.note",
                       path: "fcensor-data/FkCensorData")
                source("Архив · Hazzz895", icon: "archivebox",
                       path: "Hazzz895/FckCensorData")
            }
        } label: {
            HStack(spacing: 0) {
                SettingsLabel(title: "Каталог", subtitle: subtitle, icon: "music.note.list", color: .purple)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("Показать источники каталога")
    }
}

private struct EACCacheMenu: View {
    private let sizes: [UInt32] = [256, 512, 1024, 2048, 4096]
    @State private var limit: UInt32 = 256
    @State private var bytes: UInt64 = 0
    @State private var tracks: UInt32 = 0
    @State private var reading = true

    private func refresh() {
        reading = true
        EACReadCache { size, used, count in
            limit = size
            bytes = used
            tracks = count
            reading = false
        }
    }

    private func trackCount(_ n: Int) -> String {
        if !(11...14).contains(n % 100) {
            if n % 10 == 1 { return "\(n) трек" }
            if (2...4).contains(n % 10) { return "\(n) трека" }
        }
        return "\(n) треков"
    }

    private func option(_ size: UInt32) -> String {
        // Start with 4 MiB per song until a few actual downloads are available.
        let average = tracks >= 5 && bytes > 0 ? Double(bytes) / Double(tracks) : 4 * 1048576.0
        let capacity = Int((Double(size) * 1048576 / average).rounded(.down))
        let label = size < 1024 ? "\(size) МБ" : "\(size / 1024) ГБ"
        return "\(label) · ≈ \(trackCount(capacity))"
    }

    var body: some View {
        Menu {
            Section(header: Text("Занято \(bytes / 1048576) МБ · \(trackCount(Int(tracks)))")) {
                ForEach(sizes, id: \.self) { size in
                    Button {
                        guard size != limit else { return }
                        EACSetCacheLimit(size)
                        refresh()
                    } label: {
                        if limit == size {
                            Label(option(size), systemImage: "checkmark")
                        } else {
                            Text(option(size))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 0) {
                SettingsLabel(title: "Кеш замен", subtitle: reading ? "Подсчёт…" : option(limit),
                              icon: "internaldrive.fill", color: .blue)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .disabled(reading)
        .onAppear(perform: refresh)
    }
}

private struct EACOfflineView: View {
    @State private var status = EACOfflineStatus()
    @State private var message = "Проверка…"
    @State private var currentID: String?
    @State private var size = "Подсчёт…"
    @State private var measured: UInt32?
    @State private var reading = false
    @State private var measuring = false
    @State private var confirmClear = false
    private let updates = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private func refresh() {
        guard !reading else { return }
        reading = true
        EACReadOffline { snapshot, label, sid in
            reading = false
            status = snapshot
            message = label
            currentID = sid
            // A whole-directory scan is unnecessary for every progress update.
            if !snapshot.running && !measuring && measured != snapshot.revision {
                measuring = true
                EACReadSavedSize { bytes, tracks in
                    let amount = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                    size = "На устройстве · \(tracks) · \(amount)"
                    measured = snapshot.revision
                    measuring = false
                }
            }
        }
    }

    private func perform(_ action: EACOfflineAction) {
        EACOfflinePerform(action, currentID)
        refresh()
    }

    private var libraryNote: String {
        if !status.bridge {
            return "В этой версии Eevee нет совместимого интерфейса списка загрузок. Сохранение при прослушивании работает отдельно."
        }
        if !status.library {
            return "Проверка читает только список уже скачанных треков. Для сохранения при прослушивании Pixie не нужен."
        }
        let note = status.idOnly ? "Доступен только поиск по ID. " : ""
        return note + "Автосохранение проверяет новые загрузки после уведомления Pixie и примерно раз в 30 секунд, пока Spotify открыт. Треки из исключений пропускаются. Ограничение Wi-Fi действует только на массовую загрузку."
    }

    var body: some View {
        List {
            Section(header: Text("На устройстве"), footer: Text(
                "Сохранённые замены остаются после очистки кеша. Для прослушивания без интернета сам трек должен быть доступен офлайн в Spotify."
            )) {
                SettingsLabel(title: "Сохранённые замены", subtitle: status.running ? "Обновление…" : size,
                              icon: "internaldrive.fill", color: .blue)
                SettingsToggle(title: "Сохранять при прослушивании", subtitle: "После синхронизации, из кеша",
                               icon: "waveform", color: EeveeTheme.accent,
                               isOn: Binding(get: { status.keepPlayed },
                                             set: { perform($0 ? EACKeepPlayedOn : EACKeepPlayedOff) }))
                    .disabled(!status.available || (!status.keepPlayed && !status.enabled))
                Button { perform(EACSaveCurrent) } label: {
                    SettingsLabel(title: status.currentSaved ? "Текущая замена сохранена" : "Сохранить текущую замену",
                                  subtitle: status.currentSaved ? "На устройстве" : "Из кеша плеера",
                                  icon: status.currentSaved ? "checkmark.circle.fill" : "arrow.down.circle.fill",
                                  color: EeveeTheme.accent)
                }
                .disabled(currentID == nil || status.running)
            }
            Section(header: Text("Загрузки Spotify"), footer: Text(libraryNote)) {
                if status.library || status.automatic {
                    SettingsToggle(title: "Автосохранение загрузок", icon: "arrow.triangle.2.circlepath", color: .green,
                                   isOn: Binding(get: { status.automatic },
                                                 set: { perform($0 ? EACAutoOn : EACAutoOff) }))
                        .disabled(!status.automatic && (!status.enabled || !status.available))
                    SettingsToggle(title: "Только по Wi-Fi", icon: "wifi", color: .blue,
                                   isOn: Binding(get: { status.wifiOnly },
                                                 set: { perform($0 ? EACWiFiOnly : EACAnyNetwork) }))
                        .disabled(status.running)
                }
                if status.running {
                    Button { perform(EACStopScan) } label: {
                        SettingsLabel(title: "Остановить", icon: "stop.fill", color: .orange)
                    }
                } else if status.bridge && !status.library {
                    Button { perform(EACCheckLibrary) } label: {
                        SettingsLabel(title: "Проверить список Pixie", subtitle: "Без скачивания файлов",
                                      icon: "checkmark.circle", color: .blue)
                    }
                    .disabled(!status.available)
                } else if status.library {
                    Button { perform(EACScanDownloads) } label: {
                        SettingsLabel(title: "Скачать доступные замены", icon: "arrow.down.to.line", color: .blue)
                    }
                    .disabled(!status.enabled || !status.available)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(message)
                    if status.total > 0 {
                        if status.running {
                            ProgressView(value: Double(status.checked), total: Double(status.total))
                        }
                        Text("Проверено \(status.checked) из \(status.total) · новых \(status.saved) · ошибок \(status.failed)")
                            .font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                    }
                }
            }
            Section {
                Button { confirmClear = true } label: {
                    SettingsLabel(title: "Удалить сохранённые замены", icon: "trash.fill", color: .red)
                }
                .disabled(!status.available)
                .alert(isPresented: $confirmClear) {
                    Alert(title: Text("Удалить сохранённые замены?"),
                          message: Text("Автосохранение выключится. Загрузки Spotify и обычный кеш останутся."),
                          primaryButton: .destructive(Text("Удалить")) { perform(EACClearSaved) },
                          secondaryButton: .cancel(Text("Отмена")))
                }
            }
            EACPlayerClearance()
        }
        .eeveeSettingsStyle()
        .onAppear(perform: refresh)
        .onReceive(updates) { _ in refresh() }
    }
}

private struct EACDownloadLabel: View {
    let level: Int
    let detail: String?

    var body: some View {
        let active: Color = level == 1 ? .red : level == 2 ? .yellow : .green
        HStack(spacing: 14) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4) { index in
                    RoundedRectangle(cornerRadius: 0.8)
                        .fill(index < level ? active : Color.white.opacity(0.27))
                        .frame(width: 3, height: CGFloat(4 + 3 * index))
                }
            }
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: 0.12)))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Загрузка оригинала…")
                if let detail {
                    Text(detail).font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 2)
    }
}

struct EACSettingsLink: View {
    @ObservedObject private var releases = EACUpdates.shared

    var body: some View {
        SettingsLink(title: "AntiCensor",
                     subtitle: releases.state.available.map { "Доступно обновление · \($0.version)" }
                        ?? "Подмена звука и каталог",
                     icon: "waveform", color: EeveeTheme.accent) {
            EACStatusView()
        }
    }
}

struct EACStatusView: View {
    @ObservedObject private var releases = EACUpdates.shared
    @State private var status = EACStatus(catalogCount: 0, phase: EACWaiting)
    @State private var reading = false
    @State private var detail: String?
    @State private var signal: Int32 = 0
    @State private var checkingCatalog = false
    @State private var catalogMessage: String?
    @State private var sourceStatus: String?
    @State private var nextSourceRead = Date.distantPast
    @State private var usageEnabled = EACStatisticsEnabled()
    @State private var usageHost: String?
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
        case EACDownloading: return ("Ожидание повтора", "clock.arrow.circlepath", .orange)
        case EACDownloadFailed: return ("Ошибка загрузки оригинала", "exclamationmark.triangle.fill", .orange)
        case EACDecodeFailed: return ("Не удалось прочитать аудио", "exclamationmark.triangle.fill", .orange)
        case EACUnsupported: return ("Проверь скорость 1× и аудиовыход", "speaker.slash.fill", .orange)
        case EACUnknownTrack: return ("Не удалось определить трек", "questionmark.circle", .secondary)
        case EACMissing: return ("Нет точного совпадения", "music.note", .secondary)
        case EACWaitingAudio: return ("Ожидание аудиосигнала", "speaker.wave.2.fill", .secondary)
        default: return ("Ожидание данных плеера", "music.note", .secondary)
        }
    }

    private func refreshSourceStatus() {
        EACReadCatalogSource { summary, host in
            sourceStatus = summary
            usageHost = host
        }
    }

    private func refresh() {
        guard !reading else { return }
        reading = true
        if Date() >= nextSourceRead {
            nextSourceRead = Date().addingTimeInterval(5)
            refreshSourceStatus()
        }
        EACReadStatus { snapshot, message, strength in
            status = snapshot
            detail = message
            signal = strength
            reading = false
        }
    }

    private func checkCatalog() {
        guard !checkingCatalog else { return }
        checkingCatalog = true
        EACRefreshCatalog { result in
            checkingCatalog = false
            refreshSourceStatus()
            switch result {
            case EACCatalogChecked:
                catalogMessage = "Проверено в " + DateFormatter.localizedString(
                    from: Date(), dateStyle: .none, timeStyle: .short)
            case EACCatalogPartial:
                catalogMessage = "Обновлено частично. Повторить"
            default:
                catalogMessage = "Не удалось обновить. Повторить"
            }
            refresh()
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

    private var usageNote: String {
        guard usageEnabled else { return "Счётчик выключен. Все функции AntiCensor доступны." }
        guard sourceStatus != nil else { return "Загрузка настроек счётчика…" }
        guard usageHost != nil else { return "Сервер не подключён, статистика пока не отправляется." }
        return "При проверке каталога передаются версия мода и число дней с прошлой отметки, не чаще раза в день."
    }

    private var usageFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Только для разработки AntiCensor. Счётчик помогает планировать обновления и оценивать нагрузку на каталог.")
            Text(usageNote)
            DisclosureGroup("Как работает счётчик") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Нагрузку оцениваем примерно, по числу активных установок. Счётчик не измеряет трафик. Сведения о версиях помогают понять, какие из них ещё нужно поддерживать.")
                    if !usageEnabled || usageHost == nil {
                        Text("Если счётчик включён и сервер подключён, при проверке каталога передаются версия мода и число дней с прошлой отметки, не чаще раза в день.")
                    }
                    Text("В статистику не входят аккаунт Spotify, ID устройства и история прослушивания. Cloudflare видит IP при подключении. Счётчик сохраняет только общие итоги.")
                    if let host = usageHost {
                        Text(verbatim: host)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var catalogLabel: String {
        if status.catalogCount < 0 { return "Недоступен" }
        if status.catalogCount == 0 { return "Загрузка…" }
        return "Записей в базе · \(status.catalogCount)"
    }

    var body: some View {
        let item = display
        let sourceStatus = self.sourceStatus ?? "Загрузка источников…"
        List {
            if let release = releases.state.available {
                Section {
                    Link(destination: release.url) {
                        SettingsLabel(title: "Доступно обновление",
                                      subtitle: releases.ipa ? "IPA \(release.version) · Открыть в Telegram"
                                                             : "\(release.version) · Открыть на GitHub",
                                      icon: "arrow.down.circle.fill", color: EeveeTheme.accent, chevron: true)
                    }
                    .accessibilityHint(releases.ipa ? "Открыть пост со сборкой" : "Открыть релиз")
                }
            }

            Section(header: Text("Воспроизведение"), footer: Text(
                "Серая E — отметка Spotify. Красная E означает, что найдена запись в каталоге. Зелёная E в мини-плеере появляется во время подмены."
            )) {
                SettingsToggle(title: "Автоподмена", subtitle: "Кроме исключений",
                               icon: "waveform", color: EeveeTheme.accent, isOn: automatic)
                    .disabled(status.phase == EACConflict)
                SettingsLink(title: "Исключения", subtitle: "Треки без подмены",
                             icon: "minus.circle.fill", color: .red) {
                    EACExclusionsView()
                }
                .disabled(status.phase == EACConflict)
                SettingsLink(title: "Офлайн-замены", subtitle: "Сохранение на устройстве",
                             icon: "arrow.down.circle.fill", color: .blue) {
                    EACOfflineView()
                }
                .disabled(status.phase == EACConflict)
                EACCacheMenu()
                    .disabled(status.phase == EACConflict)
            }

            Section(header: Text("Состояние")) {
                if status.phase == EACDownloading && signal >= 0 {
                    EACDownloadLabel(level: Int(signal), detail: detail)
                } else {
                    SettingsLabel(title: item.label, subtitle: detail, icon: item.icon, color: item.color)
                }
                EACCatalogMenu(subtitle: catalogLabel, sourceStatus: sourceStatus)
                Button(action: checkCatalog) {
                    SettingsLabel(title: "Обновить каталог",
                                  subtitle: checkingCatalog ? "Загрузка источников…" : (catalogMessage ?? sourceStatus),
                                  icon: "arrow.triangle.2.circlepath", color: .blue)
                }
                .disabled(checkingCatalog || status.phase == EACConflict)
            }

            Section(header: Text("Конфиденциальность"), footer: usageFooter) {
                SettingsToggle(title: "Счётчик установок", subtitle: "Без данных о треках",
                               icon: "chart.bar.fill", color: .blue,
                               isOn: Binding(get: { usageEnabled }, set: { enabled in
                                   EACSetStatisticsEnabled(enabled)
                                   usageEnabled = enabled
                               }))
            }

            Section(header: Text("О проекте")) {
                Button(action: releases.check) {
                    SettingsLabel(title: "Проверить обновления",
                                  subtitle: releases.state.checking
                                    ? (releases.ipa ? "Проверка Telegram…" : "Проверка GitHub…")
                                    : releases.state.message,
                                  icon: "arrow.triangle.2.circlepath", color: EeveeTheme.accent)
                }
                .disabled(releases.state.checking)
                if let telegram = URL(string: EACIPAPost.channel) {
                    Link(destination: telegram) {
                        SettingsLabel(title: "Telegram", subtitle: "Сборки и новости",
                                      icon: "paperplane.fill", color: .blue, chevron: true)
                    }
                    .accessibilityHint("Открыть канал EeveeAntiCensor")
                }
                if let chat = URL(string: "https://t.me/EeveeAntiCensorChat") {
                    Link(destination: chat) {
                        SettingsLabel(title: "Ошибки и предложения", subtitle: "Чат проекта в Telegram",
                                      icon: "bubble.left.and.bubble.right.fill", color: .purple, chevron: true)
                    }
                    .accessibilityHint("Открыть чат в Telegram, чтобы сообщить об ошибке или предложить улучшение")
                }
                if let repository = URL(string: EACRelease.repository) {
                    Link(destination: repository) {
                        SettingsLabel(title: "EeveeAntiCensor на GitHub", subtitle: "Версия \(releases.installed)",
                                      icon: "arrow.up.right.square",
                                      color: EeveeTheme.accent, chevron: true)
                    }
                    .accessibilityHint("Открыть репозиторий проекта")
                }
            }
            EACPlayerClearance()
        }
        .eeveeSettingsStyle()
        .onAppear(perform: refresh)
        .onReceive(updates) { _ in refresh() }
    }
}

private struct EACExclusion: Identifiable {
    let id: String
    let title: String
    let artist: String

    init?(_ row: [String: String]) {
        guard let key = row["id"] else { return nil }
        id = key
        let name = row["title"] ?? ""
        title = name.isEmpty ? "Трек Spotify" : name
        artist = name.isEmpty ? key : (row["artist"] ?? "")
    }
}

private struct EACExclusionsView: View {
    @State private var tracks: [EACExclusion] = []
    @State private var loaded = false
    @State private var editing = false
    @State private var selected = Set<String>()
    @State private var confirming = false

    private func refresh() {
        EACReadExclusions { rows in
            tracks = rows.compactMap(EACExclusion.init).sorted {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            selected.formIntersection(tracks.map(\.id))
            if tracks.isEmpty { editing = false }
            loaded = true
        }
    }

    private func remove(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        EACRemoveExclusions(Array(ids))
        tracks.removeAll { ids.contains($0.id) }
        selected.removeAll()
        editing = false
    }

    private var controls: some View {
        HStack {
            if editing {
                Button(selected.count == tracks.count ? "Снять выделение" : "Выделить все") {
                    if selected.count == tracks.count {
                        selected.removeAll()
                    } else {
                        selected = Set(tracks.map(\.id))
                    }
                }
            } else {
                Text("Треков · \(tracks.count)").foregroundColor(.secondary)
            }
            Spacer()
            Button(editing ? "Готово" : "Изменить") {
                selected.removeAll()
                editing.toggle()
            }
        }
        .buttonStyle(BorderlessButtonStyle())
    }

    private func label(_ track: EACExclusion) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(track.title).foregroundColor(.primary).lineLimit(2)
            if !track.artist.isEmpty {
                Text(track.artist).font(.footnote).foregroundColor(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }

    private func selectableRow(_ track: EACExclusion) -> some View {
        let checked = selected.contains(track.id)
        return Button {
            if checked { selected.remove(track.id) }
            else { selected.insert(track.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(checked ? EeveeTheme.accent : Color.secondary)
                    .accessibilityHidden(true)
                label(track)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .accessibilityValue(Text(checked ? "Выбрано" : "Не выбрано"))
    }

    var body: some View {
        List {
            if !loaded {
                ProgressView()
            } else if tracks.isEmpty {
                SettingsLabel(title: "Нет исключений", subtitle: "Добавление через меню на обложке",
                              icon: "music.note", color: EeveeTheme.accent)
            } else {
                Section {
                    controls
                    if editing {
                        Button("Удалить из исключений (\(selected.count))") { confirming = true }
                            .foregroundColor(selected.isEmpty ? Color.secondary : .red)
                            .disabled(selected.isEmpty)
                    }
                }
                Section(footer: Text("Удаление из исключений снова разрешает автоподмену. Треки останутся в медиатеке Spotify.")) {
                    if editing {
                        ForEach(tracks) { track in selectableRow(track) }
                    } else {
                        ForEach(tracks) { track in label(track) }
                            .onDelete { offsets in
                                remove(Set(offsets.map { tracks[$0].id }))
                            }
                    }
                }
            }
            EACPlayerClearance()
        }
        .eeveeSettingsStyle()
        .onAppear(perform: refresh)
        .alert(isPresented: $confirming) {
            Alert(title: Text("Убрать из исключений?"),
                  message: Text("Выбрано треков — \(selected.count)."),
                  primaryButton: .destructive(Text("Удалить")) { remove(selected) },
                  secondaryButton: .cancel(Text("Отмена")))
        }
    }
}

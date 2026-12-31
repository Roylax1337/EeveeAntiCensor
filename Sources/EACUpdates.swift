import Foundation
#if canImport(Combine)
import Combine
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Only accept release tags used by this project. A final version sorts
// after its prereleases, and beta.10 sorts after beta.9.
struct EACRelease: Comparable {
    static let repository = "https://github.com/Roylax1337/EeveeAntiCensor"
    let tag: String
    private let order: [Int]
    var version: String { tag.hasPrefix("v") ? String(tag.dropFirst()) : tag }
    var url: URL? { URL(string: Self.repository + "/releases/tag/" + tag) }

    init?(_ tag: String) {
        guard tag.utf8.count <= 64 else { return nil }
        let name = tag.hasPrefix("v") ? tag.dropFirst() : tag[...]
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }
        func number(_ s: Substring) -> Int? {
            guard let n = Int(s), n >= 0, String(n) == s else { return nil }
            return n
        }
        let base = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard base.count == 3, let major = number(base[0]), let minor = number(base[1]),
              let patch = number(base[2]) else { return nil }
        var channel = 3, build = 0
        if parts.count == 2 {
            let suffix = parts[1].split(separator: ".", omittingEmptySubsequences: false)
            guard suffix.count == 2, let index = ["alpha", "beta", "rc"].firstIndex(of: String(suffix[0])),
                  let serial = number(suffix[1]) else { return nil }
            channel = index
            build = serial
        }
        self.tag = tag
        order = [major, minor, patch, channel, build]
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.order.lexicographicallyPrecedes(rhs.order) }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.order == rhs.order }

    enum Result {
        case available(EACRelease), current, unavailable, limited
    }

    // GitHub's /latest excludes betas. Ignore draft releases, unrelated
    // tags and arbitrary URLs supplied by a response.
    static func compare(_ data: Data?, status: Int, installed: String) -> Result {
        struct Release: Decodable {
            let tag_name: String
            let draft: Bool
        }
        if status == 403 || status == 429 { return .limited }
        guard status == 200, let data, let local = Self(installed),
              let list = try? JSONDecoder().decode([Release].self, from: data),
              let newest = list.compactMap({ $0.draft ? nil : Self($0.tag_name) }).max()
        else { return .unavailable }
        return newest > local ? .available(newest) : .current
    }

    static func check(installed: String, completion: @escaping (Result) -> Void) {
        let endpoint = URL(string: "https://api.github.com/repos/Roylax1337/EeveeAntiCensor/releases?per_page=100")!
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("EeveeAntiCensor", forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config)
        session.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let result = error == nil && response?.url == endpoint
                ? compare(data, status: status, installed: installed) : .unavailable
            DispatchQueue.main.async { completion(result) }
        }.resume()
        session.finishTasksAndInvalidate()
    }
}

// Telegram's public feed includes document titles. For small channels /s/
// redirects to the channel profile and only individual post pages expose
// the caption (og:description). Never trust a link from the caption.
struct EACIPAPost: Codable, Equatable {
    static let channel = "https://t.me/EeveeAntiCensor"
    static let feed = URL(string: "https://t.me/s/EeveeAntiCensor")!
    let id: Int
    let version: String

    var url: URL { URL(string: "\(Self.channel)/\(id)")! }

    // Only the project's IPA names count. A Spotify/Eevee version or an
    // announcement mentioning "IPA" alone must not trigger an update.
    private static let file = try! NSRegularExpression(
        pattern: #"(?i)(?<![\w.-])(?:Patched|NoPatch)_EeveeAntiCensor-([v0-9a-z.-]{1,64}?)(?:_Pixie)?\.ipa(?![\w./-])"#)
    private static let heading = try! NSRegularExpression(
        pattern: #"(?im)^[^a-z0-9\n]{0,16}EeveeAntiCensor[ \t]+(?:[-–—·][ \t]+)?(v?[0-9][0-9a-z.-]{0,63}|beta\.[0-9]{1,6})(?=[ \t\r\n]|$)"#)

    static func parse(_ text: String, id: Int) -> Self? {
        guard id > 0, id <= Int32.max, text.utf8.count <= 65536 else { return nil }
        let names = file.captures(in: text)
        let declared = heading.captures(in: text).first.flatMap { name in
            let tag = name.lowercased()
            // The original heading in the channel was "EeveeAntiCensor — beta.17".
            return EACRelease(tag.hasPrefix("beta.") ? "1.0.0-" + tag : tag)
        }
        if let name = names.first {
            guard let release = EACRelease(name.lowercased()),
                  declared == nil || declared == release,
                  names.dropFirst().allSatisfy({ EACRelease($0.lowercased()) == release }) else { return nil }
            return Self(id: id, version: release.version)
        }
        let lower = text.lowercased()
        guard let declared, lower.range(of: #"(?:^|\s)#release(?:\s|$)"#, options: .regularExpression) != nil,
              lower.range(of: #"\b(?:patched|nopatch|ipa)\b"#, options: .regularExpression) != nil
        else { return nil }
        return Self(id: id, version: declared.version)
    }

    private static let message = try! NSRegularExpression(
        pattern: #"(?i)\bdata-post="([a-z0-9_]+)/([1-9][0-9]{0,9})""#)
    private static let content = try! NSRegularExpression(
        pattern: #"(?is)<div\b[^>]*\bclass="tgme_widget_message_(?:document_title|text)\b[^"]*"[^>]*>(.*?)</div>"#)
    private static let description = try! NSRegularExpression(
        pattern: #"(?i)<meta\s+property="og:description"\s+content="([^"]*)""#)

    static func preview(_ html: String) -> [Self] {
        let page = html as NSString
        let matches = message.matches(in: html, range: NSRange(location: 0, length: page.length))
        var posts = [Self]()
        for (index, match) in matches.enumerated() {
            let start = NSMaxRange(match.range)
            let end = index + 1 < matches.count ? matches[index + 1].range.location : page.length
            guard page.substring(with: match.range(at: 1)).lowercased() == "eeveeanticensor",
                  let id = Int(page.substring(with: match.range(at: 2))), end - start <= 131072 else { continue }
            let block = page.substring(with: NSRange(location: start, length: end - start))
            guard !block.contains("tgme_widget_message_forwarded_from") else { continue }
            let body = content.captures(in: block).joined(separator: "\n")
                .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
            if let post = parse(body, id: id) { posts.append(post) }
        }
        return posts
    }

    static func caption(_ html: String, id: Int) -> String? {
        guard html.contains("data-telegram-post=\"EeveeAntiCensor/\(id)\"") else { return nil }
        return description.captures(in: html).first
    }
}

private extension NSRegularExpression {
    func captures(in text: String) -> [String] {
        let source = text as NSString
        return matches(in: text, range: NSRange(location: 0, length: source.length))
            .map { source.substring(with: $0.range(at: 1)) }
    }
}

// The last confirmed public post is a cursor, not a release number. Channel
// news and album messages can have their own numbers or leave gaps.
struct EACTelegramIndex: Codable, Equatable {
    var cursor = 15 // Existing public beta.17 release, also the first lookup on a fresh install.
    var latest: EACIPAPost?

    mutating func record(_ post: EACIPAPost) {
        guard let version = EACRelease(post.version) else { return }
        cursor = max(cursor, post.id)
        if let latest, let old = EACRelease(latest.version),
           version < old || (version == old && post.id < latest.id) { return }
        latest = post
    }

    func available(for installed: String) -> EACIPAPost? {
        guard let latest, latest.id > 0, latest.id <= Int32.max,
              let version = EACRelease(latest.version), let local = EACRelease(installed),
              version > local else { return nil }
        return latest
    }
}

enum EACTelegram {
    typealias Load = (URL, @escaping (String?) -> Void) -> Void
    typealias Completion = (EACTelegramIndex, Bool) -> Void

    // A check only reads public HTML. No Telegram credentials, cookies,
    // playback data, analytics headers, WebView or IPA downloads.
    static func check(_ cached: EACTelegramIndex, completion: @escaping Completion) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration: config)
        let deadline = ProcessInfo.processInfo.systemUptime + 18
        lookup(cached, load: { url, receive in
            guard ProcessInfo.processInfo.systemUptime < deadline else { receive(nil); return }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
            request.setValue("text/html", forHTTPHeaderField: "Accept")
            request.setValue("EeveeAntiCensor", forHTTPHeaderField: "User-Agent")
            let task = session.dataTask(with: request) { data, response, error in
                guard error == nil, let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.url == url || (url == EACIPAPost.feed && http.url?.absoluteString == EACIPAPost.channel),
                      let data, data.count <= 1_048_576 else { receive(nil); return }
                receive(String(data: data, encoding: .utf8))
            }
            task.priority = URLSessionTask.lowPriority
            task.resume()
        }, completion: { index, complete in
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async { completion(index, complete) }
        })
    }

    static func lookup(_ cached: EACTelegramIndex, load: @escaping Load, completion: @escaping Completion) {
        load(EACIPAPost.feed) { html in
            guard let html else { completion(cached, false); return }
            let posts = EACIPAPost.preview(html)
            if !posts.isEmpty {
                var index = EACTelegramIndex()
                for post in posts { index.record(post) }
                completion(index, true)
                return
            }
            guard html.contains("tgme_page_description") && html.contains("domain=EeveeAntiCensor") else {
                completion(cached, false)
                return
            }
            // An optional link to a release in the public channel bio can
            // jump straight over a long gap (e.g. deleted announcements).
            var start = cached.cursor
            if let range = html.range(of: #"(?i)\bt\.me/EeveeAntiCensor/[1-9][0-9]{0,9}\b"#, options: .regularExpression),
               let id = Int(html[range].split(separator: "/").last ?? ""), id <= Int32.max {
                start = max(start, id)
            }
            follow(start, index: cached, remaining: 8, empty: 0, load: load, completion: completion)
        }
    }

    // Public small-channel fallback. Re-read the cursor to pick up caption
    // edits. Stop at three empty pages or a hard per-check budget. A backlog
    // continues from the confirmed cursor, never from a guessed message ID.
    private static func follow(_ id: Int, index: EACTelegramIndex, remaining: Int, empty: Int,
                               load: @escaping Load, completion: @escaping Completion) {
        guard id > 0, id <= Int32.max, remaining > 0,
              let url = URL(string: "\(EACIPAPost.channel)/\(id)") else { completion(index, false); return }
        load(url) { html in
            guard let html else { completion(index, false); return }
            var next = index
            var gaps = 0
            if let caption = EACIPAPost.caption(html, id: id) {
                next.cursor = id
                if let post = EACIPAPost.parse(caption, id: id) {
                    next.record(post)
                } else if next.latest?.id == id {
                    next.latest = nil
                }
            } else if html.contains("tgme_page_extra") && html.contains("domain=EeveeAntiCensor&post=\(id)\"") {
                if next.latest?.id == id { next.latest = nil }
                gaps = empty + 1
                if gaps >= 3 { completion(next, next.latest != nil); return }
            } else {
                completion(index, false)
                return
            }
            follow(id + 1, index: next, remaining: remaining - 1, empty: gaps, load: load, completion: completion)
        }
    }
}

// One instance per process. Both settings screens observe the same result,
// including checks completed before either screen was created.
final class EACUpdates {
    static let shared = EACUpdates(installed: "@EAC_VERSION@", ipa: "@EAC_PACKAGE@" == "ipa")
    private static let key = "com.roylax1337.eac.telegramReleases.v1"
    let installed: String
    let ipa: Bool
    private let defaults: UserDefaults
    private let fetch: (EACTelegramIndex, @escaping EACTelegram.Completion) -> Void
    private var index: EACTelegramIndex
    private var started = false

    struct State {
        var checking = false
        var message: String
        var available: (version: String, url: URL)?
    }

    #if canImport(Combine)
    @Published
    #endif
    private(set) var state: State

    init(installed: String, ipa: Bool, defaults: UserDefaults = .standard,
         fetch: @escaping (EACTelegramIndex, @escaping EACTelegram.Completion) -> Void = EACTelegram.check) {
        self.installed = installed
        self.ipa = ipa
        self.defaults = defaults
        self.fetch = fetch
        if ipa, let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(EACTelegramIndex.self, from: data),
           saved.cursor > 0, saved.cursor <= Int32.max {
            index = saved
        } else {
            index = EACTelegramIndex()
        }
        let cached = index.available(for: installed)
        state = State(message: ipa ? "IPA в Telegram" : "Релизы GitHub, включая беты",
                      available: cached.map { ($0.version, $0.url) })
    }

    func checkOnLaunch() {
        guard ipa, !started else { return }
        check()
    }

    func check() {
        guard !state.checking else { return }
        started = true
        state.checking = true
        if ipa {
            fetch(index) { [weak self] result, complete in
                guard let self else { return }
                if result != self.index, let data = try? JSONEncoder().encode(result) {
                    self.defaults.set(data, forKey: Self.key)
                }
                self.index = result
                let latest = result.available(for: self.installed)
                let message: String
                if !complete {
                    message = "Не удалось проверить. Повторить"
                } else if let latest {
                    message = "В Telegram · IPA \(latest.version)"
                } else {
                    message = "Более новых IPA не найдено"
                }
                self.state = State(message: message, available: latest.map { ($0.version, $0.url) })
            }
        } else {
            EACRelease.check(installed: installed) { [weak self] result in
                switch result {
                case .available(let release):
                    self?.state = State(message: "Доступна версия \(release.version)",
                                        available: release.url.map { (release.version, $0) })
                case .current: self?.state = State(message: "Более новых релизов нет")
                case .limited: self?.state = State(message: "Лимит GitHub. Повторить позже")
                case .unavailable: self?.state = State(message: "Не удалось проверить. Повторить")
                }
            }
        }
    }
}

#if canImport(Combine)
extension EACUpdates: ObservableObject {}
#endif

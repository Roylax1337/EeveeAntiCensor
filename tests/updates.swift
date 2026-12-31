import Foundation

@main
struct UpdateTests {
    static func main() {
        let local = "1.0.0-beta.4"
        func test(_ json: String, _ status: Int = 200) -> EACRelease.Result {
            EACRelease.compare(Data(json.utf8), status: status, installed: local)
        }
        let published = """
        [{"tag_name":"v1.0.0-beta.9","draft":false},{"tag_name":"1.0.0-beta.10","draft":false},
         {"tag_name":"v2.0.0","draft":true},{"tag_name":"v3.0.0/../x","draft":false}]
        """
        guard case let .available(newer) = test(published),
              case .current = test(#"[{"tag_name":"v1.0.0-beta.4","draft":false}]"#),
              case .current = test(#"[{"tag_name":"v1.0.0-beta.2","draft":false}]"#),
              case .unavailable = test("[]"), case .unavailable = test("bad JSON"),
              case .unavailable = test(published, 500), case .limited = test("", 429)
        else { fatalError("Unexpected update result") }
        precondition(newer.url?.absoluteString == EACRelease.repository + "/releases/tag/1.0.0-beta.10")
        let stable = Data(#"[{"tag_name":"v1.0.0-beta.17","draft":false},{"tag_name":"v1.0.0","draft":false}]"#.utf8)
        guard case let .available(release) = EACRelease.compare(stable, status: 200, installed: "1.0.0-beta.17"),
              release.version == "1.0.0",
              case .current = EACRelease.compare(stable, status: 200, installed: "1.0.0"),
              case .current = EACRelease.compare(Data(published.utf8), status: 200, installed: "1.0.0")
        else { fatalError("Unexpected stable release or beta downgrade") }
        precondition(EACRelease("v1.0.0")! > EACRelease("1.0.0-rc.3")!)
        precondition(EACRelease("v1.0.0") == EACRelease("1.0.0"))
        precondition(EACRelease("1.0.1-beta.1")! > EACRelease("1.0.0")!)
        for invalid in ["", "v", "1.0", "1.0.0-", "v1.0.0-beta.-1", "1.2.3?token", "1.0.0/other"] {
            precondition(EACRelease(invalid) == nil)
        }
        print("Release selection, beta ordering, drafts, errors and links passed")
        telegram()
        lifecycle()
        if CommandLine.arguments.contains("--telegram") {
            EACTelegram.check(EACTelegramIndex()) { index, complete in
                guard complete, let post = index.latest else { fatalError("Telegram release not verified") }
                print("Public Telegram IPA", post.version, post.url.absoluteString)
                exit(0)
            }
            dispatchMain()
        }
    }
}

private extension UpdateTests {
    static func telegram() {
        let v = "1.0.1"
        let files = "Patched_EeveeAntiCensor-1.0.1.ipa\nNoPatch_EeveeAntiCensor-1.0.1.ipa"
        let caption = "⬆️ EeveeAntiCensor — v1.0.1\niOS 16.1+ · Spotify 9.2.10 · Eevee 7.6.0\nPatched\nNoPatch\n#release"
        let old = "⬆️ EeveeAntiCensor — beta.17\nPatched\nNoPatch\n#release"
        let post = EACIPAPost(id: 18, version: v)
        precondition(EACIPAPost.parse(files, id: 18) == post)
        precondition(EACIPAPost.parse(caption, id: 18) == post)
        precondition(EACIPAPost.parse("🎧 EeveeAntiCensor 1.0.1 · IPA #release", id: 18) == post)
        precondition(EACIPAPost.parse("EeveeAntiCensor v1.0.2\n#release\n" + files, id: 18) == nil)
        precondition(EACIPAPost.parse(old, id: 15)?.version == "1.0.0-beta.17")
        precondition(EACIPAPost.parse("NoPatch_EeveeAntiCensor-1.0.1_Pixie.ipa", id: 18) == post)
        precondition(EACIPAPost.parse("Patched_EeveeAntiCensor-1.0.1-beta.11.ipa", id: 18)?.version == "1.0.1-beta.11")
        precondition(EACIPAPost.parse(files, id: -1) == nil)
        for text in ["Spotify 9.2.10 · Eevee 7.6.0 #release", "EeveeAntiCensor 1.0.1\nСкоро IPA",
                     "Patched_Other-9.0.0.ipa", "NoPatch_EeveeAntiCensor-1.0.1.ipa.exe",
                     files + "\nPatched_EeveeAntiCensor-2.0.0.ipa", "EeveeAntiCensor 1.0.1\nIPA #releaseNotes"] {
            precondition(EACIPAPost.parse(text, id: 18) == nil, text)
        }

        let preview = """
        <div data-post="EeveeAntiCensor/17"><div class="tgme_widget_message_text">News</div></div>
        <div data-post="EeveeAntiCensorChat/90"><div class="tgme_widget_message_document_title">Patched_EeveeAntiCensor-8.0.0.ipa</div></div>
        <div data-post="EeveeAntiCensor/18"><div class="tgme_widget_message_document_title" dir="auto">\(files)</div></div>
        <div data-post="EeveeAntiCensor/19"><div class="tgme_widget_message_text js-message_text" dir="auto"><b>EeveeAntiCensor 1.0.0</b><br/>IPA <a>#release</a></div></div>
        <div data-post="EeveeAntiCensor/20"><div class="tgme_widget_message_forwarded_from"></div><div class="tgme_widget_message_document_title">Patched_EeveeAntiCensor-8.0.0.ipa</div></div>
        """
        precondition(EACIPAPost.preview(preview).map(\.version) == ["1.0.1","1.0.0"])
        let profile = #"<div class="tgme_page_description">EAC</div><a href="tg://resolve?domain=EeveeAntiCensor">"#
        func page(_ id: Int, _ body: String) -> String {
            "<meta property=\"og:description\" content=\"\(body)\"><script data-telegram-post=\"EeveeAntiCensor/\(id)\"></script>"
        }
        func lookup(_ root: String?, _ pages: [Int: String] = [:], cached: EACTelegramIndex = EACTelegramIndex(),
                    fail: Int? = nil) -> (EACTelegramIndex, Bool, [Int]) {
            var requests: [Int] = []
            var result: (EACTelegramIndex, Bool)?
            EACTelegram.lookup(cached, load: { url, respond in
                if url == EACIPAPost.feed { respond(root); return }
                let id = Int(url.lastPathComponent)!
                precondition(url.absoluteString == "https://t.me/EeveeAntiCensor/\(id)")
                requests.append(id)
                let empty = "<div class=\"tgme_page_extra\"></div><a href=\"tg://resolve?domain=EeveeAntiCensor&post=\(id)\">"
                respond(id == fail ? nil : (pages[id] ?? empty))
            }, completion: { index, complete in
                precondition(result == nil)
                result = (index, complete)
            })
            return (result!.0, result!.1, requests)
        }
        let (feed, found, urls) = lookup(preview)
        precondition(found && urls.isEmpty && feed.latest == post)
        // The channel redirects to its profile, albums leave gaps, and a
        // subsequent news post must not hide a release or supply its URL.
        let (index, ok, ids) = lookup(profile, [15: page(15,old), 18: page(18,caption), 19: page(19,"News")])
        precondition(ok && ids == Array(15...22) && index.cursor == 19 && index.latest == post)
        precondition(index.available(for: "1.0.0")?.url.absoluteString == "https://t.me/EeveeAntiCensor/18")
        precondition(index.available(for: "1.0.1") == nil && index.available(for: "1.1.0") == nil)
        let (hint, _, linked) = lookup(profile + " https://t.me/EeveeAntiCensor/80", [80: page(80,caption)])
        precondition(hint.latest?.id == 80 && linked.first == 80)
        let (offline, complete, _) = lookup(profile, cached: index, fail: 19)
        precondition(!complete && offline == index)
        precondition(!lookup("<h1>Gateway</h1>").1 && !lookup(nil).1)
        precondition(!lookup(profile, [15: page(999, caption)]).1)
        let many = Dictionary(uniqueKeysWithValues: (15...40).map { ($0, page($0,caption)) })
        let (partial, done, calls) = lookup(profile, many)
        precondition(!done && calls.count == 8 && partial.cursor == 22)
        precondition(lookup(profile, many, cached: partial).2.first == 22)
        print("Telegram releases, direct links, redirects, gaps, rate bounds and failures passed")
    }

    static func lifecycle() {
        let suite = "EACUpdates-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var calls = 0
        var respond: EACTelegram.Completion?
        func client(_ version: String = "1.0.0", ipa: Bool = true) -> EACUpdates {
            EACUpdates(installed: version, ipa: ipa, defaults: defaults) { _, completion in
                calls += 1
                respond = completion
            }
        }
        client(ipa: false).checkOnLaunch()
        precondition(calls == 0)
        let checker = client()
        checker.checkOnLaunch()
        checker.checkOnLaunch()
        checker.check()
        precondition(calls == 1 && checker.state.checking)
        var published = EACTelegramIndex()
        published.record(EACIPAPost(id: 22, version: "1.0.10"))
        published.record(EACIPAPost(id: 23, version: "1.0.9"))
        respond!(published,true)
        precondition(!checker.state.checking && checker.state.available?.version == "1.0.10")
        checker.checkOnLaunch()
        precondition(calls == 1)
        checker.check()
        precondition(calls == 2 && checker.state.checking)
        respond!(published,false)
        precondition(!checker.state.checking && checker.state.available?.url.absoluteString == "https://t.me/EeveeAntiCensor/22")
        precondition(client().state.available?.version == "1.0.10")
        precondition(client("1.0.10").state.available == nil && client(ipa: false).state.available == nil)
        print("IPA startup, manual retry, offline cache, post-install and DEB isolation passed")
    }
}

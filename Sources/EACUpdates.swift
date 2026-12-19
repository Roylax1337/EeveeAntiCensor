import Foundation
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

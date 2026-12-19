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
        precondition(EACRelease("v1.0.0")! > EACRelease("1.0.0-rc.3")!)
        precondition(EACRelease("v1.0.0") == EACRelease("1.0.0"))
        precondition(EACRelease("1.0.1-beta.1")! > EACRelease("1.0.0")!)
        for invalid in ["", "v", "1.0", "1.0.0-", "v1.0.0-beta.-1", "1.2.3?token", "1.0.0/other"] {
            precondition(EACRelease(invalid) == nil)
        }
        print("Release selection, beta ordering, drafts, errors and links passed")
    }
}

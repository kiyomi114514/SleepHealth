import Foundation

@main
struct UpdateChecks {
    static func main() throws {
        let base = "https://github.com/kiyomi114514/SleepHealth-Releases/releases/download/"
        let download = base + "v0.10.0/SleepHealth.ipa"
        func fixture(_ tag: String = "v0.10.0", name: String = "SleepHealth.ipa",
                     state: String = "uploaded", size: Int = 42, url: String? = nil,
                     draft: Bool = false, prerelease: Bool = false, empty: Bool = false) throws -> Data {
            let asset: [String: Any] = [
                "name": name, "size": size, "state": state,
                "browser_download_url": url ?? (base + tag + "/" + name)
            ]
            return try JSONSerialization.data(withJSONObject: [
                "tag_name": tag, "draft": draft, "prerelease": prerelease,
                "assets": empty ? [] : [asset]
            ])
        }

        func evaluate(_ data: Data, _ status: Int = 200, local: String = "0.9.0") throws -> UpdateResult {
            try AppUpdates.evaluate(data, status: status, local: local)
        }

        func expect(_ actual: UpdateResult, _ expected: UpdateResult, line: UInt = #line) {
            precondition(actual == expected, "Unexpected result at line \(line): \(actual)")
        }

        let package = try fixture()
        guard case .newVersion("0.10.0", let link) = try evaluate(package),
              let parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else {
            fatalError("Expected a SideStore install URL")
        }
        precondition(parts.scheme == "sidestore" && parts.host == "install")
        precondition(parts.queryItems == [URLQueryItem(name: "url", value: download)])
        try expect(evaluate(package, local: "0.10"), .current)
        try expect(evaluate(fixture("0.9.0")), .current)
        try expect(evaluate(fixture("v0.8.9")), .current)
        try expect(evaluate(fixture(draft: true)), .unavailable)
        try expect(evaluate(fixture(prerelease: true)), .unavailable)
        try expect(evaluate(Data(), 404), .unavailable)
        try expect(evaluate(Data(), 403), .limited)
        try expect(evaluate(Data(), 429), .limited)
        let invalidPackages = try [
            fixture(empty: true), fixture(size: 0), fixture(state: "new"),
            fixture(name: "Other.ipa"), fixture(url: "https://example.org/SleepHealth.ipa"),
            fixture(url: download + "?token=example"), fixture(url: base + "v0.11.0/SleepHealth.ipa")
        ]
        for data in invalidPackages {
            try expect(evaluate(data), .missingPackage("0.10.0"))
        }
        for tag in ["v", "v0..9", "0.10.0-beta", "1.2.3.4", "../1.0", "1+2"] {
            let data = try fixture(tag)
            precondition((try? evaluate(data)) == nil)
        }
        precondition((try? evaluate(package, local: "未知")) == nil)
        precondition((try? evaluate(package, 500)) == nil)
        precondition((try? evaluate(Data())) == nil)
        print("Update checks passed")
    }
}

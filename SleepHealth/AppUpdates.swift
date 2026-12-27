import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum UpdateResult: Equatable, Sendable {
    case current
    case unavailable
    case limited
    case missingPackage(String)
    case newVersion(String, URL)
}

enum AppUpdates {
    private static let repository = "kiyomi114514/SleepHealth-Releases"
    static let releases = URL(string: "https://github.com/\(repository)/releases")!
    static let endpoint = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    static let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let state: String
            let size: Int
            let browser_download_url: String
        }
    }

    // Use numeric components so 0.10.0 is newer than 0.9.0. Ignore non-release tags.
    private static func components(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        return numbers + Array(repeating: 0, count: 3 - numbers.count)
    }

    static func evaluate(_ data: Data, status: Int, local: String) throws -> UpdateResult {
        if status == 403 || status == 429 { return .limited }
        if status == 404 { return .unavailable }
        guard status == 200 else { throw URLError(.badServerResponse) }
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease else { return .unavailable }
        let tag = release.tag_name
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard let incoming = components(version), let existing = components(local) else {
            throw URLError(.cannotParseResponse)
        }
        guard existing.lexicographicallyPrecedes(incoming) else { return .current }

        // Never forward arbitrary server-provided links or authentication parameters.
        let package = "SleepHealth.ipa"
        let download = releases.appendingPathComponent("download")
            .appendingPathComponent(tag).appendingPathComponent(package)
        guard release.assets.contains(where: {
            $0.name == package && $0.state == "uploaded" && $0.size > 0 &&
            $0.browser_download_url == download.absoluteString
        }) else { return .missingPackage(version) }
        var scheme = URLComponents()
        scheme.scheme = "sidestore"
        scheme.host = "install"
        scheme.queryItems = [URLQueryItem(name: "url", value: download.absoluteString)]
        guard let link = scheme.url else { throw URLError(.badURL) }
        return .newVersion(version, link)
    }

    static func check() async throws -> UpdateResult {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 18
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("SleepHealth-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url == endpoint else {
            throw URLError(.badServerResponse)
        }
        return try evaluate(data, status: http.statusCode, local: installed)
    }
}

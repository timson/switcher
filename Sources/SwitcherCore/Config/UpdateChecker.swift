import Foundation

/// On-demand GitHub Releases update checker (never runs automatically in the background).
public struct UpdateCheckResult: Equatable, Sendable {
    public let currentVersion: String
    public let latestVersion: String
    public let releaseURL: URL
    public let isUpdateAvailable: Bool

    public init(currentVersion: String, latestVersion: String, releaseURL: URL, isUpdateAvailable: Bool) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.releaseURL = releaseURL
        self.isUpdateAvailable = isUpdateAvailable
    }
}

public enum UpdateChecker {
    public static let defaultRepo = "timson/switcher"

    /// Queries the GitHub Releases API on demand to compare `currentVersion` against the latest tag.
    public static func checkLatestRelease(
        currentVersion: String,
        repo: String = defaultRepo
    ) async throws -> UpdateCheckResult {
        guard let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Switcher/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }

        struct GitHubRelease: Decodable {
            let tag_name: String
            let html_url: String
        }

        let decoded = try JSONDecoder().decode(GitHubRelease.self, from: data)
        let latestClean = decoded.tag_name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "v", with: "")
        let currentClean = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "v", with: "")
        let url = URL(string: decoded.html_url) ?? URL(string: "https://github.com/\(repo)/releases")!

        return UpdateCheckResult(
            currentVersion: currentClean,
            latestVersion: latestClean,
            releaseURL: url,
            isUpdateAvailable: isVersion(latestClean, newerThan: currentClean)
        )
    }

    /// Compares dot-separated semantic versions (`0.8.0` > `0.7.0`, `1.0.0` > `0.9.5`).
    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = candidate.split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }
}

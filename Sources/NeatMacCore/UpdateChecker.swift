import Foundation

public struct AppUpdateInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let tagName: String
    public let version: String
    public let title: String
    public let releaseNotes: String
    public let releasePageURL: URL
    public let dmgDownloadURL: URL?
    public let zipDownloadURL: URL?
    public let publishedAt: Date?

    public init(
        tagName: String,
        version: String,
        title: String,
        releaseNotes: String,
        releasePageURL: URL,
        dmgDownloadURL: URL?,
        zipDownloadURL: URL?,
        publishedAt: Date?
    ) {
        self.id = tagName
        self.tagName = tagName
        self.version = version
        self.title = title
        self.releaseNotes = releaseNotes
        self.releasePageURL = releasePageURL
        self.dmgDownloadURL = dmgDownloadURL
        self.zipDownloadURL = zipDownloadURL
        self.publishedAt = publishedAt
    }

    public var preferredDownloadURL: URL {
        dmgDownloadURL ?? zipDownloadURL ?? releasePageURL
    }
}

public enum UpdateCheckOutcome: Sendable {
    case updateAvailable(AppUpdateInfo)
    case upToDate(currentVersion: String, latestVersion: String)
    case failed(String)
}

public struct SemanticVersion: Comparable, Hashable, Sendable {
    public let components: [Int]

    public init(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutPrefix = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let mainPart = withoutPrefix.split(separator: "-", maxSplits: 1).first.map(String.init) ?? withoutPrefix
        let parsed = mainPart.split(separator: ".").map { Int($0) ?? 0 }
        self.components = parsed.isEmpty ? [0] : parsed
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for idx in 0..<count {
            let l = idx < lhs.components.count ? lhs.components[idx] : 0
            let r = idx < rhs.components.count ? rhs.components[idx] : 0
            if l != r { return l < r }
        }
        return false
    }
}

public struct UpdateChecker: Sendable {
    public let repository: String

    public init(repository: String = "bevelic/NeatMac") {
        self.repository = repository
    }

    public static func isNewer(remoteVersion: String, than currentVersion: String) -> Bool {
        SemanticVersion(remoteVersion) > SemanticVersion(currentVersion)
    }

    public func checkForUpdates(currentVersion: String) async -> UpdateCheckOutcome {
        guard let apiURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            return .failed("无效的更新检查地址")
        }

        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NeatMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return await checkViaWebRedirect(currentVersion: currentVersion)
                    ?? .failed("服务器响应格式异常")
            }
            if http.statusCode == 404 {
                return .upToDate(currentVersion: currentVersion, latestVersion: currentVersion)
            }
            if (200...299).contains(http.statusCode) {
                return parseReleaseJSON(data: data, currentVersion: currentVersion)
            }

            // GitHub REST API returns HTTP 403/429 when unauthenticated IP rate limit (60 req/hr) is hit
            // (common on shared proxy/VPN egress IPs). Fall back seamlessly to the non-rate-limited web redirect.
            if let fallback = await checkViaWebRedirect(currentVersion: currentVersion) {
                return fallback
            }
            return .failed("检查更新失败（HTTP \(http.statusCode)）")
        } catch {
            if let fallback = await checkViaWebRedirect(currentVersion: currentVersion) {
                return fallback
            }
            return .failed("无法连接 GitHub：\(error.localizedDescription)")
        }
    }

    /// Extracts the release tag name from a redirected GitHub release URL (e.g. `.../releases/tag/v1.7.5`).
    public static func parseRedirectTag(from url: URL) -> String? {
        let components = url.pathComponents
        guard let tagIndex = components.firstIndex(of: "tag"),
              tagIndex + 1 < components.count else {
            return nil
        }
        let tag = components[tagIndex + 1].trimmingCharacters(in: .whitespacesAndNewlines)
        return tag.isEmpty ? nil : tag
    }

    /// Rate-limit-free fallback using GitHub's `/releases/latest` web redirect + raw release notes.
    private func checkViaWebRedirect(currentVersion: String) async -> UpdateCheckOutcome? {
        guard let latestWebURL = URL(string: "https://github.com/\(repository)/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: latestWebURL)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 10
        request.setValue("NeatMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...399).contains(http.statusCode),
                  let finalURL = http.url,
                  let tagName = Self.parseRedirectTag(from: finalURL) else {
                return nil
            }

            let cleanVersion = tagName.hasPrefix("v") || tagName.hasPrefix("V")
                ? String(tagName.dropFirst())
                : tagName

            guard Self.isNewer(remoteVersion: cleanVersion, than: currentVersion) else {
                return .upToDate(currentVersion: currentVersion, latestVersion: cleanVersion)
            }

            let dmgURL = URL(string: "https://github.com/\(repository)/releases/download/\(tagName)/NeatMac-\(tagName)-arm64.dmg")
            let zipURL = URL(string: "https://github.com/\(repository)/releases/download/\(tagName)/NeatMac-\(tagName)-arm64.zip")

            var notes = ""
            if let notesURL = URL(string: "https://raw.githubusercontent.com/\(repository)/\(tagName)/.github/release-notes/\(tagName).md") {
                var notesReq = URLRequest(url: notesURL)
                notesReq.timeoutInterval = 6
                if let (notesData, notesResp) = try? await URLSession.shared.data(for: notesReq),
                   let notesHTTP = notesResp as? HTTPURLResponse,
                   (200...299).contains(notesHTTP.statusCode),
                   let text = String(data: notesData, encoding: .utf8) {
                    notes = text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }

            let info = AppUpdateInfo(
                tagName: tagName,
                version: cleanVersion,
                title: "NeatMac \(tagName)",
                releaseNotes: notes,
                releasePageURL: finalURL,
                dmgDownloadURL: dmgURL,
                zipDownloadURL: zipURL,
                publishedAt: nil
            )
            return .updateAvailable(info)
        } catch {
            return nil
        }
    }

    public func parseReleaseJSON(data: Data, currentVersion: String) -> UpdateCheckOutcome {
        struct GitHubAsset: Decodable {
            let name: String
            let browser_download_url: String
        }
        struct GitHubRelease: Decodable {
            let tag_name: String
            let name: String?
            let body: String?
            let html_url: String
            let published_at: String?
            let draft: Bool?
            let prerelease: Bool?
            let assets: [GitHubAsset]?
        }

        let decoder = JSONDecoder()
        guard let release = try? decoder.decode(GitHubRelease.self, from: data) else {
            return .failed("解析更新信息失败")
        }

        if release.draft == true {
            return .upToDate(currentVersion: currentVersion, latestVersion: currentVersion)
        }

        let cleanVersion = release.tag_name.hasPrefix("v") || release.tag_name.hasPrefix("V")
            ? String(release.tag_name.dropFirst())
            : release.tag_name

        guard Self.isNewer(remoteVersion: cleanVersion, than: currentVersion) else {
            return .upToDate(currentVersion: currentVersion, latestVersion: cleanVersion)
        }

        guard let htmlURL = URL(string: release.html_url) else {
            return .failed("无效的 Release 链接")
        }

        let assets = release.assets ?? []
        let dmgURL = assets
            .first { $0.name.lowercased().hasSuffix(".dmg") }
            .flatMap { URL(string: $0.browser_download_url) }
        let zipURL = assets
            .first { $0.name.lowercased().hasSuffix(".zip") }
            .flatMap { URL(string: $0.browser_download_url) }

        let isoFormatter = ISO8601DateFormatter()
        let publishedDate = release.published_at.flatMap { isoFormatter.date(from: $0) }

        let info = AppUpdateInfo(
            tagName: release.tag_name,
            version: cleanVersion,
            title: (release.name?.isEmpty == false ? release.name! : "NeatMac \(release.tag_name)"),
            releaseNotes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            releasePageURL: htmlURL,
            dmgDownloadURL: dmgURL,
            zipDownloadURL: zipURL,
            publishedAt: publishedDate
        )
        return .updateAvailable(info)
    }
}

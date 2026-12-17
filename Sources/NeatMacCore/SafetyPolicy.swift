import Darwin
import Foundation

public enum DarwinUserDirectories {
    public static func cacheDirectory() -> URL? {
        confstrURL(_CS_DARWIN_USER_CACHE_DIR)
    }

    public static func tempDirectory() -> URL? {
        confstrURL(_CS_DARWIN_USER_TEMP_DIR)
    }

    private static func confstrURL(_ name: Int32) -> URL? {
        let len = confstr(name, nil, 0)
        guard len > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: len)
        guard confstr(name, &buffer, len) > 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let path = String(decoding: bytes, as: UTF8.self)
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
    }
}

public struct SafetyPolicy: Sendable {
    public let homeDirectory: URL
    public let darwinUserCacheDirectory: URL?
    public let darwinUserTempDirectory: URL?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        darwinUserCacheDirectory: URL? = DarwinUserDirectories.cacheDirectory(),
        darwinUserTempDirectory: URL? = DarwinUserDirectories.tempDirectory()
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.darwinUserCacheDirectory = darwinUserCacheDirectory?.resolvingSymlinksInPath().standardizedFileURL
        self.darwinUserTempDirectory = darwinUserTempDirectory?.resolvingSymlinksInPath().standardizedFileURL
    }

    /// Protected system path prefixes that NeatMac must never delete automatically.
    public static let systemOnlyPrefixes: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/etc",
        "/var",
        "/private",
        "/Library",
        "/Cores",
        "/opt"
    ]

    /// Core user directories under `~` that must never be deleted directly.
    public static let protectedHomeRelativePaths: Set<String> = [
        "",
        "Desktop",
        "Documents",
        "Downloads",
        "Movies",
        "Music",
        "Pictures",
        "Public",
        "Applications",
        "Library",
        "Library/Application Support",
        "Library/Caches",
        "Library/Preferences",
        "Library/Containers",
        "Library/Group Containers",
        "Library/Saved Application State",
        "Library/Logs",
        "Library/LaunchAgents",
        "Library/HTTPStorages",
        "Library/WebKit",
        "Library/Application Scripts",
        "Library/Keychains",
        "Library/Mail",
        "Library/Messages",
        "Library/Safari",
        "Library/Cookies",
        "Library/Mobile Documents",
        "Library/CloudStorage",
        "Library/Calendars",
        "Library/Contacts",
        "Library/AddressBook",
        "Library/Accounts",
        "Library/HomeKit",
        "Library/Passwords",
        "Library/IdentityServices",
        "Library/CoreData",
        "Library/Fonts",
        "Library/Input Methods",
        "Library/Services",
        "Library/Screen Savers",
        "Library/Developer",
        "Library/Developer/Xcode",
        ".Trash",
        ".ssh",
        ".gnupg"
    ]

    /// Prefixes / directory names inside ~/Library/* that belong to Apple or critical macOS subsystems.
    public static let protectedIdentifierPrefixes: [String] = [
        "com.apple.",
        "apple.",
        "group.com.apple.",
        "systemgroup.com.apple.",
        "com.neatmac."
    ]

    public static let protectedLibraryEntryNames: Set<String> = [
        "apple",
        "addressbook",
        "assistant",
        "caches",
        "calendars",
        "callhistorydb",
        "callhistorytransactions",
        "clouddocs",
        "cloudkit",
        "cloudstorage",
        "contacts",
        "coredata",
        "crashreporter",
        "diagnosticreports",
        "dock",
        "familycircle",
        "fileprovider",
        "finder",
        "fontcollections",
        "fonts",
        "geoservices",
        "group containers",
        "homekit",
        "icloud",
        "identityservices",
        "imessage",
        "itunes",
        "keychains",
        "knowledge",
        "mail",
        "messages",
        "metadata",
        "mobile documents",
        "mobilesync",
        "neatmac",
        "notes",
        "passkit",
        "passwords",
        "photos",
        "preferences",
        "reminders",
        "safari",
        "security",
        "shared",
        "siri",
        "spotlight",
        "suggestions",
        "syncservices",
        "system",
        "ubiquity",
        "webkit",
        ".ds_store",
        ".localized"
    ]

    public func isSystemManagedPath(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let resolvedPath = url.resolvingSymlinksInPath().standardizedFileURL.path
        let homePath = homeDirectory.path
        if path == homePath || path.hasPrefix(homePath + "/") {
            return false
        }
        if let cacheDir = darwinUserCacheDirectory?.path,
           resolvedPath.hasPrefix(cacheDir + "/") {
            return false
        }
        if let tempDir = darwinUserTempDirectory?.path,
           resolvedPath.hasPrefix(tempDir + "/") {
            return false
        }
        for prefix in Self.systemOnlyPrefixes {
            if path == prefix || path.hasPrefix(prefix + "/") {
                return true
            }
        }
        return false
    }

    public func isProtectedCoreUserPath(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let resolvedPath = url.resolvingSymlinksInPath().standardizedFileURL.path
        let homePath = homeDirectory.path

        if path == "/" || path == "/Applications" || path == "/Users" || path == homePath {
            return true
        }
        if let cacheDir = darwinUserCacheDirectory?.path, resolvedPath == cacheDir {
            return true
        }
        if let tempDir = darwinUserTempDirectory?.path, resolvedPath == tempDir {
            return true
        }

        if path.hasPrefix(homePath + "/") {
            let relative = String(path.dropFirst(homePath.count + 1))
            if Self.protectedHomeRelativePaths.contains(relative) {
                return true
            }
            // Protect everything inside sensitive user data directories
            let protectedSubtrees = [
                "Library/Keychains/",
                "Library/Mail/",
                "Library/Messages/",
                "Library/Safari/",
                "Library/Cookies/",
                "Library/Mobile Documents/",
                "Library/CloudStorage/",
                "Library/Calendars/",
                "Library/Contacts/",
                "Library/AddressBook/",
                "Library/Accounts/",
                "Library/Passwords/",
                ".ssh/",
                ".gnupg/"
            ]
            for subtree in protectedSubtrees {
                if relative.hasPrefix(subtree) {
                    return true
                }
            }
        }

        return false
    }

    public func isProtectedIdentifier(_ identifier: String) -> Bool {
        let lower = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty { return true }
        for prefix in Self.protectedIdentifierPrefixes {
            if lower.hasPrefix(prefix) {
                return true
            }
        }
        if Self.protectedLibraryEntryNames.contains(lower) {
            return true
        }
        // Strip team prefix for Group Containers (e.g., "UBF8T346G9.com.apple.xxx")
        if let dotIndex = lower.firstIndex(of: ".") {
            let suffix = String(lower[lower.index(after: dotIndex)...])
            for prefix in Self.protectedIdentifierPrefixes {
                if suffix.hasPrefix(prefix) {
                    return true
                }
            }
        }
        return false
    }

    public func isAppleSystemApp(bundleIdentifier: String, url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if path.hasPrefix("/System/") {
            return true
        }
        if bundleIdentifier.lowercased().hasPrefix("com.apple.") {
            return true
        }
        return false
    }

    public func isUserWritable(_ url: URL) -> Bool {
        let fm = FileManager.default
        let standardized = url.standardizedFileURL
        guard fm.fileExists(atPath: standardized.path) else {
            return false
        }
        let parent = standardized.deletingLastPathComponent()
        return fm.isWritableFile(atPath: parent.path) && (fm.isWritableFile(atPath: standardized.path) || isSymbolicLink(standardized))
    }

    public func isInsideTrash(_ url: URL) -> Bool {
        let trashPath = homeDirectory.appendingPathComponent(".Trash", isDirectory: true).standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(trashPath + "/")
    }

    public func canAutomaticallyDelete(
        _ url: URL,
        exclusions: ExclusionStore? = nil,
        runningBundleIDs: Set<String> = []
    ) -> (allowed: Bool, reason: String?) {
        let standardized = url.standardizedFileURL
        if isSystemManagedPath(standardized) {
            return (false, "系统级路径需手动处理（不请求管理员提权）")
        }
        if isProtectedCoreUserPath(standardized) {
            return (false, "受保护的核心用户数据目录")
        }
        let name = standardized.lastPathComponent
        if isProtectedIdentifier(name) {
            return (false, "受保护的系统或 Apple 组件")
        }
        if let exclusions, exclusions.isPathExcluded(standardized) {
            return (false, "已在排除列表中")
        }
        if !runningBundleIDs.isEmpty {
            let lowerName = name.lowercased()
            for bid in runningBundleIDs {
                let lowerBid = bid.lowercased()
                if lowerName == lowerBid || lowerName.hasPrefix(lowerBid + ".") {
                    return (false, "关联应用正在运行中")
                }
            }
        }
        if !isUserWritable(standardized) {
            return (false, "当前用户无写入权限，需管理员权限或手动处理")
        }
        return (true, nil)
    }

    /// Strict allowlist for administrator-authorized deletion.
    /// Still NEVER allows deleting `/System`, `/usr`, `/bin`, `/sbin`, `/etc`, `com.apple.*`,
    /// core user directories (`~/Documents`, `~/Library/Keychains`, etc.), or excluded/running items.
    public func canDeleteWithAdminPrivilege(
        _ url: URL,
        exclusions: ExclusionStore? = nil,
        runningBundleIDs: Set<String> = []
    ) -> (allowed: Bool, reason: String?) {
        let standardized = url.standardizedFileURL
        let path = standardized.path

        if isProtectedCoreUserPath(standardized) {
            return (false, "受保护的核心用户数据目录，禁止删除")
        }
        let name = standardized.lastPathComponent
        if isProtectedIdentifier(name) {
            return (false, "受保护的系统或 Apple 组件，禁止删除")
        }
        if let exclusions, exclusions.isPathExcluded(standardized) {
            return (false, "已在排除列表中")
        }
        if !runningBundleIDs.isEmpty {
            let lowerName = name.lowercased()
            for bid in runningBundleIDs {
                let lowerBid = bid.lowercased()
                if lowerName == lowerBid || lowerName.hasPrefix(lowerBid + ".") {
                    return (false, "关联应用正在运行中")
                }
            }
        }

        // Allowed roots for admin-privileged cleanup:
        // 1. User's home directory (e.g. TCC-protected ~/Library/Containers/* or root-owned leftovers)
        let homePath = homeDirectory.path
        if path.hasPrefix(homePath + "/") {
            return (true, nil)
        }
        // 2. Per-user Darwin cache/temp directories
        let resolvedPath = standardized.resolvingSymlinksInPath().standardizedFileURL.path
        if let cacheDir = darwinUserCacheDirectory?.path, resolvedPath.hasPrefix(cacheDir + "/") {
            return (true, nil)
        }
        if let tempDir = darwinUserTempDirectory?.path, resolvedPath.hasPrefix(tempDir + "/") {
            return (true, nil)
        }
        // 3. /Applications/<App>.app (not /Applications itself, not Apple system apps)
        if path.hasPrefix("/Applications/") && path != "/Applications" {
            return (true, nil)
        }
        // 4. Specific third-party app support / daemon directories under /Library/
        let allowedSystemLibraryRoots = [
            "/Library/LaunchAgents/",
            "/Library/LaunchDaemons/",
            "/Library/Application Support/",
            "/Library/Preferences/",
            "/Library/Caches/",
            "/Library/Logs/",
            "/Library/PrivilegedHelperTools/"
        ]
        for root in allowedSystemLibraryRoots {
            if path.hasPrefix(root) && path.count > root.count {
                return (true, nil)
            }
        }

        return (false, "受系统安全边界保护，禁止提权删除")
    }

    private func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }
}

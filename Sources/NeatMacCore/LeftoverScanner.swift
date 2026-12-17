import Foundation

public struct LeftoverScanner: Sendable {
    public let homeDirectory: URL
    public let safetyPolicy: SafetyPolicy

    /// Common shared vendor / CLI / runtime directories that should not be flagged as uninstalled-app orphans.
    private static let sharedRuntimeWhitelist: Set<String> = [
        "adobe", "amazon", "amplitude", "aws", "carthage", "clang", "claude", "cocoapods",
        "crashreporter", "developer", "docker", "dropbox", "electron", "firefox",
        "gcloud", "gemini", "git", "github", "go", "google", "gradle", "homebrew",
        "intel", "java", "jetbrains", "kubernetes", "llvm", "maven", "meta",
        "microsoft", "mozilla", "node", "npm", "nvidia", "openai", "openssl",
        "oracle", "parse", "pip", "pnpm", "podman", "python", "realm", "rollbar",
        "rust", "rustup", "sentrycrash", "steam", "swift", "swiftpm", "terraform",
        "unity", "unreal", "vagrant", "vscode", "xcode", "yarn",
        "org.swift.swiftpm", "org.sparkle-project.sparkle", "com.crashlytics",
        "com.google.keystone", "com.google.softwareupdate", "com.segment.analytics",
        "com.onevcat.kingfisher", "com.hackemist.sdwebimage", "com.github.kean.nuke"
    ]

    /// Shared third-party SDK identifier prefixes that are not standalone apps.
    private static let sharedSDKPrefixes: [String] = [
        "com.onevcat.kingfisher.",
        "com.hackemist.sdwebimage.",
        "com.github.kean.nuke.",
        "org.alamofire.",
        "io.sentry.",
        "com.microsoft.appcenter."
    ]

    private static let reverseDNSTLDs: Set<String> = [
        "com", "org", "net", "io", "app", "dev", "co", "me", "ai", "tv", "cc",
        "cn", "jp", "uk", "de", "fr", "eu", "ch", "nl", "ru", "edu", "gov",
        "xyz", "pro", "info", "biz", "tech", "studio", "software", "design"
    ]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        safetyPolicy: SafetyPolicy? = nil
    ) {
        let normalized = homeDirectory.standardizedFileURL
        self.homeDirectory = normalized
        self.safetyPolicy = safetyPolicy ?? SafetyPolicy(homeDirectory: normalized)
    }

    public func scan(
        installedApps: [InstalledApp],
        runningBundleIDs: Set<String> = [],
        exclusions: ExclusionStore? = nil
    ) -> [LeftoverGroup] {
        let inventory = InstalledInventory(apps: installedApps, runningBundleIDs: runningBundleIDs)
        let userLibrary = homeDirectory.appendingPathComponent("Library", isDirectory: true)

        let locations: [(String, AssociatedFileCategory, Bool)] = [
            // (subpath, category, scanVendorSubfolders)
            ("Application Support", .applicationSupport, true),
            ("Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments", .preferences, false),
            ("Caches", .caches, true),
            ("Preferences", .preferences, false),
            ("Preferences/ByHost", .preferences, false),
            ("PreferencePanes", .preferences, false),
            ("Containers", .containers, false),
            ("Group Containers", .groupContainers, false),
            ("Saved Application State", .savedState, false),
            ("Logs", .logs, true),
            ("LaunchAgents", .launchAgents, false),
            ("HTTPStorages", .httpStorages, false),
            ("WebKit", .webKit, false),
            ("Application Scripts", .applicationScripts, false),
            ("Internet Plug-Ins", .applicationSupport, false)
        ]

        var grouped: [String: [LeftoverItem]] = [:]
        var seenPaths = Set<String>()

        for (subpath, category, scanVendorSubfolders) in locations {
            let dir = userLibrary.appendingPathComponent(subpath, isDirectory: true)
            scanDirectory(
                dir,
                category: category,
                scanVendorSubfolders: scanVendorSubfolders,
                inventory: inventory,
                exclusions: exclusions,
                seenPaths: &seenPaths,
                grouped: &grouped
            )
        }

        // Also scan per-user Darwin cache & temp directories (/private/var/folders/.../C and .../T)
        for darwinDir in [safetyPolicy.darwinUserCacheDirectory, safetyPolicy.darwinUserTempDirectory].compactMap({ $0 }) {
            scanDirectory(
                darwinDir,
                category: .caches,
                scanVendorSubfolders: false,
                inventory: inventory,
                exclusions: exclusions,
                seenPaths: &seenPaths,
                grouped: &grouped
            )
        }

        return grouped
            .map { key, items in
                LeftoverGroup(
                    sourceIdentifier: key,
                    items: items.sorted { $0.size > $1.size }
                )
            }
            .sorted { lhs, rhs in
                if lhs.totalSize != rhs.totalSize {
                    return lhs.totalSize > rhs.totalSize
                }
                return lhs.sourceIdentifier.localizedCaseInsensitiveCompare(rhs.sourceIdentifier) == .orderedAscending
            }
    }

    private func scanDirectory(
        _ directory: URL,
        category: AssociatedFileCategory,
        scanVendorSubfolders: Bool,
        inventory: InstalledInventory,
        exclusions: ExclusionStore?,
        seenPaths: inout Set<String>,
        grouped: inout [String: [LeftoverItem]]
    ) {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for child in children {
            let path = child.standardizedFileURL.path
            guard seenPaths.insert(path).inserted else { continue }

            let name = child.lastPathComponent
            if safetyPolicy.isProtectedIdentifier(name) || safetyPolicy.isProtectedCoreUserPath(child) {
                continue
            }
            if !safetyPolicy.isUserWritable(child) {
                continue
            }
            if let exclusions, exclusions.isPathExcluded(child) {
                continue
            }

            // Descend into multi-product vendor folders (e.g. JetBrains/IntelliJIdea2026.1)
            if scanVendorSubfolders && VendorProductRules.knownVendorFolderNames.contains(name.lowercased()) {
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values?.isDirectory == true && values?.isSymbolicLink != true {
                    scanVendorFolder(
                        child,
                        vendorName: name.lowercased(),
                        category: category,
                        inventory: inventory,
                        exclusions: exclusions,
                        seenPaths: &seenPaths,
                        grouped: &grouped
                    )
                    continue
                }
            }

            guard let identifier = extractSourceIdentifier(from: name, category: category) else {
                continue
            }

            recordIfOrphan(
                child: child,
                name: name,
                identifier: identifier,
                category: category,
                inventory: inventory,
                exclusions: exclusions,
                grouped: &grouped
            )
        }
    }

    private func scanVendorFolder(
        _ vendorDir: URL,
        vendorName: String,
        category: AssociatedFileCategory,
        inventory: InstalledInventory,
        exclusions: ExclusionStore?,
        seenPaths: inout Set<String>,
        grouped: inout [String: [LeftoverItem]]
    ) {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: vendorDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for child in children {
            let path = child.standardizedFileURL.path
            guard seenPaths.insert(path).inserted else { continue }

            let name = child.lastPathComponent
            if safetyPolicy.isProtectedIdentifier(name) || safetyPolicy.isProtectedCoreUserPath(child) {
                continue
            }
            if !safetyPolicy.isUserWritable(child) {
                continue
            }
            if let exclusions, exclusions.isPathExcluded(child) {
                continue
            }

            let identifier: String?
            if vendorName == "jetbrains" {
                identifier = VendorProductRules.jetBrainsCanonicalID(forFolderName: name)
                    ?? extractSourceIdentifier(from: name, category: category)
            } else {
                identifier = extractSourceIdentifier(from: name, category: category)
            }

            guard let identifier else { continue }

            recordIfOrphan(
                child: child,
                name: name,
                identifier: identifier,
                category: category,
                inventory: inventory,
                exclusions: exclusions,
                grouped: &grouped
            )
        }
    }

    private func recordIfOrphan(
        child: URL,
        name: String,
        identifier: String,
        category: AssociatedFileCategory,
        inventory: InstalledInventory,
        exclusions: ExclusionStore?,
        grouped: inout [String: [LeftoverItem]]
    ) {
        if safetyPolicy.isProtectedIdentifier(identifier) {
            return
        }
        if Self.sharedRuntimeWhitelist.contains(identifier.lowercased()) {
            return
        }
        let lowerID = identifier.lowercased()
        if Self.sharedSDKPrefixes.contains(where: { lowerID.hasPrefix($0) }) {
            return
        }
        if let exclusions, exclusions.isBundleIdentifierExcluded(identifier) {
            return
        }
        if inventory.matchesInstalledOrRunning(identifier: identifier, rawName: name) {
            return
        }

        let size = FileSizeCalculator.size(of: child)
        let groupKey = identifier.lowercased()
        let item = LeftoverItem(
            url: child,
            name: name,
            size: size,
            sourceIdentifier: groupKey,
            locationCategory: category
        )
        grouped[groupKey, default: []].append(item)
    }

    private func extractSourceIdentifier(
        from rawName: String,
        category: AssociatedFileCategory
    ) -> String? {
        // Recognize JetBrains product-code preferences (e.g. jetbrains.iu.csat.plist -> com.jetbrains.intellij)
        if category == .preferences,
           let jbID = VendorProductRules.jetBrainsCanonicalID(forPreferenceFile: rawName) {
            return jbID
        }

        var cleaned = rawName
        if cleaned.lowercased() == ".globalpreferences.plist" {
            return nil
        }

        // Strip ByHost hardware UUID suffix: e.g. `com.foo.bar.A1B2C3D4-....plist`
        if let range = cleaned.range(of: #"\.[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\.plist$"#, options: .regularExpression) {
            cleaned.removeSubrange(range)
        }

        // Strip macOS SharedFileList `.sfl2` / `.sfl3` / `.sfl4` / etc.
        if let range = cleaned.range(of: #"\.sfl\d*$"#, options: [.regularExpression, .caseInsensitive]) {
            cleaned.removeSubrange(range)
        }

        // Strip well-known file suffixes
        let suffixes = [
            ".LSSharedFileList.plist",
            ".savedState",
            ".binarycookies",
            ".plist",
            ".log"
        ]
        for suffix in suffixes {
            if cleaned.lowercased().hasSuffix(suffix.lowercased()) {
                cleaned = String(cleaned.dropLast(suffix.count))
            }
        }

        // Handle Group Containers team prefix like "UBF8T346G9.com.example.app" or "group.com.example.app"
        if category == .groupContainers {
            if cleaned.lowercased().hasPrefix("group.") {
                cleaned = String(cleaned.dropFirst("group.".count))
            } else if let dot = cleaned.firstIndex(of: ".") {
                let prefix = String(cleaned[..<dot])
                let remainder = String(cleaned[cleaned.index(after: dot)...])
                if prefix.count == 10 && prefix.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) {
                    cleaned = remainder
                }
            }
        }

        guard !cleaned.isEmpty else { return nil }

        if isReverseDNSIdentifier(cleaned) {
            return normalizeReverseDNS(cleaned)
        }

        return nil
    }

    private func isReverseDNSIdentifier(_ value: String) -> Bool {
        let parts = value.split(separator: ".")
        guard parts.count >= 3 else { return false }
        let first = String(parts[0]).lowercased()
        guard Self.reverseDNSTLDs.contains(first) else { return false }
        return parts.allSatisfy { !$0.isEmpty && !$0.contains(" ") }
    }

    /// Collapses helper sub-identifiers like `com.vendor.app.helper` into `com.vendor.app` for cleaner grouping.
    private func normalizeReverseDNS(_ value: String) -> String {
        let parts = value.split(separator: ".").map(String.init)
        guard parts.count > 3 else { return value }
        let trailingHelperTokens: Set<String> = [
            "helper", "agent", "daemon", "launcher", "updater", "autoupdate",
            "shipit", "loginhelper", "widget", "extension", "shareextension",
            "quicklook", "finder", "gpu", "renderer", "plugin", "service"
        ]
        if let last = parts.last?.lowercased(), trailingHelperTokens.contains(last) {
            return parts.dropLast().joined(separator: ".")
        }
        return value
    }
}

private struct InstalledInventory {
    let bundleIDs: Set<String>
    let appNames: Set<String>
    let bundlePrefixes: Set<String>

    init(apps: [InstalledApp], runningBundleIDs: Set<String>) {
        var bids = Set(runningBundleIDs.map { $0.lowercased() })
        var names = Set<String>()
        var prefixes = Set<String>()
        let discovery = AppDiscoveryService()

        for app in apps {
            let bid = app.bundleIdentifier.lowercased()
            if !bid.isEmpty {
                bids.insert(bid)
                let parts = bid.split(separator: ".")
                if parts.count >= 3 {
                    prefixes.insert(parts.prefix(3).joined(separator: "."))
                }
            }
            // Also register embedded PlugIns / Helpers / LoginItems / XPCServices bundle IDs
            for embeddedID in discovery.embeddedBundleIdentifiers(in: app.url) {
                bids.insert(embeddedID)
            }
            // Also register bundled standalone helper executable names (e.g. `wallpaper-wgpu`)
            for helperExec in discovery.embeddedHelperExecutableNames(in: app.url) {
                names.insert(helperExec)
            }
            names.insert(app.name.lowercased())
            names.insert(app.name.lowercased().replacingOccurrences(of: " ", with: ""))
            names.insert(VendorProductRules.normalizedBaseName(app.name))
            names.insert(app.url.deletingPathExtension().lastPathComponent.lowercased())
            if let exec = app.executableName?.lowercased(), !exec.isEmpty {
                names.insert(exec)
            }
        }

        for bid in runningBundleIDs {
            let lower = bid.lowercased()
            let parts = lower.split(separator: ".")
            if parts.count >= 3 {
                prefixes.insert(parts.prefix(3).joined(separator: "."))
            }
        }

        self.bundleIDs = bids
        self.appNames = names
        self.bundlePrefixes = prefixes
    }

    func matchesInstalledOrRunning(identifier: String, rawName: String) -> Bool {
        let lowerID = identifier.lowercased()
        let lowerRaw = rawName.lowercased()

        if bundleIDs.contains(lowerID) || bundleIDs.contains(lowerRaw) {
            return true
        }

        for bid in bundleIDs {
            if lowerID.hasPrefix(bid + ".") || bid.hasPrefix(lowerID + ".") {
                return true
            }
            // Protect same-vendor sub-extensions like `com.tencent.qqexdoc` when `com.tencent.qq` is installed
            if lowerID.hasPrefix(bid) && lowerID.count > bid.count {
                let remainder = String(lowerID.dropFirst(bid.count))
                if remainder.hasPrefix("ex") || remainder.hasPrefix("helper") || remainder.hasPrefix("updater") || remainder.hasPrefix("-") || remainder.hasPrefix("_") {
                    return true
                }
            }
        }

        let parts = lowerID.split(separator: ".")
        if parts.count >= 3 {
            let prefix3 = parts.prefix(3).joined(separator: ".")
            if bundlePrefixes.contains(prefix3) {
                return true
            }
            // Protect single-app vendor sibling identifiers (e.g. WaifuX.app `com.waifux.app` -> `com.waifux.wallpaperengine`)
            let vendorToken = String(parts[1])
            if vendorToken.count >= 4,
               !VendorProductRules.knownVendorFolderNames.contains(vendorToken),
               appNames.contains(vendorToken) {
                return true
            }
            if let productToken = parts.dropFirst(2).first {
                let token = String(productToken)
                if token.count >= 4 && appNames.contains(token) {
                    return true
                }
                // Match helper/updater variants like `wetypeupdater` -> installed `wetype`
                let helperSuffixes = ["updater", "helper", "agent", "daemon", "launcher"]
                for suffix in helperSuffixes where token.hasSuffix(suffix) {
                    let base = String(token.dropLast(suffix.count))
                    if base.count >= 4 && appNames.contains(base) {
                        return true
                    }
                }
            }
        }

        if appNames.contains(lowerID) || appNames.contains(lowerRaw) {
            return true
        }

        return false
    }
}

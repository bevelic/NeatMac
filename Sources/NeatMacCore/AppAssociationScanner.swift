import Foundation
import Security

public struct AppAssociationScanner: Sendable {
    public let homeDirectory: URL
    public let systemLibraryDirectory: URL
    public let safetyPolicy: SafetyPolicy

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemLibraryDirectory: URL = URL(fileURLWithPath: "/Library", isDirectory: true),
        safetyPolicy: SafetyPolicy? = nil
    ) {
        let normalizedHome = homeDirectory.standardizedFileURL
        self.homeDirectory = normalizedHome
        self.systemLibraryDirectory = systemLibraryDirectory.standardizedFileURL
        self.safetyPolicy = safetyPolicy ?? SafetyPolicy(homeDirectory: normalizedHome)
    }

    public func scan(app: InstalledApp, exclusions: ExclusionStore? = nil) -> AppScanReport {
        var items: [ScannedFileItem] = []
        var seenPaths = Set<String>()

        // 1. Add the .app bundle itself
        // Only Apple system apps (or paths disallowed even with admin privilege) are locked.
        // Third-party apps installed under /Applications (including root-owned App Store apps)
        // are selectable by default and automatically elevate via admin privileges if needed.
        let appPath = app.url.standardizedFileURL.path
        seenPaths.insert(appPath)
        let canDeleteAppDirectly = !app.isSystemApp && safetyPolicy.isUserWritable(app.url) && !safetyPolicy.isSystemManagedPath(app.url)
        let canDeleteAppWithAdmin = !app.isSystemApp && safetyPolicy.canDeleteWithAdminPrivilege(app.url).allowed
        let appManual = app.isSystemApp || (!canDeleteAppDirectly && !canDeleteAppWithAdmin)
        let appManualReason: String? = if app.isSystemApp {
            "Apple 系统应用受保护，不允许自动卸载"
        } else if appManual {
            "受系统路径保护，无法自动移除"
        } else {
            nil
        }
        items.append(
            ScannedFileItem(
                url: app.url,
                name: app.url.lastPathComponent,
                size: app.bundleSize > 0 ? app.bundleSize : FileSizeCalculator.size(of: app.url),
                category: .appBundle,
                requiresManualAction: appManual,
                manualReason: appManualReason,
                isSelectedByDefault: !appManual
            )
        )

        let matcher = AppMatcher(app: app)
        let userLibrary = homeDirectory.appendingPathComponent("Library", isDirectory: true)

        // 2. Scan user-level Library directories (supporting 1-level vendor subfolders for Support/Caches/Logs)
        let userLocations: [(String, AssociatedFileCategory, Bool)] = [
            ("Application Support", .applicationSupport, true),
            ("Application Support/CrashReporter", .logs, false),
            ("Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments", .preferences, false),
            ("Caches", .caches, true),
            ("Caches/org.sparkle-project.Sparkle", .caches, false),
            ("Caches/SentryCrash", .caches, false),
            ("Caches/com.crashlytics", .caches, false),
            ("Preferences", .preferences, false),
            ("Preferences/ByHost", .preferences, false),
            ("PreferencePanes", .preferences, false),
            ("Containers", .containers, false),
            ("Group Containers", .groupContainers, false),
            ("Saved Application State", .savedState, false),
            ("Logs", .logs, true),
            ("Logs/DiagnosticReports", .logs, false),
            ("LaunchAgents", .launchAgents, false),
            ("HTTPStorages", .httpStorages, false),
            ("WebKit", .webKit, false),
            ("Application Scripts", .applicationScripts, false),
            ("Internet Plug-Ins", .applicationSupport, false),
            ("Services", .applicationSupport, false)
        ]

        for (subpath, category, descendIntoVendorFolders) in userLocations {
            let dir = userLibrary.appendingPathComponent(subpath, isDirectory: true)
            let matches = scanDirectory(
                dir,
                category: category,
                matcher: matcher,
                isSystemLevel: false,
                descendIntoVendorFolders: descendIntoVendorFolders,
                exclusions: exclusions
            )
            for item in matches where seenPaths.insert(item.id).inserted {
                items.append(item)
            }
        }

        // 3. Scan per-user Darwin cache & temp directories (/private/var/folders/.../C and .../T)
        for darwinDir in [safetyPolicy.darwinUserCacheDirectory, safetyPolicy.darwinUserTempDirectory].compactMap({ $0 }) {
            let matches = scanDirectory(
                darwinDir,
                category: .caches,
                matcher: matcher,
                isSystemLevel: false,
                descendIntoVendorFolders: false,
                exclusions: exclusions
            )
            for item in matches where seenPaths.insert(item.id).inserted {
                items.append(item)
            }
        }

        // 4. Scan system-level /Library directories (always manual/admin action)
        let systemSubpaths: [(String, Bool)] = [
            ("LaunchAgents", false),
            ("LaunchDaemons", false),
            ("Application Support", true),
            ("Application Support/CrashReporter", false),
            ("Preferences", false),
            ("Caches", true),
            ("Logs", true),
            ("Logs/DiagnosticReports", false),
            ("Internet Plug-Ins", false),
            ("PrivilegedHelperTools", false)
        ]

        for (subpath, descendVendor) in systemSubpaths {
            let dir = systemLibraryDirectory.appendingPathComponent(subpath, isDirectory: true)
            let matches = scanDirectory(
                dir,
                category: .systemManual,
                matcher: matcher,
                isSystemLevel: true,
                descendIntoVendorFolders: descendVendor,
                exclusions: exclusions
            )
            for item in matches where seenPaths.insert(item.id).inserted {
                items.append(item)
            }
        }

        // Sort: appBundle first, then removable items by size desc, then system manual items by size desc
        items.sort { lhs, rhs in
            if lhs.category == .appBundle && rhs.category != .appBundle { return true }
            if lhs.category != .appBundle && rhs.category == .appBundle { return false }
            if lhs.requiresManualAction != rhs.requiresManualAction {
                return !lhs.requiresManualAction
            }
            if lhs.size != rhs.size {
                return lhs.size > rhs.size
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        return AppScanReport(app: app, items: items)
    }

    private func scanDirectory(
        _ directory: URL,
        category: AssociatedFileCategory,
        matcher: AppMatcher,
        isSystemLevel: Bool,
        descendIntoVendorFolders: Bool,
        exclusions: ExclusionStore?
    ) -> [ScannedFileItem] {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [ScannedFileItem] = []
        for child in children {
            let name = child.lastPathComponent
            if safetyPolicy.isProtectedIdentifier(name) {
                continue
            }
            if !isSystemLevel && safetyPolicy.isProtectedCoreUserPath(child) {
                continue
            }
            if let exclusions, exclusions.isPathExcluded(child) {
                continue
            }

            let isMatch: Bool
            if category == .launchAgents || (isSystemLevel && (directory.lastPathComponent == "LaunchAgents" || directory.lastPathComponent == "LaunchDaemons")) {
                isMatch = matcher.matchesEntry(name: name, category: category) || matcher.matchesLaunchPlist(at: child)
            } else {
                isMatch = matcher.matchesEntry(name: name, category: category)
            }

            if isMatch {
                results.append(makeScannedItem(for: child, category: category, isSystemLevel: isSystemLevel))
                continue
            }

            // Descend 1 level into vendor directories (e.g., JetBrains/IntelliJIdea2026.1, Google/Chrome, Adobe/...)
            if descendIntoVendorFolders,
               matcher.shouldDescendIntoVendorFolder(name: name) {
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values?.isDirectory == true && values?.isSymbolicLink != true {
                    let nested = scanDirectory(
                        child,
                        category: category,
                        matcher: matcher,
                        isSystemLevel: isSystemLevel,
                        descendIntoVendorFolders: false,
                        exclusions: exclusions
                    )
                    results.append(contentsOf: nested)
                }
            }
        }
        return results
    }

    private func makeScannedItem(
        for url: URL,
        category: AssociatedFileCategory,
        isSystemLevel: Bool
    ) -> ScannedFileItem {
        let writable = safetyPolicy.isUserWritable(url)
        let requiresManual = isSystemLevel || !writable || safetyPolicy.isSystemManagedPath(url)
        let reason: String? = if isSystemLevel || safetyPolicy.isSystemManagedPath(url) {
            "系统级路径，需手动处理"
        } else if !writable {
            "无写入权限，需手动处理"
        } else {
            nil
        }

        let size = FileSizeCalculator.size(of: url)
        return ScannedFileItem(
            url: url,
            name: url.lastPathComponent,
            size: size,
            category: isSystemLevel ? .systemManual : category,
            requiresManualAction: requiresManual,
            manualReason: reason,
            isSelectedByDefault: !requiresManual
        )
    }
}

struct AppMatcher: Sendable {
    let bundleID: String
    let vendorToken: String?
    let productToken: String?
    let appName: String
    let bundleStem: String
    let compactName: String
    let normalizedBase: String
    let executableName: String?
    let appPath: String
    let jetBrainsProduct: VendorProductRules.JetBrainsProduct?
    let appGroupEntitlements: Set<String>
    let extraIncludeTerms: [String]
    let extraExcludeTerms: [String]

    private static let genericNames: Set<String> = [
        "app", "helper", "launcher", "agent", "daemon", "applet", "main", "mac", "macos", "client", "desktop"
    ]

    /// Per-app matching overrides inspired by PureMac's Conditions database.
    private static let perAppOverrides: [String: (include: [String], exclude: [String])] = [
        "us.zoom.xos": (["zoom"], []),
        "com.microsoft.teams2": ([], ["office"]),
        "com.robotsandpencils.xcodesapp": ([], ["com.apple.dt.xcode", "xcodecleaner"]),
        "com.xcodesorg.xcodesapp": ([], ["com.apple.dt.xcode", "xcodecleaner"]),
        "com.tinyspeck.slackmacgap": (["slack"], []),
        "com.hnc.discord": (["discord"], []),
        "com.microsoft.vscode": (["code", "vscode"], [])
    ]

    init(app: InstalledApp) {
        self.bundleID = app.bundleIdentifier.lowercased()
        self.vendorToken = VendorProductRules.vendorToken(from: app.bundleIdentifier)
        let parts = app.bundleIdentifier.lowercased().split(separator: ".")
        self.productToken = parts.count >= 3 ? String(parts[2]) : nil
        self.appName = app.name.lowercased()
        self.bundleStem = app.url.deletingPathExtension().lastPathComponent.lowercased()
        self.compactName = app.name.lowercased().replacingOccurrences(of: " ", with: "")
        self.normalizedBase = VendorProductRules.normalizedBaseName(app.name)
        self.executableName = app.executableName?.lowercased()
        self.appPath = app.url.standardizedFileURL.path.lowercased()
        self.jetBrainsProduct = VendorProductRules.jetBrainsProduct(forBundleID: app.bundleIdentifier)
        self.appGroupEntitlements = Self.extractAppGroups(from: app.url)
        let override = Self.perAppOverrides[self.bundleID]
        self.extraIncludeTerms = override?.include ?? []
        self.extraExcludeTerms = override?.exclude ?? []
    }

    /// Reads `com.apple.security.application-groups` from the app's code signature so Group Containers
    /// with custom team-prefixed names are matched with 100% precision.
    private static func extractAppGroups(from appURL: URL) -> Set<String> {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appURL as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else {
            return []
        }
        var infoRef: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any],
              let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return Set(groups.map { $0.lowercased() })
    }

    func shouldDescendIntoVendorFolder(name: String) -> Bool {
        let lower = name.lowercased()
        if let vendorToken, lower == vendorToken {
            return true
        }
        return VendorProductRules.knownVendorFolderNames.contains(lower)
    }

    func matchesEntry(name: String, category: AssociatedFileCategory) -> Bool {
        let lower = name.lowercased()
        let stem = stripKnownSuffix(from: lower)

        // Respect per-app exclude terms first
        for excluded in extraExcludeTerms {
            if lower.contains(excluded) {
                return false
            }
        }

        // 0. Exact App Group entitlement match (100% precision for Group Containers!)
        if category == .groupContainers && !appGroupEntitlements.isEmpty {
            if appGroupEntitlements.contains(lower) {
                return true
            }
        }

        // 1. Exact or prefixed Bundle ID match (highest precision)
        if !bundleID.isEmpty {
            if lower == bundleID || stem == bundleID {
                return true
            }
            if lower.hasPrefix(bundleID + ".") || stem.hasPrefix(bundleID + ".") {
                return true
            }
            if lower.hasPrefix(bundleID + "-") || lower.hasPrefix(bundleID + "_") {
                return true
            }
            // Group Containers often have TeamID prefix: e.g., "UBF8T346G9.com.example.app" or "group.com.example.app"
            if category == .groupContainers {
                if lower.hasSuffix("." + bundleID) || lower.contains("." + bundleID + ".") {
                    return true
                }
            }
        }

        // 2. Vendor + product prefix in Preferences (e.g., jetbrains.iu.csat.plist, jetbrains.idea.plist)
        if category == .preferences {
            if let jb = jetBrainsProduct,
               let mappedID = VendorProductRules.jetBrainsCanonicalID(forPreferenceFile: lower),
               mappedID == jb.canonicalID {
                return true
            }
            if let vendorToken, let productToken, productToken.count >= 3 {
                let vp = "\(vendorToken).\(productToken)"
                if stem == vp || stem.hasPrefix(vp + ".") {
                    return true
                }
            }
        }

        // For strict bundle-ID-based directories, avoid loose name-only matching
        if category == .containers || category == .savedState || category == .preferences {
            if !bundleID.isEmpty {
                return false
            }
        }

        // 3. JetBrains product-specific versioned folder match (e.g., IntelliJIdea2026.1)
        if let jb = jetBrainsProduct {
            let entryBase = VendorProductRules.normalizedBaseName(stem)
            if jb.folderBases.contains(entryBase) {
                return true
            }
        }

        // 4. Exact App Name / Bundle Stem / Compact Name / Version-stripped normalized base match
        let nameCandidates = [appName, bundleStem, compactName].filter {
            $0.count >= 3 && !Self.genericNames.contains($0)
        }

        for candidate in nameCandidates + extraIncludeTerms {
            if lower == candidate || stem == candidate {
                return true
            }
            if category == .groupContainers && (lower.hasSuffix("." + candidate) || lower.contains("." + candidate + ".")) {
                return true
            }
        }

        // Versioned folder match: e.g. "IntelliJIdea2026.1" -> normalizedBase "intellijidea" == app's normalizedBase
        if normalizedBase.count >= 4 && !Self.genericNames.contains(normalizedBase) {
            let entryBase = VendorProductRules.normalizedBaseName(stem)
            if entryBase == normalizedBase {
                return true
            }
        }

        if let exec = executableName, exec.count >= 4, !Self.genericNames.contains(exec) {
            if lower == exec || stem == exec {
                return true
            }
        }

        return false
    }

    func matchesLaunchPlist(at url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "plist",
              let dict = NSDictionary(contentsOf: url) as? [String: Any] else {
            return false
        }
        if let label = (dict["Label"] as? String)?.lowercased(), !bundleID.isEmpty {
            if label == bundleID || label.hasPrefix(bundleID + ".") {
                return true
            }
        }
        if let program = (dict["Program"] as? String)?.lowercased(), program.contains(appPath) {
            return true
        }
        if let args = dict["ProgramArguments"] as? [String] {
            for arg in args {
                if arg.lowercased().contains(appPath) {
                    return true
                }
            }
        }
        return false
    }

    private func stripKnownSuffix(from lower: String) -> String {
        var result = lower
        // Strip ByHost hardware UUID suffix: e.g. `com.foo.bar.A1B2C3D4-....plist`
        if let range = result.range(of: #"\.[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.plist$"#, options: .regularExpression) {
            result.removeSubrange(range)
        }
        // Strip SharedFileList `.sfl2` / `.sfl3` / `.sfl4` etc.
        if let range = result.range(of: #"\.sfl\d*$"#, options: .regularExpression) {
            result.removeSubrange(range)
        }
        let suffixes = [
            ".lssharedfilelist.plist",
            ".plist",
            ".savedstate",
            ".binarycookies",
            ".log",
            ".ips",
            ".crash"
        ]
        for suffix in suffixes where result.hasSuffix(suffix) {
            result = String(result.dropLast(suffix.count))
        }
        return result
    }
}

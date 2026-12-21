import Foundation

public struct AppDiscoveryService: Sendable {
    public let searchDirectories: [URL]
    public let safetyPolicy: SafetyPolicy

    public init(
        searchDirectories: [URL]? = nil,
        safetyPolicy: SafetyPolicy = SafetyPolicy()
    ) {
        self.safetyPolicy = safetyPolicy
        if let searchDirectories {
            self.searchDirectories = searchDirectories
        } else {
            self.searchDirectories = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                safetyPolicy.homeDirectory.appendingPathComponent("Applications", isDirectory: true)
            ]
        }
    }

    /// Discovers installed user-facing apps in configured directories.
    public func discoverInstalledApps(runningBundleIDs: Set<String> = [], includeSize: Bool = true) -> [InstalledApp] {
        var found: [InstalledApp] = []
        var seenPaths = Set<String>()

        for dir in searchDirectories {
            let apps = scanDirectory(dir, maxDepth: 2, runningBundleIDs: runningBundleIDs, includeSize: includeSize)
            for app in apps {
                let path = app.url.standardizedFileURL.path
                if seenPaths.insert(path).inserted {
                    found.append(app)
                }
            }
        }

        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Discovers all installed apps including system apps and Input Methods,
    /// used as reference inventory for orphan detection.
    public func discoverAllKnownAppInventory(runningBundleIDs: Set<String> = []) -> [InstalledApp] {
        let inventoryDirs: [URL] = searchDirectories + [
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Library/CoreServices", isDirectory: true),
            URL(fileURLWithPath: "/Library/Input Methods", isDirectory: true),
            safetyPolicy.homeDirectory.appendingPathComponent("Library/Input Methods", isDirectory: true)
        ]
        var found: [InstalledApp] = []
        var seenPaths = Set<String>()

        for dir in inventoryDirs {
            let apps = scanDirectory(dir, maxDepth: 2, runningBundleIDs: runningBundleIDs, includeSize: false)
            for app in apps {
                let path = app.url.standardizedFileURL.path
                if seenPaths.insert(path).inserted {
                    found.append(app)
                }
            }
        }
        return found
    }

    /// Collects embedded helper/extension/XPC bundle identifiers inside an `.app` bundle
    /// (e.g., `Contents/PlugIns/*.appex`, `Contents/Helpers/*.app`, `Contents/Library/LoginItems/*.app`, `Contents/XPCServices/*.xpc`).
    public func embeddedBundleIdentifiers(in appURL: URL) -> Set<String> {
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let subdirs = [
            "PlugIns",
            "Helpers",
            "Library/LoginItems",
            "XPCServices",
            "Resources/Screen Savers"
        ]
        let fm = FileManager.default
        var ids = Set<String>()

        for sub in subdirs {
            let dir = contents.appendingPathComponent(sub, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for child in children {
                let infoPlist = child
                    .appendingPathComponent("Contents", isDirectory: true)
                    .appendingPathComponent("Info.plist", isDirectory: false)
                if let dict = NSDictionary(contentsOf: infoPlist) as? [String: Any],
                   let bid = (dict["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !bid.isEmpty {
                    ids.insert(bid.lowercased())
                }
            }
        }
        return ids
    }

    /// Collects names of standalone bundled helper executables inside `Contents/MacOS` and `Contents/Resources`
    /// (e.g., `wallpaper-wgpu` inside `WaifuX.app/Contents/Resources/Resources/wallpaper-wgpu`)
    /// so their runtime caches are not falsely flagged as orphans while the host app is installed.
    public func embeddedHelperExecutableNames(in appURL: URL) -> Set<String> {
        let fm = FileManager.default
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let candidateDirs = [
            contents.appendingPathComponent("MacOS", isDirectory: true),
            contents.appendingPathComponent("Resources", isDirectory: true),
            contents.appendingPathComponent("Resources/Resources", isDirectory: true),
            contents.appendingPathComponent("Helpers", isDirectory: true)
        ]

        var names = Set<String>()
        for dir in candidateDirs {
            guard let children = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .isExecutableKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for child in children {
                guard child.pathExtension.isEmpty else { continue }
                let vals = try? child.resourceValues(forKeys: [.isRegularFileKey, .isExecutableKey])
                guard vals?.isRegularFile == true, vals?.isExecutable == true else { continue }
                let name = child.lastPathComponent.lowercased()
                if name.count >= 5 {
                    names.insert(name)
                }
            }
        }
        return names
    }

    /// Inspects a single `.app` bundle (used for Drag & Drop uninstall or refreshing a single app).
    public func inspectApp(at url: URL, runningBundleIDs: Set<String> = [], includeSize: Bool = true) -> InstalledApp? {
        let standardized = url.standardizedFileURL
        guard standardized.pathExtension.lowercased() == "app" else { return nil }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: standardized.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }

        let infoPlistURL = standardized
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)

        let info = (NSDictionary(contentsOf: infoPlistURL) as? [String: Any]) ?? [:]
        let fallbackName = standardized.deletingPathExtension().lastPathComponent
        let displayName = (info["CFBundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundleName = (info["CFBundleName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = [displayName, bundleName, fallbackName]
            .compactMap { $0 }
            .first { !$0.isEmpty } ?? fallbackName

        let bundleID = (info["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let shortVersion = info["CFBundleShortVersionString"] as? String
        let buildVersion = info["CFBundleVersion"] as? String
        let version = [shortVersion, buildVersion].compactMap { $0 }.first { !$0.isEmpty } ?? "—"
        let executableName = info["CFBundleExecutable"] as? String

        let isSystem = safetyPolicy.isAppleSystemApp(bundleIdentifier: bundleID, url: standardized)
        let isRunning = !bundleID.isEmpty && runningBundleIDs.contains(bundleID.lowercased())
        let size = includeSize ? FileSizeCalculator.size(of: standardized) : 0
        let dateVals = try? standardized.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey])
        let installedDate = dateVals?.addedToDirectoryDate ?? dateVals?.creationDate ?? dateVals?.contentModificationDate

        return InstalledApp(
            name: name,
            bundleIdentifier: bundleID,
            version: version,
            url: standardized,
            bundleSize: size,
            isSystemApp: isSystem,
            isRunning: isRunning,
            executableName: executableName,
            installedDate: installedDate
        )
    }

    private func scanDirectory(
        _ directory: URL,
        maxDepth: Int,
        runningBundleIDs: Set<String>,
        includeSize: Bool
    ) -> [InstalledApp] {
        guard maxDepth > 0 else { return [] }
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [InstalledApp] = []
        for child in children {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                continue
            }
            if child.pathExtension.lowercased() == "app" {
                if let app = inspectApp(at: child, runningBundleIDs: runningBundleIDs, includeSize: includeSize) {
                    results.append(app)
                }
            } else if values?.isDirectory == true && maxDepth > 1 {
                results.append(contentsOf: scanDirectory(
                    child,
                    maxDepth: maxDepth - 1,
                    runningBundleIDs: runningBundleIDs,
                    includeSize: includeSize
                ))
            }
        }
        return results
    }
}

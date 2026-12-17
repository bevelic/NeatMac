import Foundation

public struct SystemJunkScanner: Sendable {
    public let homeDirectory: URL
    public let safetyPolicy: SafetyPolicy

    /// Cache directories belonging to developer tools that are surfaced in `.developerJunk` instead of `.userCaches`.
    private static let developerCacheNames: Set<String> = [
        "org.swift.swiftpm",
        "cocoapods",
        "org.carthage.carthagekit"
    ]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        safetyPolicy: SafetyPolicy? = nil
    ) {
        let normalized = homeDirectory.standardizedFileURL
        self.homeDirectory = normalized
        self.safetyPolicy = safetyPolicy ?? SafetyPolicy(homeDirectory: normalized)
    }

    public func scanAll(
        runningBundleIDs: Set<String> = [],
        exclusions: ExclusionStore? = nil
    ) -> [JunkCategoryGroup] {
        [
            scanUserCaches(runningBundleIDs: runningBundleIDs, exclusions: exclusions),
            scanUserLogs(runningBundleIDs: runningBundleIDs, exclusions: exclusions),
            scanTrash(exclusions: exclusions),
            scanDeveloperJunk(exclusions: exclusions)
        ]
    }

    public func scanUserCaches(
        runningBundleIDs: Set<String> = [],
        exclusions: ExclusionStore? = nil
    ) -> JunkCategoryGroup {
        let cachesDir = homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Caches", isDirectory: true)

        let (children, denied) = listDirectory(cachesDir)
        var items: [JunkItem] = []

        for child in children {
            let name = child.lastPathComponent
            if Self.developerCacheNames.contains(name.lowercased()) {
                continue
            }
            let check = safetyPolicy.canAutomaticallyDelete(
                child,
                exclusions: exclusions,
                runningBundleIDs: runningBundleIDs
            )
            guard check.allowed else { continue }

            let size = FileSizeCalculator.size(of: child)
            guard size > 0 else { continue }

            items.append(
                JunkItem(
                    url: child,
                    name: name,
                    detail: "用户应用缓存",
                    size: size,
                    category: .userCaches
                )
            )
        }

        return JunkCategoryGroup(
            category: .userCaches,
            items: items.sorted { $0.size > $1.size },
            permissionDenied: denied
        )
    }

    public func scanUserLogs(
        runningBundleIDs: Set<String> = [],
        exclusions: ExclusionStore? = nil
    ) -> JunkCategoryGroup {
        let library = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        let logRoots: [(URL, String)] = [
            (library.appendingPathComponent("Logs", isDirectory: true), "用户日志"),
            (library.appendingPathComponent("Logs/DiagnosticReports", isDirectory: true), "崩溃诊断日志"),
            (library.appendingPathComponent("Application Support/CrashReporter", isDirectory: true), "崩溃报告")
        ]

        var items: [JunkItem] = []
        var anyDenied = false
        var seenPaths = Set<String>()

        for (dir, label) in logRoots {
            let (children, denied) = listDirectory(dir)
            if denied { anyDenied = true }

            for child in children {
                let standardizedPath = child.standardizedFileURL.path
                guard seenPaths.insert(standardizedPath).inserted else { continue }
                let name = child.lastPathComponent
                if name.lowercased() == "diagnosticreports" { continue }

                let check = safetyPolicy.canAutomaticallyDelete(
                    child,
                    exclusions: exclusions,
                    runningBundleIDs: runningBundleIDs
                )
                guard check.allowed else { continue }

                let size = FileSizeCalculator.size(of: child)
                guard size > 0 else { continue }

                items.append(
                    JunkItem(
                        url: child,
                        name: name,
                        detail: label,
                        size: size,
                        category: .userLogs
                    )
                )
            }
        }

        return JunkCategoryGroup(
            category: .userLogs,
            items: items.sorted { $0.size > $1.size },
            permissionDenied: anyDenied
        )
    }

    public func scanTrash(exclusions: ExclusionStore? = nil) -> JunkCategoryGroup {
        let trashDir = homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
        let (children, denied) = listDirectory(trashDir)
        var items: [JunkItem] = []

        for child in children {
            let name = child.lastPathComponent
            if name == ".DS_Store" || name == ".localized" {
                continue
            }
            if let exclusions, exclusions.isPathExcluded(child) {
                continue
            }
            guard safetyPolicy.isUserWritable(child) else { continue }

            let size = FileSizeCalculator.size(of: child)
            items.append(
                JunkItem(
                    url: child,
                    name: name,
                    detail: "废纸篓项目（清理后将永久移除）",
                    size: size,
                    category: .trash,
                    requiresPermanentDelete: true
                )
            )
        }

        return JunkCategoryGroup(
            category: .trash,
            items: items.sorted { $0.size > $1.size },
            permissionDenied: denied
        )
    }

    public func scanDeveloperJunk(exclusions: ExclusionStore? = nil) -> JunkCategoryGroup {
        let library = homeDirectory.appendingPathComponent("Library", isDirectory: true)
        var items: [JunkItem] = []
        var anyDenied = false

        // 1. Expandable subdirectories inside Xcode DerivedData & CoreSimulator Caches
        let expandableRoots: [(URL, String)] = [
            (library.appendingPathComponent("Developer/Xcode/DerivedData", isDirectory: true), "Xcode DerivedData 构建缓存"),
            (library.appendingPathComponent("Developer/CoreSimulator/Caches", isDirectory: true), "Xcode 模拟器缓存")
        ]

        for (root, label) in expandableRoots {
            let (children, denied) = listDirectory(root)
            if denied { anyDenied = true }
            for child in children {
                if let exclusions, exclusions.isPathExcluded(child) { continue }
                guard safetyPolicy.isUserWritable(child) else { continue }
                let size = FileSizeCalculator.size(of: child)
                guard size > 0 else { continue }
                items.append(
                    JunkItem(
                        url: child,
                        name: child.lastPathComponent,
                        detail: label,
                        size: size,
                        category: .developerJunk
                    )
                )
            }
        }

        // 2. Standalone developer cache directories (SwiftPM, CocoaPods, Carthage)
        let standaloneCaches: [(URL, String, String)] = [
            (library.appendingPathComponent("Caches/org.swift.swiftpm", isDirectory: true), "SwiftPM 缓存 (Caches)", "Swift Package Manager 依赖缓存"),
            (library.appendingPathComponent("org.swift.swiftpm", isDirectory: true), "SwiftPM 配置与缓存", "Swift Package Manager 本地缓存"),
            (library.appendingPathComponent("Caches/CocoaPods", isDirectory: true), "CocoaPods 缓存", "CocoaPods 本地包缓存"),
            (library.appendingPathComponent("Caches/org.carthage.CarthageKit", isDirectory: true), "Carthage 缓存", "Carthage 构建缓存")
        ]

        let fm = FileManager.default
        for (url, displayName, detail) in standaloneCaches {
            guard fm.fileExists(atPath: url.path) else { continue }
            if let exclusions, exclusions.isPathExcluded(url) { continue }
            guard safetyPolicy.isUserWritable(url) else { continue }
            let size = FileSizeCalculator.size(of: url)
            guard size > 0 else { continue }
            items.append(
                JunkItem(
                    url: url,
                    name: displayName,
                    detail: detail,
                    size: size,
                    category: .developerJunk
                )
            )
        }

        return JunkCategoryGroup(
            category: .developerJunk,
            items: items.sorted { $0.size > $1.size },
            permissionDenied: anyDenied
        )
    }

    private func listDirectory(_ directory: URL) -> ([URL], Bool) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            return ([], false)
        }
        do {
            let children = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            return (children, false)
        } catch let error as NSError {
            let isPermDenied = error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError
                || error.domain == NSPOSIXErrorDomain && error.code == Int(EPERM)
                || error.domain == NSPOSIXErrorDomain && error.code == Int(EACCES)
            return ([], isPermDenied)
        }
    }
}

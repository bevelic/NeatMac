import Foundation

public enum LargeFileCategory: String, CaseIterable, Identifiable, Sendable {
    case video = "视频"
    case archive = "压缩包与镜像"
    case document = "文档与设计稿"
    case image = "图片与素材"
    case audio = "音频"
    case other = "其他大文件"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .video: return "film.fill"
        case .archive: return "archivebox.fill"
        case .document: return "doc.richtext.fill"
        case .image: return "photo.fill"
        case .audio: return "waveform"
        case .other: return "doc.fill"
        }
    }

    public static func classify(pathExtension ext: String) -> LargeFileCategory {
        switch ext.lowercased() {
        case "mp4", "mov", "mkv", "avi", "webm", "m4v", "flv", "wmv", "ts", "mpg", "mpeg", "rmvb":
            return .video
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "dmg", "iso", "pkg", "xip", "ipsw", "img":
            return .archive
        case "pdf", "pptx", "ppt", "key", "docx", "doc", "xlsx", "xls", "pages", "numbers", "psd", "ai", "sketch", "fig", "xd", "epub":
            return .document
        case "png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "tif", "bmp", "raw", "cr2", "cr3", "nef", "arw", "dng", "svg":
            return .image
        case "mp3", "wav", "flac", "aac", "m4a", "aiff", "aif", "ogg", "wma", "opus", "alac":
            return .audio
        default:
            return .other
        }
    }
}

public enum LargeFileThreshold: Int64, CaseIterable, Identifiable, Sendable {
    case mb50 = 52_428_800
    case mb100 = 104_857_600
    case mb250 = 262_144_000
    case mb500 = 524_288_000
    case gb1 = 1_073_741_824

    public var id: Int64 { rawValue }

    public var title: String {
        switch self {
        case .mb50: return "≥ 50 MB"
        case .mb100: return "≥ 100 MB"
        case .mb250: return "≥ 250 MB"
        case .mb500: return "≥ 500 MB"
        case .gb1: return "≥ 1 GB"
        }
    }
}

public struct LargeFileItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    public let modifiedDate: Date
    public let category: LargeFileCategory

    public init(
        url: URL,
        name: String? = nil,
        size: Int64,
        modifiedDate: Date,
        category: LargeFileCategory
    ) {
        let standardized = url.standardizedFileURL
        self.id = standardized.path
        self.url = standardized
        self.name = name ?? standardized.lastPathComponent
        self.size = size
        self.modifiedDate = modifiedDate
        self.category = category
    }
}

public struct LargeFileScanProgress: Sendable {
    public let scannedCount: Int
    public let matchedCount: Int
    public let matchedBytes: Int64
    public let currentFolder: String

    public init(scannedCount: Int, matchedCount: Int, matchedBytes: Int64, currentFolder: String) {
        self.scannedCount = scannedCount
        self.matchedCount = matchedCount
        self.matchedBytes = matchedBytes
        self.currentFolder = currentFolder
    }
}

/// Scans user directories (or a chosen volume/folder) for large standalone files,
/// using macOS Spotlight index (`mdfind`) for sub-second results with a fast multi-threaded
/// filesystem fallback for unindexed directories, strictly excluding system paths and `.app` bundles.
public struct LargeFileScanner: Sendable {
    public let homeDirectory: URL
    public let safetyPolicy: SafetyPolicy

    /// Bundle/package extensions that must NEVER be descended into or treated as standalone junk files.
    private static let skippedPackageExtensions: Set<String> = [
        "app", "framework", "kext", "xpc", "appex", "bundle", "plugin",
        "photoslibrary", "musiclibrary", "tvlibrary", "migratedphotolibrary",
        "xcodeproj", "xcworkspace", "playground"
    ]

    /// Top-level directories inside `~` to skip so we exclude system/app internals and Trash.
    private static let skippedHomeTopFolders: Set<String> = [
        "Library",
        "Applications",
        ".Trash"
    ]

    /// High-file-count developer/dependency folders to skip during fallback filesystem traversal.
    private static let skippedDirectoryNames: Set<String> = [
        ".git", ".svn", ".hg", ".Trash", "node_modules", ".build",
        "Pods", "Carthage", "deps", "target", "vendor",
        ".venv", "venv", "__pycache__", "site-packages",
        ".gradle", ".m2", ".cargo", ".npm", ".pnpm-store", ".yarn",
        "DerivedData", ".next", ".nuxt", ".cache"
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
        rootDirectory: URL? = nil,
        minimumBytes: Int64 = LargeFileThreshold.mb100.rawValue,
        exclusions: ExclusionStore? = nil,
        useSpotlightIndex: Bool = true,
        isCancelled: (@Sendable () -> Bool)? = nil,
        onProgress: (@Sendable (LargeFileScanProgress) -> Void)? = nil
    ) -> [LargeFileItem] {
        let root = (rootDirectory ?? homeDirectory).standardizedFileURL

        // 1. Fast path: macOS Spotlight index (typically finishes in < 0.5s across entire home directory!)
        if useSpotlightIndex && canUseSpotlight(for: root) {
            onProgress?(LargeFileScanProgress(
                scannedCount: 0,
                matchedCount: 0,
                matchedBytes: 0,
                currentFolder: "正在通过 Spotlight 极速索引检索…"
            ))

            if let spotlightItems = scanViaSpotlight(
                root: root,
                minimumBytes: minimumBytes,
                exclusions: exclusions,
                isCancelled: isCancelled,
                onProgress: onProgress
            ) {
                return spotlightItems
            }
        }

        // 2. Fallback: Parallel multi-threaded directory traversal (for unindexed drives or temp dirs)
        return scanViaParallelTraversal(
            root: root,
            minimumBytes: minimumBytes,
            exclusions: exclusions,
            isCancelled: isCancelled,
            onProgress: onProgress
        )
    }

    // MARK: - Spotlight Fast Path

    private func canUseSpotlight(for root: URL) -> Bool {
        let path = root.path
        // Temp directories used by tests or scratch aren't Spotlight-indexed
        if path.hasPrefix("/var/folders/") || path.hasPrefix("/private/var/folders/") || path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: "/usr/bin/mdfind")
    }

    private func scanViaSpotlight(
        root: URL,
        minimumBytes: Int64,
        exclusions: ExclusionStore?,
        isCancelled: (@Sendable () -> Bool)?,
        onProgress: (@Sendable (LargeFileScanProgress) -> Void)?
    ) -> [LargeFileItem]? {
        let query = "kMDItemFSSize >= \(minimumBytes)"
        guard let paths = runMdfind(root: root, query: query) else {
            return nil
        }

        // If Spotlight returned 0 hits, verify whether Spotlight actually indexes this root
        if paths.isEmpty {
            if !isSpotlightIndexed(root: root) {
                return nil // Fall back to filesystem traversal
            }
            return []
        }

        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .ubiquitousItemDownloadingStatusKey
        ]

        var results: [LargeFileItem] = []
        var matchedBytes: Int64 = 0

        for (idx, path) in paths.enumerated() {
            if isCancelled?() == true { break }
            guard !path.isEmpty else { continue }

            let url = URL(fileURLWithPath: path).standardizedFileURL
            if shouldExcludeCandidatePath(url, root: root, exclusions: exclusions) {
                continue
            }

            guard let values = try? url.resourceValues(forKeys: resourceKeys),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  values.ubiquitousItemDownloadingStatus != .notDownloaded else {
                continue
            }

            let size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
            guard size >= minimumBytes else { continue }

            let modified = values.contentModificationDate ?? Date.distantPast
            let category = LargeFileCategory.classify(pathExtension: url.pathExtension)
            results.append(
                LargeFileItem(
                    url: url,
                    name: url.lastPathComponent,
                    size: size,
                    modifiedDate: modified,
                    category: category
                )
            )
            matchedBytes += size

            if idx % 25 == 0 {
                onProgress?(LargeFileScanProgress(
                    scannedCount: idx + 1,
                    matchedCount: results.count,
                    matchedBytes: matchedBytes,
                    currentFolder: url.deletingLastPathComponent().lastPathComponent
                ))
            }
        }

        onProgress?(LargeFileScanProgress(
            scannedCount: paths.count,
            matchedCount: results.count,
            matchedBytes: matchedBytes,
            currentFolder: "Spotlight 索引检索完成"
        ))

        return results.sorted { lhs, rhs in
            if lhs.size != rhs.size { return lhs.size > rhs.size }
            return lhs.modifiedDate < rhs.modifiedDate
        }
    }

    private func runMdfind(root: URL, query: String) -> [String]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-0", "-onlyin", root.path, query]

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        guard !data.isEmpty else { return [] }

        return data.split(separator: 0).compactMap { String(data: $0, encoding: .utf8) }
    }

    private func isSpotlightIndexed(root: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-count", "-onlyin", root.path, "kMDItemFSName == '*'"]

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = Pipe()

        do {
            try process.run()
            let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let count = Int(text) else {
                return false
            }
            return count > 0
        } catch {
            return false
        }
    }

    private func shouldExcludeCandidatePath(_ url: URL, root: URL, exclusions: ExclusionStore?) -> Bool {
        let path = url.path
        if safetyPolicy.isSystemManagedPath(url) || safetyPolicy.isProtectedCoreUserPath(url) {
            return true
        }
        if let exclusions, exclusions.isPathExcluded(url) {
            return true
        }

        // Skip anything inside ~/Library, ~/Applications, ~/.Trash
        let homePath = homeDirectory.path
        if path.hasPrefix(homePath + "/") {
            let relative = String(path.dropFirst(homePath.count + 1))
            if let firstComponent = relative.split(separator: "/").first {
                if Self.skippedHomeTopFolders.contains(String(firstComponent)) {
                    return true
                }
            }
        }

        // Skip anything inside an .app / .framework / .photoslibrary / .git / node_modules ancestor
        for component in url.pathComponents {
            if Self.skippedDirectoryNames.contains(component) {
                return true
            }
            if let dotIdx = component.lastIndex(of: ".") {
                let ext = String(component[component.index(after: dotIdx)...]).lowercased()
                if Self.skippedPackageExtensions.contains(ext) {
                    return true
                }
            }
        }

        return false
    }

    // MARK: - Parallel Filesystem Fallback

    private func scanViaParallelTraversal(
        root: URL,
        minimumBytes: Int64,
        exclusions: ExclusionStore?,
        isCancelled: (@Sendable () -> Bool)?,
        onProgress: (@Sendable (LargeFileScanProgress) -> Void)?
    ) -> [LargeFileItem] {
        let fm = FileManager.default
        let isScanningHome = root.path == homeDirectory.path

        guard let topChildren = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey, .ubiquitousItemDownloadingStatusKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var topLevelFiles: [URL] = []
        var topLevelDirs: [URL] = []

        for child in topChildren {
            let name = child.lastPathComponent
            let ext = child.pathExtension.lowercased()
            if isScanningHome && Self.skippedHomeTopFolders.contains(name) { continue }
            if Self.skippedDirectoryNames.contains(name) || Self.skippedPackageExtensions.contains(ext) { continue }
            if safetyPolicy.isSystemManagedPath(child) { continue }
            if let exclusions, exclusions.isPathExcluded(child) { continue }

            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { continue }
            if values?.isDirectory == true {
                topLevelDirs.append(child)
            } else {
                topLevelFiles.append(child)
            }
        }

        let dirsSnapshot = topLevelDirs
        let accumulator = ParallelScanAccumulator()

        // Check top-level files directly
        for file in topLevelFiles {
            if let item = inspectFile(file, minimumBytes: minimumBytes) {
                accumulator.append([item])
                accumulator.addProgress(scanned: 1, bytes: item.size)
            } else {
                accumulator.addProgress(scanned: 1, bytes: 0)
            }
        }

        // Concurrently traverse each top-level directory
        DispatchQueue.concurrentPerform(iterations: dirsSnapshot.count) { index in
            if isCancelled?() == true { return }
            let dir = dirsSnapshot[index]
            let localResults = traverseSubtree(
                dir,
                minimumBytes: minimumBytes,
                exclusions: exclusions,
                isCancelled: isCancelled
            ) { deltaScanned, deltaMatched, deltaBytes, folderName in
                let snapshot = accumulator.addProgress(scanned: deltaScanned, bytes: deltaBytes, extraMatched: deltaMatched)
                onProgress?(LargeFileScanProgress(
                    scannedCount: snapshot.scanned,
                    matchedCount: snapshot.matched,
                    matchedBytes: snapshot.bytes,
                    currentFolder: folderName
                ))
            }

            accumulator.append(localResults)
        }

        let finalResults = accumulator.results()
        let finalScanned = accumulator.scannedCount()

        onProgress?(LargeFileScanProgress(
            scannedCount: finalScanned,
            matchedCount: finalResults.count,
            matchedBytes: finalResults.reduce(0) { $0 + $1.size },
            currentFolder: "扫描完成"
        ))

        return finalResults.sorted { lhs, rhs in
            if lhs.size != rhs.size { return lhs.size > rhs.size }
            return lhs.modifiedDate < rhs.modifiedDate
        }
    }

    private func traverseSubtree(
        _ directory: URL,
        minimumBytes: Int64,
        exclusions: ExclusionStore?,
        isCancelled: (@Sendable () -> Bool)?,
        onBatch: (Int, Int, Int64, String) -> Void
    ) -> [LargeFileItem] {
        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .ubiquitousItemDownloadingStatusKey
        ]

        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [.skipsHiddenFiles],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        var results: [LargeFileItem] = []
        var batchScanned = 0
        var batchBytes: Int64 = 0

        for case let fileURL as URL in enumerator {
            if isCancelled?() == true { break }

            let name = fileURL.lastPathComponent
            let ext = fileURL.pathExtension.lowercased()

            guard let values = try? fileURL.resourceValues(forKeys: resourceKeys) else {
                continue
            }
            if values.isSymbolicLink == true { continue }

            if values.isDirectory == true {
                if Self.skippedPackageExtensions.contains(ext) || Self.skippedDirectoryNames.contains(name) {
                    enumerator.skipDescendants()
                    continue
                }
                if let exclusions, exclusions.isPathExcluded(fileURL) {
                    enumerator.skipDescendants()
                    continue
                }
                continue
            }

            guard values.isRegularFile == true else { continue }
            if values.ubiquitousItemDownloadingStatus == .notDownloaded { continue }

            batchScanned += 1
            let size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
            if size >= minimumBytes {
                let standardized = fileURL.standardizedFileURL
                if !safetyPolicy.isProtectedCoreUserPath(standardized),
                   !(exclusions?.isPathExcluded(standardized) ?? false) {
                    let modified = values.contentModificationDate ?? Date.distantPast
                    let category = LargeFileCategory.classify(pathExtension: ext)
                    results.append(
                        LargeFileItem(
                            url: standardized,
                            name: name,
                            size: size,
                            modifiedDate: modified,
                            category: category
                        )
                    )
                    batchBytes += size
                }
            }

            if batchScanned >= 500 {
                onBatch(batchScanned, results.count, batchBytes, fileURL.deletingLastPathComponent().lastPathComponent)
                batchScanned = 0
                batchBytes = 0
            }
        }

        if batchScanned > 0 || batchBytes > 0 {
            onBatch(batchScanned, results.count, batchBytes, directory.lastPathComponent)
        }
        return results
    }

    private func inspectFile(_ url: URL, minimumBytes: Int64) -> LargeFileItem? {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey,
            .contentModificationDateKey, .ubiquitousItemDownloadingStatusKey
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              values.ubiquitousItemDownloadingStatus != .notDownloaded else {
            return nil
        }
        let size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
        guard size >= minimumBytes else { return nil }
        let standardized = url.standardizedFileURL
        guard !safetyPolicy.isProtectedCoreUserPath(standardized) else { return nil }
        return LargeFileItem(
            url: standardized,
            name: standardized.lastPathComponent,
            size: size,
            modifiedDate: values.contentModificationDate ?? Date.distantPast,
            category: LargeFileCategory.classify(pathExtension: standardized.pathExtension)
        )
    }
}

private final class ParallelScanAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [LargeFileItem] = []
    private var totalScanned = 0
    private var totalBytes: Int64 = 0

    func append(_ newItems: [LargeFileItem]) {
        guard !newItems.isEmpty else { return }
        lock.lock()
        items.append(contentsOf: newItems)
        lock.unlock()
    }

    @discardableResult
    func addProgress(scanned: Int, bytes: Int64, extraMatched: Int = 0) -> (scanned: Int, matched: Int, bytes: Int64) {
        lock.lock()
        defer { lock.unlock() }
        totalScanned += scanned
        totalBytes += bytes
        return (totalScanned, items.count + extraMatched, totalBytes)
    }

    func results() -> [LargeFileItem] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    func scannedCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return totalScanned
    }
}

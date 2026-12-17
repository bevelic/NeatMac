import CryptoKit
import Foundation

public enum DuplicateMinSize: Int64, CaseIterable, Identifiable, Sendable {
    case kb100 = 102_400
    case mb1 = 1_048_576
    case mb10 = 10_485_760
    case mb50 = 52_428_800

    public var id: Int64 { rawValue }

    public var title: String {
        switch self {
        case .kb100: return "≥ 100 KB"
        case .mb1: return "≥ 1 MB"
        case .mb10: return "≥ 10 MB"
        case .mb50: return "≥ 50 MB"
        }
    }
}

public struct DuplicateFileEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    public let modifiedDate: Date

    public init(url: URL, size: Int64, modifiedDate: Date) {
        let standardized = url.standardizedFileURL
        self.id = standardized.path
        self.url = standardized
        self.name = standardized.lastPathComponent
        self.size = size
        self.modifiedDate = modifiedDate
    }
}

public struct DuplicateFileGroup: Identifiable, Hashable, Sendable {
    public let id: String          // SHA-256 hex digest
    public let fileSize: Int64
    public let items: [DuplicateFileEntry]

    public init(hash: String, fileSize: Int64, items: [DuplicateFileEntry]) {
        self.id = hash
        self.fileSize = fileSize
        self.items = items
    }

    public var reclaimableBytes: Int64 {
        guard items.count > 1 else { return 0 }
        return fileSize * Int64(items.count - 1)
    }

    public var displayName: String {
        items.first?.name ?? id
    }
}

public struct DuplicateScanProgress: Sendable {
    public let stageTitle: String
    public let scannedCount: Int
    public let groupCount: Int

    public init(stageTitle: String, scannedCount: Int, groupCount: Int) {
        self.stageTitle = stageTitle
        self.scannedCount = scannedCount
        self.groupCount = groupCount
    }
}

/// 3-stage exact duplicate file scanner:
/// 1) Group by exact byte size
/// 2) Filter via fast 16KB head+tail partial SHA-256
/// 3) Verify bit-for-bit identity via streaming full SHA-256
public struct DuplicateFileScanner: Sendable {
    public let homeDirectory: URL
    public let safetyPolicy: SafetyPolicy

    private static let skippedPackages: Set<String> = [
        "app", "framework", "kext", "xpc", "appex", "bundle", "plugin",
        "photoslibrary", "musiclibrary", "tvlibrary", "xcodeproj", "xcworkspace"
    ]

    private static let skippedDirNames: Set<String> = [
        ".git", ".svn", ".hg", ".Trash", "node_modules", ".build", "Pods", "target", "deps", ".venv", "venv"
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
        directory: URL,
        minimumBytes: Int64 = DuplicateMinSize.mb1.rawValue,
        exclusions: ExclusionStore? = nil,
        isCancelled: (@Sendable () -> Bool)? = nil,
        onProgress: (@Sendable (DuplicateScanProgress) -> Void)? = nil
    ) -> [DuplicateFileGroup] {
        let root = directory.standardizedFileURL
        let fm = FileManager.default
        let isScanningHome = root.path == homeDirectory.path

        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .ubiquitousItemDownloadingStatusKey
        ]

        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        // Stage 1: Bucket by exact logical file size
        var sizeBuckets: [Int64: [(url: URL, modified: Date)]] = [:]
        var scannedCount = 0

        for case let fileURL as URL in enumerator {
            if isCancelled?() == true { return [] }
            let name = fileURL.lastPathComponent
            let ext = fileURL.pathExtension.lowercased()

            guard let values = try? fileURL.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true { continue }

            if values.isDirectory == true {
                if Self.skippedPackages.contains(ext) || Self.skippedDirNames.contains(name) {
                    enumerator.skipDescendants()
                    continue
                }
                if isScanningHome && fileURL.deletingLastPathComponent().standardizedFileURL.path == homeDirectory.path {
                    if name == "Library" || name == "Applications" || name == ".Trash" {
                        enumerator.skipDescendants()
                        continue
                    }
                }
                if let exclusions, exclusions.isPathExcluded(fileURL) {
                    enumerator.skipDescendants()
                    continue
                }
                continue
            }

            guard values.isRegularFile == true else { continue }
            if values.ubiquitousItemDownloadingStatus == .notDownloaded { continue }

            let fileSize = Int64(values.fileSize ?? 0)
            guard fileSize >= minimumBytes else { continue }

            let standardized = fileURL.standardizedFileURL
            if safetyPolicy.isSystemManagedPath(standardized) || safetyPolicy.isProtectedCoreUserPath(standardized) {
                continue
            }
            if let exclusions, exclusions.isPathExcluded(standardized) {
                continue
            }

            scannedCount += 1
            sizeBuckets[fileSize, default: []].append((standardized, values.contentModificationDate ?? .distantPast))

            if scannedCount % 250 == 0 {
                onProgress?(DuplicateScanProgress(stageTitle: "正在按大小分组扫描…", scannedCount: scannedCount, groupCount: 0))
            }
        }

        let candidateBuckets = sizeBuckets.filter { $0.value.count >= 2 }
        guard !candidateBuckets.isEmpty else { return [] }

        onProgress?(DuplicateScanProgress(
            stageTitle: "正在计算快速指纹与 SHA-256 校验…",
            scannedCount: scannedCount,
            groupCount: 0
        ))

        // Stage 2 & 3: Partial hash -> Full SHA-256
        var groups: [DuplicateFileGroup] = []

        for (size, files) in candidateBuckets {
            if isCancelled?() == true { break }

            var partialBuckets: [String: [(url: URL, modified: Date)]] = [:]
            for file in files {
                if isCancelled?() == true { break }
                if let partial = partialHash(url: file.url, fileSize: size) {
                    partialBuckets[partial, default: []].append(file)
                }
            }

            for (_, partialMatches) in partialBuckets where partialMatches.count >= 2 {
                var fullBuckets: [String: [DuplicateFileEntry]] = [:]
                for file in partialMatches {
                    if isCancelled?() == true { break }
                    if let full = fullSHA256(url: file.url) {
                        fullBuckets[full, default: []].append(
                            DuplicateFileEntry(url: file.url, size: size, modifiedDate: file.modified)
                        )
                    }
                }

                for (hash, entries) in fullBuckets where entries.count >= 2 {
                    let sortedEntries = entries.sorted { $0.modifiedDate < $1.modifiedDate }
                    groups.append(DuplicateFileGroup(hash: hash, fileSize: size, items: sortedEntries))
                }
            }
        }

        return groups.sorted { lhs, rhs in
            if lhs.reclaimableBytes != rhs.reclaimableBytes {
                return lhs.reclaimableBytes > rhs.reclaimableBytes
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private func partialHash(url: URL, fileSize: Int64) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let sampleSize = 16 * 1024
        var hasher = SHA256()

        guard let head = try? handle.read(upToCount: sampleSize), !head.isEmpty else { return nil }
        hasher.update(data: head)

        if fileSize > Int64(sampleSize * 2) {
            do {
                try handle.seek(toOffset: UInt64(fileSize) - UInt64(sampleSize))
                if let tail = try handle.read(upToCount: sampleSize), !tail.isEmpty {
                    hasher.update(data: tail)
                }
            } catch {
                return nil
            }
        }

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func fullSHA256(url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunkSize = 256 * 1024
        while let chunk = try? handle.read(upToCount: chunkSize), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

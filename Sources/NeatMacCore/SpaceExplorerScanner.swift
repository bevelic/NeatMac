import Foundation

public struct SpaceExplorerEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    public let isDirectory: Bool
    public let isPackage: Bool
    public let childCount: Int
    public let modifiedDate: Date

    public init(
        url: URL,
        name: String? = nil,
        size: Int64,
        isDirectory: Bool,
        isPackage: Bool,
        childCount: Int = 0,
        modifiedDate: Date = .distantPast
    ) {
        let standardized = url.standardizedFileURL
        self.id = standardized.path
        self.url = standardized
        self.name = name ?? standardized.lastPathComponent
        self.size = size
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.childCount = childCount
        self.modifiedDate = modifiedDate
    }

    public var canDrillDown: Bool {
        isDirectory && !isPackage
    }
}

public struct SpaceExplorerScanner: Sendable {
    public let safetyPolicy: SafetyPolicy

    public init(safetyPolicy: SafetyPolicy = SafetyPolicy()) {
        self.safetyPolicy = safetyPolicy
    }

    /// Scans immediate children of `directory` concurrently and computes accurate disk usage for each entry.
    public func scan(directory: URL, includeHidden: Bool = false) -> [SpaceExplorerEntry] {
        let root = directory.standardizedFileURL
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isPackageKey,
            .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]

        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        guard let children = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: options
        ) else {
            return []
        }

        final class LockedEntries: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [SpaceExplorerEntry] = []

            init(capacity: Int) {
                items.reserveCapacity(capacity)
            }

            func append(_ entry: SpaceExplorerEntry) {
                lock.lock()
                items.append(entry)
                lock.unlock()
            }

            func snapshot() -> [SpaceExplorerEntry] {
                lock.lock()
                defer { lock.unlock() }
                return items
            }
        }

        let snapshot = children
        let collector = LockedEntries(capacity: snapshot.count)

        DispatchQueue.concurrentPerform(iterations: snapshot.count) { index in
            let child = snapshot[index]
            guard let values = try? child.resourceValues(forKeys: keys) else { return }
            if values.isSymbolicLink == true { return }

            let isDir = values.isDirectory == true
            let isPackage = values.isPackage == true
            let modified = values.contentModificationDate ?? .distantPast

            let size: Int64
            let childCount: Int
            if isDir {
                size = FileSizeCalculator.size(of: child)
                childCount = (try? FileManager.default.contentsOfDirectory(atPath: child.path).count) ?? 0
            } else {
                size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
                childCount = 0
            }

            let entry = SpaceExplorerEntry(
                url: child,
                name: child.lastPathComponent,
                size: size,
                isDirectory: isDir,
                isPackage: isPackage,
                childCount: childCount,
                modifiedDate: modified
            )

            collector.append(entry)
        }

        return collector.snapshot().sorted { lhs, rhs in
            if lhs.size != rhs.size { return lhs.size > rhs.size }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

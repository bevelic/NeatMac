import Foundation

public enum FileSizeCalculator {
    private static let resourceKeys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .isSymbolicLinkKey,
        .totalFileAllocatedSizeKey,
        .fileAllocatedSizeKey,
        .fileSizeKey
    ]

    /// Computes disk usage of a file or directory without following symbolic links.
    public static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]) else {
            return 0
        }

        if values.isSymbolicLink == true {
            return Int64(values.fileSize ?? 0)
        }

        if values.isDirectory != true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
        }

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return 0
        }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let itemValues = try? fileURL.resourceValues(forKeys: resourceKeys) else {
                continue
            }
            if itemValues.isSymbolicLink == true {
                continue
            }
            if itemValues.isRegularFile == true {
                total += Int64(itemValues.totalFileAllocatedSize ?? itemValues.fileAllocatedSize ?? itemValues.fileSize ?? 0)
            }
        }
        return total
    }
}

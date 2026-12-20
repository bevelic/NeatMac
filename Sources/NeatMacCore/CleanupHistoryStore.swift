import Foundation

public struct CleanupHistoryRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    public let category: String
    public let itemCount: Int
    public let freedBytes: Int64
    public let modeTitle: String
    public let sampleItems: [String]

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        category: String,
        itemCount: Int,
        freedBytes: Int64,
        modeTitle: String,
        sampleItems: [String] = []
    ) {
        self.id = id
        self.date = date
        self.category = category
        self.itemCount = max(0, itemCount)
        self.freedBytes = max(0, freedBytes)
        self.modeTitle = modeTitle
        self.sampleItems = Array(sampleItems.prefix(20))
    }
}

/// Persists cleanup history and cumulative reclaimed disk space so users can audit
/// past cleanups and recover items from Trash / Recently Deleted if needed.
public final class CleanupHistoryStore: @unchecked Sendable {
    private let storageURL: URL
    private let lock = NSLock()
    private let maxRecords: Int
    private var records: [CleanupHistoryRecord]

    public init(storageURL: URL? = nil, maxRecords: Int = 200) {
        self.maxRecords = max(10, maxRecords)
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/NeatMac", isDirectory: true)
            self.storageURL = appSupport.appendingPathComponent("cleanup-history.json", isDirectory: false)
        }
        self.records = Self.load(from: self.storageURL)
    }

    public func allRecords() -> [CleanupHistoryRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }

    public var totalFreedBytes: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return records.reduce(0) { $0 + $1.freedBytes }
    }

    public var totalCleanedItems: Int {
        lock.lock()
        defer { lock.unlock() }
        return records.reduce(0) { $0 + $1.itemCount }
    }

    public func append(_ record: CleanupHistoryRecord) {
        guard record.itemCount > 0 || record.freedBytes > 0 else { return }
        lock.lock()
        records.insert(record, at: 0)
        if records.count > maxRecords {
            records = Array(records.prefix(maxRecords))
        }
        persistLocked()
        lock.unlock()
    }

    public func remove(id: UUID) {
        lock.lock()
        records.removeAll { $0.id == id }
        persistLocked()
        lock.unlock()
    }

    public func clearAll() {
        lock.lock()
        records.removeAll()
        persistLocked()
        lock.unlock()
    }

    private func persistLocked() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(records) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    private static func load(from url: URL) -> [CleanupHistoryRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([CleanupHistoryRecord].self, from: data)) ?? []
    }
}

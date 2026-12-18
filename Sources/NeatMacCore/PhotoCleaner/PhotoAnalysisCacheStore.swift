import Foundation

/// Persists VLM photo-group evaluation results on disk so large 5,000+ photo runs
/// can be paused/resumed without re-spending API tokens on already-analyzed groups.
public final class PhotoAnalysisCacheStore: @unchecked Sendable {
    private let storageURL: URL
    private let lock = NSLock()
    private var entries: [String: PhotoGroupAIResult]

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/NeatMac", isDirectory: true)
            self.storageURL = appSupport.appendingPathComponent("photo-ai-cache.json", isDirectory: false)
        }
        self.entries = Self.load(from: self.storageURL)
    }

    public func cacheKey(groupID: String, model: String) -> String {
        "\(groupID)|\(model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    public func result(for groupID: String, model: String) -> PhotoGroupAIResult? {
        lock.lock()
        defer { lock.unlock() }
        return entries[cacheKey(groupID: groupID, model: model)]
    }

    public func save(_ result: PhotoGroupAIResult, for groupID: String, model: String) {
        lock.lock()
        entries[cacheKey(groupID: groupID, model: model)] = result
        persistLocked()
        lock.unlock()
    }

    public func clearAll() {
        lock.lock()
        entries.removeAll()
        persistLocked()
        lock.unlock()
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    private func persistLocked() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    private static func load(from url: URL) -> [String: PhotoGroupAIResult] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: PhotoGroupAIResult].self, from: data)) ?? [:]
    }
}

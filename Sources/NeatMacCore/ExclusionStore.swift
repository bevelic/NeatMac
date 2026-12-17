import Foundation

public final class ExclusionStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var entries: [ExclusionEntry] = []

    public static var defaultStorageURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("NeatMac", isDirectory: true)
            .appendingPathComponent("exclusions.json", isDirectory: false)
    }

    public init(fileURL: URL = ExclusionStore.defaultStorageURL) {
        self.fileURL = fileURL
        self.entries = Self.load(from: fileURL)
    }

    public func allEntries() -> [ExclusionEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    @discardableResult
    public func add(kind: ExclusionEntry.Kind, value: String, note: String = "") -> ExclusionEntry? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let normalizedValue: String
        if kind == .path {
            normalizedValue = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath).standardizedFileURL.path
        } else {
            normalizedValue = trimmed
        }

        lock.lock()
        defer { lock.unlock() }

        if entries.contains(where: { $0.kind == kind && $0.value.caseInsensitiveCompare(normalizedValue) == .orderedSame }) {
            return nil
        }

        let entry = ExclusionEntry(kind: kind, value: normalizedValue, note: note)
        entries.insert(entry, at: 0)
        saveLocked()
        return entry
    }

    public func remove(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.id == id }
        saveLocked()
    }

    public func isPathExcluded(_ url: URL) -> Bool {
        let targetPath = url.standardizedFileURL.path
        lock.lock()
        let snapshot = entries
        lock.unlock()

        for entry in snapshot where entry.kind == .path {
            if targetPath == entry.value || targetPath.hasPrefix(entry.value + "/") {
                return true
            }
        }
        return false
    }

    public func isBundleIdentifierExcluded(_ bundleID: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        let lower = bundleID.lowercased()
        lock.lock()
        let snapshot = entries
        lock.unlock()

        for entry in snapshot where entry.kind == .bundleIdentifier {
            if lower == entry.value.lowercased() || lower.hasPrefix(entry.value.lowercased() + ".") {
                return true
            }
        }
        return false
    }

    private func saveLocked() {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    private static func load(from url: URL) -> [ExclusionEntry] {
        guard let data = try? Data(contentsOf: url) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ExclusionEntry].self, from: data)) ?? []
    }
}

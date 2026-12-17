import Foundation

public struct TrashedAppLeftover: Identifiable, Sendable {
    public let id: String
    public let app: InstalledApp
    public let removableItems: [ScannedFileItem]
    public let manualItems: [ScannedFileItem]

    public init(app: InstalledApp, removableItems: [ScannedFileItem], manualItems: [ScannedFileItem]) {
        self.id = app.bundleIdentifier.isEmpty ? app.url.standardizedFileURL.path : app.bundleIdentifier
        self.app = app
        self.removableItems = removableItems
        self.manualItems = manualItems
    }

    public var totalRemovableSize: Int64 {
        removableItems.reduce(0) { $0 + $1.size }
    }

    public var totalManualSize: Int64 {
        manualItems.reduce(0) { $0 + $1.size }
    }

    public var totalSize: Int64 {
        totalRemovableSize + totalManualSize
    }
}

public struct TrashedAppAlert: Identifiable, Sendable {
    public let id = UUID()
    public let entries: [TrashedAppLeftover]
    public let detectedAt: Date

    public init(entries: [TrashedAppLeftover], detectedAt: Date = Date()) {
        self.entries = entries
        self.detectedAt = detectedAt
    }

    public var totalRemovableSize: Int64 {
        entries.reduce(0) { $0 + $1.totalRemovableSize }
    }

    public var totalRemovableCount: Int {
        entries.reduce(0) { $0 + $1.removableItems.count }
    }

    public var totalManualCount: Int {
        entries.reduce(0) { $0 + $1.manualItems.count }
    }
}

/// Watches `/Applications`, `~/Applications`, and `~/.Trash` for `.app` bundles moved to Trash,
/// then scans their associated leftover files and notifies the handler.
public final class TrashAppMonitor: @unchecked Sendable {
    private let watchedAppDirectories: [URL]
    private let trashDirectory: URL
    private let discoveryService: AppDiscoveryService
    private let associationScanner: AppAssociationScanner
    private let exclusions: ExclusionStore?
    private let debounceInterval: TimeInterval

    private let queue = DispatchQueue(label: "com.neatmac.trash-monitor", qos: .utility)
    private var sources: [DispatchSourceFileSystemObject] = []
    private var debounceWorkItem: DispatchWorkItem?

    /// Cached snapshot of installed apps (keyed by standardized `.app` path).
    private var knownAppsByPath: [String: InstalledApp] = [:]
    /// Cached snapshot of `.app` paths already inside `~/.Trash` before monitoring started.
    private var knownTrashAppPaths: Set<String> = []
    /// Apps recently uninstalled by NeatMac itself (suppressed from triggering duplicate popups).
    private var suppressedKeys: [String: Date] = [:]
    /// Apps already alerted recently so repeated FS events don't re-pop.
    private var recentlyAlertedKeys: [String: Date] = [:]

    private var isRunning = false
    private var onAlert: (@Sendable (TrashedAppAlert) -> Void)?

    public init(
        watchedAppDirectories: [URL]? = nil,
        trashDirectory: URL? = nil,
        safetyPolicy: SafetyPolicy = SafetyPolicy(),
        exclusions: ExclusionStore? = nil,
        debounceInterval: TimeInterval = 0.85
    ) {
        let appDirs = watchedAppDirectories ?? [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            safetyPolicy.homeDirectory.appendingPathComponent("Applications", isDirectory: true)
        ]
        self.watchedAppDirectories = appDirs
        self.trashDirectory = trashDirectory ?? safetyPolicy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
        self.discoveryService = AppDiscoveryService(searchDirectories: appDirs, safetyPolicy: safetyPolicy)
        self.associationScanner = AppAssociationScanner(homeDirectory: safetyPolicy.homeDirectory, safetyPolicy: safetyPolicy)
        self.exclusions = exclusions
        self.debounceInterval = debounceInterval
    }

    public func start(onAlert: @escaping @Sendable (TrashedAppAlert) -> Void) {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.onAlert = onAlert
            self.isRunning = true
            self.captureInitialSnapshotsLocked()
            self.installWatchersLocked()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.isRunning = false
            self.debounceWorkItem?.cancel()
            self.debounceWorkItem = nil
            for source in self.sources {
                source.cancel()
            }
            self.sources.removeAll()
        }
    }

    /// Suppresses alerts for apps that NeatMac itself is about to uninstall.
    public func suppress(appURLs: [URL], bundleIdentifiers: [String] = []) {
        queue.async { [weak self] in
            guard let self else { return }
            let expiry = Date().addingTimeInterval(20)
            for url in appURLs {
                self.suppressedKeys[url.standardizedFileURL.path.lowercased()] = expiry
                self.suppressedKeys[url.lastPathComponent.lowercased()] = expiry
            }
            for bid in bundleIdentifiers where !bid.isEmpty {
                self.suppressedKeys[bid.lowercased()] = expiry
            }
        }
    }

    /// Evaluates current directory state against the previous snapshot and returns any detected leftover alert.
    /// Exposed internally/publicly so unit tests can verify detection deterministically without waiting on FS timers.
    public func evaluateChangesNow() -> TrashedAppAlert? {
        queue.sync {
            processChangesLocked()
        }
    }

    /// Captures the current installed & trash app baseline (useful for deterministic testing).
    public func refreshBaseline() {
        queue.sync {
            captureInitialSnapshotsLocked()
        }
    }

    // MARK: - Private

    private func captureInitialSnapshotsLocked() {
        let installed = discoveryService.discoverInstalledApps(includeSize: false)
        knownAppsByPath = Dictionary(uniqueKeysWithValues: installed.map { ($0.url.standardizedFileURL.path, $0) })
        knownTrashAppPaths = listAppPaths(in: trashDirectory)
    }

    private func installWatchersLocked() {
        let allDirs = watchedAppDirectories + [trashDirectory]
        for dir in allDirs {
            guard FileManager.default.fileExists(atPath: dir.path) else { continue }
            let fd = open(dir.path, O_EVTONLY)
            guard fd >= 0 else { continue }

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete],
                queue: queue
            )
            source.setEventHandler { [weak self] in
                self?.scheduleEvaluationLocked()
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            sources.append(source)
        }
    }

    private func scheduleEvaluationLocked() {
        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            if let alert = self.processChangesLocked() {
                self.onAlert?(alert)
            }
        }
        debounceWorkItem = work
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    private func processChangesLocked() -> TrashedAppAlert? {
        pruneExpiredSuppressionsLocked()

        // 1. Diff installed app directories
        let currentInstalled = discoveryService.discoverInstalledApps(includeSize: false)
        let currentByPath = Dictionary(uniqueKeysWithValues: currentInstalled.map { ($0.url.standardizedFileURL.path, $0) })

        var candidateApps: [InstalledApp] = []
        var seenDedupeKeys = Set<String>()

        for (oldPath, oldApp) in knownAppsByPath {
            if currentByPath[oldPath] == nil && !FileManager.default.fileExists(atPath: oldPath) {
                let key = dedupeKey(for: oldApp)
                if !isSuppressedLocked(app: oldApp) && seenDedupeKeys.insert(key).inserted {
                    candidateApps.append(oldApp)
                }
            }
        }
        knownAppsByPath = currentByPath

        // 2. Diff ~/.Trash for any newly trashed .app (catches apps dragged from Downloads/Desktop/etc.)
        let currentTrashPaths = listAppPaths(in: trashDirectory)
        let newlyTrashedPaths = currentTrashPaths.subtracting(knownTrashAppPaths)
        knownTrashAppPaths = currentTrashPaths

        for trashPath in newlyTrashedPaths {
            let trashURL = URL(fileURLWithPath: trashPath, isDirectory: true)
            guard let app = discoveryService.inspectApp(at: trashURL, includeSize: false) else { continue }
            // Skip if an app with the same bundle ID is still installed in /Applications (e.g. replaced during an update)
            if !app.bundleIdentifier.isEmpty,
               currentInstalled.contains(where: { $0.bundleIdentifier.caseInsensitiveCompare(app.bundleIdentifier) == .orderedSame }) {
                continue
            }
            let key = dedupeKey(for: app)
            if !isSuppressedLocked(app: app) && seenDedupeKeys.insert(key).inserted {
                candidateApps.append(app)
            }
        }

        guard !candidateApps.isEmpty else { return nil }

        // 3. Scan associated leftover files for each trashed app (excluding the .app bundle itself)
        var leftovers: [TrashedAppLeftover] = []
        let now = Date()

        for app in candidateApps {
            if app.isSystemApp { continue }
            let report = associationScanner.scan(app: app, exclusions: exclusions)
            let removable = report.removableItems.filter { $0.category != .appBundle }
            let manual = report.manualItems.filter { $0.category != .appBundle }

            guard !removable.isEmpty || !manual.isEmpty else { continue }

            let key = dedupeKey(for: app)
            recentlyAlertedKeys[key] = now.addingTimeInterval(30)
            leftovers.append(
                TrashedAppLeftover(
                    app: app,
                    removableItems: removable,
                    manualItems: manual
                )
            )
        }

        guard !leftovers.isEmpty else { return nil }
        leftovers.sort { $0.totalSize > $1.totalSize }
        return TrashedAppAlert(entries: leftovers, detectedAt: now)
    }

    private func listAppPaths(in directory: URL) -> Set<String> {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return Set(
            children
                .filter { $0.pathExtension.lowercased() == "app" }
                .map { $0.standardizedFileURL.path }
        )
    }

    private func dedupeKey(for app: InstalledApp) -> String {
        if !app.bundleIdentifier.isEmpty {
            return app.bundleIdentifier.lowercased()
        }
        return app.url.lastPathComponent.lowercased()
    }

    private func isSuppressedLocked(app: InstalledApp) -> Bool {
        let now = Date()
        let keys = [
            app.url.standardizedFileURL.path.lowercased(),
            app.url.lastPathComponent.lowercased(),
            app.bundleIdentifier.lowercased()
        ].filter { !$0.isEmpty }

        for key in keys {
            if let expiry = suppressedKeys[key], expiry > now {
                return true
            }
            if let expiry = recentlyAlertedKeys[key], expiry > now {
                return true
            }
        }
        return false
    }

    private func pruneExpiredSuppressionsLocked() {
        let now = Date()
        suppressedKeys = suppressedKeys.filter { $0.value > now }
        recentlyAlertedKeys = recentlyAlertedKeys.filter { $0.value > now }
    }
}

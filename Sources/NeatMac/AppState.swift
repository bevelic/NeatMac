import AppKit
import Foundation
import NeatMacCore
import Observation

public enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "概览"
    case uninstaller = "应用卸载"
    case dragDrop = "拖拽卸载"
    case leftovers = "残留清理"
    case systemJunk = "系统垃圾"
    case developerCleaner = "开发清理"
    case largeFiles = "大文件清理"
    case spaceExplorer = "空间分析"
    case duplicates = "重复文件"
    case exclusions = "排除列表"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .uninstaller: return "square.stack.3d.up.slash"
        case .dragDrop: return "arrow.down.app"
        case .leftovers: return "doc.badge.ellipsis"
        case .systemJunk: return "sparkles"
        case .developerCleaner: return "hammer.fill"
        case .largeFiles: return "externaldrive.fill"
        case .spaceExplorer: return "chart.bar.doc.horizontal.fill"
        case .duplicates: return "doc.on.doc.fill"
        case .exclusions: return "shield.lefthalf.filled"
        }
    }

    public enum Group: String, CaseIterable, Identifiable {
        case maintenance = "概览"
        case apps = "应用程序"
        case cleanup = "空间清理"
        case tools = "实用工具"

        public var id: String { rawValue }

        public var sections: [SidebarSection] {
            switch self {
            case .maintenance: return [.overview]
            case .apps: return [.uninstaller, .dragDrop, .leftovers]
            case .cleanup: return [.systemJunk, .developerCleaner, .largeFiles]
            case .tools: return [.spaceExplorer, .duplicates, .exclusions]
            }
        }
    }
}

public enum LargeFileSortOrder: String, CaseIterable, Identifiable {
    case sizeDesc = "按大小（从大到小）"
    case oldestFirst = "按修改时间（最早优先）"
    case newestFirst = "按修改时间（最新优先）"
    case nameAsc = "按名称（A–Z）"

    public var id: String { rawValue }
}

public enum AppSortOrder: String, CaseIterable, Identifiable {
    case sizeDesc = "按大小（从大到小）"
    case sizeAsc = "按大小（从小到大）"
    case nameAsc = "按名称（A–Z）"
    case nameDesc = "按名称（Z–A）"

    public var id: String { rawValue }
}

public struct PendingDeletionRequest: Identifiable {
    public let id = UUID()
    public let title: String
    public let message: String
    public let targets: [DeletionTarget]
    public let effectiveMode: DeletionMode
    public let onComplete: @MainActor (DeletionSummary) -> Void
}

@MainActor
@Observable
public final class AppState {
    // Navigation & global policy
    public var selectedSection: SidebarSection = .uninstaller
    public var deletionMode: DeletionMode = .moveToTrash

    // Services
    public let safetyPolicy = SafetyPolicy()
    public let exclusionStore = ExclusionStore()
    public let discoveryService: AppDiscoveryService
    public let associationScanner: AppAssociationScanner
    public let leftoverScanner: LeftoverScanner
    public let junkScanner: SystemJunkScanner
    public let developerScanner: DeveloperCleanerScanner
    public let largeFileScanner: LargeFileScanner
    public let duplicateScanner: DuplicateFileScanner
    public let spaceExplorerScanner: SpaceExplorerScanner
    public let metricsService = SystemMetricsService()
    public let deletionEngine: DeletionEngine
    public let runningAppController = RunningAppController()
    public let trashMonitor: TrashAppMonitor
    public let updateChecker = UpdateChecker()
    public let updateInstaller = AppUpdateInstaller()
    private var trashPanelController: TrashMonitorPanelController?

    // Auto-update state
    public let currentAppVersion: String = {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }()
    public var availableUpdate: AppUpdateInfo?
    public var isCheckingUpdates = false
    public var showUpdateSheet = false
    public var updateInstallPhase: UpdateInstallPhase = .idle

    private static let lastUpdateCheckKey = "NeatMac.lastUpdateCheckTimestamp"
    private static let skippedUpdateVersionKey = "NeatMac.skippedUpdateVersion"

    // Trash monitor state
    public var isTrashMonitorEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isTrashMonitorEnabled, forKey: Self.trashMonitorKey)
            if isTrashMonitorEnabled {
                startTrashMonitor()
            } else {
                trashMonitor.stop()
                trashPanelController?.dismiss()
            }
        }
    }

    private static let trashMonitorKey = "NeatMac.isTrashMonitorEnabled"

    // App Uninstaller state
    public var installedApps: [InstalledApp] = []
    public var isLoadingApps = false
    public var appSearchQuery = ""
    public var appSortOrder: AppSortOrder = .sizeDesc
    public var selectedAppID: String?
    public var selectedAppReport: AppScanReport?
    public var isScanningApp = false
    public var selectedAppFileIDs: Set<String> = []
    public var isQuittingApp = false

    // Drag & Drop Uninstaller state
    public var droppedAppReport: AppScanReport?
    public var isScanningDroppedApp = false
    public var droppedAppFileIDs: Set<String> = []
    public var dropErrorMessage: String?

    // Leftover Cleaner state
    public var leftoverGroups: [LeftoverGroup] = []
    public var isScanningLeftovers = false
    public var hasScannedLeftovers = false
    public var selectedLeftoverIDs: Set<String> = []

    // System Junk state
    public var junkGroups: [JunkCategoryGroup] = []
    public var isScanningJunk = false
    public var hasScannedJunk = false
    public var selectedJunkIDs: Set<String> = []

    // Large Files state
    public var largeFiles: [LargeFileItem] = []
    public var isScanningLargeFiles = false
    public var hasScannedLargeFiles = false
    public var largeFileScanProgress: LargeFileScanProgress?
    public var largeFileThreshold: LargeFileThreshold = .mb100
    public var largeFileRootURL: URL = FileManager.default.homeDirectoryForCurrentUser
    public var largeFileSearchQuery = ""
    public var largeFileCategoryFilter: LargeFileCategory? = nil
    public var largeFileSortOrder: LargeFileSortOrder = .sizeDesc
    public var selectedLargeFileIDs: Set<String> = []
    private var largeFileScanCancelBox: ScanCancelFlag?

    // Developer Cleaner state
    public var devJunkGroups: [DevJunkCategoryGroup] = []
    public var isScanningDevJunk = false
    public var hasScannedDevJunk = false
    public var selectedDevJunkIDs: Set<String> = []

    // Duplicate Files state
    public var duplicateGroups: [DuplicateFileGroup] = []
    public var isScanningDuplicates = false
    public var hasScannedDuplicates = false
    public var duplicateScanProgress: DuplicateScanProgress?
    public var duplicateRootURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    public var duplicateMinSize: DuplicateMinSize = .mb1
    public var selectedDuplicateIDs: Set<String> = []
    private var duplicateScanCancelBox: ScanCancelFlag?

    // Space Explorer state
    public var spaceExplorerCurrentURL: URL = FileManager.default.homeDirectoryForCurrentUser
    public var spaceExplorerEntries: [SpaceExplorerEntry] = []
    public var isScanningSpace = false
    public var hasScannedSpace = false

    // Overview Metrics state
    public var systemMetrics: SystemMetricsSnapshot?

    // Exclusions state
    public var exclusionEntries: [ExclusionEntry] = []

    // Deletion & feedback state
    public var isDeleting = false
    public var deletionProgress: DeletionProgress?
    public var pendingConfirmation: PendingDeletionRequest?
    public var lastSummary: DeletionSummary?
    public var statusMessage: String?

    public init() {
        let policy = SafetyPolicy()
        self.discoveryService = AppDiscoveryService(safetyPolicy: policy)
        self.associationScanner = AppAssociationScanner(safetyPolicy: policy)
        self.leftoverScanner = LeftoverScanner(safetyPolicy: policy)
        self.junkScanner = SystemJunkScanner(safetyPolicy: policy)
        self.developerScanner = DeveloperCleanerScanner(safetyPolicy: policy)
        self.largeFileScanner = LargeFileScanner(safetyPolicy: policy)
        self.duplicateScanner = DuplicateFileScanner(safetyPolicy: policy)
        self.spaceExplorerScanner = SpaceExplorerScanner(safetyPolicy: policy)
        self.deletionEngine = DeletionEngine(safetyPolicy: policy)
        self.trashMonitor = TrashAppMonitor(safetyPolicy: policy, exclusions: exclusionStore)
        self.exclusionEntries = exclusionStore.allEntries()

        if UserDefaults.standard.object(forKey: Self.trashMonitorKey) == nil {
            self.isTrashMonitorEnabled = true
        } else {
            self.isTrashMonitorEnabled = UserDefaults.standard.bool(forKey: Self.trashMonitorKey)
        }

        self.trashPanelController = TrashMonitorPanelController { [weak self] alert in
            guard let self else {
                return DeletionSummary(succeededURLs: [], freedBytes: 0, failures: [], mode: .moveToTrash)
            }
            return await self.cleanTrashedAppAlert(alert)
        }

        if isTrashMonitorEnabled {
            startTrashMonitor()
        }
    }

    public func startTrashMonitor() {
        trashMonitor.start { [weak self] alert in
            Task { @MainActor [weak self] in
                guard let self, self.isTrashMonitorEnabled else { return }
                self.trashPanelController?.present(alert: alert)
            }
        }
    }

    public func cleanTrashedAppAlert(_ alert: TrashedAppAlert) async -> DeletionSummary {
        let urls = alert.entries.flatMap { $0.removableItems.map(\.url) }
        let engine = deletionEngine
        let exclusions = exclusionStore
        let running = runningAppController.runningBundleIdentifiers()

        let summary = await Task.detached(priority: .userInitiated) {
            engine.delete(
                urls: urls,
                mode: .moveToTrash,
                exclusions: exclusions,
                runningBundleIDs: running,
                allowAdminFallback: true
            )
        }.value

        lastSummary = summary
        applyInstantRemoval(succeededURLs: summary.succeededURLs)
        return summary
    }

    /// Immediately removes deleted items from in-memory UI lists so the UI updates in 0 ms
    /// without waiting for a full disk re-scan of all installed apps or files.
    private func applyInstantRemoval(succeededURLs: [URL]) {
        guard !succeededURLs.isEmpty else { return }
        let removedPaths = Set(succeededURLs.map { $0.standardizedFileURL.path })

        // 1. Installed apps & selected app detail
        installedApps.removeAll { removedPaths.contains($0.url.standardizedFileURL.path) }
        selectedAppFileIDs.subtract(removedPaths)
        if let report = selectedAppReport {
            if removedPaths.contains(report.app.url.standardizedFileURL.path) {
                selectedAppID = nil
                selectedAppReport = nil
                selectedAppFileIDs = []
            } else {
                let remaining = report.items.filter { !removedPaths.contains($0.url.standardizedFileURL.path) }
                selectedAppReport = AppScanReport(app: report.app, items: remaining)
            }
        }

        // 2. Drag & Drop report
        droppedAppFileIDs.subtract(removedPaths)
        if let report = droppedAppReport {
            if removedPaths.contains(report.app.url.standardizedFileURL.path) {
                droppedAppReport = nil
                droppedAppFileIDs = []
            } else {
                let remaining = report.items.filter { !removedPaths.contains($0.url.standardizedFileURL.path) }
                droppedAppReport = AppScanReport(app: report.app, items: remaining)
            }
        }

        // 3. Leftover groups
        selectedLeftoverIDs.subtract(removedPaths)
        if !leftoverGroups.isEmpty {
            leftoverGroups = leftoverGroups.compactMap { group in
                let remaining = group.items.filter { !removedPaths.contains($0.url.standardizedFileURL.path) }
                return remaining.isEmpty ? nil : LeftoverGroup(sourceIdentifier: group.sourceIdentifier, items: remaining)
            }
        }

        // 4. System junk groups
        selectedJunkIDs.subtract(removedPaths)
        if !junkGroups.isEmpty {
            junkGroups = junkGroups.map { group in
                let remaining = group.items.filter { !removedPaths.contains($0.url.standardizedFileURL.path) }
                return JunkCategoryGroup(category: group.category, items: remaining, permissionDenied: group.permissionDenied)
            }
        }

        // 5. Large files
        selectedLargeFileIDs.subtract(removedPaths)
        if !largeFiles.isEmpty {
            largeFiles.removeAll { removedPaths.contains($0.url.standardizedFileURL.path) }
        }

        // 6. Developer junk
        selectedDevJunkIDs.subtract(removedPaths)
        if !devJunkGroups.isEmpty {
            devJunkGroups = devJunkGroups.map { group in
                let remaining = group.items.filter { !removedPaths.contains($0.url.standardizedFileURL.path) }
                return DevJunkCategoryGroup(category: group.category, items: remaining)
            }
        }

        // 7. Duplicates
        selectedDuplicateIDs.subtract(removedPaths)
        if !duplicateGroups.isEmpty {
            duplicateGroups = duplicateGroups.compactMap { group in
                let remaining = group.items.filter { !removedPaths.contains($0.url.standardizedFileURL.path) }
                return remaining.count >= 2 ? DuplicateFileGroup(hash: group.id, fileSize: group.fileSize, items: remaining) : nil
            }
        }

        // 8. Space explorer
        if !spaceExplorerEntries.isEmpty {
            spaceExplorerEntries.removeAll { removedPaths.contains($0.url.standardizedFileURL.path) }
        }
    }

    // MARK: - Computed

    public var filteredInstalledApps: [InstalledApp] {
        let query = appSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = installedApps.filter { app in
            if query.isEmpty { return true }
            return app.name.lowercased().contains(query)
                || app.bundleIdentifier.lowercased().contains(query)
        }
        return filtered.sorted { lhs, rhs in
            switch appSortOrder {
            case .sizeDesc:
                if lhs.bundleSize != rhs.bundleSize { return lhs.bundleSize > rhs.bundleSize }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .sizeAsc:
                if lhs.bundleSize != rhs.bundleSize { return lhs.bundleSize < rhs.bundleSize }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .nameAsc:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .nameDesc:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedDescending
            }
        }
    }

    public var selectedApp: InstalledApp? {
        guard let selectedAppID else { return nil }
        return installedApps.first { $0.id == selectedAppID }
    }

    public var totalLeftoverSize: Int64 {
        leftoverGroups.reduce(0) { $0 + $1.totalSize }
    }

    public var selectedLeftoverSize: Int64 {
        leftoverGroups
            .flatMap(\.items)
            .filter { selectedLeftoverIDs.contains($0.id) }
            .reduce(0) { $0 + $1.size }
    }

    public var totalJunkSize: Int64 {
        junkGroups.reduce(0) { $0 + $1.totalSize }
    }

    public var selectedJunkSize: Int64 {
        junkGroups
            .flatMap(\.items)
            .filter { selectedJunkIDs.contains($0.id) }
            .reduce(0) { $0 + $1.size }
    }

    public var totalLargeFileSize: Int64 {
        largeFiles.reduce(0) { $0 + $1.size }
    }

    public var selectedLargeFileSize: Int64 {
        largeFiles
            .filter { selectedLargeFileIDs.contains($0.id) }
            .reduce(0) { $0 + $1.size }
    }

    public var totalDevJunkSize: Int64 {
        devJunkGroups.reduce(0) { $0 + $1.totalSize }
    }

    public var selectedDevJunkSize: Int64 {
        devJunkGroups
            .flatMap(\.items)
            .filter { selectedDevJunkIDs.contains($0.id) }
            .reduce(0) { $0 + $1.size }
    }

    public var totalDuplicateReclaimableSize: Int64 {
        duplicateGroups.reduce(0) { $0 + $1.reclaimableBytes }
    }

    public var selectedDuplicateSize: Int64 {
        duplicateGroups
            .flatMap(\.items)
            .filter { selectedDuplicateIDs.contains($0.id) }
            .reduce(0) { $0 + $1.size }
    }

    public var filteredLargeFiles: [LargeFileItem] {
        let query = largeFileSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = largeFiles.filter { item in
            if let cat = largeFileCategoryFilter, item.category != cat {
                return false
            }
            if query.isEmpty { return true }
            return item.name.lowercased().contains(query) || item.url.path.lowercased().contains(query)
        }
        return filtered.sorted { lhs, rhs in
            switch largeFileSortOrder {
            case .sizeDesc:
                if lhs.size != rhs.size { return lhs.size > rhs.size }
                return lhs.modifiedDate < rhs.modifiedDate
            case .oldestFirst:
                if lhs.modifiedDate != rhs.modifiedDate { return lhs.modifiedDate < rhs.modifiedDate }
                return lhs.size > rhs.size
            case .newestFirst:
                if lhs.modifiedDate != rhs.modifiedDate { return lhs.modifiedDate > rhs.modifiedDate }
                return lhs.size > rhs.size
            case .nameAsc:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    // MARK: - App Uninstaller Actions

    public func loadInstalledApps() async {
        guard !isLoadingApps else { return }
        isLoadingApps = true
        let running = runningAppController.runningBundleIdentifiers()
        let service = discoveryService

        let apps = await Task.detached(priority: .userInitiated) {
            service.discoverInstalledApps(runningBundleIDs: running, includeSize: true)
        }.value

        installedApps = apps
        isLoadingApps = false

        if let currentID = selectedAppID,
           let refreshed = apps.first(where: { $0.id == currentID }) {
            await scanSelectedApp(refreshed)
        } else {
            selectedAppID = nil
            selectedAppReport = nil
            selectedAppFileIDs = []
        }
    }

    public func selectApp(_ app: InstalledApp) async {
        selectedAppID = app.id
        await scanSelectedApp(app)
    }

    public func scanSelectedApp(_ app: InstalledApp) async {
        isScanningApp = true
        let scanner = associationScanner
        let exclusions = exclusionStore
        let isRunning = runningAppController.isAppRunning(bundleIdentifier: app.bundleIdentifier, bundleURL: app.url)
        let updatedApp = InstalledApp(
            id: app.id,
            name: app.name,
            bundleIdentifier: app.bundleIdentifier,
            version: app.version,
            url: app.url,
            bundleSize: app.bundleSize,
            isSystemApp: app.isSystemApp,
            isRunning: isRunning,
            executableName: app.executableName
        )

        let report = await Task.detached(priority: .userInitiated) {
            scanner.scan(app: updatedApp, exclusions: exclusions)
        }.value

        if selectedAppID == app.id {
            selectedAppReport = report
            selectedAppFileIDs = Set(report.items.filter(\.isSelectedByDefault).map(\.id))
            if let idx = installedApps.firstIndex(where: { $0.id == app.id }) {
                installedApps[idx] = updatedApp
            }
        }
        isScanningApp = false
    }

    public func quitApp(_ app: InstalledApp, force: Bool = false, isDroppedTarget: Bool = false) async -> Bool {
        isQuittingApp = true
        let stopped = await runningAppController.quitApp(
            bundleIdentifier: app.bundleIdentifier,
            bundleURL: app.url,
            force: force
        )
        isQuittingApp = false

        if isDroppedTarget {
            if let dropped = droppedAppReport?.app {
                await inspectDroppedApp(at: dropped.url)
            }
        } else {
            await scanSelectedApp(app)
        }

        statusMessage = stopped
            ? "已退出「\(app.name)」"
            : "「\(app.name)」未能及时退出，请先保存文档或尝试强制退出"
        return stopped
    }

    public func requestUninstallSelectedApp() {
        guard let report = selectedAppReport else { return }
        let selectedItems = report.items.filter { selectedAppFileIDs.contains($0.id) }
        let targets = selectedItems.map { DeletionTarget(url: $0.url, knownSize: $0.size) }
        guard !targets.isEmpty else { return }

        trashMonitor.suppress(appURLs: [report.app.url], bundleIdentifiers: [report.app.bundleIdentifier])

        requestDeletion(
            targets: targets,
            mode: deletionMode,
            title: "确认卸载「\(report.app.name)」",
            totalBytes: selectedItems.reduce(0) { $0 + $1.size },
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    // MARK: - Drag & Drop Uninstaller

    public func handleDroppedURLs(_ urls: [URL]) async {
        dropErrorMessage = nil
        guard let appURL = urls.first(where: { $0.pathExtension.lowercased() == "app" }) else {
            dropErrorMessage = "请拖入有效的 .app 应用程序包。"
            return
        }
        selectedSection = .dragDrop
        await inspectDroppedApp(at: appURL)
    }

    public func inspectDroppedApp(at url: URL) async {
        isScanningDroppedApp = true
        dropErrorMessage = nil

        let running = runningAppController.runningBundleIdentifiers()
        let discovery = discoveryService
        let scanner = associationScanner
        let exclusions = exclusionStore

        let result: AppScanReport? = await Task.detached(priority: .userInitiated) {
            guard let app = discovery.inspectApp(at: url, runningBundleIDs: running, includeSize: true) else {
                return nil
            }
            return scanner.scan(app: app, exclusions: exclusions)
        }.value

        if let report = result {
            droppedAppReport = report
            droppedAppFileIDs = Set(report.items.filter(\.isSelectedByDefault).map(\.id))
        } else {
            droppedAppReport = nil
            droppedAppFileIDs = []
            dropErrorMessage = "无法解析该应用程序：\(url.lastPathComponent)"
        }
        isScanningDroppedApp = false
    }

    public func requestUninstallDroppedApp() {
        guard let report = droppedAppReport else { return }
        let selectedItems = report.items.filter { droppedAppFileIDs.contains($0.id) }
        let targets = selectedItems.map { DeletionTarget(url: $0.url, knownSize: $0.size) }
        guard !targets.isEmpty else { return }

        trashMonitor.suppress(appURLs: [report.app.url], bundleIdentifiers: [report.app.bundleIdentifier])

        requestDeletion(
            targets: targets,
            mode: deletionMode,
            title: "确认卸载「\(report.app.name)」",
            totalBytes: selectedItems.reduce(0) { $0 + $1.size },
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    // MARK: - Leftover Cleaner

    public func scanLeftovers() async {
        guard !isScanningLeftovers else { return }
        isScanningLeftovers = true
        let running = runningAppController.runningBundleIdentifiers()
        let discovery = discoveryService
        let scanner = leftoverScanner
        let exclusions = exclusionStore

        let groups = await Task.detached(priority: .userInitiated) {
            let inventory = discovery.discoverAllKnownAppInventory(runningBundleIDs: running)
            return scanner.scan(
                installedApps: inventory,
                runningBundleIDs: running,
                exclusions: exclusions
            )
        }.value

        leftoverGroups = groups
        selectedLeftoverIDs = Set(groups.flatMap(\.items).map(\.id))
        hasScannedLeftovers = true
        isScanningLeftovers = false
    }

    public func requestCleanLeftovers() {
        let items = leftoverGroups.flatMap(\.items).filter { selectedLeftoverIDs.contains($0.id) }
        guard !items.isEmpty else { return }

        requestDeletion(
            targets: items.map { DeletionTarget(url: $0.url, knownSize: $0.size) },
            mode: deletionMode,
            title: "确认清理残留文件",
            totalBytes: items.reduce(0) { $0 + $1.size },
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    // MARK: - System Junk Cleaner

    public func scanSystemJunk() async {
        guard !isScanningJunk else { return }
        isScanningJunk = true
        let running = runningAppController.runningBundleIdentifiers()
        let scanner = junkScanner
        let exclusions = exclusionStore

        let groups = await Task.detached(priority: .userInitiated) {
            scanner.scanAll(runningBundleIDs: running, exclusions: exclusions)
        }.value

        junkGroups = groups
        // Pre-select safe cache/log/developer items; leave Trash unchecked by default for safety
        selectedJunkIDs = Set(
            groups
                .filter { $0.category != .trash }
                .flatMap(\.items)
                .map(\.id)
        )
        hasScannedJunk = true
        isScanningJunk = false
    }

    public func requestCleanSystemJunk() {
        let items = junkGroups.flatMap(\.items).filter { selectedJunkIDs.contains($0.id) }
        guard !items.isEmpty else { return }

        let containsTrash = items.contains { $0.requiresPermanentDelete }

        requestDeletion(
            targets: items.map { DeletionTarget(url: $0.url, knownSize: $0.size) },
            mode: deletionMode,
            title: containsTrash && deletionMode == .moveToTrash ? "确认清理系统垃圾（含废纸篓）" : "确认清理系统垃圾",
            totalBytes: items.reduce(0) { $0 + $1.size },
            requiresConfirmationEvenForTrash: containsTrash,
            customPermanentWarning: containsTrash && deletionMode == .moveToTrash
                ? "选中项包含废纸篓中的文件，清理废纸篓将永久移除这些文件且无法恢复；其余项目将移到废纸篓。"
                : nil
        ) { _ in }
    }

    // MARK: - Large Files Cleaner

    public func scanLargeFiles() async {
        guard !isScanningLargeFiles else { return }
        isScanningLargeFiles = true
        let cancelFlag = ScanCancelFlag()
        largeFileScanCancelBox = cancelFlag

        largeFileScanProgress = LargeFileScanProgress(
            scannedCount: 0,
            matchedCount: 0,
            matchedBytes: 0,
            currentFolder: "正在通过 Spotlight 极速索引检索…"
        )

        let scanner = largeFileScanner
        let root = largeFileRootURL
        let minBytes = largeFileThreshold.rawValue
        let exclusions = exclusionStore

        let progressHandler: @Sendable (LargeFileScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                self?.largeFileScanProgress = progress
            }
        }

        let items = await Task.detached(priority: .userInitiated) {
            scanner.scan(
                rootDirectory: root,
                minimumBytes: minBytes,
                exclusions: exclusions,
                useSpotlightIndex: true,
                isCancelled: { cancelFlag.isCancelled },
                onProgress: progressHandler
            )
        }.value

        largeFiles = items
        selectedLargeFileIDs = [] // Never pre-select user's personal large files
        hasScannedLargeFiles = true
        largeFileScanProgress = nil
        largeFileScanCancelBox = nil
        isScanningLargeFiles = false
    }

    public func cancelLargeFileScan() {
        largeFileScanCancelBox?.cancel()
    }

    public func requestCleanLargeFiles() {
        let items = largeFiles.filter { selectedLargeFileIDs.contains($0.id) }
        guard !items.isEmpty else { return }

        requestDeletion(
            targets: items.map { DeletionTarget(url: $0.url, knownSize: $0.size) },
            mode: deletionMode,
            title: "确认清理大文件",
            totalBytes: items.reduce(0) { $0 + $1.size },
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    // MARK: - Developer Cleaner

    public func scanDeveloperJunk() async {
        guard !isScanningDevJunk else { return }
        isScanningDevJunk = true
        let scanner = developerScanner
        let exclusions = exclusionStore

        let groups = await Task.detached(priority: .userInitiated) {
            scanner.scanAll(exclusions: exclusions)
        }.value

        devJunkGroups = groups
        // Pre-select safe caches; leave project rustTargets & nodeModules unchecked by default
        selectedDevJunkIDs = Set(
            groups
                .filter { $0.category != .rustTargets && $0.category != .nodeModules }
                .flatMap(\.items)
                .map(\.id)
        )
        hasScannedDevJunk = true
        isScanningDevJunk = false
    }

    public func requestCleanDeveloperJunk() {
        let items = devJunkGroups.flatMap(\.items).filter { selectedDevJunkIDs.contains($0.id) }
        guard !items.isEmpty else { return }

        requestDeletion(
            targets: items.map { DeletionTarget(url: $0.url, knownSize: $0.size) },
            mode: deletionMode,
            title: "确认清理开发垃圾",
            totalBytes: items.reduce(0) { $0 + $1.size },
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    // MARK: - Duplicate Files

    public func scanDuplicates() async {
        guard !isScanningDuplicates else { return }
        isScanningDuplicates = true
        let cancelFlag = ScanCancelFlag()
        duplicateScanCancelBox = cancelFlag
        duplicateScanProgress = DuplicateScanProgress(stageTitle: "正在扫描目录…", scannedCount: 0, groupCount: 0)

        let scanner = duplicateScanner
        let root = duplicateRootURL
        let minBytes = duplicateMinSize.rawValue
        let exclusions = exclusionStore
        let progressHandler: @Sendable (DuplicateScanProgress) -> Void = { [weak self] p in
            Task { @MainActor in
                self?.duplicateScanProgress = p
            }
        }

        let groups = await Task.detached(priority: .userInitiated) {
            scanner.scan(
                directory: root,
                minimumBytes: minBytes,
                exclusions: exclusions,
                isCancelled: { cancelFlag.isCancelled },
                onProgress: progressHandler
            )
        }.value

        duplicateGroups = groups
        selectedDuplicateIDs = []
        hasScannedDuplicates = true
        duplicateScanProgress = nil
        duplicateScanCancelBox = nil
        isScanningDuplicates = false
    }

    public func cancelDuplicateScan() {
        duplicateScanCancelBox?.cancel()
    }

    public func smartSelectDuplicates(keepOldest: Bool) {
        var ids = Set<String>()
        for group in duplicateGroups where group.items.count > 1 {
            let ordered = group.items.sorted {
                keepOldest ? $0.modifiedDate < $1.modifiedDate : $0.modifiedDate > $1.modifiedDate
            }
            for duplicate in ordered.dropFirst() {
                ids.insert(duplicate.id)
            }
        }
        selectedDuplicateIDs = ids
    }

    public func requestCleanDuplicates() {
        let items = duplicateGroups.flatMap(\.items).filter { selectedDuplicateIDs.contains($0.id) }
        guard !items.isEmpty else { return }

        requestDeletion(
            targets: items.map { DeletionTarget(url: $0.url, knownSize: $0.size) },
            mode: deletionMode,
            title: "确认清理重复文件",
            totalBytes: items.reduce(0) { $0 + $1.size },
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    // MARK: - Space Explorer & System Metrics

    public func scanSpaceExplorer(directory: URL? = nil) async {
        let target = (directory ?? spaceExplorerCurrentURL).standardizedFileURL
        spaceExplorerCurrentURL = target
        isScanningSpace = true
        let scanner = spaceExplorerScanner

        let entries = await Task.detached(priority: .userInitiated) {
            scanner.scan(directory: target, includeHidden: false)
        }.value

        if spaceExplorerCurrentURL == target {
            spaceExplorerEntries = entries
            hasScannedSpace = true
        }
        isScanningSpace = false
    }

    public func requestDeleteSpaceEntry(_ entry: SpaceExplorerEntry) {
        requestDeletion(
            targets: [DeletionTarget(url: entry.url, knownSize: entry.size)],
            mode: deletionMode,
            title: "确认删除「\(entry.name)」",
            totalBytes: entry.size,
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    public func refreshSystemMetrics() {
        systemMetrics = metricsService.captureSnapshot()
    }

    // MARK: - Auto Update Checker

    public func checkForUpdates(manual: Bool) async {
        guard !isCheckingUpdates else { return }

        if !manual {
            let lastTimestamp = UserDefaults.standard.double(forKey: Self.lastUpdateCheckKey)
            let twelveHours: TimeInterval = 12 * 3600
            if lastTimestamp > 0 && Date().timeIntervalSince1970 - lastTimestamp < twelveHours {
                return
            }
        }

        isCheckingUpdates = true
        let checker = updateChecker
        let version = currentAppVersion

        let outcome = await checker.checkForUpdates(currentVersion: version)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastUpdateCheckKey)
        isCheckingUpdates = false

        switch outcome {
        case .updateAvailable(let info):
            let skipped = UserDefaults.standard.string(forKey: Self.skippedUpdateVersionKey)
            if !manual && skipped == info.version {
                return
            }
            availableUpdate = info
            if manual {
                showUpdateSheet = true
            }
        case .upToDate(let current, _):
            availableUpdate = nil
            if manual {
                statusMessage = "当前已是最新版本（v\(current)）"
            }
        case .failed(let message):
            if manual {
                statusMessage = message
            }
        }
    }

    public func skipAvailableUpdate() {
        updateInstaller.cancelDownload()
        if let version = availableUpdate?.version {
            UserDefaults.standard.set(version, forKey: Self.skippedUpdateVersionKey)
        }
        availableUpdate = nil
        updateInstallPhase = .idle
        showUpdateSheet = false
    }

    public func startUpdateDownload() {
        guard let info = availableUpdate else { return }
        updateInstallPhase = .downloading(receivedBytes: 0, totalBytes: 0, fraction: 0)

        let installer = updateInstaller
        let phaseHandler: @Sendable (UpdateInstallPhase) -> Void = { [weak self] phase in
            Task { @MainActor in
                self?.updateInstallPhase = phase
            }
        }

        Task {
            do {
                _ = try await installer.downloadAndPrepare(info: info, onPhase: phaseHandler)
            } catch is CancellationError {
                updateInstallPhase = .idle
            } catch let urlError as URLError where urlError.code == .cancelled {
                updateInstallPhase = .idle
            } catch {
                updateInstallPhase = .failed(error.localizedDescription)
            }
        }
    }

    public func cancelUpdateDownload() {
        updateInstaller.cancelDownload()
        updateInstallPhase = .idle
    }

    public func installAndRelaunchUpdate() {
        guard case .readyToInstall(let newAppURL, let stagingDir) = updateInstallPhase else { return }
        updateInstallPhase = .installing

        let bundleURL = Bundle.main.bundleURL
        let targetAppURL: URL = bundleURL.pathExtension.lowercased() == "app"
            ? bundleURL
            : URL(fileURLWithPath: "/Applications/NeatMac.app", isDirectory: true)

        do {
            try updateInstaller.launchInstallAndRelaunch(
                newAppURL: newAppURL,
                stagingDirectory: stagingDir,
                targetAppURL: targetAppURL
            )
            NSApp.terminate(nil)
        } catch {
            updateInstallPhase = .failed("安装失败：\(error.localizedDescription)")
        }
    }

    public func openUpdateDownload(_ info: AppUpdateInfo) {
        NSWorkspace.shared.open(info.preferredDownloadURL)
    }

    public func openReleasePage(_ info: AppUpdateInfo) {
        NSWorkspace.shared.open(info.releasePageURL)
    }

    // MARK: - Exclusions

    public func addExclusion(kind: ExclusionEntry.Kind, value: String, note: String = "") {
        if exclusionStore.add(kind: kind, value: value, note: note) != nil {
            exclusionEntries = exclusionStore.allEntries()
            statusMessage = "已加入排除列表：\(value)"
            // Remove newly excluded path from current selections immediately
            if kind == .path {
                let normalized = URL(fileURLWithPath: (value as NSString).expandingTildeInPath).standardizedFileURL.path
                selectedAppFileIDs.remove(normalized)
                droppedAppFileIDs.remove(normalized)
                selectedLeftoverIDs.remove(normalized)
                selectedJunkIDs.remove(normalized)
                selectedLargeFileIDs.remove(normalized)
            }
        }
    }

    public func removeExclusion(id: UUID) {
        exclusionStore.remove(id: id)
        exclusionEntries = exclusionStore.allEntries()
    }

    // MARK: - Deletion Execution & Secondary Confirmation

    private func requestDeletion(
        targets: [DeletionTarget],
        mode: DeletionMode,
        title: String,
        totalBytes: Int64,
        requiresConfirmationEvenForTrash: Bool,
        customPermanentWarning: String? = nil,
        onComplete: @escaping @MainActor (DeletionSummary) -> Void
    ) {
        let sizeText = ByteFormat.string(from: totalBytes)

        if mode == .permanentDelete || requiresConfirmationEvenForTrash {
            let warning = customPermanentWarning ?? "即将永久删除 \(targets.count) 个项目（共 \(sizeText)）。此操作不可撤销，文件不会进入废纸篓，请再次确认。"
            pendingConfirmation = PendingDeletionRequest(
                title: title,
                message: warning,
                targets: targets,
                effectiveMode: mode,
                onComplete: onComplete
            )
        } else {
            Task {
                await executeDeletion(targets: targets, mode: mode, onComplete: onComplete)
            }
        }
    }

    public func confirmPendingDeletion() {
        guard let request = pendingConfirmation else { return }
        pendingConfirmation = nil
        Task {
            await executeDeletion(targets: request.targets, mode: request.effectiveMode, onComplete: request.onComplete)
        }
    }

    private func executeDeletion(
        targets: [DeletionTarget],
        mode: DeletionMode,
        onComplete: @escaping @MainActor (DeletionSummary) -> Void
    ) async {
        isDeleting = true
        let totalBytes = targets.reduce(Int64(0)) { $0 + max(0, $1.knownSize ?? 0) }
        deletionProgress = DeletionProgress(
            phase: .deleting,
            completedCount: 0,
            totalCount: targets.count,
            freedBytes: 0,
            totalBytes: totalBytes,
            currentItemName: targets.first?.url.lastPathComponent ?? "准备清理…",
            mode: mode
        )

        let engine = deletionEngine
        let exclusions = exclusionStore
        let running = runningAppController.runningBundleIdentifiers()

        let progressHandler: @Sendable (DeletionProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                self?.deletionProgress = progress
            }
        }

        let summary = await Task.detached(priority: .userInitiated) {
            engine.delete(
                targets: targets,
                mode: mode,
                exclusions: exclusions,
                runningBundleIDs: running,
                allowAdminFallback: true,
                onProgress: progressHandler
            )
        }.value

        applyInstantRemoval(succeededURLs: summary.succeededURLs)
        lastSummary = summary
        deletionProgress = nil
        isDeleting = false
        onComplete(summary)
    }

    public func retryPermissionBlockedWithAdmin() {
        guard let summary = lastSummary, !summary.permissionBlockedURLs.isEmpty else { return }
        let targets = summary.permissionBlockedURLs.map { DeletionTarget(url: $0, knownSize: nil) }
        Task { [weak self] in
            guard let self else { return }
            await self.executeDeletion(targets: targets, mode: .permanentDelete) { _ in }
        }
    }
}

private final class ScanCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

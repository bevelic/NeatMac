import AppKit
import Foundation
import NeatMacCore
import Observation

public enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "概览"
    case uninstaller = "应用卸载"
    case packageUpdates = "应用更新"
    case leftovers = "残留清理"
    case systemJunk = "系统垃圾"
    case developerCleaner = "开发清理"
    case largeFiles = "大文件清理"
    case photoCleaner = "照片清理"
    case spaceExplorer = "空间分析"
    case duplicates = "重复文件"
    case purePaste = "纯净粘贴"
    case keepAwake = "保持唤醒"
    case startupItems = "启动项管理"
    case settings = "设置"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .overview: return L10n.t("概览", "Overview")
        case .uninstaller: return L10n.t("应用卸载", "Uninstaller")
        case .packageUpdates: return L10n.t("应用更新", "App Updates")
        case .leftovers: return L10n.t("残留清理", "Leftovers")
        case .systemJunk: return L10n.t("系统垃圾", "System Junk")
        case .developerCleaner: return L10n.t("开发清理", "Dev Cleaner")
        case .largeFiles: return L10n.t("大文件清理", "Large Files")
        case .photoCleaner: return L10n.t("照片清理", "Photo Cleaner")
        case .spaceExplorer: return L10n.t("空间分析", "Space Lens")
        case .duplicates: return L10n.t("重复文件", "Duplicates")
        case .purePaste: return L10n.t("纯净粘贴", "Pure Paste")
        case .keepAwake: return L10n.t("保持唤醒", "Keep Awake")
        case .startupItems: return L10n.t("启动项管理", "Startup Items")
        case .settings: return L10n.t("设置", "Settings")
        }
    }

    public var systemImage: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .uninstaller: return "square.stack.3d.up.slash"
        case .packageUpdates: return "arrow.triangle.2.circlepath.circle.fill"
        case .leftovers: return "doc.badge.ellipsis"
        case .systemJunk: return "sparkles"
        case .developerCleaner: return "hammer.fill"
        case .largeFiles: return "externaldrive.fill"
        case .photoCleaner: return "photo.stack.fill"
        case .spaceExplorer: return "chart.bar.doc.horizontal.fill"
        case .duplicates: return "doc.on.doc.fill"
        case .purePaste: return "doc.plaintext.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        case .startupItems: return "bolt.badge.clock.fill"
        case .settings: return "gearshape.fill"
        }
    }

    public enum Group: String, CaseIterable, Identifiable {
        case maintenance = "概览"
        case apps = "应用程序"
        case cleanup = "空间清理"
        case tools = "实用工具"

        public var id: String { rawValue }

        public var localizedTitle: String {
            switch self {
            case .maintenance: return L10n.t("概览", "Overview")
            case .apps: return L10n.t("应用程序", "Applications")
            case .cleanup: return L10n.t("空间清理", "Cleanup")
            case .tools: return L10n.t("实用工具", "Utilities")
            }
        }

        public var systemImage: String {
            switch self {
            case .maintenance: return "gauge.with.dots.needle.33percent"
            case .apps: return "square.grid.2x2.fill"
            case .cleanup: return "wand.and.stars"
            case .tools: return "wrench.and.screwdriver.fill"
            }
        }

        public var sections: [SidebarSection] {
            switch self {
            case .maintenance: return [.overview]
            case .apps: return [.uninstaller, .packageUpdates, .leftovers]
            case .cleanup: return [.systemJunk, .largeFiles, .duplicates, .developerCleaner]
            case .tools: return [.purePaste, .keepAwake, .spaceExplorer, .startupItems]
            }
        }

        public static var collapsibleGroups: [Group] {
            [.apps, .cleanup, .tools]
        }
    }

    public var parentGroup: Group? {
        for group in Group.collapsibleGroups where group.sections.contains(self) {
            return group
        }
        return nil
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
    case installedNewest = "按安装时间（最新优先）"
    case installedOldest = "按安装时间（最早优先）"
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
    public var appLanguage: AppLanguage = L10n.currentLanguage {
        didSet {
            L10n.currentLanguage = appLanguage
        }
    }

    // Appearance & Theme state
    public var appThemePreset: AppThemePreset {
        didSet {
            UserDefaults.standard.set(appThemePreset.rawValue, forKey: Self.themePresetKey)
        }
    }
    public var appAccentChoice: AppAccentChoice {
        didSet {
            UserDefaults.standard.set(appAccentChoice.rawValue, forKey: Self.accentChoiceKey)
        }
    }
    public var enableLiquidGlass: Bool {
        didSet {
            UserDefaults.standard.set(enableLiquidGlass, forKey: Self.liquidGlassKey)
        }
    }
    public var toastStylePreset: ToastStylePreset {
        didSet {
            UserDefaults.standard.set(toastStylePreset.rawValue, forKey: Self.toastStyleKey)
        }
    }
    public var toastDurationSeconds: Double {
        didSet {
            UserDefaults.standard.set(toastDurationSeconds, forKey: Self.toastDurationKey)
        }
    }
    public var appIconPreset: AppIconPreset {
        didSet {
            UserDefaults.standard.set(appIconPreset.rawValue, forKey: Self.appIconPresetKey)
            AppIconManager.apply(appIconPreset)
        }
    }

    // Pro License & Alipay NowPay Direct state
    public let proLicenseManager = ProLicenseManager()
    public var proLicenseState: ProLicenseState

    public let nowPayClient = AlipayNowPayClient()
    public let nowPayDeviceID: String
    public let nowPayDeviceName: String
    public var nowPayAccountIdentifier: String {
        didSet {
            let trimmed = nowPayAccountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed, forKey: Self.nowPayAccountKey)
        }
    }
    /// Active `external_buyer_id`: uses the shared account ID when configured (supports up to 3 Macs),
    /// otherwise falls back to this Mac's hardware UUID for zero-login checkout.
    public var nowPayBuyerID: String {
        let trimmed = nowPayAccountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nowPayDeviceID : DeviceIdentityProvider.accountBuyerID(from: trimmed)
    }
    public var nowPayServerBaseURL: String {
        didSet {
            nowPayClient.serverBaseURL = nowPayServerBaseURL
        }
    }
    public var nowPayMode: String = "live"
    public var nowPayProducts: [NowPayProductInfo] = []
    public var nowPayEntitlement: NowPayEntitlementState
    public struct ActiveNowPayCheckout: Identifiable, Equatable {
        public var id: String { order.outRequestNo }
        public let order: NowPayPurchaseOrder
        public let productTitle: String
        public let skuTitle: String
        public let priceYuan: String
    }

    public var lastNowPayOrder: NowPayPurchaseOrder?
    public var activeNowPayCheckout: ActiveNowPayCheckout?
    public var nowPayErrorMessage: String?
    public var isLoadingNowPayProducts = false
    public var isConsultingNowPay = false
    public var isCreatingNowPayOrder = false
    public var pendingAppIconPresetAfterPurchase: AppIconPreset?
    public var openSettingsProTabOnAppear = false
    public var requiresOnlineProReverification = false
    public var proOfflineDaysCount = 0

    private static let nowPayAccountKey = "NeatMac.nowPay.accountIdentifier"

    /// Unified Pro entitlement: active Alipay NowPay Direct purchase (within 14-day offline grace) OR activated key.
    public var hasProEntitlement: Bool {
        (nowPayEntitlement.isCurrentlyValid && !requiresOnlineProReverification) || proLicenseState.isActivated
    }

    public var neatAppearance: NeatAppearance {
        NeatAppearance(
            theme: appThemePreset,
            accentChoice: appAccentChoice,
            enableLiquidGlass: enableLiquidGlass,
            toastStyle: toastStylePreset,
            toastDuration: toastDurationSeconds
        )
    }

    private static let themePresetKey = "NeatMac.appThemePreset"
    private static let accentChoiceKey = "NeatMac.appAccentChoice"
    private static let liquidGlassKey = "NeatMac.enableLiquidGlass"
    private static let toastStyleKey = "NeatMac.toastStylePreset"
    private static let toastDurationKey = "NeatMac.toastDurationSeconds"
    private static let appIconPresetKey = "NeatMac.appIconPreset"

    // Services
    public let safetyPolicy = SafetyPolicy()
    public let exclusionStore = ExclusionStore()
    public let cleanupHistoryStore = CleanupHistoryStore()
    public let permissionsService = SystemPermissionsService()
    public let startupItemsScanner: StartupItemsScanner
    public let discoveryService: AppDiscoveryService
    public let associationScanner: AppAssociationScanner
    public let leftoverScanner: LeftoverScanner
    public let junkScanner: SystemJunkScanner
    public let developerScanner: DeveloperCleanerScanner
    public let largeFileScanner: LargeFileScanner
    public let duplicateScanner: DuplicateFileScanner
    public let spaceExplorerScanner: SpaceExplorerScanner
    public let photoCleanerEngine: PhotoCleanerEngine
    public let photoAIProfileStore: PhotoAIProfileStore
    public let photoIgnoredStore = PhotoIgnoredGroupsStore()
    public let packageUpdateManager = PackageUpdateManager()
    public let ignoredPackageUpdateStore = IgnoredPackageUpdateStore()
    public let metricsService = SystemMetricsService()
    public let deletionEngine: DeletionEngine
    public let runningAppController = RunningAppController()
    public let trashMonitor: TrashAppMonitor
    public let purePasteConfigStore = PurePasteConfigStore()
    public let purePasteMonitor: PurePasteMonitor
    public let keepAwakeConfigStore = KeepAwakeConfigStore()
    public let keepAwakeController: KeepAwakeController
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
    public static let purePasteEnabledKey = "NeatMac.isPurePasteEnabled"
    public static let keepAwakeActiveKey = "NeatMac.isKeepAwakeActive"

    // Keep Awake state
    public var keepAwakeConfig: KeepAwakeConfig {
        didSet {
            guard keepAwakeConfig != oldValue else { return }
            keepAwakeConfigStore.save(keepAwakeConfig)
            keepAwakeController.updateConfig(keepAwakeConfig)
        }
    }
    public var keepAwakeState: KeepAwakeRuntimeState = KeepAwakeRuntimeState()

    // Pure Paste state
    public var purePasteConfig: PurePasteConfig {
        didSet {
            guard purePasteConfig != oldValue else { return }
            UserDefaults.standard.set(purePasteConfig.isEnabled, forKey: Self.purePasteEnabledKey)
            purePasteConfigStore.save(purePasteConfig)
            purePasteMonitor.updateConfig(purePasteConfig)
            if !purePasteConfig.isEnabled {
                purePastePausedUntil = nil
                purePasteSkipNextArmed = false
            }
        }
    }
    public var purePasteCleanedCount: Int = 0
    public var purePasteRecentEvents: [PurePasteEventSummary] = []
    public var purePastePausedUntil: Date? = nil
    public var purePasteSkipNextArmed: Bool = false
    private var purePastePauseTask: Task<Void, Never>?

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
    public var duplicateRootURL: URL = FileManager.default.homeDirectoryForCurrentUser
    public var duplicateMinSize: DuplicateMinSize = .mb1
    public var selectedDuplicateIDs: Set<String> = []
    private var duplicateScanCancelBox: ScanCancelFlag?

    // Space Explorer state
    public var spaceExplorerCurrentURL: URL = FileManager.default.homeDirectoryForCurrentUser
    public var spaceExplorerEntries: [SpaceExplorerEntry] = []
    public var isScanningSpace = false
    public var hasScannedSpace = false

    // AI Photo Cleaner state
    public var photoSourceType: PhotoSourceType = .photoLibrary
    public var photoLocalFolderURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true)
    public var photoLibraryAuthStatus: PhotoLibraryAuthStatus = .notDetermined
    public var photoAlbums: [PhotoAlbumOption] = []
    public var activePhotoTab: PhotoCleanupTab = .similar
    public var photoScanOptions = PhotoScanOptions()
    public var photoAIProfiles: [PhotoAIProfile] = []
    public var activePhotoAIProfileID: UUID?
    public var showPhotoAISettingsSheet = false
    public var similarPhotoGroups: [SimilarPhotoGroup] = []
    public var ignoredPhotoGroups: [IgnoredPhotoGroupRecord] = []
    public var ignoredPhotoItems: [IgnoredPhotoItemRecord] = []
    public var screenshotPhotos: [PhotoItem] = []
    public var blurryPhotos: [PhotoItem] = []
    public var largeVideoItems: [PhotoItem] = []
    public var selectedPhotoGroupID: String?
    public var selectedPhotoIDsForDeletion: Set<String> = []
    public var totalScannedPhotoCount = 0
    public var isScanningPhotos = false
    public var hasScannedPhotos = false
    public var isAnalyzingPhotosWithAI = false
    public var analyzingSinglePhotoGroupID: String?
    public var photoScanProgress: PhotoScanProgress?
    public var photoErrorMessage: String?
    public var pendingPhotoLibraryDeletionIDs: [String] = []
    public var showPhotoLibraryDeleteConfirm = false
    public var pendingAIBatchEstimate: PhotoAIBatchEstimate?
    public var pendingAIBatchForceReanalyze = false
    public var showAIBatchEstimateAlert = false
    public var totalSessionAITokensUsed = 0
    private var photoScanCancelBox: ScanCancelFlag?
    private var photoAICancelBox: ScanCancelFlag?

    // Smart Scan state
    public var isRunningSmartScan = false
    public var hasCompletedSmartScan = false
    public var smartScanStatusText = ""

    // Startup Items state
    public var startupItems: [StartupItem] = []
    public var isScanningStartupItems = false
    public var hasScannedStartupItems = false

    // Cleanup History & Permissions state
    public var cleanupHistoryRecords: [CleanupHistoryRecord] = []
    public var fullDiskAccessStatus: FullDiskAccessStatus = .unknown
    public var launchAtLoginStatus: LaunchAtLoginStatus = .disabled

    // Overview Metrics state
    public var systemMetrics: SystemMetricsSnapshot?
    public var isReclaimingMemory = false
    public var memoryReclaimFeedback: String?
    private var memoryReclaimFeedbackTask: Task<Void, Never>?

    // Exclusions state
    public var exclusionEntries: [ExclusionEntry] = []

    // Package Updates state
    public var installedEcosystems: [PackageEcosystem: String] = [:]
    public var selectedPackageEcosystem: PackageEcosystem? = nil
    public var packageScanResults: [PackageEcosystem: EcosystemScanResult] = [:]
    public var isScanningPackageUpdates = false
    public var hasScannedPackageUpdates = false
    public var updatingPackageIDs: Set<String> = []
    public var isUpgradingAllPackages = false
    public var batchUpgradeCompleted = 0
    public var batchUpgradeTotal = 0
    public var batchUpgradeSucceeded = 0
    public var batchUpgradeFailed = 0
    public var batchUpgradeCurrentName = ""
    private var batchUpgradeCancelBox: ScanCancelFlag?
    public var packageUpgradeErrors: [String: String] = [:]
    public var ignoredPackageUpdates: [IgnoredPackageUpdate] = []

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
        self.startupItemsScanner = StartupItemsScanner(safetyPolicy: policy)
        self.photoCleanerEngine = PhotoCleanerEngine()
        self.photoAIProfileStore = PhotoAIProfileStore()
        self.deletionEngine = DeletionEngine(safetyPolicy: policy)
        self.trashMonitor = TrashAppMonitor(safetyPolicy: policy, exclusions: exclusionStore)
        let loadedPurePasteConfig = purePasteConfigStore.load()
        self.purePasteConfig = loadedPurePasteConfig
        self.purePasteMonitor = PurePasteMonitor(config: loadedPurePasteConfig)
        UserDefaults.standard.set(loadedPurePasteConfig.isEnabled, forKey: Self.purePasteEnabledKey)
        let loadedKeepAwakeConfig = keepAwakeConfigStore.load()
        self.keepAwakeConfig = loadedKeepAwakeConfig
        self.keepAwakeController = KeepAwakeController(config: loadedKeepAwakeConfig)
        self.keepAwakeState = self.keepAwakeController.currentState()
        UserDefaults.standard.set(false, forKey: Self.keepAwakeActiveKey)
        self.exclusionEntries = exclusionStore.allEntries()
        self.cleanupHistoryRecords = cleanupHistoryStore.allRecords()
        self.fullDiskAccessStatus = permissionsService.checkFullDiskAccess()
        self.launchAtLoginStatus = permissionsService.launchAtLoginStatus()
        self.photoAIProfiles = photoAIProfileStore.allProfiles()
        self.activePhotoAIProfileID = photoAIProfileStore.activeProfile()?.id
        self.ignoredPhotoGroups = photoIgnoredStore.allIgnoredGroups()
        self.ignoredPhotoItems = photoIgnoredStore.allIgnoredItems()
        self.ignoredPackageUpdates = ignoredPackageUpdateStore.allEntries()
        self.photoLibraryAuthStatus = photoCleanerEngine.sourceService.photoLibraryAuthorizationStatus()

        if UserDefaults.standard.object(forKey: Self.photoAnalysisResolutionKey) != nil {
            let savedAnalysisDim = UserDefaults.standard.integer(forKey: Self.photoAnalysisResolutionKey)
            var initialOptions = PhotoScanOptions()
            initialOptions.analysisResolutionPreset = PhotoAnalysisResolutionPreset.closest(to: savedAnalysisDim)
            self.photoScanOptions = initialOptions
        }

        if let rawTheme = UserDefaults.standard.string(forKey: Self.themePresetKey),
           let preset = AppThemePreset(rawValue: rawTheme) {
            self.appThemePreset = preset
        } else {
            self.appThemePreset = .midnightDark
        }

        if let rawAccent = UserDefaults.standard.string(forKey: Self.accentChoiceKey),
           let choice = AppAccentChoice(rawValue: rawAccent) {
            self.appAccentChoice = choice
        } else {
            self.appAccentChoice = .dynamic
        }

        if UserDefaults.standard.object(forKey: Self.liquidGlassKey) == nil {
            self.enableLiquidGlass = true
        } else {
            self.enableLiquidGlass = UserDefaults.standard.bool(forKey: Self.liquidGlassKey)
        }

        if let rawToastStyle = UserDefaults.standard.string(forKey: Self.toastStyleKey),
           let style = ToastStylePreset(rawValue: rawToastStyle) {
            self.toastStylePreset = style
        } else {
            self.toastStylePreset = .liquidGlass
        }

        let savedDuration = UserDefaults.standard.double(forKey: Self.toastDurationKey)
        self.toastDurationSeconds = savedDuration >= 1.5 ? savedDuration : 3.0

        let initialLicense = proLicenseManager.currentState()
        let initialEntitlement = nowPayClient.loadCachedEntitlement()
        self.proLicenseState = initialLicense
        self.nowPayDeviceID = DeviceIdentityProvider.stableBuyerID()
        self.nowPayDeviceName = DeviceIdentityProvider.currentDeviceName()
        self.nowPayAccountIdentifier = UserDefaults.standard.string(forKey: Self.nowPayAccountKey) ?? ""
        self.nowPayServerBaseURL = nowPayClient.serverBaseURL
        self.nowPayEntitlement = initialEntitlement
        self.requiresOnlineProReverification = nowPayClient.isOfflineGraceExpired()
        self.proOfflineDaysCount = nowPayClient.daysSinceLastVerification() ?? 0

        if let rawIcon = UserDefaults.standard.string(forKey: Self.appIconPresetKey),
           let iconPreset = AppIconPreset(rawValue: rawIcon),
           (!iconPreset.isProExclusive || (initialEntitlement.isCurrentlyValid && !nowPayClient.isOfflineGraceExpired()) || initialLicense.isActivated) {
            self.appIconPreset = iconPreset
        } else {
            self.appIconPreset = .classic
        }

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

        purePasteMonitor.setEventHandler { [weak self] summary in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.purePasteCleanedCount += 1
                self.purePasteSkipNextArmed = false
                self.purePasteRecentEvents.insert(summary, at: 0)
                if self.purePasteRecentEvents.count > 12 {
                    self.purePasteRecentEvents.removeLast(self.purePasteRecentEvents.count - 12)
                }
            }
        }
        purePasteMonitor.setSkipConsumedHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.purePasteSkipNextArmed = false
            }
        }
        if purePasteConfig.isEnabled {
            purePasteMonitor.start()
        }

        keepAwakeController.setStateHandler { [weak self] runtime in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.keepAwakeState = runtime
                UserDefaults.standard.set(runtime.isActive, forKey: Self.keepAwakeActiveKey)
            }
        }
        keepAwakeController.startObservingSystem()

        revertProExclusiveAppearanceIfNeeded()

        // Background Pro status verification: runs silently every 7 days; keeps last state on network failure;
        // prompts user to reconnect if offline for more than 14 days.
        Task { @MainActor [weak self] in
            await self?.checkProEntitlementInBackgroundIfNeeded()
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

        // 9. Local folder photo cleaner items
        if !similarPhotoGroups.isEmpty {
            removePhotoIDsFromMemory(removedPaths)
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
            case .installedNewest:
                let ld = lhs.installedDate ?? .distantPast
                let rd = rhs.installedDate ?? .distantPast
                if ld != rd { return ld > rd }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .installedOldest:
                let ld = lhs.installedDate ?? .distantFuture
                let rd = rhs.installedDate ?? .distantFuture
                if ld != rd { return ld < rd }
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

    public var activePhotoAIProfile: PhotoAIProfile? {
        if let id = activePhotoAIProfileID, let match = photoAIProfiles.first(where: { $0.id == id }) {
            return match
        }
        return photoAIProfiles.first
    }

    public var totalPhotoReclaimableSize: Int64 {
        let simBytes = similarPhotoGroups.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
        let extraBytes = screenshotPhotos.reduce(Int64(0)) { $0 + $1.fileSize }
            + blurryPhotos.reduce(Int64(0)) { $0 + $1.fileSize }
            + largeVideoItems.reduce(Int64(0)) { $0 + $1.fileSize }
        return simBytes + extraBytes
    }

    public var allKnownPhotoItemsByID: [String: PhotoItem] {
        var map: [String: PhotoItem] = [:]
        for item in similarPhotoGroups.flatMap(\.photos) { map[item.id] = item }
        for item in screenshotPhotos { map[item.id] = item }
        for item in blurryPhotos { map[item.id] = item }
        for item in largeVideoItems { map[item.id] = item }
        return map
    }

    public var selectedPhotoDeletionSize: Int64 {
        let map = allKnownPhotoItemsByID
        return selectedPhotoIDsForDeletion.reduce(Int64(0)) { $0 + (map[$1]?.fileSize ?? 0) }
    }

    public var totalCumulativeFreedBytes: Int64 {
        cleanupHistoryRecords.reduce(0) { $0 + $1.freedBytes }
    }

    public var smartScanReclaimableBytes: Int64 {
        selectedJunkSize + selectedLeftoverSize + selectedDevJunkSize
    }

    public var smartScanSelectedCount: Int {
        selectedJunkIDs.count + selectedLeftoverIDs.count + selectedDevJunkIDs.count
    }

    public var analyzedPhotoGroupCount: Int {
        similarPhotoGroups.filter { $0.aiResult != nil }.count
    }

    public var selectedPhotoGroup: SimilarPhotoGroup? {
        if let id = selectedPhotoGroupID, let match = similarPhotoGroups.first(where: { $0.id == id }) {
            return match
        }
        return similarPhotoGroups.first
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
            statusMessage = "请拖入有效的 .app 应用程序包。"
            return
        }
        selectedSection = .uninstaller
        isScanningApp = true

        let running = runningAppController.runningBundleIdentifiers()
        let discovery = discoveryService
        let scanner = associationScanner
        let exclusions = exclusionStore

        let result: AppScanReport? = await Task.detached(priority: .userInitiated) {
            guard let app = discovery.inspectApp(at: appURL, runningBundleIDs: running, includeSize: true) else {
                return nil
            }
            return scanner.scan(app: app, exclusions: exclusions)
        }.value

        if let report = result {
            selectedAppID = report.app.id
            selectedAppReport = report
            selectedAppFileIDs = Set(report.items.filter(\.isSelectedByDefault).map(\.id))
            if !installedApps.contains(where: { $0.id == report.app.id }) {
                installedApps.insert(report.app, at: 0)
            }
        } else {
            statusMessage = "无法解析该应用程序：\(appURL.lastPathComponent)"
        }
        isScanningApp = false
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
            currentFolder: "正在通过 Spotlight 索引检索…"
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

    public func reclaimMemoryNow() {
        guard !isReclaimingMemory else { return }
        isReclaimingMemory = true
        memoryReclaimFeedback = nil
        memoryReclaimFeedbackTask?.cancel()

        let service = metricsService
        Task { @MainActor [weak self] in
            let (result, updatedSnapshot) = await Task.detached(priority: .utility) {
                let reclaimResult = service.reclaimMemory()
                let snapshot = service.captureSnapshot()
                return (reclaimResult, snapshot)
            }.value

            guard let self else { return }
            self.systemMetrics = updatedSnapshot
            self.isReclaimingMemory = false
            if result.freedBytes >= 10 * 1024 * 1024 {
                self.memoryReclaimFeedback = L10n.t(
                    "已释放 \(ByteFormat.string(from: result.freedBytes))",
                    "Freed \(ByteFormat.string(from: result.freedBytes))"
                )
            } else {
                self.memoryReclaimFeedback = L10n.t("内存状态良好", "Memory already optimal")
            }
            self.memoryReclaimFeedbackTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled else { return }
                self?.memoryReclaimFeedback = nil
            }
        }
    }

    // MARK: - AI Photo Cleaner

    public func refreshPhotoLibraryAuthStatus() {
        photoLibraryAuthStatus = photoCleanerEngine.sourceService.photoLibraryAuthorizationStatus()
    }

    public func loadPhotoAlbums() async {
        refreshPhotoLibraryAuthStatus()
        guard photoLibraryAuthStatus.canReadPhotos else { return }
        photoAlbums = await photoCleanerEngine.sourceService.fetchPhotoAlbums()
    }

    public func requestPhotoLibraryPermission() async {
        photoLibraryAuthStatus = await photoCleanerEngine.sourceService.requestPhotoLibraryAuthorization()
    }

    public func setActivePhotoAIProfile(_ id: UUID) {
        activePhotoAIProfileID = id
        photoAIProfileStore.setActiveProfile(id: id)
        // Re-attach cached results for newly selected model if groups are already loaded
        if let model = activePhotoAIProfile?.model, !similarPhotoGroups.isEmpty {
            for idx in similarPhotoGroups.indices {
                similarPhotoGroups[idx].aiResult = photoCleanerEngine.cacheStore.result(
                    for: similarPhotoGroups[idx].id,
                    model: model
                )
                similarPhotoGroups[idx].aiError = nil
            }
        }
    }

    public func savePhotoAIProfile(_ profile: PhotoAIProfile, apiKey: String) {
        photoAIProfileStore.upsert(profile, apiKey: apiKey)
        photoAIProfiles = photoAIProfileStore.allProfiles()
        if activePhotoAIProfileID == nil {
            activePhotoAIProfileID = profile.id
            photoAIProfileStore.setActiveProfile(id: profile.id)
        }
    }

    public func deletePhotoAIProfile(id: UUID) {
        photoAIProfileStore.remove(id: id)
        photoAIProfiles = photoAIProfileStore.allProfiles()
        activePhotoAIProfileID = photoAIProfileStore.activeProfile()?.id
    }

    public func photoAIAPIKey(for profileID: UUID) -> String {
        photoAIProfileStore.apiKey(for: profileID)
    }

    public func testPhotoAIProfile(_ profile: PhotoAIProfile, apiKey: String) async throws -> String {
        try await photoCleanerEngine.llmClient.testConnection(profile: profile, apiKey: apiKey)
    }

    public func fetchPhotoAIModels(profile: PhotoAIProfile, apiKey: String) async throws -> [String] {
        try await photoCleanerEngine.llmClient.fetchAvailableModels(profile: profile, apiKey: apiKey)
    }

    private static let photoAnalysisResolutionKey = "NeatMac.photoAnalysisMaxPixelDimension"

    public func setPhotoAnalysisResolutionPreset(_ preset: PhotoAnalysisResolutionPreset) {
        photoScanOptions.analysisResolutionPreset = preset
        UserDefaults.standard.set(preset.rawValue, forKey: Self.photoAnalysisResolutionKey)
    }

    public func clearPhotoAICache() {
        photoCleanerEngine.cacheStore.clearAll()
        for idx in similarPhotoGroups.indices {
            similarPhotoGroups[idx].aiResult = nil
            similarPhotoGroups[idx].aiError = nil
        }
        statusMessage = "已清空照片 AI 分析缓存"
    }

    public func scanSimilarPhotos() async {
        guard !isScanningPhotos else { return }
        isScanningPhotos = true
        photoErrorMessage = nil

        let cancelFlag = ScanCancelFlag()
        photoScanCancelBox = cancelFlag
        photoScanProgress = PhotoScanProgress(
            phase: .loadingLibrary,
            processedCount: 0,
            totalCount: 0,
            detail: photoSourceType == .photoLibrary ? "正在连接系统照片图库（含 iCloud）…" : "正在扫描文件夹中的照片…"
        )

        let engine = photoCleanerEngine
        let source = photoSourceType
        let folder = photoLocalFolderURL
        let options = photoScanOptions
        let modelName = activePhotoAIProfile?.model
        let exclusions = exclusionStore

        if source == .photoLibrary {
            refreshPhotoLibraryAuthStatus()
            if photoLibraryAuthStatus == .notDetermined {
                await requestPhotoLibraryPermission()
            }
            if photoLibraryAuthStatus.canReadPhotos && photoAlbums.isEmpty {
                await loadPhotoAlbums()
            }
        }

        let progressHandler: @Sendable (PhotoScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                guard let self else { return }
                if source == .photoLibrary && !self.photoLibraryAuthStatus.canReadPhotos {
                    self.refreshPhotoLibraryAuthStatus()
                }
                self.photoScanProgress = progress
            }
        }

        do {
            let outcome = try await engine.scanAndGroup(
                source: source,
                localFolderURL: folder,
                options: options,
                activeModelName: modelName,
                exclusions: exclusions,
                isCancelled: { cancelFlag.isCancelled },
                onProgress: progressHandler
            )

            refreshPhotoLibraryAuthStatus()
            if !outcome.wasCancelled {
                totalScannedPhotoCount = outcome.totalScannedPhotos
                similarPhotoGroups = outcome.groups.filter { group in
                    !photoIgnoredStore.isGroupIgnored(photoIDs: group.photos.map(\.id))
                }
                screenshotPhotos = outcome.screenshots.filter { !photoIgnoredStore.isItemIgnored(id: $0.id) }
                blurryPhotos = outcome.blurryPhotos.filter { !photoIgnoredStore.isItemIgnored(id: $0.id) }
                largeVideoItems = outcome.largeVideos.filter { !photoIgnoredStore.isItemIgnored(id: $0.id) }
                sortPhotoGroupsForReview()
                selectedPhotoGroupID = similarPhotoGroups.first?.id
                selectedPhotoIDsForDeletion = []
                hasScannedPhotos = true
                if similarPhotoGroups.contains(where: { $0.aiResult != nil }) {
                    applyPhotoRecommendations(aiOnly: true)
                }
                if source == .photoLibrary && photoAlbums.isEmpty {
                    await loadPhotoAlbums()
                }
            } else {
                statusMessage = L10n.t("已取消照片扫描", "Photo scan cancelled")
            }
        } catch {
            refreshPhotoLibraryAuthStatus()
            photoErrorMessage = error.localizedDescription
        }

        photoScanProgress = nil
        photoScanCancelBox = nil
        isScanningPhotos = false
    }

    public func cancelPhotoScan() {
        photoScanCancelBox?.cancel()
    }

    public func ignorePhotoGroupPermanently(_ group: SimilarPhotoGroup) {
        let photoIDs = group.photos.map(\.id)
        let title = group.photos.prefix(2).map(\.filename).joined(separator: " / ")
        photoIgnoredStore.ignoreGroup(photoIDs: photoIDs, displayTitle: title.isEmpty ? "\(group.photos.count) 张相似照片" : title)
        ignoredPhotoGroups = photoIgnoredStore.allIgnoredGroups()

        for id in photoIDs {
            selectedPhotoIDsForDeletion.remove(id)
        }

        if let idx = similarPhotoGroups.firstIndex(where: { $0.id == group.id }) {
            similarPhotoGroups.remove(at: idx)
            if idx < similarPhotoGroups.count {
                selectedPhotoGroupID = similarPhotoGroups[idx].id
            } else {
                selectedPhotoGroupID = similarPhotoGroups.last?.id
            }
        }
        statusMessage = L10n.t("已确认全部保留，后续重新扫描将不再提示此组照片", "Confirmed to keep all photos in this group — won't reappear on future scans")
    }

    public func ignorePhotoItemPermanently(_ item: PhotoItem) {
        photoIgnoredStore.ignoreItem(id: item.id, displayName: item.filename)
        ignoredPhotoItems = photoIgnoredStore.allIgnoredItems()
        selectedPhotoIDsForDeletion.remove(item.id)
        screenshotPhotos.removeAll { $0.id == item.id }
        blurryPhotos.removeAll { $0.id == item.id }
        largeVideoItems.removeAll { $0.id == item.id }
        statusMessage = L10n.t("已永久忽略「\(item.filename)」，后续扫描不再提示", "Ignored \(item.filename) — won't reappear on future scans")
    }

    public func restoreIgnoredPhotoGroup(id: String) {
        photoIgnoredStore.removeIgnoredGroup(id: id)
        ignoredPhotoGroups = photoIgnoredStore.allIgnoredGroups()
    }

    public func restoreIgnoredPhotoItem(id: String) {
        photoIgnoredStore.removeIgnoredItem(id: id)
        ignoredPhotoItems = photoIgnoredStore.allIgnoredItems()
    }

    public func clearAllIgnoredPhotos() {
        photoIgnoredStore.clearAll()
        ignoredPhotoGroups = []
        ignoredPhotoItems = []
        statusMessage = L10n.t("已清空全部已忽略照片记录，重新扫描后将再次显示", "Cleared all ignored photo records")
    }

    public func prepareAIBatchAnalysis(forceReanalyze: Bool = false) {
        guard requireProEntitlement(featureName: L10n.t("AI 智能选片", "AI Photo Selection")) else { return }
        guard !isAnalyzingPhotosWithAI, !similarPhotoGroups.isEmpty else { return }
        guard let profile = activePhotoAIProfile else {
            showPhotoAISettingsSheet = true
            return
        }
        let apiKey = photoAIProfileStore.apiKey(for: profile.id)
        if profile.apiProtocol.requiresAPIKey && !profile.isLocalEndpoint && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            photoErrorMessage = L10n.t(
                "请先为「\(profile.name)」填写 API Key，或切换为本地 Ollama / LM Studio 模型。",
                "Please enter an API Key for \"\(profile.name)\" or switch to a local Ollama / LM Studio model."
            )
            showPhotoAISettingsSheet = true
            return
        }
        pendingAIBatchForceReanalyze = forceReanalyze
        pendingAIBatchEstimate = photoCleanerEngine.estimateAIBatch(
            groups: similarPhotoGroups,
            profile: profile,
            options: photoScanOptions,
            forceReanalyze: forceReanalyze
        )
        showAIBatchEstimateAlert = true
    }

    public func analyzeAllPhotoGroupsWithAI(forceReanalyze: Bool = false) async {
        guard !isAnalyzingPhotosWithAI, !similarPhotoGroups.isEmpty else { return }
        guard let profile = activePhotoAIProfile else {
            showPhotoAISettingsSheet = true
            return
        }

        let apiKey = photoAIProfileStore.apiKey(for: profile.id)
        if profile.apiProtocol.requiresAPIKey && !profile.isLocalEndpoint && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            photoErrorMessage = "请先为「\(profile.name)」填写 API Key，或切换为本地 Ollama / LM Studio 模型。"
            showPhotoAISettingsSheet = true
            return
        }

        isAnalyzingPhotosWithAI = true
        photoErrorMessage = nil
        let cancelFlag = ScanCancelFlag()
        photoAICancelBox = cancelFlag

        let groupsSnapshot = similarPhotoGroups
        let options = photoScanOptions
        let engine = photoCleanerEngine

        let progressHandler: @Sendable (PhotoScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                self?.photoScanProgress = progress
            }
        }

        let updateHandler: @Sendable (String, PhotoGroupAIResult?, String?) -> Void = { [weak self] groupID, result, errorMsg in
            Task { @MainActor in
                guard let self,
                      let idx = self.similarPhotoGroups.firstIndex(where: { $0.id == groupID }) else { return }
                if let result {
                    self.similarPhotoGroups[idx].aiResult = result
                    self.similarPhotoGroups[idx].aiError = nil
                    if let usage = result.tokenUsage {
                        self.totalSessionAITokensUsed += usage.totalTokens
                    }
                    // Auto-apply AI selection only when confidence is sufficient;
                    // skip auto-checking when the top two photos are too close (< 5 pts).
                    let group = self.similarPhotoGroups[idx]
                    if result.isLowConfidence {
                        for photo in group.photos {
                            self.selectedPhotoIDsForDeletion.remove(photo.id)
                        }
                    } else {
                        for photo in group.photos {
                            if photo.id == result.bestPhotoID {
                                self.selectedPhotoIDsForDeletion.remove(photo.id)
                            } else {
                                self.selectedPhotoIDsForDeletion.insert(photo.id)
                            }
                        }
                    }
                } else if let errorMsg {
                    self.similarPhotoGroups[idx].aiError = errorMsg
                }
            }
        }

        await engine.analyzeGroups(
            groupsSnapshot,
            profile: profile,
            apiKey: apiKey,
            options: options,
            forceReanalyze: forceReanalyze,
            isCancelled: { cancelFlag.isCancelled },
            onGroupUpdated: updateHandler,
            onProgress: progressHandler
        )

        photoScanProgress = nil
        photoAICancelBox = nil
        isAnalyzingPhotosWithAI = false

        sortPhotoGroupsForReview()
        let analyzed = analyzedPhotoGroupCount
        let lowConfidenceCount = similarPhotoGroups.filter(\.isAILowConfidence).count
        if lowConfidenceCount > 0 {
            selectedPhotoGroupID = similarPhotoGroups.first(where: \.isAILowConfidence)?.id ?? selectedPhotoGroupID
            statusMessage = "AI 选片完成：已分析 \(analyzed) / \(similarPhotoGroups.count) 组，其中 \(lowConfidenceCount) 组分差较小未自动勾选（已置顶），请人工确认。"
        } else {
            statusMessage = "AI 选片完成：已分析 \(analyzed) / \(similarPhotoGroups.count) 组，并自动保留每组最佳照片。"
        }
    }

    private func sortPhotoGroupsForReview() {
        similarPhotoGroups.sort { lhs, rhs in
            if lhs.isAILowConfidence != rhs.isAILowConfidence {
                return lhs.isAILowConfidence && !rhs.isAILowConfidence
            }
            if lhs.captureDate != rhs.captureDate {
                return lhs.captureDate > rhs.captureDate
            }
            return lhs.reclaimableBytes > rhs.reclaimableBytes
        }
    }

    public func cancelPhotoAIAnalysis() {
        photoAICancelBox?.cancel()
    }

    public func analyzeSinglePhotoGroup(_ group: SimilarPhotoGroup, forceReanalyze: Bool = true) async {
        guard requireProEntitlement(featureName: L10n.t("AI 智能选片", "AI Photo Selection")) else { return }
        guard analyzingSinglePhotoGroupID == nil, !isAnalyzingPhotosWithAI else { return }
        guard let profile = activePhotoAIProfile else {
            showPhotoAISettingsSheet = true
            return
        }

        let apiKey = photoAIProfileStore.apiKey(for: profile.id)
        if profile.apiProtocol.requiresAPIKey && !profile.isLocalEndpoint && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            photoErrorMessage = "请先为「\(profile.name)」填写 API Key。"
            showPhotoAISettingsSheet = true
            return
        }

        analyzingSinglePhotoGroupID = group.id
        photoErrorMessage = nil

        do {
            let result = try await photoCleanerEngine.analyzeGroup(
                group,
                profile: profile,
                apiKey: apiKey,
                options: photoScanOptions,
                forceReanalyze: forceReanalyze
            )
            if let idx = similarPhotoGroups.firstIndex(where: { $0.id == group.id }) {
                similarPhotoGroups[idx].aiResult = result
                similarPhotoGroups[idx].aiError = nil
                if let usage = result.tokenUsage {
                    totalSessionAITokensUsed += usage.totalTokens
                }
                if result.isLowConfidence {
                    for photo in similarPhotoGroups[idx].photos {
                        selectedPhotoIDsForDeletion.remove(photo.id)
                    }
                } else {
                    for photo in similarPhotoGroups[idx].photos {
                        if photo.id == result.bestPhotoID {
                            selectedPhotoIDsForDeletion.remove(photo.id)
                        } else {
                            selectedPhotoIDsForDeletion.insert(photo.id)
                        }
                    }
                }
            }
        } catch {
            if let idx = similarPhotoGroups.firstIndex(where: { $0.id == group.id }) {
                similarPhotoGroups[idx].aiError = error.localizedDescription
            }
            photoErrorMessage = error.localizedDescription
        }

        analyzingSinglePhotoGroupID = nil
    }

    public func applyPhotoRecommendations(aiOnly: Bool) {
        var nextSelection = selectedPhotoIDsForDeletion
        if !aiOnly {
            nextSelection.removeAll()
        }
        for group in similarPhotoGroups {
            if aiOnly && group.aiResult == nil { continue }
            if group.isAILowConfidence {
                for photo in group.photos {
                    nextSelection.remove(photo.id)
                }
                continue
            }
            guard let keepID = aiOnly ? group.aiResult?.bestPhotoID : group.recommendedBestID else { continue }
            for photo in group.photos {
                if photo.id == keepID {
                    nextSelection.remove(photo.id)
                } else {
                    nextSelection.insert(photo.id)
                }
            }
        }
        selectedPhotoIDsForDeletion = nextSelection
    }

    public func keepOnlyPhoto(_ photoID: String, in group: SimilarPhotoGroup) {
        for photo in group.photos {
            if photo.id == photoID {
                selectedPhotoIDsForDeletion.remove(photo.id)
            } else {
                selectedPhotoIDsForDeletion.insert(photo.id)
            }
        }
    }

    public func requestCleanSelectedPhotos() {
        let map = allKnownPhotoItemsByID
        let selectedPhotos = selectedPhotoIDsForDeletion.compactMap { map[$0] }
        guard !selectedPhotos.isEmpty else { return }

        let libraryPhotos = selectedPhotos.filter { $0.source == .photoLibrary }
        let localPhotos = selectedPhotos.filter { $0.source == .localFolder }

        if !libraryPhotos.isEmpty {
            pendingPhotoLibraryDeletionIDs = libraryPhotos.compactMap(\.localIdentifier)
            showPhotoLibraryDeleteConfirm = true
            return
        }

        if !localPhotos.isEmpty {
            let targets = localPhotos.compactMap { item -> DeletionTarget? in
                guard let url = item.fileURL else { return nil }
                return DeletionTarget(url: url, knownSize: item.fileSize)
            }
            guard !targets.isEmpty else { return }
            requestDeletion(
                targets: targets,
                mode: deletionMode,
                title: L10n.t("确认清理选中的照片/视频", "Confirm Photo/Video Cleanup"),
                totalBytes: localPhotos.reduce(0) { $0 + $1.fileSize },
                requiresConfirmationEvenForTrash: false
            ) { _ in }
        }
    }

    public func confirmPhotoLibraryDeletion() async {
        let idsToDelete = pendingPhotoLibraryDeletionIDs
        pendingPhotoLibraryDeletionIDs = []
        showPhotoLibraryDeleteConfirm = false
        guard !idsToDelete.isEmpty else { return }

        isDeleting = true
        photoErrorMessage = nil

        do {
            let deletedLocalIDs = try await photoCleanerEngine.sourceService.deletePhotoLibraryAssets(localIdentifiers: idsToDelete)
            let removedPhotoIDs = Set(deletedLocalIDs.map { "ph://\($0)" })
            let map = allKnownPhotoItemsByID
            let deletedItems = removedPhotoIDs.compactMap { map[$0] }
            let freedBytes = deletedItems.reduce(Int64(0)) { $0 + $1.fileSize }

            removePhotoIDsFromMemory(removedPhotoIDs)
            cleanupHistoryStore.append(CleanupHistoryRecord(
                category: L10n.t("AI 照片清理（系统图库）", "AI Photo Cleaner (Photos)"),
                itemCount: deletedLocalIDs.count,
                freedBytes: freedBytes,
                modeTitle: L10n.t("最近删除 (30天)", "Recently Deleted"),
                sampleItems: deletedItems.map(\.filename)
            ))
            cleanupHistoryRecords = cleanupHistoryStore.allRecords()
            statusMessage = L10n.t(
                "已将 \(deletedLocalIDs.count) 项移至系统照片「最近删除」（约释放 \(ByteFormat.string(from: freedBytes))，30 天内可恢复）。",
                "Moved \(deletedLocalIDs.count) item(s) to Photos Recently Deleted (~\(ByteFormat.string(from: freedBytes)), recoverable for 30 days)."
            )
        } catch {
            photoErrorMessage = error.localizedDescription
        }

        isDeleting = false
    }

    private func removePhotoIDsFromMemory(_ removedIDs: Set<String>) {
        guard !removedIDs.isEmpty else { return }
        selectedPhotoIDsForDeletion.subtract(removedIDs)
        screenshotPhotos.removeAll { removedIDs.contains($0.id) }
        blurryPhotos.removeAll { removedIDs.contains($0.id) }
        largeVideoItems.removeAll { removedIDs.contains($0.id) }

        var autoIgnoredCount = 0
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        similarPhotoGroups = similarPhotoGroups.compactMap { group in
            let deletedInGroup = group.photos.filter { removedIDs.contains($0.id) }
            guard !deletedInGroup.isEmpty else { return group }

            let remaining = group.photos.filter { !removedIDs.contains($0.id) }
            if remaining.count >= 2 {
                // User manually reviewed this group, deleted part of it, and intentionally kept >= 2 photos.
                // Persist the remaining subset so future scans will not resurface these kept photos again.
                let title = "\(remaining.count) 张已保留（\(formatter.string(from: group.captureDate))）"
                photoIgnoredStore.ignoreGroup(photoIDs: remaining.map(\.id), displayTitle: title)
                autoIgnoredCount += 1
            }
            return nil
        }

        if autoIgnoredCount > 0 {
            ignoredPhotoGroups = photoIgnoredStore.allIgnoredGroups()
        }

        if let current = selectedPhotoGroupID,
           !similarPhotoGroups.contains(where: { $0.id == current }) {
            selectedPhotoGroupID = similarPhotoGroups.first?.id
        }
    }

    // MARK: - Smart Scan (One-Click Full Checkup)

    public func runSmartScan() async {
        guard !isRunningSmartScan else { return }
        isRunningSmartScan = true
        smartScanStatusText = L10n.t("正在扫描系统垃圾、应用残留与开发缓存…", "Scanning system junk, leftovers & dev caches…")

        async let junkTask: Void = scanSystemJunk()
        async let leftoverTask: Void = scanLeftovers()
        async let devTask: Void = scanDeveloperJunk()
        _ = await (junkTask, leftoverTask, devTask)

        hasCompletedSmartScan = true
        isRunningSmartScan = false
        smartScanStatusText = L10n.t(
            "体检完成：共发现 \(smartScanSelectedCount) 项可安全清理（\(ByteFormat.string(from: smartScanReclaimableBytes))）",
            "Checkup complete: \(smartScanSelectedCount) safe items (\(ByteFormat.string(from: smartScanReclaimableBytes)))"
        )
    }

    public func requestSmartScanClean() {
        let junkTargets = junkGroups
            .flatMap(\.items)
            .filter { selectedJunkIDs.contains($0.id) && !$0.requiresPermanentDelete }
            .map { DeletionTarget(url: $0.url, knownSize: $0.size) }
        let leftoverTargets = leftoverGroups
            .flatMap(\.items)
            .filter { selectedLeftoverIDs.contains($0.id) }
            .map { DeletionTarget(url: $0.url, knownSize: $0.size) }
        let devTargets = devJunkGroups
            .flatMap(\.items)
            .filter { selectedDevJunkIDs.contains($0.id) }
            .map { DeletionTarget(url: $0.url, knownSize: $0.size) }

        var seen = Set<String>()
        var combined: [DeletionTarget] = []
        for target in (junkTargets + leftoverTargets + devTargets) {
            if seen.insert(target.url.standardizedFileURL.path).inserted {
                combined.append(target)
            }
        }
        guard !combined.isEmpty else { return }

        requestDeletion(
            targets: combined,
            mode: deletionMode,
            title: L10n.t("一键全盘清理", "One-Click Smart Clean"),
            totalBytes: combined.reduce(0) { $0 + ($1.knownSize ?? 0) },
            requiresConfirmationEvenForTrash: false
        ) { _ in }
    }

    // MARK: - Startup Items & Background Agents

    public func scanStartupItems() async {
        guard !isScanningStartupItems else { return }
        isScanningStartupItems = true
        let scanner = startupItemsScanner
        let items = await Task.detached(priority: .userInitiated) {
            scanner.scanAll()
        }.value
        startupItems = items
        hasScannedStartupItems = true
        isScanningStartupItems = false
    }

    public func toggleStartupItem(_ item: StartupItem, enabled: Bool) async {
        let scanner = startupItemsScanner
        do {
            try await Task.detached(priority: .userInitiated) {
                try scanner.setUserAgentEnabled(enabled, item: item)
            }.value
            await scanStartupItems()
            statusMessage = enabled
                ? L10n.t("已启用启动项「\(item.displayName)」", "Enabled startup item \"\(item.displayName)\"")
                : L10n.t("已禁用启动项「\(item.displayName)」", "Disabled startup item \"\(item.displayName)\"")
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    public func requestDeleteStartupItem(_ item: StartupItem) {
        guard !item.isAppleProtected else { return }
        requestDeletion(
            targets: [DeletionTarget(url: item.plistURL, knownSize: nil)],
            mode: deletionMode,
            title: L10n.t("移除启动项「\(item.displayName)」", "Remove Startup Item \"\(item.displayName)\""),
            totalBytes: 0,
            requiresConfirmationEvenForTrash: false
        ) { [weak self] _ in
            Task { await self?.scanStartupItems() }
        }
    }

    // MARK: - Permissions & Cleanup History

    public func refreshSystemPermissions() {
        fullDiskAccessStatus = permissionsService.checkFullDiskAccess()
        launchAtLoginStatus = permissionsService.launchAtLoginStatus()
        refreshPhotoLibraryAuthStatus()
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try permissionsService.setLaunchAtLogin(enabled)
            launchAtLoginStatus = permissionsService.launchAtLoginStatus()
            statusMessage = enabled
                ? L10n.t("已开启开机自动启动", "Launch at Login enabled")
                : L10n.t("已关闭开机自动启动", "Launch at Login disabled")
        } catch {
            statusMessage = L10n.t("开机自启设置失败：\(error.localizedDescription)", "Failed to update Launch at Login: \(error.localizedDescription)")
        }
    }

    public func clearCleanupHistory() {
        cleanupHistoryStore.clearAll()
        cleanupHistoryRecords = []
        statusMessage = L10n.t("已清空清理历史记录", "Cleanup history cleared")
    }

    public func activateProLicense(code: String) -> Bool {
        let result = proLicenseManager.activate(licenseKey: code)
        proLicenseState = result.state
        if result.succeeded, let pendingIcon = pendingAppIconPresetAfterPurchase {
            pendingAppIconPresetAfterPurchase = nil
            appIconPreset = pendingIcon
            statusMessage = L10n.t("激活成功，已自动切换为「\(pendingIcon.title)」图标", "Activated — switched to \(pendingIcon.title) icon.")
        } else {
            statusMessage = result.message
        }
        if result.succeeded {
            let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            Task { [weak self] in
                guard let self else { return }
                await self.syncLicenseKeyWithServer(code: trimmed)
            }
        }
        return result.succeeded
    }

    /// Silently re-verifies any locally stored signed license key on app launch so
    /// remotely revoked or expired keys are caught automatically when online.
    public func verifyStoredLicenseOnLaunch() async {
        guard let storedKey = proLicenseManager.storedRawKey(), !storedKey.isEmpty else {
            return
        }
        await syncLicenseKeyWithServer(code: storedKey)
    }

    private func syncLicenseKeyWithServer(code: String) async {
        do {
            let res = try await nowPayClient.activateLicenseOnline(
                code: code,
                deviceId: nowPayDeviceID,
                deviceName: nowPayDeviceName
            )
            if !res.ok {
                proLicenseState = proLicenseManager.deactivate()
                revertProExclusiveAppearanceIfNeeded()
                statusMessage = res.error ?? L10n.t("授权码校验未通过", "License verification failed")
            } else {
                let isoFrac = ISO8601DateFormatter()
                isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                let activatedDate = res.activatedAt.flatMap { isoFrac.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
                let expiresDate = res.expiresAt.flatMap { isoFrac.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
                let updated = proLicenseManager.activate(
                    licenseKey: code,
                    serverActivatedAt: activatedDate,
                    serverExpiresAt: expiresDate
                )
                proLicenseState = updated.state
            }
        } catch {
            // If offline or server endpoint not yet deployed (404), keep verified signed local license active
        }
    }

    public func deactivateProLicense() {
        proLicenseState = proLicenseManager.deactivate()
        revertProExclusiveAppearanceIfNeeded()
        statusMessage = L10n.t("已退出激活码状态", "License key deactivated")
    }

    // MARK: - App Icon Entitlement Gate & Alipay NowPay Direct

    /// Enforces Pro entitlement for gated Pro features; if not unlocked, redirects user to Settings -> NeatMac Pro.
    @discardableResult
    public func requireProEntitlement(featureName: String) -> Bool {
        if hasProEntitlement {
            return true
        }
        openSettingsProTabOnAppear = true
        selectedSection = .settings
        statusMessage = L10n.t(
            "「\(featureName)」为 NeatMac Pro 专属功能，请先解锁后使用",
            "\(featureName) requires NeatMac Pro."
        )
        return false
    }

    /// Attempts to switch the theme preset. Returns `true` if allowed and applied;
    /// returns `false` if the theme requires Pro entitlement.
    @discardableResult
    public func selectThemePreset(_ preset: AppThemePreset) -> Bool {
        if preset.isProExclusive && !hasProEntitlement {
            requireProEntitlement(featureName: L10n.t("「\(preset.title)」主题", "\(preset.title) Theme"))
            return false
        }
        appThemePreset = preset
        return true
    }

    private func revertProExclusiveAppearanceIfNeeded() {
        guard !hasProEntitlement else { return }
        if appIconPreset.isProExclusive {
            appIconPreset = .classic
        }
        if appThemePreset.isProExclusive {
            appThemePreset = appThemePreset.isDark ? .midnightDark : .pureLight
        }
    }

    /// Attempts to switch the App Icon. Returns `true` if allowed and applied;
    /// returns `false` if the icon requires Pro entitlement (caller should direct user to Pro tab).
    @discardableResult
    public func selectAppIcon(_ preset: AppIconPreset) -> Bool {
        if preset.isProExclusive && !hasProEntitlement {
            pendingAppIconPresetAfterPurchase = preset
            statusMessage = L10n.t(
                "「\(preset.title)」需要 NeatMac Pro，请先解锁后切换",
                "\(preset.title) requires NeatMac Pro."
            )
            return false
        }
        pendingAppIconPresetAfterPurchase = nil
        appIconPreset = preset
        statusMessage = L10n.t("已切换应用图标为「\(preset.title)」", "App icon changed to \(preset.title)")
        return true
    }

    public func refreshNowPayProducts() async {
        guard !isLoadingNowPayProducts else { return }
        isLoadingNowPayProducts = true
        nowPayErrorMessage = nil
        defer { isLoadingNowPayProducts = false }
        do {
            let res = try await nowPayClient.fetchProducts()
            nowPayMode = res.mode
            nowPayProducts = res.products
        } catch {
            nowPayErrorMessage = error.localizedDescription
        }
    }

    /// Periodic background check: refreshes Pro entitlement silently every 7 days.
    /// If network fails, preserves last cached state; if offline > 14 days, prompts user to reconnect.
    public func checkProEntitlementInBackgroundIfNeeded() async {
        guard nowPayEntitlement.isCurrentlyValid else { return }
        proOfflineDaysCount = nowPayClient.daysSinceLastVerification() ?? 0

        guard nowPayClient.needsBackgroundRefresh() else { return }
        await consultNowPayEntitlement(withRetry: false, silent: true)
    }

    public func consultNowPayEntitlement(withRetry: Bool = false, silent: Bool = false) async {
        guard !isConsultingNowPay else { return }
        isConsultingNowPay = true
        if !silent {
            nowPayErrorMessage = nil
        }
        let wasActiveBefore = nowPayEntitlement.isCurrentlyValid
        defer { isConsultingNowPay = false }
        do {
            let result: NowPayEntitlementState
            if withRetry {
                result = try await nowPayClient.consultEntitlementWithRetry(
                    externalBuyerId: nowPayBuyerID,
                    deviceId: nowPayDeviceID,
                    deviceName: nowPayDeviceName
                )
            } else {
                result = try await nowPayClient.consultEntitlement(
                    externalBuyerId: nowPayBuyerID,
                    deviceId: nowPayDeviceID,
                    deviceName: nowPayDeviceName
                )
            }
            nowPayEntitlement = result
            nowPayMode = result.mode
            requiresOnlineProReverification = false
            proOfflineDaysCount = 0

            revertProExclusiveAppearanceIfNeeded()

            if result.deviceLimitExceeded == true {
                if !silent {
                    statusMessage = result.error ?? L10n.t("已达到最多 3 台设备上限，请先解绑旧设备后再试", "Reached 3-device limit; unbind an older Mac first")
                }
            } else if result.isCurrentlyValid {
                lastNowPayOrder = nil
                if let pendingIcon = pendingAppIconPresetAfterPurchase {
                    pendingAppIconPresetAfterPurchase = nil
                    appIconPreset = pendingIcon
                    statusMessage = L10n.t("支付已确认，已自动切换为「\(pendingIcon.title)」图标", "Pro unlocked — switched to \(pendingIcon.title) icon.")
                } else if !silent {
                    statusMessage = L10n.t("\(result.planSummaryTitle) 权益已生效", "\(result.planSummaryTitle) is active")
                }
            } else if !silent {
                if wasActiveBefore {
                    lastNowPayOrder = nil
                    statusMessage = L10n.t("当前订阅已失效或已退款，Pro 权益已同步更新", "Your subscription has expired or been refunded; Pro status updated")
                } else if withRetry {
                    statusMessage = L10n.t("暂未查到已支付订单，如刚付款请稍候再试", "No paid order found yet; if you just paid, retry in a moment")
                }
            }
        } catch {
            // Network/server failure: keep previous cached entitlement intact (never strip Pro on transient offline errors).
            let daysOffline = nowPayClient.daysSinceLastVerification() ?? 0
            proOfflineDaysCount = daysOffline
            if nowPayClient.isOfflineGraceExpired() {
                requiresOnlineProReverification = true
                revertProExclusiveAppearanceIfNeeded()
                statusMessage = L10n.t(
                    "NeatMac Pro 已离线超过 14 天，请联网验证激活状态以继续使用 Pro 权益",
                    "NeatMac Pro has been offline for over 14 days — please reconnect to verify your license"
                )
            } else if !silent {
                nowPayErrorMessage = error.localizedDescription
                if wasActiveBefore {
                    statusMessage = L10n.t(
                        "网络异常，暂保留上次激活状态：\(error.localizedDescription)",
                        "Network error — keeping last verified status: \(error.localizedDescription)"
                    )
                } else {
                    statusMessage = L10n.t(
                        "刷新状态失败：\(error.localizedDescription)",
                        "Status check failed: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    public func unbindNowPayDevice(deviceId: String) async {
        do {
            _ = try await nowPayClient.unbindDevice(externalBuyerId: nowPayBuyerID, deviceId: deviceId)
            if deviceId == nowPayDeviceID {
                nowPayClient.clearCachedEntitlement()
                nowPayEntitlement = .inactive
                revertProExclusiveAppearanceIfNeeded()
            }
            statusMessage = L10n.t("已解绑该设备席位", "Device seat unbound")
            await consultNowPayEntitlement(withRetry: false)
        } catch {
            statusMessage = L10n.t("解绑设备失败：\(error.localizedDescription)", "Failed to unbind device: \(error.localizedDescription)")
        }
    }

    public func startNowPayPurchase(product: NowPayProductInfo, sku: NowPaySkuInfo? = nil, displaySkuTitle: String? = nil) async {
        guard !isCreatingNowPayOrder else { return }
        isCreatingNowPayOrder = true
        nowPayErrorMessage = nil
        defer { isCreatingNowPayOrder = false }
        do {
            let order = try await nowPayClient.createPurchase(
                outProductId: product.outProductId,
                skuId: sku?.skuId,
                externalBuyerId: nowPayBuyerID
            )
            lastNowPayOrder = order
            nowPayMode = order.mode

            // In Live mode (or whenever Alipay returns `purchase_qr_code`), present the native QR payment sheet
            // instead of invoking `alipays://` (which macOS cannot open).
            if let qr = order.purchaseQrCode, !qr.isEmpty {
                activeNowPayCheckout = ActiveNowPayCheckout(
                    order: order,
                    productTitle: product.title,
                    skuTitle: displaySkuTitle ?? sku?.title ?? "",
                    priceYuan: sku?.priceYuan ?? ""
                )
                statusMessage = L10n.t("请使用手机支付宝扫码完成付款", "Scan the QR code with Alipay on your phone to pay")
            } else if let webURL = order.webBrowserURL {
                NSWorkspace.shared.open(webURL)
                statusMessage = L10n.t(
                    "已在浏览器打开收银台，付款完成后请点击「我已完成支付」",
                    "Opened checkout in your browser. Click Verify Payment after paying."
                )
            } else {
                activeNowPayCheckout = ActiveNowPayCheckout(
                    order: order,
                    productTitle: product.title,
                    skuTitle: displaySkuTitle ?? sku?.title ?? "",
                    priceYuan: sku?.priceYuan ?? ""
                )
            }
        } catch {
            nowPayErrorMessage = error.localizedDescription
            statusMessage = L10n.t("创建购买订单失败：\(error.localizedDescription)", "Failed to create order: \(error.localizedDescription)")
        }
    }

    /// Reserved quota balance query (`quota.query`) for future pay-per-use AI/credit packs.
    public func queryNowPayQuota(outProductId: String) async throws -> NowPayQuotaBalance {
        try await nowPayClient.queryQuota(outProductId: outProductId, externalBuyerId: nowPayBuyerID)
    }

    /// Reserved idempotent quota verification (`quota.verify`) with recovery (`quota.refresh`) on demand.
    public func verifyNowPayQuota(
        outProductId: String,
        quantity: Int = 1,
        scene: String = "default",
        outRequestNo: String = AlipayNowPayClient.makeIdempotentRequestNo(prefix: "use")
    ) async throws -> NowPayQuotaVerifyResult {
        try await nowPayClient.verifyQuota(
            outRequestNo: outRequestNo,
            outProductId: outProductId,
            externalBuyerId: nowPayBuyerID,
            quantity: quantity,
            scene: scene
        )
    }

    public func refreshNowPayQuota(outRequestNo: String, outProductId: String) async throws -> NowPayQuotaVerifyResult {
        try await nowPayClient.refreshQuota(
            outRequestNo: outRequestNo,
            outProductId: outProductId,
            externalBuyerId: nowPayBuyerID
        )
    }

    public var visiblePackageUpdates: [PackageUpdateItem] {
        let ecosystems: [PackageEcosystem] = if let selected = selectedPackageEcosystem {
            [selected]
        } else {
            PackageEcosystem.allCases
        }
        return ecosystems
            .compactMap { packageScanResults[$0]?.items }
            .flatMap { $0 }
            .filter { !ignoredPackageUpdateStore.isIgnored($0) }
    }

    public var totalOutdatedPackageCount: Int {
        packageScanResults.values
            .flatMap(\.items)
            .filter { !ignoredPackageUpdateStore.isIgnored($0) }
            .count
    }

    public func detectInstalledPackageEcosystems() async {
        let manager = packageUpdateManager
        let found = await Task.detached(priority: .utility) {
            manager.detectInstalledEcosystems()
        }.value
        installedEcosystems = found
    }

    public func scanPackageUpdates(ecosystem: PackageEcosystem? = nil) async {
        guard !isScanningPackageUpdates else { return }
        isScanningPackageUpdates = true
        packageUpgradeErrors.removeAll()

        if installedEcosystems.isEmpty {
            await detectInstalledPackageEcosystems()
        }

        let targetEcosystems: [PackageEcosystem]
        if let eco = ecosystem ?? selectedPackageEcosystem {
            targetEcosystems = [eco]
        } else {
            targetEcosystems = PackageEcosystem.allCases.filter { installedEcosystems[$0] != nil }
        }

        let manager = packageUpdateManager
        let results: [EcosystemScanResult] = await withTaskGroup(of: EcosystemScanResult.self) { group in
            for eco in targetEcosystems {
                group.addTask {
                    await manager.scan(ecosystem: eco)
                }
            }
            var collected: [EcosystemScanResult] = []
            for await res in group {
                collected.append(res)
            }
            return collected
        }

        for res in results {
            packageScanResults[res.ecosystem] = res
        }
        hasScannedPackageUpdates = true
        isScanningPackageUpdates = false
    }

    public func upgradeSinglePackage(_ item: PackageUpdateItem) async {
        guard !updatingPackageIDs.contains(item.id) else { return }
        updatingPackageIDs.insert(item.id)
        packageUpgradeErrors.removeValue(forKey: item.id)

        let manager = packageUpdateManager
        let result = await Task.detached(priority: .userInitiated) {
            manager.upgrade(item: item)
        }.value

        updatingPackageIDs.remove(item.id)
        if result.succeeded {
            if let existing = packageScanResults[item.ecosystem] {
                let remaining = existing.items.filter { $0.id != item.id }
                packageScanResults[item.ecosystem] = EcosystemScanResult(
                    ecosystem: existing.ecosystem,
                    isInstalled: existing.isInstalled,
                    binaryPath: existing.binaryPath,
                    items: remaining,
                    errorMessage: existing.errorMessage
                )
            }
            statusMessage = "已成功更新「\(item.name)」至 \(item.latestVersion)"
        } else {
            packageUpgradeErrors[item.id] = result.message
        }
    }

    public func upgradeAllVisiblePackages() async {
        guard requireProEntitlement(featureName: L10n.t("一键批量更新", "Batch App Updates")) else { return }
        guard !isUpgradingAllPackages else { return }
        let items = visiblePackageUpdates
        guard !items.isEmpty else { return }

        let cancelFlag = ScanCancelFlag()
        batchUpgradeCancelBox = cancelFlag
        isUpgradingAllPackages = true
        batchUpgradeTotal = items.count
        batchUpgradeCompleted = 0
        batchUpgradeSucceeded = 0
        batchUpgradeFailed = 0

        for item in items {
            if cancelFlag.isCancelled { break }
            batchUpgradeCurrentName = item.name
            await upgradeSinglePackage(item)
            batchUpgradeCompleted += 1
            if packageUpgradeErrors[item.id] == nil {
                batchUpgradeSucceeded += 1
            } else {
                batchUpgradeFailed += 1
            }
        }

        let wasCancelled = cancelFlag.isCancelled
        isUpgradingAllPackages = false
        batchUpgradeCancelBox = nil
        batchUpgradeCurrentName = ""
        if wasCancelled {
            statusMessage = "已停止批量更新：已完成 \(batchUpgradeCompleted)/\(batchUpgradeTotal)（成功 \(batchUpgradeSucceeded)，失败 \(batchUpgradeFailed)）"
        } else {
            statusMessage = batchUpgradeFailed == 0
                ? "全部 \(batchUpgradeSucceeded) 个应用/包已更新完成"
                : "批量更新完成：成功 \(batchUpgradeSucceeded) 项，失败 \(batchUpgradeFailed) 项"
        }
    }

    public func cancelBatchPackageUpgrade() {
        batchUpgradeCancelBox?.cancel()
    }

    public func ignorePackageUpdate(_ item: PackageUpdateItem) {
        ignoredPackageUpdateStore.ignore(item)
        ignoredPackageUpdates = ignoredPackageUpdateStore.allEntries()
        statusMessage = "已忽略「\(item.name)」的更新提示"
    }

    public func cleanupOrphanCaskRecord(_ item: PackageUpdateItem) async {
        guard item.ecosystem == .homebrew && item.isCask else { return }
        updatingPackageIDs.insert(item.id)
        let manager = packageUpdateManager
        let result = await Task.detached(priority: .userInitiated) {
            manager.forceUninstallOrphanCask(name: item.name)
        }.value
        updatingPackageIDs.remove(item.id)

        if result.succeeded {
            packageUpgradeErrors.removeValue(forKey: item.id)
            if let existing = packageScanResults[.homebrew] {
                let remaining = existing.items.filter { $0.id != item.id }
                packageScanResults[.homebrew] = EcosystemScanResult(
                    ecosystem: .homebrew,
                    isInstalled: existing.isInstalled,
                    binaryPath: existing.binaryPath,
                    items: remaining,
                    errorMessage: existing.errorMessage
                )
            }
            statusMessage = result.message
        } else {
            packageUpgradeErrors[item.id] = result.message
        }
    }

    public func restoreIgnoredPackageUpdate(id: String) {
        ignoredPackageUpdateStore.remove(id: id)
        ignoredPackageUpdates = ignoredPackageUpdateStore.allEntries()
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

        let targetAppURL = AppUpdateInstaller.resolveInstallTargetURL(currentBundleURL: Bundle.main.bundleURL)

        do {
            try updateInstaller.launchInstallAndRelaunch(
                newAppURL: newAppURL,
                stagingDirectory: stagingDir,
                targetAppURL: targetAppURL
            )
            // Dismiss the modal update sheet first so AppKit does not block termination,
            // then terminate cleanly with a forced exit fallback so the updater replaces and relaunches a single instance.
            showUpdateSheet = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                NSApp.terminate(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    exit(0)
                }
            }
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
        if !summary.succeededURLs.isEmpty {
            cleanupHistoryStore.append(CleanupHistoryRecord(
                category: selectedSection.localizedTitle,
                itemCount: summary.succeededURLs.count,
                freedBytes: summary.freedBytes,
                modeTitle: mode.shortTitle,
                sampleItems: summary.succeededURLs.map(\.lastPathComponent)
            ))
            cleanupHistoryRecords = cleanupHistoryStore.allRecords()
        }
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

    // MARK: - Pure Paste Actions

    public func purifyClipboardNow() {
        if let summary = purePasteMonitor.purifyCurrentClipboardNow() {
            let rulesText = summary.appliedRules.prefix(2).joined(separator: " · ")
            statusMessage = L10n.t(
                "已净化当前剪贴板（\(rulesText.isEmpty ? "纯文本" : rulesText)，耗时 \(Self.formatMicroseconds(summary.durationMicroseconds))）",
                "Clipboard purified (\(rulesText.isEmpty ? "Plain Text" : rulesText), \(Self.formatMicroseconds(summary.durationMicroseconds)))"
            )
        } else {
            statusMessage = L10n.t("当前剪贴板已是纯净内容或受安全保护跳过", "Clipboard is already clean or protected")
        }
    }

    public func armSkipNextPurePasteCopy() {
        purePasteSkipNextArmed = true
        purePasteMonitor.armSkipNextCopy()
        statusMessage = L10n.t("下一次复制将保留原始格式，之后自动恢复净化", "Next copy will keep original formatting")
    }

    public func pausePurePaste(minutes: Int) {
        let seconds = TimeInterval(minutes * 60)
        purePastePausedUntil = Date().addingTimeInterval(seconds)
        purePasteMonitor.pause(forSeconds: seconds)
        purePastePauseTask?.cancel()
        purePastePauseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled, let self else { return }
            self.purePastePausedUntil = nil
        }
        statusMessage = L10n.t("纯净粘贴已暂停 \(minutes) 分钟", "Pure Paste paused for \(minutes) min")
    }

    public func resumePurePaste() {
        purePastePauseTask?.cancel()
        purePastePauseTask = nil
        purePastePausedUntil = nil
        purePasteSkipNextArmed = false
        purePasteMonitor.pause(forSeconds: nil)
        statusMessage = L10n.t("已恢复纯净粘贴", "Pure Paste resumed")
    }

    public func addPurePasteAppRule(bundleID: String, displayName: String) {
        let trimmedID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return }
        if purePasteConfig.appRules.contains(where: { $0.bundleIdentifier.caseInsensitiveCompare(trimmedID) == .orderedSame }) {
            return
        }
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        purePasteConfig.appRules.append(
            PurePasteAppRule(bundleIdentifier: trimmedID, displayName: name.isEmpty ? trimmedID : name)
        )
    }

    public func removePurePasteAppRule(bundleID: String) {
        purePasteConfig.appRules.removeAll { $0.bundleIdentifier == bundleID }
    }

    public func addPurePasteCustomRule(_ rule: PurePasteCustomRule) {
        guard !rule.pattern.isEmpty else { return }
        purePasteConfig.customRules.append(rule)
    }

    public func removePurePasteCustomRule(id: UUID) {
        purePasteConfig.customRules.removeAll { $0.id == id }
    }

    public func togglePurePasteCustomRule(id: UUID) {
        guard let idx = purePasteConfig.customRules.firstIndex(where: { $0.id == id }) else { return }
        purePasteConfig.customRules[idx].isEnabled.toggle()
    }

    public func resetPurePasteConfig() {
        let keepEnabled = purePasteConfig.isEnabled
        var fresh = PurePasteConfig()
        fresh.isEnabled = keepEnabled
        purePasteConfig = fresh
        statusMessage = L10n.t("已恢复默认设置", "Restored default settings")
    }

    // MARK: - Keep Awake Actions

    public func toggleKeepAwake(_ enabled: Bool) {
        if enabled {
            keepAwakeController.activate(durationMinutes: keepAwakeConfig.defaultDurationMinutes)
        } else {
            keepAwakeController.deactivate()
        }
    }

    public func activateKeepAwake(durationMinutes: Int) {
        keepAwakeConfig.defaultDurationMinutes = durationMinutes
        keepAwakeController.activate(durationMinutes: durationMinutes)
    }

    public func deactivateKeepAwake() {
        keepAwakeController.deactivate()
    }

    public func addKeepAwakeTriggerApp(bundleID: String, displayName: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if keepAwakeConfig.triggerApps.contains(where: { $0.bundleIdentifier.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return
        }
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        keepAwakeConfig.triggerApps.append(
            KeepAwakeAppTrigger(bundleIdentifier: trimmed, displayName: name.isEmpty ? trimmed : name)
        )
    }

    public func removeKeepAwakeTriggerApp(bundleID: String) {
        keepAwakeConfig.triggerApps.removeAll { $0.bundleIdentifier == bundleID }
    }

    public func stopBackgroundServicesOnTerminate() {
        keepAwakeController.stopAll()
        purePasteMonitor.stop()
    }

    public static func formatClockTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    public static func formatMicroseconds(_ us: Int) -> String {
        if us < 1_000 {
            return "\(us) µs"
        }
        return String(format: "%.2f ms", Double(us) / 1_000.0)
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

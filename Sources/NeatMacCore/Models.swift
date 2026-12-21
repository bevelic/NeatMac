import Foundation

public enum DeletionMode: String, CaseIterable, Identifiable, Sendable {
    case moveToTrash
    case permanentDelete

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .moveToTrash:
            return "移到废纸篓（推荐）"
        case .permanentDelete:
            return "永久删除"
        }
    }

    public var shortTitle: String {
        switch self {
        case .moveToTrash:
            return "移到废纸篓"
        case .permanentDelete:
            return "永久删除"
        }
    }
}

public enum AssociatedFileCategory: String, CaseIterable, Identifiable, Sendable {
    case appBundle = "应用程序本体"
    case applicationSupport = "Application Support"
    case caches = "缓存 (Caches)"
    case preferences = "偏好设置 (Preferences)"
    case containers = "沙盒容器 (Containers)"
    case groupContainers = "共享容器 (Group Containers)"
    case savedState = "已保存状态 (Saved State)"
    case logs = "日志 (Logs)"
    case launchAgents = "用户启动项 (LaunchAgents)"
    case httpStorages = "网络存储 (HTTPStorages)"
    case webKit = "WebKit 数据"
    case applicationScripts = "应用脚本 (Application Scripts)"
    case systemManual = "系统级文件（需手动处理）"

    public var id: String { rawValue }

    public var isSystemManual: Bool {
        self == .systemManual
    }
}

public enum JunkCategory: String, CaseIterable, Identifiable, Sendable {
    case userCaches = "用户缓存"
    case userLogs = "应用与系统用户日志"
    case trash = "废纸篓"
    case developerJunk = "开发垃圾"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .userCaches:
            return "~/Library/Caches 中的安全可清缓存"
        case .userLogs:
            return "~/Library/Logs 中的应用与用户日志"
        case .trash:
            return "~/.Trash 中待清空的废纸篓文件"
        case .developerJunk:
            return "Xcode DerivedData、模拟器缓存、SwiftPM 缓存等"
        }
    }

    public var systemImage: String {
        switch self {
        case .userCaches:
            return "internaldrive"
        case .userLogs:
            return "doc.text.magnifyingglass"
        case .trash:
            return "trash"
        case .developerJunk:
            return "hammer"
        }
    }
}

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String
    public let version: String
    public let url: URL
    public let bundleSize: Int64
    public let isSystemApp: Bool
    public let isRunning: Bool
    public let executableName: String?
    public let installedDate: Date?

    public init(
        id: String? = nil,
        name: String,
        bundleIdentifier: String,
        version: String,
        url: URL,
        bundleSize: Int64,
        isSystemApp: Bool,
        isRunning: Bool,
        executableName: String? = nil,
        installedDate: Date? = nil
    ) {
        self.id = id ?? url.standardizedFileURL.path
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.url = url
        self.bundleSize = bundleSize
        self.isSystemApp = isSystemApp
        self.isRunning = isRunning
        self.executableName = executableName
        self.installedDate = installedDate
    }
}

public struct ScannedFileItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    public let category: AssociatedFileCategory
    public let requiresManualAction: Bool
    public let manualReason: String?
    public let isSelectedByDefault: Bool

    public init(
        url: URL,
        name: String? = nil,
        size: Int64,
        category: AssociatedFileCategory,
        requiresManualAction: Bool = false,
        manualReason: String? = nil,
        isSelectedByDefault: Bool = true
    ) {
        let standardized = url.standardizedFileURL
        self.id = standardized.path
        self.url = standardized
        self.name = name ?? standardized.lastPathComponent
        self.size = size
        self.category = category
        self.requiresManualAction = requiresManualAction
        self.manualReason = manualReason
        self.isSelectedByDefault = requiresManualAction ? false : isSelectedByDefault
    }
}

public struct AppScanReport: Sendable {
    public let app: InstalledApp
    public let items: [ScannedFileItem]

    public init(app: InstalledApp, items: [ScannedFileItem]) {
        self.app = app
        self.items = items
    }

    public var removableItems: [ScannedFileItem] {
        items.filter { !$0.requiresManualAction }
    }

    public var manualItems: [ScannedFileItem] {
        items.filter { $0.requiresManualAction }
    }

    public var totalRemovableSize: Int64 {
        removableItems.reduce(0) { $0 + $1.size }
    }

    public var totalManualSize: Int64 {
        manualItems.reduce(0) { $0 + $1.size }
    }
}

public struct LeftoverItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    public let sourceIdentifier: String
    public let locationCategory: AssociatedFileCategory

    public init(
        url: URL,
        name: String? = nil,
        size: Int64,
        sourceIdentifier: String,
        locationCategory: AssociatedFileCategory
    ) {
        let standardized = url.standardizedFileURL
        self.id = standardized.path
        self.url = standardized
        self.name = name ?? standardized.lastPathComponent
        self.size = size
        self.sourceIdentifier = sourceIdentifier
        self.locationCategory = locationCategory
    }
}

public struct LeftoverGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let sourceIdentifier: String
    public let items: [LeftoverItem]

    public init(sourceIdentifier: String, items: [LeftoverItem]) {
        self.id = sourceIdentifier
        self.sourceIdentifier = sourceIdentifier
        self.items = items
    }

    public var totalSize: Int64 {
        items.reduce(0) { $0 + $1.size }
    }
}

public struct JunkItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let detail: String
    public let size: Int64
    public let category: JunkCategory
    public let requiresPermanentDelete: Bool

    public init(
        url: URL,
        name: String? = nil,
        detail: String = "",
        size: Int64,
        category: JunkCategory,
        requiresPermanentDelete: Bool = false
    ) {
        let standardized = url.standardizedFileURL
        self.id = standardized.path
        self.url = standardized
        self.name = name ?? standardized.lastPathComponent
        self.detail = detail
        self.size = size
        self.category = category
        self.requiresPermanentDelete = requiresPermanentDelete
    }
}

public struct JunkCategoryGroup: Identifiable, Hashable, Sendable {
    public let category: JunkCategory
    public let items: [JunkItem]
    public let permissionDenied: Bool

    public var id: JunkCategory { category }

    public init(category: JunkCategory, items: [JunkItem], permissionDenied: Bool = false) {
        self.category = category
        self.items = items
        self.permissionDenied = permissionDenied
    }

    public var totalSize: Int64 {
        items.reduce(0) { $0 + $1.size }
    }
}

public struct ExclusionEntry: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case path
        case bundleIdentifier

        public var title: String {
            switch self {
            case .path:
                return "路径"
            case .bundleIdentifier:
                return "Bundle ID"
            }
        }
    }

    public let id: UUID
    public let kind: Kind
    public let value: String
    public let note: String
    public let createdAt: Date

    public init(id: UUID = UUID(), kind: Kind, value: String, note: String = "", createdAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.value = value
        self.note = note
        self.createdAt = createdAt
    }
}

public struct DeletionTarget: Hashable, Sendable {
    public let url: URL
    public let knownSize: Int64?

    public init(url: URL, knownSize: Int64? = nil) {
        self.url = url.standardizedFileURL
        self.knownSize = knownSize
    }
}

public struct DeletionProgress: Sendable {
    public enum Phase: Sendable {
        case deleting
        case awaitingAdmin
    }

    public let phase: Phase
    public let completedCount: Int
    public let totalCount: Int
    public let freedBytes: Int64
    public let totalBytes: Int64
    public let currentItemName: String
    public let mode: DeletionMode

    public init(
        phase: Phase = .deleting,
        completedCount: Int,
        totalCount: Int,
        freedBytes: Int64,
        totalBytes: Int64,
        currentItemName: String,
        mode: DeletionMode
    ) {
        self.phase = phase
        self.completedCount = completedCount
        self.totalCount = totalCount
        self.freedBytes = freedBytes
        self.totalBytes = totalBytes
        self.currentItemName = currentItemName
        self.mode = mode
    }

    public var fractionCompleted: Double {
        if totalBytes > 0 {
            let byteRatio = Double(min(freedBytes, totalBytes)) / Double(totalBytes)
            let countRatio = totalCount > 0 ? Double(completedCount) / Double(totalCount) : 0
            return min(1.0, max(byteRatio, countRatio * 0.15))
        }
        guard totalCount > 0 else { return 0 }
        return min(1.0, Double(completedCount) / Double(totalCount))
    }
}

public struct DeletionFailure: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let reason: String

    public init(url: URL, reason: String) {
        self.id = url.standardizedFileURL.path
        self.url = url.standardizedFileURL
        self.reason = reason
    }
}

public struct DeletionSummary: Sendable {
    public let succeededURLs: [URL]
    public let freedBytes: Int64
    public let failures: [DeletionFailure]
    public let skippedManualURLs: [URL]
    public let permissionBlockedURLs: [URL]
    public let usedAdminPrivileges: Bool
    public let mode: DeletionMode

    public init(
        succeededURLs: [URL],
        freedBytes: Int64,
        failures: [DeletionFailure],
        skippedManualURLs: [URL] = [],
        permissionBlockedURLs: [URL] = [],
        usedAdminPrivileges: Bool = false,
        mode: DeletionMode
    ) {
        self.succeededURLs = succeededURLs
        self.freedBytes = freedBytes
        self.failures = failures
        self.skippedManualURLs = skippedManualURLs
        self.permissionBlockedURLs = permissionBlockedURLs
        self.usedAdminPrivileges = usedAdminPrivileges
        self.mode = mode
    }
}

public enum ByteFormat {
    public static func string(from bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }
}

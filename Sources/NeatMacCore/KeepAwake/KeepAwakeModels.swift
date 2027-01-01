import Foundation

public enum KeepAwakeDurationPreset: Equatable, Hashable, Identifiable, Sendable {
    case indefinite
    case minutes(Int)

    public var id: String {
        switch self {
        case .indefinite: return "indefinite"
        case .minutes(let m): return "min_\(m)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .indefinite: return "∞"
        case .minutes(let m):
            if m >= 60 && m % 60 == 0 {
                return "\(m / 60)h"
            }
            return "\(m)m"
        }
    }

    public var localizedTitle: String {
        switch self {
        case .indefinite:
            return L10n.t("一直开启", "Indefinitely")
        case .minutes(let m):
            if m >= 60 {
                let h = m / 60
                let rem = m % 60
                if rem == 0 {
                    return L10n.t("\(h) 小时", "\(h) hr")
                }
                return L10n.t("\(h) 小时 \(rem) 分钟", "\(h) hr \(rem) min")
            }
            return L10n.t("\(m) 分钟", "\(m) min")
        }
    }

    public static let quickPresets: [KeepAwakeDurationPreset] = [
        .indefinite,
        .minutes(15),
        .minutes(30),
        .minutes(45),
        .minutes(60),
        .minutes(240),
        .minutes(480)
    ]

    public static let menuBarPresets: [KeepAwakeDurationPreset] = [
        .indefinite,
        .minutes(15),
        .minutes(30),
        .minutes(60),
        .minutes(240)
    ]
}

public struct KeepAwakeAppTrigger: Identifiable, Codable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public var bundleIdentifier: String
    public var displayName: String

    public init(bundleIdentifier: String, displayName: String) {
        self.bundleIdentifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct KeepAwakeConfig: Codable, Equatable, Sendable {
    /// Default duration in minutes; 0 means indefinite.
    public var defaultDurationMinutes: Int
    /// Allow display / screensaver to sleep while keeping system & background tasks awake.
    public var allowDisplaySleep: Bool
    /// Keep system awake when MacBook lid is closed (effective on AC power / system policy).
    public var keepAwakeWhenLidClosed: Bool
    /// Automatically activate when NeatMac launches.
    public var activateOnLaunch: Bool
    /// Automatically re-activate after Mac wakes from sleep.
    public var activateAfterWake: Bool
    /// Automatically activate when charger is connected.
    public var activateOnChargerConnect: Bool
    /// Automatically deactivate when charger is disconnected.
    public var deactivateOnChargerDisconnect: Bool
    /// Deactivate when battery level drops below threshold.
    public var deactivateOnLowBattery: Bool
    /// Low battery threshold percentage (e.g. 20).
    public var lowBatteryThreshold: Int
    /// Keep awake automatically while any of these apps are running.
    public var triggerApps: [KeepAwakeAppTrigger]

    public init(
        defaultDurationMinutes: Int = 0,
        allowDisplaySleep: Bool = false,
        keepAwakeWhenLidClosed: Bool = false,
        activateOnLaunch: Bool = false,
        activateAfterWake: Bool = false,
        activateOnChargerConnect: Bool = false,
        deactivateOnChargerDisconnect: Bool = false,
        deactivateOnLowBattery: Bool = true,
        lowBatteryThreshold: Int = 20,
        triggerApps: [KeepAwakeAppTrigger] = []
    ) {
        self.defaultDurationMinutes = defaultDurationMinutes
        self.allowDisplaySleep = allowDisplaySleep
        self.keepAwakeWhenLidClosed = keepAwakeWhenLidClosed
        self.activateOnLaunch = activateOnLaunch
        self.activateAfterWake = activateAfterWake
        self.activateOnChargerConnect = activateOnChargerConnect
        self.deactivateOnChargerDisconnect = deactivateOnChargerDisconnect
        self.deactivateOnLowBattery = deactivateOnLowBattery
        self.lowBatteryThreshold = lowBatteryThreshold
        self.triggerApps = triggerApps
    }
}

public struct PowerSourceStatus: Equatable, Sendable {
    public let hasBattery: Bool
    public let isOnACPower: Bool
    public let batteryPercentage: Int?

    public init(hasBattery: Bool, isOnACPower: Bool, batteryPercentage: Int?) {
        self.hasBattery = hasBattery
        self.isOnACPower = isOnACPower
        self.batteryPercentage = batteryPercentage
    }

    public static let desktopAC = PowerSourceStatus(hasBattery: false, isOnACPower: true, batteryPercentage: nil)
}

public struct KeepAwakeRuntimeState: Equatable, Sendable {
    public let isActive: Bool
    public let expiresAt: Date?
    public let activeTriggerAppName: String?
    public let powerStatus: PowerSourceStatus
    public let lastReason: String?

    public init(
        isActive: Bool = false,
        expiresAt: Date? = nil,
        activeTriggerAppName: String? = nil,
        powerStatus: PowerSourceStatus = .desktopAC,
        lastReason: String? = nil
    ) {
        self.isActive = isActive
        self.expiresAt = expiresAt
        self.activeTriggerAppName = activeTriggerAppName
        self.powerStatus = powerStatus
        self.lastReason = lastReason
    }
}

public final class KeepAwakeConfigStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var cachedConfig: KeepAwakeConfig

    public init(fileURL: URL? = nil) {
        let resolvedURL = fileURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NeatMac", isDirectory: true)
            .appendingPathComponent("keep_awake_config.json", isDirectory: false)
        self.fileURL = resolvedURL
        self.cachedConfig = Self.loadFromDisk(url: resolvedURL)
    }

    public func load() -> KeepAwakeConfig {
        lock.lock()
        defer { lock.unlock() }
        return cachedConfig
    }

    public func save(_ config: KeepAwakeConfig) {
        lock.lock()
        cachedConfig = config
        let url = fileURL
        lock.unlock()

        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: url, options: .atomic)
        } catch {
            // Preserve in-memory config if disk write fails.
        }
    }

    private static func loadFromDisk(url: URL) -> KeepAwakeConfig {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(KeepAwakeConfig.self, from: data) else {
            return KeepAwakeConfig()
        }
        return decoded
    }
}

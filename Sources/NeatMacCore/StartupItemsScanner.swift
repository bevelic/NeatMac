import Foundation

public enum StartupItemScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case userLaunchAgent
    case systemLaunchAgent
    case systemLaunchDaemon

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .userLaunchAgent:
            return L10n.t("用户启动代理 (~/Library/LaunchAgents)", "User Launch Agents (~/Library/LaunchAgents)")
        case .systemLaunchAgent:
            return L10n.t("全局启动代理 (/Library/LaunchAgents)", "Global Launch Agents (/Library/LaunchAgents)")
        case .systemLaunchDaemon:
            return L10n.t("系统守护进程 (/Library/LaunchDaemons)", "System Launch Daemons (/Library/LaunchDaemons)")
        }
    }

    public var shortTitle: String {
        switch self {
        case .userLaunchAgent: return L10n.t("用户代理", "User Agent")
        case .systemLaunchAgent: return L10n.t("全局代理", "Global Agent")
        case .systemLaunchDaemon: return L10n.t("系统守护", "Daemon")
        }
    }

    public var isUserEditable: Bool {
        self == .userLaunchAgent
    }
}

public struct StartupItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let displayName: String
    public let scope: StartupItemScope
    public let plistURL: URL
    public let executablePath: String?
    public let executableExists: Bool
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let isEnabled: Bool
    public let isAppleProtected: Bool

    public init(
        label: String,
        displayName: String,
        scope: StartupItemScope,
        plistURL: URL,
        executablePath: String?,
        executableExists: Bool,
        runAtLoad: Bool,
        keepAlive: Bool,
        isEnabled: Bool,
        isAppleProtected: Bool
    ) {
        let standardized = plistURL.standardizedFileURL
        self.id = standardized.path
        self.label = label
        self.displayName = displayName
        self.scope = scope
        self.plistURL = standardized
        self.executablePath = executablePath
        self.executableExists = executableExists
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.isEnabled = isEnabled
        self.isAppleProtected = isAppleProtected
    }

    public var isOrphaned: Bool {
        executablePath != nil && !executableExists
    }
}

public final class StartupItemsScanner: @unchecked Sendable {
    private let homeDirectory: URL
    private let systemLibraryDirectory: URL
    private let safetyPolicy: SafetyPolicy

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemLibraryDirectory: URL = URL(fileURLWithPath: "/Library", isDirectory: true),
        safetyPolicy: SafetyPolicy = SafetyPolicy()
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.systemLibraryDirectory = systemLibraryDirectory.standardizedFileURL
        self.safetyPolicy = safetyPolicy
    }

    public func scanAll() -> [StartupItem] {
        let sources: [(URL, StartupItemScope)] = [
            (homeDirectory.appendingPathComponent("Library/LaunchAgents", isDirectory: true), .userLaunchAgent),
            (systemLibraryDirectory.appendingPathComponent("LaunchAgents", isDirectory: true), .systemLaunchAgent),
            (systemLibraryDirectory.appendingPathComponent("LaunchDaemons", isDirectory: true), .systemLaunchDaemon)
        ]

        var items: [StartupItem] = []
        let fm = FileManager.default

        for (dirURL, scope) in sources {
            guard let files = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for fileURL in files where fileURL.pathExtension.lowercased() == "plist" {
                if let item = parsePlist(at: fileURL, scope: scope) {
                    items.append(item)
                }
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.scope != rhs.scope {
                let order: [StartupItemScope] = [.userLaunchAgent, .systemLaunchAgent, .systemLaunchDaemon]
                return (order.firstIndex(of: lhs.scope) ?? 0) < (order.firstIndex(of: rhs.scope) ?? 0)
            }
            if lhs.isEnabled != rhs.isEnabled {
                return lhs.isEnabled && !rhs.isEnabled
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    public func parsePlist(at url: URL, scope: StartupItemScope) -> StartupItem? {
        guard let data = try? Data(contentsOf: url),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dict = raw as? [String: Any] else {
            return nil
        }

        let label = (dict["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? url.deletingPathExtension().lastPathComponent
        let isApple = safetyPolicy.isProtectedIdentifier(label) || label.lowercased().hasPrefix("com.apple.")

        let executablePath: String?
        if let args = dict["ProgramArguments"] as? [String], let first = args.first, !first.isEmpty {
            executablePath = first
        } else if let program = dict["Program"] as? String, !program.isEmpty {
            executablePath = program
        } else {
            executablePath = nil
        }

        let executableExists: Bool
        if let path = executablePath {
            executableExists = FileManager.default.fileExists(atPath: path)
        } else {
            executableExists = true
        }

        let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
        let keepAlive: Bool
        if let b = dict["KeepAlive"] as? Bool {
            keepAlive = b
        } else if dict["KeepAlive"] is [String: Any] {
            keepAlive = true
        } else {
            keepAlive = false
        }

        let disabled = (dict["Disabled"] as? Bool) ?? false
        let displayName = Self.humanReadableName(label: label, executablePath: executablePath)

        return StartupItem(
            label: label,
            displayName: displayName,
            scope: scope,
            plistURL: url,
            executablePath: executablePath,
            executableExists: executableExists,
            runAtLoad: runAtLoad,
            keepAlive: keepAlive,
            isEnabled: !disabled,
            isAppleProtected: isApple
        )
    }

    /// Enables or disables a user LaunchAgent by updating its `Disabled` key and invoking `launchctl`.
    public func setUserAgentEnabled(_ enabled: Bool, item: StartupItem) throws {
        guard item.scope == .userLaunchAgent, !item.isAppleProtected else {
            throw NSError(
                domain: "NeatMac.StartupItems",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("仅支持直接切换非 Apple 的用户级 LaunchAgents。", "Only non-Apple user LaunchAgents can be toggled directly.")]
            )
        }

        let data = try Data(contentsOf: item.plistURL)
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard var dict = try PropertyListSerialization.propertyList(from: data, options: [], format: &format) as? [String: Any] else {
            throw NSError(
                domain: "NeatMac.StartupItems",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("无法解析 plist 配置文件。", "Unable to parse plist configuration.")]
            )
        }

        dict["Disabled"] = !enabled
        let updatedData = try PropertyListSerialization.data(fromPropertyList: dict, format: format, options: 0)
        try updatedData.write(to: item.plistURL, options: .atomic)

        // Best-effort launchctl sync for current GUI user domain
        let uid = getuid()
        let domain = "gui/\(uid)"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        if enabled {
            process.arguments = ["enable", "\(domain)/\(item.label)"]
        } else {
            process.arguments = ["disable", "\(domain)/\(item.label)"]
        }
        try? process.run()
        process.waitUntilExit()

        let bootProcess = Process()
        bootProcess.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        bootProcess.arguments = enabled
            ? ["bootstrap", domain, item.plistURL.path]
            : ["bootout", domain, item.plistURL.path]
        try? bootProcess.run()
        bootProcess.waitUntilExit()
    }

    private static func humanReadableName(label: String, executablePath: String?) -> String {
        if let path = executablePath {
            let components = path.split(separator: "/")
            if let appComponent = components.first(where: { $0.lowercased().hasSuffix(".app") }) {
                return String(appComponent.dropLast(4))
            }
        }
        let parts = label.split(separator: ".")
        if parts.count >= 2 {
            let candidate = parts.dropFirst().joined(separator: " ")
            return candidate
        }
        return label
    }
}

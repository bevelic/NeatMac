import AppKit
import Foundation
import ServiceManagement

public enum FullDiskAccessStatus: Sendable, Equatable {
    case granted
    case denied
    case unknown

    public var isGranted: Bool { self == .granted }
}

public enum LaunchAtLoginStatus: Sendable, Equatable {
    case enabled
    case disabled
    case requiresApproval
    case unavailable

    public var isEnabled: Bool { self == .enabled }
}

/// Inspects and opens macOS system permissions (Full Disk Access, Photos, Login Items)
/// and manages Launch-at-Login via `SMAppService`.
public final class SystemPermissionsService: @unchecked Sendable {
    public init() {}

    /// Heuristic check for macOS Full Disk Access without triggering any user prompt.
    public func checkFullDiskAccess() -> FullDiskAccessStatus {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let protectedProbes: [URL] = [
            home.appendingPathComponent("Library/Safari/CloudTabs.db"),
            home.appendingPathComponent("Library/Safari/Bookmarks.plist"),
            home.appendingPathComponent("Library/Mail"),
            home.appendingPathComponent("Library/Messages"),
            URL(fileURLWithPath: "/Library/Application Support/com.apple.TCC/TCC.db")
        ]

        var sawProtectedTarget = false
        for url in protectedProbes {
            let path = url.path
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir) {
                sawProtectedTarget = true
                if isDir.boolValue {
                    if (try? fm.contentsOfDirectory(atPath: path)) != nil {
                        return .granted
                    }
                } else {
                    let fd = open(path, O_RDONLY)
                    if fd >= 0 {
                        close(fd)
                        return .granted
                    }
                }
            }
        }

        return sawProtectedTarget ? .denied : .unknown
    }

    /// Resets stale TCC Full Disk Access entries for this app's bundle identifier
    /// (useful after an ad-hoc signed update changes the binary CDHash) and opens System Settings.
    @MainActor
    @discardableResult
    public static func resetFullDiskAccessAndOpenSettings() -> Bool {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.neatmac.app"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "SystemPolicyAllFiles", bundleID]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        var ok = false
        do {
            try process.run()
            process.waitUntilExit()
            ok = (process.terminationStatus == 0)
        } catch {
            ok = false
        }
        openFullDiskAccessSettings()
        return ok
    }

    public func launchAtLoginStatus() -> LaunchAtLoginStatus {
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .notRegistered, .notFound:
            return .disabled
        case .requiresApproval:
            return .requiresApproval
        @unknown default:
            return .unavailable
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    @MainActor
    public static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public static func openPhotosPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    public static func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

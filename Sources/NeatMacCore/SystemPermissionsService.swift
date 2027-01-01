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

    /// Resets stale TCC Full Disk Access entries for this app's bundle identifier,
    /// opens System Settings -> Full Disk Access, and reveals the app bundle in Finder
    /// so the user can toggle or drag it in with minimal steps.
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
        revealCurrentAppInFinder()
        openFullDiskAccessSettings()
        return ok
    }

    /// Reveals the running NeatMac.app bundle in Finder (falls back to /Applications/NeatMac.app).
    @MainActor
    public static func revealCurrentAppInFinder() {
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "app" {
            NSWorkspace.shared.activateFileViewerSelecting([bundleURL])
            return
        }
        let installedURL = URL(fileURLWithPath: "/Applications/NeatMac.app")
        if FileManager.default.fileExists(atPath: installedURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([installedURL])
        }
    }

    /// Relaunches NeatMac cleanly so newly granted macOS TCC permissions take effect immediately.
    @MainActor
    public static func relaunchApplication() {
        let bundleURL: URL = {
            if Bundle.main.bundleURL.pathExtension == "app" {
                return Bundle.main.bundleURL
            }
            return URL(fileURLWithPath: "/Applications/NeatMac.app")
        }()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", bundleURL.path]
        try? process.run()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            NSApp.terminate(nil)
        }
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
        openPrivacySubpane(anchor: "Privacy_AllFiles")
    }

    @MainActor
    public static func openPhotosPrivacySettings() {
        openPrivacySubpane(anchor: "Privacy_Photos")
    }

    /// Uses the modern PrivacySecurity extension URL scheme and re-dispatches once after
    /// System Settings cold-starts (works around macOS dropping sub-pane anchors on cold launch).
    @MainActor
    private static func openPrivacySubpane(anchor: String) {
        let primaryURL = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")
        let fallbackURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
        guard let url = primaryURL ?? fallbackURL else { return }

        let settingsWasRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.systempreferences"
        }

        NSWorkspace.shared.open(url)
        if !settingsWasRunning {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    @MainActor
    public static func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

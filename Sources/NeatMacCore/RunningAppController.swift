import AppKit
import Foundation

public struct RunningAppController: Sendable {
    public init() {}

    @MainActor
    public func runningBundleIdentifiers() -> Set<String> {
        let apps = NSWorkspace.shared.runningApplications
        return Set(apps.compactMap { $0.bundleIdentifier?.lowercased() })
    }

    @MainActor
    public func isAppRunning(bundleIdentifier: String, bundleURL: URL? = nil) -> Bool {
        let lowerID = bundleIdentifier.lowercased()
        let standardizedPath = bundleURL?.standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.contains { running in
            if !lowerID.isEmpty, running.bundleIdentifier?.lowercased() == lowerID {
                return true
            }
            if let standardizedPath, running.bundleURL?.standardizedFileURL.path == standardizedPath {
                return true
            }
            return false
        }
    }

    /// Attempts to gracefully quit all running instances of the app and waits up to `timeout`.
    @MainActor
    public func quitApp(bundleIdentifier: String, bundleURL: URL? = nil, force: Bool = false, timeout: TimeInterval = 4.0) async -> Bool {
        let lowerID = bundleIdentifier.lowercased()
        let standardizedPath = bundleURL?.standardizedFileURL.path

        let targets = NSWorkspace.shared.runningApplications.filter { running in
            if !lowerID.isEmpty, running.bundleIdentifier?.lowercased() == lowerID {
                return true
            }
            if let standardizedPath, running.bundleURL?.standardizedFileURL.path == standardizedPath {
                return true
            }
            return false
        }

        guard !targets.isEmpty else { return true }

        for app in targets {
            if force {
                _ = app.forceTerminate()
            } else {
                _ = app.terminate()
            }
        }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isAppRunning(bundleIdentifier: bundleIdentifier, bundleURL: bundleURL) {
                return true
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }

        return !isAppRunning(bundleIdentifier: bundleIdentifier, bundleURL: bundleURL)
    }

    @MainActor
    public static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url.standardizedFileURL])
    }

    @MainActor
    public static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

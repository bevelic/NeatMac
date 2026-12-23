import Foundation

public enum UpdateInstallPhase: Sendable {
    case idle
    case downloading(receivedBytes: Int64, totalBytes: Int64, fraction: Double)
    case extracting
    case readyToInstall(appURL: URL, stagingDirectory: URL)
    case installing
    case failed(String)
}

/// Downloads a GitHub Release archive (`.zip` preferred, `.dmg` fallback) with real-time progress,
/// extracts and validates `NeatMac.app`, and performs atomic in-place replacement + relaunch.
public final class AppUpdateInstaller: NSObject, @unchecked Sendable {
    private let lock = NSLock()
    private var activeSession: URLSession?
    private var activeTask: URLSessionDownloadTask?
    private var progressHandler: (@Sendable (UpdateInstallPhase) -> Void)?
    private var completionContinuation: CheckedContinuation<URL, Error>?

    public override init() {
        super.init()
    }

    public func cancelDownload() {
        lock.lock()
        let task = activeTask
        let session = activeSession
        activeTask = nil
        activeSession = nil
        lock.unlock()

        task?.cancel()
        session?.invalidateAndCancel()
    }

    /// Downloads the update archive with live progress and extracts `NeatMac.app` into a staging directory.
    public func downloadAndPrepare(
        info: AppUpdateInfo,
        onPhase: @escaping @Sendable (UpdateInstallPhase) -> Void
    ) async throws -> (appURL: URL, stagingDirectory: URL) {
        // Prefer .zip for fast, clean extraction without DMG mount overhead; fall back to .dmg.
        let downloadURL: URL
        let isZip: Bool
        if let zipURL = info.zipDownloadURL {
            downloadURL = zipURL
            isZip = true
        } else if let dmgURL = info.dmgDownloadURL {
            downloadURL = dmgURL
            isZip = false
        } else {
            throw UpdateInstallerError.noDownloadableAsset
        }

        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeatMac-Update-\(info.version)-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        onPhase(.downloading(receivedBytes: 0, totalBytes: 0, fraction: 0))

        let downloadedTempFile = try await downloadFile(from: downloadURL, onPhase: onPhase)
        let archiveFile = stagingDir.appendingPathComponent(isZip ? "update.zip" : "update.dmg")
        try? FileManager.default.removeItem(at: archiveFile)
        try FileManager.default.moveItem(at: downloadedTempFile, to: archiveFile)

        onPhase(.extracting)

        let extractedAppURL: URL
        if isZip {
            extractedAppURL = try extractAppFromZip(archiveFile, into: stagingDir)
        } else {
            extractedAppURL = try extractAppFromDMG(archiveFile, into: stagingDir)
        }

        try validateExtractedApp(at: extractedAppURL)
        onPhase(.readyToInstall(appURL: extractedAppURL, stagingDirectory: stagingDir))
        return (extractedAppURL, stagingDir)
    }

    /// Resolves the destination `.app` bundle path, avoiding read-only App Translocation or mounted DMG paths.
    public static func resolveInstallTargetURL(currentBundleURL: URL) -> URL {
        let path = currentBundleURL.standardizedFileURL.path
        let isAppBundle = currentBundleURL.pathExtension.lowercased() == "app"
        let isTranslocated = path.contains("/AppTranslocation/")
        let isMountedVolume = path.hasPrefix("/Volumes/")
        if isAppBundle && !isTranslocated && !isMountedVolume {
            return currentBundleURL.standardizedFileURL
        }
        return URL(fileURLWithPath: "/Applications/NeatMac.app", isDirectory: true)
    }

    /// Launches a detached helper script that waits for `currentPID` to exit (terminating it if needed),
    /// replaces `targetAppURL` with `newAppURL`, strips quarantine xattrs, and relaunches the new app.
    public func launchInstallAndRelaunch(
        newAppURL: URL,
        stagingDirectory: URL,
        targetAppURL: URL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        let fm = FileManager.default
        let targetParent = targetAppURL.deletingLastPathComponent()
        let isDirectWritable = fm.isWritableFile(atPath: targetParent.path)
            && (!fm.fileExists(atPath: targetAppURL.path) || fm.isWritableFile(atPath: targetAppURL.path))

        if isDirectWritable {
            let scriptURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("neatmac-apply-update-\(UUID().uuidString.prefix(8)).sh")

            let script = """
            #!/bin/bash
            set -e
            PID="$1"
            NEW_APP="$2"
            TARGET_APP="$3"
            STAGE_DIR="$4"

            for _ in $(seq 1 40); do
              kill -0 "$PID" 2>/dev/null || break
              sleep 0.15
            done

            if kill -0 "$PID" 2>/dev/null; then
              kill -TERM "$PID" 2>/dev/null || true
              for _ in $(seq 1 20); do
                kill -0 "$PID" 2>/dev/null || break
                sleep 0.1
              done
              if kill -0 "$PID" 2>/dev/null; then
                kill -KILL "$PID" 2>/dev/null || true
                sleep 0.2
              fi
            fi

            /usr/bin/xattr -dr com.apple.quarantine "$NEW_APP" 2>/dev/null || true
            /bin/rm -rf "$TARGET_APP"
            /bin/mv "$NEW_APP" "$TARGET_APP"
            /usr/bin/open "$TARGET_APP"
            /bin/rm -rf "$STAGE_DIR" "$0"
            """

            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [
                scriptURL.path,
                String(currentPID),
                newAppURL.standardizedFileURL.path,
                targetAppURL.standardizedFileURL.path,
                stagingDirectory.standardizedFileURL.path
            ]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
        } else {
            // Target directory requires administrator authorization (e.g. standard user replacing /Applications/NeatMac.app)
            let qNew = shellSingleQuote(newAppURL.standardizedFileURL.path)
            let qTarget = shellSingleQuote(targetAppURL.standardizedFileURL.path)
            let qStage = shellSingleQuote(stagingDirectory.standardizedFileURL.path)
            let cmd = "/usr/bin/xattr -dr com.apple.quarantine \(qNew) 2>/dev/null || true; /bin/rm -rf \(qTarget) && /bin/mv \(qNew) \(qTarget) && /bin/rm -rf \(qStage)"
            let appleScript = """
            do shell script "\(escapeForAppleScript(cmd))" with administrator privileges with prompt "NeatMac 需要管理员权限以安装新版本。"
            """
            let osascript = Process()
            osascript.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            osascript.arguments = ["-e", appleScript]
            try osascript.run()
            osascript.waitUntilExit()
            guard osascript.terminationStatus == 0 else {
                throw UpdateInstallerError.installFailed("管理员授权已取消或替换失败")
            }

            // Wait for the old process to fully exit before launching the newly installed app
            let relaunchScriptURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("neatmac-relaunch-\(UUID().uuidString.prefix(8)).sh")
            let relaunchScript = """
            #!/bin/bash
            PID="$1"
            TARGET_APP="$2"

            for _ in $(seq 1 40); do
              kill -0 "$PID" 2>/dev/null || break
              sleep 0.15
            done

            if kill -0 "$PID" 2>/dev/null; then
              kill -TERM "$PID" 2>/dev/null || true
              for _ in $(seq 1 20); do
                kill -0 "$PID" 2>/dev/null || break
                sleep 0.1
              done
              if kill -0 "$PID" 2>/dev/null; then
                kill -KILL "$PID" 2>/dev/null || true
                sleep 0.2
              fi
            fi

            /usr/bin/open "$TARGET_APP"
            /bin/rm -f "$0"
            """
            try relaunchScript.write(to: relaunchScriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: relaunchScriptURL.path)

            let relaunchProc = Process()
            relaunchProc.executableURL = URL(fileURLWithPath: "/bin/bash")
            relaunchProc.arguments = [
                relaunchScriptURL.path,
                String(currentPID),
                targetAppURL.standardizedFileURL.path
            ]
            relaunchProc.standardInput = FileHandle.nullDevice
            relaunchProc.standardOutput = FileHandle.nullDevice
            relaunchProc.standardError = FileHandle.nullDevice
            try relaunchProc.run()
        }
    }

    // MARK: - Private Download & Extract

    private func downloadFile(
        from url: URL,
        onPhase: @escaping @Sendable (UpdateInstallPhase) -> Void
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 600
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)

            var request = URLRequest(url: url)
            request.setValue("NeatMac-Updater", forHTTPHeaderField: "User-Agent")
            let task = session.downloadTask(with: request)

            lock.lock()
            self.activeSession = session
            self.activeTask = task
            self.progressHandler = onPhase
            self.completionContinuation = continuation
            lock.unlock()

            task.resume()
        }
    }

    private func extractAppFromZip(_ zipURL: URL, into stagingDir: URL) throws -> URL {
        let extractDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zipURL.path, extractDir.path]
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw UpdateInstallerError.extractionFailed("解压 ZIP 安装包失败")
        }

        return try locateAppBundle(in: extractDir)
    }

    private func extractAppFromDMG(_ dmgURL: URL, into stagingDir: URL) throws -> URL {
        let mountDir = stagingDir.appendingPathComponent("mount", isDirectory: true)
        let copyDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: copyDir, withIntermediateDirectories: true)

        let attach = Process()
        attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attach.arguments = ["attach", dmgURL.path, "-nobrowse", "-quiet", "-mountpoint", mountDir.path]
        try attach.run()
        attach.waitUntilExit()

        guard attach.terminationStatus == 0 else {
            throw UpdateInstallerError.extractionFailed("挂载 DMG 镜像失败")
        }

        defer {
            let detach = Process()
            detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            detach.arguments = ["detach", mountDir.path, "-quiet", "-force"]
            try? detach.run()
            detach.waitUntilExit()
        }

        let mountedApp = try locateAppBundle(in: mountDir)
        let copiedApp = copyDir.appendingPathComponent(mountedApp.lastPathComponent, isDirectory: true)
        try FileManager.default.copyItem(at: mountedApp, to: copiedApp)
        return copiedApp
    }

    private func locateAppBundle(in directory: URL) throws -> URL {
        let children = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        if let app = children.first(where: { $0.pathExtension.lowercased() == "app" }) {
            return app
        }
        throw UpdateInstallerError.extractionFailed("安装包内未找到 .app 应用程序")
    }

    private func validateExtractedApp(at appURL: URL) throws {
        let infoPlist = appURL.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: infoPlist) as? [String: Any],
              let bundleID = dict["CFBundleIdentifier"] as? String,
              bundleID == "com.neatmac.app" else {
            throw UpdateInstallerError.invalidBundle("下载的应用包校验失败（Bundle ID 不匹配）")
        }
    }

    private func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func escapeForAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}

extension AppUpdateInstaller: URLSessionDownloadDelegate {
    public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        lock.lock()
        let handler = progressHandler
        lock.unlock()

        let fraction: Double = totalBytesExpectedToWrite > 0
            ? min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
            : 0
        handler?(.downloading(
            receivedBytes: totalBytesWritten,
            totalBytes: totalBytesExpectedToWrite,
            fraction: fraction
        ))
    }

    public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Move out of URLSession's ephemeral location before returning from delegate callback
        let persistentTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("neatmac-dl-\(UUID().uuidString).tmp")
        do {
            try FileManager.default.moveItem(at: location, to: persistentTemp)
            finishContinuation(with: .success(persistentTemp))
        } catch {
            finishContinuation(with: .failure(error))
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finishContinuation(with: .failure(error))
        }
    }

    private func finishContinuation(with result: Result<URL, Error>) {
        lock.lock()
        let cont = completionContinuation
        let session = activeSession
        completionContinuation = nil
        activeTask = nil
        activeSession = nil
        progressHandler = nil
        lock.unlock()

        session?.finishTasksAndInvalidate()
        cont?.resume(with: result)
    }
}

public enum UpdateInstallerError: LocalizedError, Sendable {
    case noDownloadableAsset
    case extractionFailed(String)
    case invalidBundle(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noDownloadableAsset:
            return "当前版本未附带可自动安装的 .zip 或 .dmg，请前往 GitHub Releases 手动下载。"
        case .extractionFailed(let msg):
            return msg
        case .invalidBundle(let msg):
            return msg
        case .installFailed(let msg):
            return msg
        }
    }
}

import Foundation

public struct PrivilegedDeletionResult: Sendable {
    public let succeededURLs: [URL]
    public let freedBytes: Int64
    public let failures: [DeletionFailure]
    public let userCancelled: Bool

    public init(
        succeededURLs: [URL],
        freedBytes: Int64,
        failures: [DeletionFailure],
        userCancelled: Bool = false
    ) {
        self.succeededURLs = succeededURLs
        self.freedBytes = freedBytes
        self.failures = failures
        self.userCancelled = userCancelled
    }
}

/// Executes batched administrator-authorized deletion using macOS's native authorization dialog
/// (`osascript` `do shell script ... with administrator privileges`), strictly gated by `SafetyPolicy`.
public struct PrivilegedDeletionHelper: Sendable {
    public let safetyPolicy: SafetyPolicy

    public init(safetyPolicy: SafetyPolicy = SafetyPolicy()) {
        self.safetyPolicy = safetyPolicy
    }

    public func deleteWithAdminPrivileges(
        urls: [URL],
        exclusions: ExclusionStore? = nil,
        runningBundleIDs: Set<String> = []
    ) -> PrivilegedDeletionResult {
        let fm = FileManager.default
        var approved: [(url: URL, size: Int64)] = []
        var failures: [DeletionFailure] = []

        let uniqueURLs = Array(Set(urls.map { $0.standardizedFileURL }))
            .sorted { $0.path.count > $1.path.count }

        for url in uniqueURLs {
            guard fm.fileExists(atPath: url.path) else { continue }
            let check = safetyPolicy.canDeleteWithAdminPrivilege(
                url,
                exclusions: exclusions,
                runningBundleIDs: runningBundleIDs
            )
            if !check.allowed {
                failures.append(DeletionFailure(url: url, reason: check.reason ?? "受安全策略保护，禁止提权删除"))
                continue
            }
            if url.path.contains("\0") || url.path.contains("\n") {
                failures.append(DeletionFailure(url: url, reason: "路径包含非法字符，已跳过"))
                continue
            }
            approved.append((url, FileSizeCalculator.size(of: url)))
        }

        guard !approved.isEmpty else {
            return PrivilegedDeletionResult(succeededURLs: [], freedBytes: 0, failures: failures)
        }

        // Build single batched shell command so macOS only prompts for password/Touch ID once.
        let quotedPaths = approved.map { shellSingleQuote($0.url.path) }.joined(separator: " ")
        let shellCommand = "/bin/rm -rf -- \(quotedPaths)"
        let appleScriptSource = """
        do shell script "\(escapeForAppleScriptDoubleQuotes(shellCommand))" with administrator privileges with prompt "NeatMac 需要管理员权限以清理受权限保护的残留文件或系统级关联文件。"
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScriptSource]

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        process.standardOutput = Pipe()

        var scriptError = ""
        do {
            try process.run()
            process.waitUntilExit()
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            scriptError = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        } catch {
            scriptError = error.localizedDescription
        }

        let userCancelled = scriptError.contains("(-128)") || scriptError.lowercased().contains("user canceled")

        var succeeded: [URL] = []
        var freedBytes: Int64 = 0

        for item in approved {
            if !fm.fileExists(atPath: item.url.path) {
                succeeded.append(item.url)
                freedBytes += item.size
            } else {
                let reason = userCancelled
                    ? "已取消管理员授权"
                    : (scriptError.isEmpty ? "管理员权限删除失败（可能受 SIP 系统完整性保护）" : scriptError)
                failures.append(DeletionFailure(url: item.url, reason: reason))
            }
        }

        return PrivilegedDeletionResult(
            succeededURLs: succeeded,
            freedBytes: freedBytes,
            failures: failures,
            userCancelled: userCancelled
        )
    }

    private func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func escapeForAppleScriptDoubleQuotes(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}

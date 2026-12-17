import Foundation

public struct DeletionEngine: Sendable {
    public let safetyPolicy: SafetyPolicy
    public let privilegedHelper: PrivilegedDeletionHelper

    public init(safetyPolicy: SafetyPolicy = SafetyPolicy()) {
        self.safetyPolicy = safetyPolicy
        self.privilegedHelper = PrivilegedDeletionHelper(safetyPolicy: safetyPolicy)
    }

    public func delete(
        urls: [URL],
        mode: DeletionMode,
        exclusions: ExclusionStore? = nil,
        runningBundleIDs: Set<String> = [],
        allowAdminFallback: Bool = false,
        onProgress: (@Sendable (DeletionProgress) -> Void)? = nil
    ) -> DeletionSummary {
        let targets = urls.map { DeletionTarget(url: $0, knownSize: nil) }
        return delete(
            targets: targets,
            mode: mode,
            exclusions: exclusions,
            runningBundleIDs: runningBundleIDs,
            allowAdminFallback: allowAdminFallback,
            onProgress: onProgress
        )
    }

    public func delete(
        targets: [DeletionTarget],
        mode: DeletionMode,
        exclusions: ExclusionStore? = nil,
        runningBundleIDs: Set<String> = [],
        allowAdminFallback: Bool = false,
        onProgress: (@Sendable (DeletionProgress) -> Void)? = nil
    ) -> DeletionSummary {
        let fm = FileManager.default
        var succeeded: [URL] = []
        var failures: [DeletionFailure] = []
        var skippedManual: [URL] = []
        var adminCandidates: [URL] = []
        var freedBytes: Int64 = 0

        // Deduplicate by path (keeping largest knownSize if duplicated) & sort deepest paths first
        var deduped: [String: DeletionTarget] = [:]
        for target in targets {
            let key = target.url.path
            if let existing = deduped[key] {
                if (target.knownSize ?? 0) > (existing.knownSize ?? 0) {
                    deduped[key] = target
                }
            } else {
                deduped[key] = target
            }
        }
        let orderedTargets = deduped.values.sorted { $0.url.path.count > $1.url.path.count }
        let totalCount = orderedTargets.count
        let totalKnownBytes = orderedTargets.reduce(Int64(0)) { $0 + max(0, $1.knownSize ?? 0) }
        var processedCount = 0

        for target in orderedTargets {
            let url = target.url
            onProgress?(DeletionProgress(
                phase: .deleting,
                completedCount: processedCount,
                totalCount: totalCount,
                freedBytes: freedBytes,
                totalBytes: max(totalKnownBytes, freedBytes),
                currentItemName: url.lastPathComponent,
                mode: mode
            ))

            guard fm.fileExists(atPath: url.path) else {
                processedCount += 1
                continue
            }

            let check = safetyPolicy.canAutomaticallyDelete(
                url,
                exclusions: exclusions,
                runningBundleIDs: runningBundleIDs
            )
            if !check.allowed {
                if safetyPolicy.isSystemManagedPath(url) || !safetyPolicy.isUserWritable(url) {
                    if allowAdminFallback && safetyPolicy.canDeleteWithAdminPrivilege(
                        url,
                        exclusions: exclusions,
                        runningBundleIDs: runningBundleIDs
                    ).allowed {
                        adminCandidates.append(url)
                    } else {
                        skippedManual.append(url)
                        processedCount += 1
                    }
                } else {
                    failures.append(DeletionFailure(url: url, reason: check.reason ?? "受安全策略保护，已跳过"))
                    processedCount += 1
                }
                continue
            }

            // Reuse known size from scan to avoid slow redundant directory traversal on multi-GB folders
            let itemSize = target.knownSize ?? FileSizeCalculator.size(of: url)

            do {
                let effectiveMode: DeletionMode = safetyPolicy.isInsideTrash(url) ? .permanentDelete : mode
                switch effectiveMode {
                case .moveToTrash:
                    var resultingURL: NSURL?
                    try fm.trashItem(at: url, resultingItemURL: &resultingURL)
                case .permanentDelete:
                    try fm.removeItem(at: url)
                }
                succeeded.append(url)
                freedBytes += itemSize
                processedCount += 1
            } catch {
                if isPermissionError(error) {
                    if allowAdminFallback {
                        adminCandidates.append(url)
                    } else {
                        failures.append(DeletionFailure(url: url, reason: error.localizedDescription))
                        processedCount += 1
                    }
                } else {
                    failures.append(DeletionFailure(url: url, reason: error.localizedDescription))
                    processedCount += 1
                }
            }

            onProgress?(DeletionProgress(
                phase: .deleting,
                completedCount: processedCount,
                totalCount: totalCount,
                freedBytes: freedBytes,
                totalBytes: max(totalKnownBytes, freedBytes),
                currentItemName: url.lastPathComponent,
                mode: mode
            ))
        }

        var usedAdmin = false
        var permissionBlocked: [URL] = []

        if !adminCandidates.isEmpty {
            usedAdmin = true
            onProgress?(DeletionProgress(
                phase: .awaitingAdmin,
                completedCount: processedCount,
                totalCount: totalCount,
                freedBytes: freedBytes,
                totalBytes: max(totalKnownBytes, freedBytes),
                currentItemName: "等待管理员授权清理 \(adminCandidates.count) 个受保护项目…",
                mode: mode
            ))

            let adminResult = privilegedHelper.deleteWithAdminPrivileges(
                urls: adminCandidates,
                exclusions: exclusions,
                runningBundleIDs: runningBundleIDs
            )
            succeeded.append(contentsOf: adminResult.succeededURLs)
            freedBytes += adminResult.freedBytes
            failures.append(contentsOf: adminResult.failures)
            permissionBlocked = adminResult.failures.map(\.url)
            processedCount = totalCount

            onProgress?(DeletionProgress(
                phase: .deleting,
                completedCount: totalCount,
                totalCount: totalCount,
                freedBytes: freedBytes,
                totalBytes: max(totalKnownBytes, freedBytes),
                currentItemName: "清理完成",
                mode: mode
            ))
        } else {
            permissionBlocked = failures
                .filter { $0.reason.contains("许可") || $0.reason.lowercased().contains("permission") }
                .map(\.url)
        }

        return DeletionSummary(
            succeededURLs: succeeded,
            freedBytes: freedBytes,
            failures: failures,
            skippedManualURLs: skippedManual,
            permissionBlockedURLs: permissionBlocked,
            usedAdminPrivileges: usedAdmin,
            mode: mode
        )
    }

    private func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            if nsError.code == NSFileWriteNoPermissionError || nsError.code == NSFileReadNoPermissionError {
                return true
            }
        }
        if nsError.domain == NSPOSIXErrorDomain {
            if nsError.code == Int(EPERM) || nsError.code == Int(EACCES) {
                return true
            }
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            return isPermissionError(underlying)
        }
        let desc = nsError.localizedDescription.lowercased()
        return desc.contains("permission") || desc.contains("没有访问许可") || desc.contains("operation not permitted")
    }
}

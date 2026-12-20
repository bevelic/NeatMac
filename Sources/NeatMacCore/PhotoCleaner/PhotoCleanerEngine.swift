import Foundation

public struct PhotoScanOutcome: Sendable {
    public let totalScannedPhotos: Int
    public let groups: [SimilarPhotoGroup]
    public let screenshots: [PhotoItem]
    public let blurryPhotos: [PhotoItem]
    public let largeVideos: [PhotoItem]
    public let wasCancelled: Bool

    public init(
        totalScannedPhotos: Int,
        groups: [SimilarPhotoGroup],
        screenshots: [PhotoItem] = [],
        blurryPhotos: [PhotoItem] = [],
        largeVideos: [PhotoItem] = [],
        wasCancelled: Bool
    ) {
        self.totalScannedPhotos = totalScannedPhotos
        self.groups = groups
        self.screenshots = screenshots
        self.blurryPhotos = blurryPhotos
        self.largeVideos = largeVideos
        self.wasCancelled = wasCancelled
    }
}

public final class PhotoCleanerEngine: @unchecked Sendable {
    public let sourceService: PhotoSourceService
    public let imageLoader: PhotoImageLoader
    public let similarityEngine: PhotoSimilarityEngine
    public let llmClient: PhotoVisionLLMClient
    public let cacheStore: PhotoAnalysisCacheStore

    public init(
        sourceService: PhotoSourceService = PhotoSourceService(),
        imageLoader: PhotoImageLoader = PhotoImageLoader(),
        similarityEngine: PhotoSimilarityEngine? = nil,
        llmClient: PhotoVisionLLMClient = PhotoVisionLLMClient(),
        cacheStore: PhotoAnalysisCacheStore = PhotoAnalysisCacheStore()
    ) {
        self.sourceService = sourceService
        self.imageLoader = imageLoader
        self.similarityEngine = similarityEngine ?? PhotoSimilarityEngine(imageLoader: imageLoader)
        self.llmClient = llmClient
        self.cacheStore = cacheStore
    }

    // MARK: - Stage 1 & 2: Scan Source + Local Vision Grouping

    public func scanAndGroup(
        source: PhotoSourceType,
        localFolderURL: URL?,
        options: PhotoScanOptions,
        activeModelName: String?,
        exclusions: ExclusionStore? = nil,
        isCancelled: @escaping @Sendable () -> Bool = { false },
        onProgress: (@Sendable (PhotoScanProgress) -> Void)? = nil
    ) async throws -> PhotoScanOutcome {
        let items: [PhotoItem]
        switch source {
        case .photoLibrary:
            items = try await sourceService.fetchPhotoLibraryItems(
                albumIdentifier: options.albumIdentifier,
                dateRange: options.dateRange,
                includeLargeVideos: options.includeLargeVideos,
                largeVideoMinBytes: options.largeVideoMinBytes,
                isCancelled: isCancelled,
                onProgress: onProgress
            )
        case .localFolder:
            guard let folder = localFolderURL else {
                return PhotoScanOutcome(totalScannedPhotos: 0, groups: [], wasCancelled: false)
            }
            let svc = sourceService
            let includeSub = options.includeSubfolders
            let dateRange = options.dateRange
            let includeVideos = options.includeLargeVideos
            let minVideoBytes = options.largeVideoMinBytes
            items = await Task.detached(priority: .userInitiated) {
                svc.fetchLocalFolderItems(
                    rootURL: folder,
                    includeSubfolders: includeSub,
                    dateRange: dateRange,
                    includeLargeVideos: includeVideos,
                    largeVideoMinBytes: minVideoBytes,
                    exclusions: exclusions,
                    isCancelled: isCancelled,
                    onProgress: onProgress
                )
            }.value
        }

        if isCancelled() {
            return PhotoScanOutcome(totalScannedPhotos: items.count, groups: [], wasCancelled: true)
        }

        let largeVideos = items
            .filter(\.isVideo)
            .sorted { $0.fileSize > $1.fileSize }
        let photoItems = items.filter { !$0.isVideo }
        let screenshots = photoItems
            .filter(\.isScreenshot)
            .sorted { $0.creationDate > $1.creationDate }

        let simEngine = similarityEngine
        let analysis = await Task.detached(priority: .userInitiated) {
            simEngine.analyzePhotos(
                items: photoItems,
                options: options,
                isCancelled: isCancelled,
                onProgress: onProgress
            )
        }.value

        if isCancelled() {
            return PhotoScanOutcome(totalScannedPhotos: items.count, groups: [], wasCancelled: true)
        }

        var groups = analysis.groups

        // Attach cached AI evaluations for the currently selected model (if any)
        if let modelName = activeModelName, !modelName.isEmpty {
            for idx in groups.indices {
                if let cached = cacheStore.result(for: groups[idx].id, model: modelName) {
                    groups[idx].aiResult = cached
                }
            }
        }

        return PhotoScanOutcome(
            totalScannedPhotos: items.count,
            groups: groups,
            screenshots: screenshots,
            blurryPhotos: analysis.blurryPhotos,
            largeVideos: largeVideos,
            wasCancelled: false
        )
    }

    // MARK: - Pre-flight AI Usage Estimate

    public func estimateAIBatch(
        groups: [SimilarPhotoGroup],
        profile: PhotoAIProfile,
        options: PhotoScanOptions,
        forceReanalyze: Bool = false
    ) -> PhotoAIBatchEstimate {
        var cachedCount = 0
        var pendingGroups = 0
        var pendingPhotos = 0

        for group in groups {
            if !forceReanalyze, cacheStore.result(for: group.id, model: profile.model) != nil {
                cachedCount += 1
            } else {
                pendingGroups += 1
                pendingPhotos += group.photos.count
            }
        }

        let preset = options.analysisResolutionPreset
        let avgBytesPerPhoto: Int64
        let estTokensPerPhoto: Int
        switch preset {
        case .economy:
            avgBytesPerPhoto = 95_000
            estTokensPerPhoto = 520
        case .standard:
            avgBytesPerPhoto = 240_000
            estTokensPerPhoto = 1100
        case .original:
            avgBytesPerPhoto = 1_400_000
            estTokensPerPhoto = 2200
        }

        let estimatedPayloadBytes = Int64(pendingPhotos) * avgBytesPerPhoto
        let estimatedPromptTokens = pendingGroups * 320 + pendingPhotos * estTokensPerPhoto

        return PhotoAIBatchEstimate(
            totalGroups: groups.count,
            cachedGroups: cachedCount,
            pendingGroups: pendingGroups,
            pendingPhotoCount: pendingPhotos,
            estimatedPayloadBytes: estimatedPayloadBytes,
            estimatedPromptTokens: estimatedPromptTokens,
            resolutionLabel: preset.shortTitle
        )
    }

    // MARK: - Stage 3: Single Group AI Evaluation

    public func analyzeGroup(
        _ group: SimilarPhotoGroup,
        profile: PhotoAIProfile,
        apiKey: String,
        options: PhotoScanOptions,
        forceReanalyze: Bool = false
    ) async throws -> PhotoGroupAIResult {
        if !forceReanalyze, let cached = cacheStore.result(for: group.id, model: profile.model) {
            return cached
        }

        let payloads = await buildImagePayloads(for: group, options: options)
        let result = try await llmClient.evaluateGroup(
            payloads: payloads,
            profile: profile,
            apiKey: apiKey
        )
        cacheStore.save(result, for: group.id, model: profile.model)
        return result
    }

    // MARK: - Stage 3: Batch AI Evaluation with Bounded Concurrency

    public func analyzeGroups(
        _ groups: [SimilarPhotoGroup],
        profile: PhotoAIProfile,
        apiKey: String,
        options: PhotoScanOptions,
        forceReanalyze: Bool = false,
        isCancelled: @escaping @Sendable () -> Bool = { false },
        onGroupUpdated: @escaping @Sendable (String, PhotoGroupAIResult?, String?) -> Void,
        onProgress: (@Sendable (PhotoScanProgress) -> Void)? = nil
    ) async {
        let total = groups.count
        guard total > 0 else { return }

        let targetGroups: [SimilarPhotoGroup]
        var alreadyDone = 0

        if forceReanalyze {
            targetGroups = groups
        } else {
            var pending: [SimilarPhotoGroup] = []
            for group in groups {
                if let cached = cacheStore.result(for: group.id, model: profile.model) {
                    alreadyDone += 1
                    onGroupUpdated(group.id, cached, nil)
                } else {
                    pending.append(group)
                }
            }
            targetGroups = pending
        }

        onProgress?(PhotoScanProgress(
            phase: .analyzingWithAI,
            processedCount: alreadyDone,
            totalCount: total,
            groupCount: total,
            detail: alreadyDone > 0
                ? "已命中 \(alreadyDone) 组缓存，正在调用 \(profile.name) 分析剩余 \(targetGroups.count) 组…"
                : "正在调用 \(profile.name) 分析 \(targetGroups.count) 组相似照片…"
        ))

        guard !targetGroups.isEmpty else {
            onProgress?(PhotoScanProgress(
                phase: .completed,
                processedCount: total,
                totalCount: total,
                groupCount: total,
                detail: "全部 \(total) 组已完成分析"
            ))
            return
        }

        let maxConcurrency = max(1, min(6, profile.maxConcurrency))
        let counter = AtomicCounter(initialValue: alreadyDone)

        await withTaskGroup(of: Void.self) { taskGroup in
            var nextIndex = 0

            func enqueueNext() {
                guard nextIndex < targetGroups.count, !isCancelled() else { return }
                let group = targetGroups[nextIndex]
                nextIndex += 1

                taskGroup.addTask { [weak self] in
                    guard let self else { return }
                    if isCancelled() { return }
                    do {
                        let result = try await self.analyzeGroup(
                            group,
                            profile: profile,
                            apiKey: apiKey,
                            options: options,
                            forceReanalyze: forceReanalyze
                        )
                        onGroupUpdated(group.id, result, nil)
                    } catch is CancellationError {
                        return
                    } catch {
                        onGroupUpdated(group.id, nil, error.localizedDescription)
                    }

                    let done = counter.increment()
                    onProgress?(PhotoScanProgress(
                        phase: .analyzingWithAI,
                        processedCount: done,
                        totalCount: total,
                        groupCount: total,
                        detail: "大模型已完成 \(done) / \(total) 组选片"
                    ))
                }
            }

            for _ in 0..<min(maxConcurrency, targetGroups.count) {
                enqueueNext()
            }

            while await taskGroup.next() != nil {
                if isCancelled() {
                    taskGroup.cancelAll()
                    break
                }
                enqueueNext()
            }
        }

        onProgress?(PhotoScanProgress(
            phase: isCancelled() ? .cancelled : .completed,
            processedCount: counter.value,
            totalCount: total,
            groupCount: total,
            detail: isCancelled()
                ? "已停止大模型分析（已完成 \(counter.value) / \(total) 组，进度已自动缓存）"
                : "全部 \(total) 组分析完成"
        ))
    }

    // MARK: - Helpers

    private func buildImagePayloads(
        for group: SimilarPhotoGroup,
        options: PhotoScanOptions
    ) async -> [PhotoImagePayload] {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var payloads: [PhotoImagePayload] = []
        payloads.reserveCapacity(group.photos.count)

        for (offset, photo) in group.photos.enumerated() {
            if let jpegData = await imageLoader.loadJPEGData(
                for: photo,
                maxPixelDimension: options.analysisMaxPixelDimension,
                quality: options.analysisJPEGQuality,
                allowNetwork: true
            ) {
                let timeText = dateFormatter.string(from: photo.creationDate)
                payloads.append(PhotoImagePayload(
                    photoID: photo.id,
                    index: offset + 1,
                    filename: photo.filename,
                    captureTimeText: timeText,
                    resolutionText: photo.resolutionText,
                    isFavorite: photo.isFavorite,
                    jpegData: jpegData
                ))
            }
        }
        return payloads
    }
}

private final class AtomicCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count: Int

    init(initialValue: Int) {
        self.count = initialValue
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    @discardableResult
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}

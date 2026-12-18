import Foundation

public enum PhotoSourceType: String, CaseIterable, Codable, Identifiable, Sendable {
    case photoLibrary = "系统照片图库（含 iCloud）"
    case localFolder = "本地文件夹"

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .photoLibrary: return "系统照片图库"
        case .localFolder: return "本地文件夹"
        }
    }

    public var systemImage: String {
        switch self {
        case .photoLibrary: return "photo.on.rectangle.angled"
        case .localFolder: return "folder.fill"
        }
    }
}

public enum PhotoLibraryAuthStatus: String, Sendable, Equatable {
    case notDetermined
    case authorized
    case limited
    case denied
    case restricted

    public var canReadPhotos: Bool {
        self == .authorized || self == .limited
    }

    public var title: String {
        switch self {
        case .notDetermined: return "尚未授权"
        case .authorized: return "已授权完整访问"
        case .limited: return "已授权部分照片"
        case .denied: return "访问被拒绝"
        case .restricted: return "受系统限制"
        }
    }
}

public enum PhotoSimilarityPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case strict = "严格（几乎同角度连拍）"
    case balanced = "均衡（推荐）"
    case relaxed = "宽松（同场景不同表情）"

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .strict: return "严格"
        case .balanced: return "均衡"
        case .relaxed: return "宽松"
        }
    }

    /// Vision `VNFeaturePrintObservation` distance threshold (smaller = more similar).
    public var distanceThreshold: Float {
        switch self {
        case .strict: return 0.34
        case .balanced: return 0.46
        case .relaxed: return 0.58
        }
    }
}

public enum PhotoTimeWindowOption: Int, CaseIterable, Codable, Identifiable, Sendable {
    case fiveMinutes = 300
    case thirtyMinutes = 1800
    case twentyFourHours = 86400
    case unlimited = 0

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .fiveMinutes: return "5 分钟内"
        case .thirtyMinutes: return "30 分钟内"
        case .twentyFourHours: return "24 小时内"
        case .unlimited: return "不限时间"
        }
    }

    public var seconds: TimeInterval {
        TimeInterval(rawValue)
    }
}

public enum PhotoAnalysisResolutionPreset: Int, CaseIterable, Codable, Identifiable, Sendable {
    case economy = 768
    case standard = 1280
    case original = 0

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .economy: return "省流（768px）"
        case .standard: return "清晰（1280px）"
        case .original: return "原图"
        }
    }

    public var shortTitle: String {
        switch self {
        case .economy: return "省流 768px"
        case .standard: return "清晰 1280px"
        case .original: return "原图"
        }
    }

    public var detail: String {
        switch self {
        case .economy: return "速度最快、Token 消耗最低，适合风景与大特写"
        case .standard: return "兼顾速度与清晰度，推荐日常人像与连拍对比"
        case .original: return "按原图分辨率发送（不缩放），细节最完整，适合多人合影与细微对焦对比，但耗时与 Token 消耗更高"
        }
    }

    public var jpegQuality: Double {
        switch self {
        case .economy: return 0.78
        case .standard: return 0.82
        case .original: return 0.90
        }
    }

    public static func closest(to pixelDimension: Int) -> PhotoAnalysisResolutionPreset {
        if pixelDimension <= 0 { return .original }
        if pixelDimension <= 960 { return .economy }
        if pixelDimension <= 1600 { return .standard }
        return .original
    }
}

public struct PhotoScanOptions: Codable, Hashable, Sendable {
    public var similarityPreset: PhotoSimilarityPreset
    public var timeWindow: PhotoTimeWindowOption
    public var maxGroupSize: Int
    public var includeSubfolders: Bool
    /// Maximum pixel dimension for VLM payloads; `0` means full original resolution (no downscaling).
    public var analysisMaxPixelDimension: Int
    public var analysisJPEGQuality: Double

    public var analysisResolutionPreset: PhotoAnalysisResolutionPreset {
        get { PhotoAnalysisResolutionPreset.closest(to: analysisMaxPixelDimension) }
        set {
            analysisMaxPixelDimension = newValue.rawValue
            analysisJPEGQuality = newValue.jpegQuality
        }
    }

    public init(
        similarityPreset: PhotoSimilarityPreset = .balanced,
        timeWindow: PhotoTimeWindowOption = .thirtyMinutes,
        maxGroupSize: Int = 8,
        includeSubfolders: Bool = true,
        analysisMaxPixelDimension: Int = 768,
        analysisJPEGQuality: Double = 0.78
    ) {
        self.similarityPreset = similarityPreset
        self.timeWindow = timeWindow
        self.maxGroupSize = max(2, min(16, maxGroupSize))
        self.includeSubfolders = includeSubfolders
        self.analysisMaxPixelDimension = analysisMaxPixelDimension <= 0 ? 0 : max(384, min(4096, analysisMaxPixelDimension))
        self.analysisJPEGQuality = max(0.4, min(0.95, analysisJPEGQuality))
    }
}

public struct PhotoItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let source: PhotoSourceType
    public let localIdentifier: String?
    public let fileURL: URL?
    public let filename: String
    public let creationDate: Date
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let fileSize: Int64
    public let isFavorite: Bool
    public let isCloudAsset: Bool
    public var sharpnessScore: Double?

    public init(
        id: String,
        source: PhotoSourceType,
        localIdentifier: String? = nil,
        fileURL: URL? = nil,
        filename: String,
        creationDate: Date,
        pixelWidth: Int,
        pixelHeight: Int,
        fileSize: Int64,
        isFavorite: Bool = false,
        isCloudAsset: Bool = false,
        sharpnessScore: Double? = nil
    ) {
        self.id = id
        self.source = source
        self.localIdentifier = localIdentifier
        self.fileURL = fileURL?.standardizedFileURL
        self.filename = filename
        self.creationDate = creationDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.fileSize = max(0, fileSize)
        self.isFavorite = isFavorite
        self.isCloudAsset = isCloudAsset
        self.sharpnessScore = sharpnessScore
    }

    public var resolutionText: String {
        guard pixelWidth > 0, pixelHeight > 0 else { return "未知尺寸" }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    public var pixelCount: Int64 {
        Int64(max(0, pixelWidth)) * Int64(max(0, pixelHeight))
    }
}

public struct PhotoEvaluationItem: Codable, Hashable, Sendable {
    public let photoID: String
    public let score: Double
    public let note: String
    public let issues: [String]

    public init(photoID: String, score: Double, note: String, issues: [String] = []) {
        self.photoID = photoID
        self.score = max(0, min(100, score))
        self.note = note
        self.issues = issues
    }
}

public struct PhotoGroupAIResult: Codable, Hashable, Sendable {
    public static let lowConfidenceScoreMarginThreshold: Double = 5.0

    public let bestPhotoID: String
    public let summaryReason: String
    public let evaluations: [String: PhotoEvaluationItem]
    public let modelUsed: String
    public let analyzedAt: Date

    public init(
        bestPhotoID: String,
        summaryReason: String,
        evaluations: [String: PhotoEvaluationItem],
        modelUsed: String,
        analyzedAt: Date = Date()
    ) {
        self.bestPhotoID = bestPhotoID
        self.summaryReason = summaryReason
        self.evaluations = evaluations
        self.modelUsed = modelUsed
        self.analyzedAt = analyzedAt
    }

    /// Score difference between the recommended best photo and the runner-up photo.
    public var topScoreMargin: Double? {
        guard evaluations.count >= 2 else { return nil }
        if let bestEval = evaluations[bestPhotoID] {
            let runnerUpScore = evaluations.values
                .filter { $0.photoID != bestPhotoID }
                .map(\.score)
                .max()
            guard let runnerUpScore else { return nil }
            return max(0, bestEval.score - runnerUpScore)
        }
        let sortedScores = evaluations.values.map(\.score).sorted(by: >)
        guard sortedScores.count >= 2 else { return nil }
        return max(0, sortedScores[0] - sortedScores[1])
    }

    /// True when the top two photos have very close scores (< 5 points), requiring manual confirmation.
    public var isLowConfidence: Bool {
        guard let margin = topScoreMargin else { return false }
        return margin < Self.lowConfidenceScoreMarginThreshold
    }
}

public struct SimilarPhotoGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public var photos: [PhotoItem]
    public let averageDistance: Float
    public var aiResult: PhotoGroupAIResult?
    public var aiError: String?

    public init(
        id: String,
        photos: [PhotoItem],
        averageDistance: Float,
        aiResult: PhotoGroupAIResult? = nil,
        aiError: String? = nil
    ) {
        self.id = id
        self.photos = photos
        self.averageDistance = averageDistance
        self.aiResult = aiResult
        self.aiError = aiError
    }

    public var captureDate: Date {
        photos.map(\.creationDate).min() ?? Date()
    }

    public var totalSize: Int64 {
        photos.reduce(0) { $0 + $1.fileSize }
    }

    /// Best photo ID using AI result if available, otherwise local quality heuristic.
    public var recommendedBestID: String? {
        if let aiBest = aiResult?.bestPhotoID, photos.contains(where: { $0.id == aiBest }) {
            return aiBest
        }
        return localBestPhotoID
    }

    public var isAILowConfidence: Bool {
        aiResult?.isLowConfidence == true
    }

    /// Deterministic local fallback: Favorite > Sharpness > Resolution > FileSize > Earliest.
    public var localBestPhotoID: String? {
        photos.max { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite {
                return !lhs.isFavorite && rhs.isFavorite
            }
            let lhsSharp = lhs.sharpnessScore ?? -1
            let rhsSharp = rhs.sharpnessScore ?? -1
            if abs(lhsSharp - rhsSharp) > 1.0 {
                return lhsSharp < rhsSharp
            }
            if lhs.pixelCount != rhs.pixelCount {
                return lhs.pixelCount < rhs.pixelCount
            }
            if lhs.fileSize != rhs.fileSize {
                return lhs.fileSize < rhs.fileSize
            }
            return lhs.creationDate > rhs.creationDate
        }?.id
    }

    public var reclaimableBytes: Int64 {
        guard photos.count > 1 else { return 0 }
        let keepSize = photos.first(where: { $0.id == recommendedBestID })?.fileSize ?? 0
        return max(0, totalSize - keepSize)
    }

    public static func stableGroupID(for photoIDs: [String]) -> String {
        let joined = photoIDs.sorted().joined(separator: "\n")
        // Stable FNV-1a 64-bit hex digest (deterministic across launches)
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in joined.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(format: "pg-%016llx-%d", hash, photoIDs.count)
    }
}

public enum PhotoScanPhase: String, Sendable, Equatable {
    case idle
    case loadingLibrary
    case extractingFeatures
    case grouping
    case analyzingWithAI
    case completed
    case cancelled

    public var title: String {
        switch self {
        case .idle: return "就绪"
        case .loadingLibrary: return "正在读取照片清单"
        case .extractingFeatures: return "正在提取视觉特征"
        case .grouping: return "正在聚类相似照片"
        case .analyzingWithAI: return "大模型正在挑选最佳照片"
        case .completed: return "完成"
        case .cancelled: return "已取消"
        }
    }
}

public struct PhotoScanProgress: Sendable, Equatable {
    public let phase: PhotoScanPhase
    public let processedCount: Int
    public let totalCount: Int
    public let groupCount: Int
    public let detail: String

    public init(
        phase: PhotoScanPhase,
        processedCount: Int,
        totalCount: Int,
        groupCount: Int = 0,
        detail: String = ""
    ) {
        self.phase = phase
        self.processedCount = processedCount
        self.totalCount = totalCount
        self.groupCount = groupCount
        self.detail = detail
    }

    public var fractionCompleted: Double {
        guard totalCount > 0 else { return 0 }
        return min(1.0, max(0.0, Double(processedCount) / Double(totalCount)))
    }
}

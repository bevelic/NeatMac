import CoreGraphics
import Foundation
import Vision

public struct SimilarityCluster: Equatable, Sendable {
    public let indices: [Int]
    public let averageDistance: Float

    public init(indices: [Int], averageDistance: Float) {
        self.indices = indices
        self.averageDistance = averageDistance
    }
}

public final class PhotoSimilarityEngine: @unchecked Sendable {
    private let imageLoader: PhotoImageLoader

    public init(imageLoader: PhotoImageLoader = PhotoImageLoader()) {
        self.imageLoader = imageLoader
    }

    /// Extracts Apple Vision feature prints locally and clusters visually similar photos into groups.
    public func findSimilarGroups(
        items: [PhotoItem],
        options: PhotoScanOptions,
        isCancelled: @Sendable () -> Bool = { false },
        onProgress: (@Sendable (PhotoScanProgress) -> Void)? = nil
    ) -> [SimilarPhotoGroup] {
        guard items.count >= 2 else { return [] }

        let sortedItems = items.sorted { lhs, rhs in
            if lhs.creationDate != rhs.creationDate {
                return lhs.creationDate < rhs.creationDate
            }
            return lhs.filename.localizedStandardCompare(rhs.filename) == .orderedAscending
        }

        let total = sortedItems.count
        var featurePrints: [VNFeaturePrintObservation?] = Array(repeating: nil, count: total)
        var sharpnessByIndex: [Int: Double] = [:]

        onProgress?(PhotoScanProgress(
            phase: .extractingFeatures,
            processedCount: 0,
            totalCount: total,
            detail: "正在使用 Apple Vision 提取视觉特征…"
        ))

        for idx in 0..<total {
            if isCancelled() { return [] }
            let item = sortedItems[idx]

            autoreleasepool {
                if let cgImage = imageLoader.loadCGImageSync(
                    for: item,
                    maxPixelDimension: 384,
                    allowNetwork: true
                ) {
                    if let obs = Self.computeFeaturePrint(cgImage: cgImage) {
                        featurePrints[idx] = obs
                    }
                    sharpnessByIndex[idx] = PhotoImageLoader.computeSharpnessScore(cgImage: cgImage)
                }
            }

            if (idx + 1) % 20 == 0 || idx + 1 == total {
                onProgress?(PhotoScanProgress(
                    phase: .extractingFeatures,
                    processedCount: idx + 1,
                    totalCount: total,
                    detail: "已提取 \(idx + 1) / \(total) 张照片视觉特征"
                ))
            }
        }

        if isCancelled() { return [] }

        onProgress?(PhotoScanProgress(
            phase: .grouping,
            processedCount: 0,
            totalCount: total,
            detail: "正在聚类相似照片分组…"
        ))

        let dates = sortedItems.map(\.creationDate)
        let clusters = Self.clusterIndices(
            count: total,
            dates: dates,
            distanceBetween: { i, j in
                guard let obsA = featurePrints[i], let obsB = featurePrints[j] else {
                    return nil
                }
                var dist: Float = 0
                do {
                    try obsA.computeDistance(&dist, to: obsB)
                    return dist
                } catch {
                    return nil
                }
            },
            threshold: options.similarityPreset.distanceThreshold,
            timeWindowSeconds: options.timeWindow.seconds,
            maxGroupSize: options.maxGroupSize,
            isCancelled: isCancelled
        )

        var groups: [SimilarPhotoGroup] = []
        groups.reserveCapacity(clusters.count)

        for cluster in clusters {
            let groupPhotos: [PhotoItem] = cluster.indices.map { i in
                var photo = sortedItems[i]
                photo.sharpnessScore = sharpnessByIndex[i]
                return photo
            }
            let groupID = SimilarPhotoGroup.stableGroupID(for: groupPhotos.map(\.id))
            groups.append(SimilarPhotoGroup(
                id: groupID,
                photos: groupPhotos,
                averageDistance: cluster.averageDistance
            ))
        }

        // Order groups by newest capture date first so recent photos appear at the top
        groups.sort { lhs, rhs in
            if lhs.captureDate != rhs.captureDate {
                return lhs.captureDate > rhs.captureDate
            }
            return lhs.reclaimableBytes > rhs.reclaimableBytes
        }

        onProgress?(PhotoScanProgress(
            phase: .completed,
            processedCount: total,
            totalCount: total,
            groupCount: groups.count,
            detail: "共发现 \(groups.count) 组相似照片"
        ))

        return groups
    }

    // MARK: - Pure Deterministic Clustering (Unit-Testable)

    /// Clusters sorted indices using time-windowed comparison + Union-Find, splitting oversized bursts.
    public static func clusterIndices(
        count: Int,
        dates: [Date],
        distanceBetween: (Int, Int) -> Float?,
        threshold: Float,
        timeWindowSeconds: TimeInterval,
        maxGroupSize: Int,
        isCancelled: () -> Bool = { false }
    ) -> [SimilarityCluster] {
        guard count >= 2, dates.count == count else { return [] }

        var parent = Array(0..<count)
        func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root {
                parent[root] = parent[parent[root]]
                root = parent[root]
            }
            return root
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb {
                parent[rb] = ra
            }
        }

        var edgeDistances: [Int: [Float]] = [:]

        if timeWindowSeconds > 0 {
            // Sliding window comparison: O(N * W) — super fast even for 5,000–50,000 photos
            for i in 0..<count {
                if isCancelled() { return [] }
                let dateI = dates[i]
                var j = i + 1
                var windowComparisons = 0
                while j < count && windowComparisons < 64 {
                    if dates[j].timeIntervalSince(dateI) > timeWindowSeconds {
                        break
                    }
                    if let dist = distanceBetween(i, j), dist <= threshold {
                        union(i, j)
                        edgeDistances[i, default: []].append(dist)
                        edgeDistances[j, default: []].append(dist)
                    }
                    j += 1
                    windowComparisons += 1
                }
            }
        } else {
            // Unlimited time window: representative-based clustering to avoid O(N^2) blowup on huge libraries
            var representatives: [Int] = []
            for i in 0..<count {
                if isCancelled() { return [] }
                var bestRep: Int?
                var bestDist = Float.greatestFiniteMagnitude
                for rep in representatives {
                    if let dist = distanceBetween(rep, i), dist <= threshold, dist < bestDist {
                        bestDist = dist
                        bestRep = rep
                    }
                }
                if let matchedRep = bestRep {
                    union(matchedRep, i)
                    edgeDistances[matchedRep, default: []].append(bestDist)
                    edgeDistances[i, default: []].append(bestDist)
                } else {
                    representatives.append(i)
                }
            }
        }

        var buckets: [Int: [Int]] = [:]
        for i in 0..<count {
            buckets[find(i), default: []].append(i)
        }

        let safeMaxSize = max(2, maxGroupSize)
        var results: [SimilarityCluster] = []

        for (_, members) in buckets where members.count >= 2 {
            let sortedMembers = members.sorted()
            if sortedMembers.count <= safeMaxSize {
                let avgDist = averageDistance(for: sortedMembers, edgeDistances: edgeDistances)
                results.append(SimilarityCluster(indices: sortedMembers, averageDistance: avgDist))
            } else {
                // Split large burst sequences into consecutive chunks of <= safeMaxSize
                var offset = 0
                while offset < sortedMembers.count {
                    var end = min(offset + safeMaxSize, sortedMembers.count)
                    // Avoid leaving a trailing single orphan photo
                    if sortedMembers.count - end == 1 {
                        end -= 1
                    }
                    let slice = Array(sortedMembers[offset..<end])
                    if slice.count >= 2 {
                        let avgDist = averageDistance(for: slice, edgeDistances: edgeDistances)
                        results.append(SimilarityCluster(indices: slice, averageDistance: avgDist))
                    }
                    offset = end
                }
            }
        }

        return results.sorted { ($0.indices.first ?? 0) < ($1.indices.first ?? 0) }
    }

    private static func averageDistance(for indices: [Int], edgeDistances: [Int: [Float]]) -> Float {
        let all = indices.flatMap { edgeDistances[$0] ?? [] }
        guard !all.isEmpty else { return 0 }
        return all.reduce(0, +) / Float(all.count)
    }

    private static func computeFeaturePrint(cgImage: CGImage) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            return request.results?.first as? VNFeaturePrintObservation
        } catch {
            return nil
        }
    }
}

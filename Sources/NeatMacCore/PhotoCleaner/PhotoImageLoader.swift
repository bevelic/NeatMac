import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

public final class PhotoImageLoader: @unchecked Sendable {
    public init() {}

    // MARK: - Synchronous CGImage Loading (for background Vision feature extraction)

    /// Loads a `CGImage` synchronously. Pass `maxPixelDimension <= 0` to load full original resolution.
    /// Uses a bounded timeout when `allowNetwork == true` so a stalled iCloud download can never hang scanning.
    public func loadCGImageSync(
        for item: PhotoItem,
        maxPixelDimension: Int,
        allowNetwork: Bool = true,
        timeoutSeconds: TimeInterval = 6.0
    ) -> CGImage? {
        switch item.source {
        case .localFolder:
            guard let url = item.fileURL else { return nil }
            if maxPixelDimension <= 0 {
                return Self.loadLocalOriginal(url: url)
            }
            return Self.loadLocalThumbnail(url: url, maxPixelDimension: maxPixelDimension)

        case .photoLibrary:
            guard let localID = item.localIdentifier else { return nil }
            let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil)
            guard let asset = fetch.firstObject else { return nil }

            let targetSize = maxPixelDimension <= 0
                ? PHImageManagerMaximumSize
                : CGSize(width: maxPixelDimension, height: maxPixelDimension)

            if !allowNetwork {
                let options = PHImageRequestOptions()
                options.isSynchronous = true
                options.deliveryMode = .highQualityFormat
                options.resizeMode = maxPixelDimension <= 0 ? .none : .fast
                options.isNetworkAccessAllowed = false

                var resultImage: CGImage?
                PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: .aspectFit,
                    options: options
                ) { image, _ in
                    if let image {
                        resultImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    }
                }
                return resultImage
            }

            // Network-enabled PhotoKit request: NEVER use `isSynchronous = true` because a stalled iCloud
            // download blocks indefinitely and cannot be cancelled. Use an async request with semaphore timeout.
            let options = PHImageRequestOptions()
            options.isSynchronous = false
            options.deliveryMode = .highQualityFormat
            options.resizeMode = maxPixelDimension <= 0 ? .none : .fast
            options.isNetworkAccessAllowed = true

            let semaphore = DispatchSemaphore(value: 0)
            let box = SyncImageBox()
            let requestID = PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = info?[PHImageErrorKey] != nil

                if isDegraded && !isCancelled && !hasError {
                    if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        box.setFallback(cg)
                    }
                    return
                }
                if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    box.setFinal(cg)
                }
                if box.markSignaled() {
                    semaphore.signal()
                }
            }

            if semaphore.wait(timeout: .now() + max(1.0, timeoutSeconds)) == .timedOut {
                PHImageManager.default().cancelImageRequest(requestID)
            }
            return box.bestImage()
        }
    }

    // MARK: - Async Loading (for UI thumbnails & VLM JPEG payloads)

    /// Loads a `CGImage` asynchronously. Pass `maxPixelDimension <= 0` to load full original resolution.
    public func loadCGImage(
        for item: PhotoItem,
        maxPixelDimension: Int,
        allowNetwork: Bool = true
    ) async -> CGImage? {
        switch item.source {
        case .localFolder:
            guard let url = item.fileURL else { return nil }
            return await Task.detached(priority: .userInitiated) {
                if maxPixelDimension <= 0 {
                    return Self.loadLocalOriginal(url: url)
                }
                return Self.loadLocalThumbnail(url: url, maxPixelDimension: maxPixelDimension)
            }.value

        case .photoLibrary:
            guard let localID = item.localIdentifier else { return nil }
            return await loadPhotoKitCGImage(
                localIdentifier: localID,
                maxPixelDimension: maxPixelDimension,
                allowNetwork: allowNetwork
            )
        }
    }

    public func loadCGImage(
        forPhotoID photoID: String,
        maxPixelDimension: Int,
        allowNetwork: Bool = true
    ) async -> CGImage? {
        if photoID.hasPrefix("ph://") {
            let localID = String(photoID.dropFirst("ph://".count))
            guard !localID.isEmpty else { return nil }
            return await loadPhotoKitCGImage(
                localIdentifier: localID,
                maxPixelDimension: maxPixelDimension,
                allowNetwork: allowNetwork
            )
        } else {
            let url = URL(fileURLWithPath: photoID)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return await Task.detached(priority: .userInitiated) {
                if maxPixelDimension <= 0 {
                    return Self.loadLocalOriginal(url: url)
                }
                return Self.loadLocalThumbnail(url: url, maxPixelDimension: maxPixelDimension)
            }.value
        }
    }

    /// Loads an `AVPlayerItem` for local video files or Apple Photos Library videos (supporting iCloud streaming).
    public func loadAVPlayerItem(for item: PhotoItem) async -> AVPlayerItem? {
        switch item.source {
        case .localFolder:
            guard let url = item.fileURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
            return AVPlayerItem(url: url)

        case .photoLibrary:
            guard let localID = item.localIdentifier else { return nil }
            let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil)
            guard let asset = fetch.firstObject else { return nil }

            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic

            let requestIDBox = PhotoKitRequestIDBox()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<AVPlayerItem?, Never>) in
                    let resumeGuard = ContinuationResumeGuard()
                    let reqID = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { playerItem, _ in
                        if resumeGuard.tryClaim() {
                            continuation.resume(returning: playerItem)
                        }
                    }
                    requestIDBox.set(reqID)
                }
            } onCancel: {
                if let reqID = requestIDBox.get() {
                    PHImageManager.default().cancelImageRequest(reqID)
                }
            }
        }
    }

    public func loadJPEGData(
        for item: PhotoItem,
        maxPixelDimension: Int,
        quality: Double = 0.78,
        allowNetwork: Bool = true
    ) async -> Data? {
        guard let cgImage = await loadCGImage(
            for: item,
            maxPixelDimension: maxPixelDimension,
            allowNetwork: allowNetwork
        ) else {
            return nil
        }
        return Self.encodeJPEG(cgImage: cgImage, quality: quality)
    }

    // MARK: - Local Sharpness Estimation (Laplacian Variance)

    /// Computes a fast sharpness score from a downsampled grayscale representation.
    /// Higher values indicate sharper edges / better focus.
    public static func computeSharpnessScore(cgImage: CGImage) -> Double {
        computeSharpnessScore(cgImage: cgImage, maxAnalysisDimension: 256)
    }

    /// Computes sharpness prioritizing Vision normalized face/subject regions of interest (bottom-left origin).
    /// Falls back to full-image sharpness if no valid ROI can be cropped.
    public static func computeSharpnessScore(
        cgImage: CGImage,
        normalizedROIs: [CGRect],
        maxAnalysisDimension: Int = 512
    ) -> Double {
        guard !normalizedROIs.isEmpty else {
            return computeSharpnessScore(cgImage: cgImage, maxAnalysisDimension: maxAnalysisDimension)
        }

        let imgWidth = CGFloat(cgImage.width)
        let imgHeight = CGFloat(cgImage.height)
        let imageBounds = CGRect(x: 0, y: 0, width: imgWidth, height: imgHeight)

        var weightedSum: Double = 0
        var totalWeight: Double = 0

        for roi in normalizedROIs {
            guard roi.width > 0, roi.height > 0 else { continue }
            // Convert Vision normalized rect (bottom-left origin) to CGImage pixel rect (top-left origin)
            let rawRect = CGRect(
                x: roi.minX * imgWidth,
                y: (1.0 - roi.maxY) * imgHeight,
                width: roi.width * imgWidth,
                height: roi.height * imgHeight
            )
            let paddedRect = rawRect
                .insetBy(dx: -rawRect.width * 0.1, dy: -rawRect.height * 0.1)
                .intersection(imageBounds)
                .integral

            guard paddedRect.width >= 8, paddedRect.height >= 8,
                  let faceCrop = cgImage.cropping(to: paddedRect) else {
                continue
            }

            let score = computeSharpnessScore(cgImage: faceCrop, maxAnalysisDimension: maxAnalysisDimension)
            let area = Double(paddedRect.width * paddedRect.height)
            weightedSum += score * area
            totalWeight += area
        }

        if totalWeight > 0 {
            return weightedSum / totalWeight
        }
        return computeSharpnessScore(cgImage: cgImage, maxAnalysisDimension: maxAnalysisDimension)
    }

    private static func computeSharpnessScore(cgImage: CGImage, maxAnalysisDimension: Int) -> Double {
        let maxDim = max(32, maxAnalysisDimension)
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW >= 4, srcH >= 4 else { return 0 }

        let scale = min(1.0, Double(maxDim) / Double(max(srcW, srcH)))
        let width = max(4, Int(Double(srcW) * scale))
        let height = max(4, Int(Double(srcH) * scale))

        var pixels = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let created = pixels.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard created else { return 0 }

        // 3x3 Laplacian kernel: [0, 1, 0; 1, -4, 1; 0, 1, 0]
        var sum: Double = 0
        var sumSq: Double = 0
        var count: Int = 0

        for y in 1..<(height - 1) {
            let row = y * width
            let rowUp = (y - 1) * width
            let rowDown = (y + 1) * width
            for x in 1..<(width - 1) {
                let center = Double(pixels[row + x])
                let lap = Double(pixels[rowUp + x])
                    + Double(pixels[rowDown + x])
                    + Double(pixels[row + x - 1])
                    + Double(pixels[row + x + 1])
                    - 4.0 * center
                sum += lap
                sumSq += lap * lap
                count += 1
            }
        }

        guard count > 0 else { return 0 }
        let mean = sum / Double(count)
        let variance = max(0, (sumSq / Double(count)) - (mean * mean))
        return variance
    }

    // MARK: - Helpers

    /// Loads full original resolution with EXIF orientation applied.
    public static func loadLocalOriginal(url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int,
           let h = props[kCGImagePropertyPixelHeight] as? Int,
           max(w, h) > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(w, h),
                kCGImageSourceShouldCacheImmediately: true
            ]
            if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return oriented
            }
        }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    public static func loadLocalThumbnail(url: URL, maxPixelDimension: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelDimension),
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    public static func encodeJPEG(cgImage: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.3, min(0.95, quality))
        ]
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private func loadPhotoKitCGImage(
        localIdentifier: String,
        maxPixelDimension: Int,
        allowNetwork: Bool
    ) async -> CGImage? {
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = fetch.firstObject else { return nil }

        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = maxPixelDimension <= 0 ? .none : .fast
        options.isNetworkAccessAllowed = allowNetwork

        let targetSize = maxPixelDimension <= 0
            ? PHImageManagerMaximumSize
            : CGSize(width: maxPixelDimension, height: maxPixelDimension)

        let requestBox = PhotoKitRequestIDBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let guardBox = ContinuationResumeGuard()
                let box = SyncImageBox()
                let reqID = PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: .aspectFit,
                    options: options
                ) { image, info in
                    let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let hasError = info?[PHImageErrorKey] != nil

                    if isDegraded && !isCancelled && !hasError {
                        if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                            box.setFallback(cg)
                        }
                        return
                    }
                    if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                        box.setFinal(cg)
                    }
                    guard guardBox.tryClaim() else { return }
                    continuation.resume(returning: box.bestImage())
                }
                requestBox.set(reqID)
            }
        } onCancel: {
            if let reqID = requestBox.get() {
                PHImageManager.default().cancelImageRequest(reqID)
            }
        }
    }
}

private final class PhotoKitRequestIDBox: @unchecked Sendable {
    private let lock = NSLock()
    private var id: PHImageRequestID?

    func set(_ newID: PHImageRequestID) {
        lock.lock()
        id = newID
        lock.unlock()
    }

    func get() -> PHImageRequestID? {
        lock.lock()
        defer { lock.unlock() }
        return id
    }
}

private final class ContinuationResumeGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func tryClaim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if resumed { return false }
        resumed = true
        return true
    }
}

private final class SyncImageBox: @unchecked Sendable {
    private let lock = NSLock()
    private var finalImage: CGImage?
    private var fallbackImage: CGImage?
    private var signaled = false

    func setFallback(_ image: CGImage) {
        lock.lock()
        fallbackImage = image
        lock.unlock()
    }

    func setFinal(_ image: CGImage) {
        lock.lock()
        finalImage = image
        lock.unlock()
    }

    func markSignaled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if signaled { return false }
        signaled = true
        return true
    }

    func bestImage() -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return finalImage ?? fallbackImage
    }
}

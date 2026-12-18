import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

public final class PhotoImageLoader: @unchecked Sendable {
    public init() {}

    // MARK: - Synchronous CGImage Loading (for background Vision feature extraction)

    public func loadCGImageSync(
        for item: PhotoItem,
        maxPixelDimension: Int,
        allowNetwork: Bool = true
    ) -> CGImage? {
        switch item.source {
        case .localFolder:
            guard let url = item.fileURL else { return nil }
            return Self.loadLocalThumbnail(url: url, maxPixelDimension: maxPixelDimension)

        case .photoLibrary:
            guard let localID = item.localIdentifier else { return nil }
            let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil)
            guard let asset = fetch.firstObject else { return nil }

            let options = PHImageRequestOptions()
            options.isSynchronous = true
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = allowNetwork

            var resultImage: CGImage?
            let targetSize = CGSize(width: maxPixelDimension, height: maxPixelDimension)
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
    }

    // MARK: - Async Loading (for UI thumbnails & VLM JPEG payloads)

    public func loadCGImage(
        for item: PhotoItem,
        maxPixelDimension: Int,
        allowNetwork: Bool = true
    ) async -> CGImage? {
        switch item.source {
        case .localFolder:
            guard let url = item.fileURL else { return nil }
            return await Task.detached(priority: .userInitiated) {
                Self.loadLocalThumbnail(url: url, maxPixelDimension: maxPixelDimension)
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
        let maxDim = 256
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
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = allowNetwork

        let targetSize = CGSize(width: maxPixelDimension, height: maxPixelDimension)
        return await withCheckedContinuation { continuation in
            let guardBox = ContinuationResumeGuard()
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = info?[PHImageErrorKey] != nil

                if isDegraded && !isCancelled && !hasError {
                    return
                }
                guard guardBox.tryClaim() else { return }
                let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                continuation.resume(returning: cgImage)
            }
        }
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

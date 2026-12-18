import Foundation
import ImageIO
import Photos

public enum PhotoSourceError: LocalizedError, Sendable {
    case photoLibraryAccessDenied
    case deletionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .photoLibraryAccessDenied:
            return "未获得系统照片图库访问权限。请在「系统设置 → 隐私与安全性 → 照片」中允许 NeatMac 访问。"
        case .deletionFailed(let detail):
            return "删除照片失败：\(detail)"
        }
    }
}

public final class PhotoSourceService: @unchecked Sendable {
    public static let supportedImageExtensions: Set<String> = [
        "jpg", "jpeg", "heic", "heif", "png", "webp", "tiff", "tif",
        "bmp", "gif", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf"
    ]

    public init() {}

    // MARK: - PhotoKit Authorization

    public func photoLibraryAuthorizationStatus() -> PhotoLibraryAuthStatus {
        Self.mapAuthStatus(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    public func requestPhotoLibraryAuthorization() async -> PhotoLibraryAuthStatus {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return Self.mapAuthStatus(status)
    }

    private static func mapAuthStatus(_ status: PHAuthorizationStatus) -> PhotoLibraryAuthStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    // MARK: - Fetch Photo Library (including iCloud Photos)

    public func fetchPhotoLibraryItems(
        isCancelled: @escaping @Sendable () -> Bool = { false },
        onProgress: (@Sendable (PhotoScanProgress) -> Void)? = nil
    ) async throws -> [PhotoItem] {
        var status = photoLibraryAuthorizationStatus()
        if status == .notDetermined {
            status = await requestPhotoLibraryAuthorization()
        }
        guard status.canReadPhotos else {
            throw PhotoSourceError.photoLibraryAccessDenied
        }

        return await Task.detached(priority: .userInitiated) {
            let fetchOptions = PHFetchOptions()
            fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            fetchOptions.includeHiddenAssets = false

            let result = PHAsset.fetchAssets(with: .image, options: fetchOptions)
            let total = result.count
            var items: [PhotoItem] = []
            items.reserveCapacity(total)

            onProgress?(PhotoScanProgress(
                phase: .loadingLibrary,
                processedCount: 0,
                totalCount: total,
                detail: "发现 \(total) 张系统照片，正在读取元数据…"
            ))

            for index in 0..<total {
                if isCancelled() { break }
                let asset = result.object(at: index)
                let resources = PHAssetResource.assetResources(for: asset)
                let primaryResource = resources.first(where: { $0.type == .photo || $0.type == .fullSizePhoto }) ?? resources.first

                let filename = primaryResource?.originalFilename ?? "IMG_\(index + 1).JPG"
                let fileSize: Int64
                if let exactSize = primaryResource?.value(forKey: "fileSize") as? Int64, exactSize > 0 {
                    fileSize = exactSize
                } else {
                    // Fallback estimate when iCloud resource size metadata is unavailable
                    fileSize = max(250_000, Int64(asset.pixelWidth) * Int64(asset.pixelHeight) / 3)
                }

                let isLocallyAvailable = (primaryResource?.value(forKey: "locallyAvailable") as? Bool) ?? true
                let item = PhotoItem(
                    id: "ph://\(asset.localIdentifier)",
                    source: .photoLibrary,
                    localIdentifier: asset.localIdentifier,
                    fileURL: nil,
                    filename: filename,
                    creationDate: asset.creationDate ?? asset.modificationDate ?? Date.distantPast,
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    fileSize: fileSize,
                    isFavorite: asset.isFavorite,
                    isCloudAsset: !isLocallyAvailable
                )
                items.append(item)

                if (index + 1) % 250 == 0 || index + 1 == total {
                    onProgress?(PhotoScanProgress(
                        phase: .loadingLibrary,
                        processedCount: index + 1,
                        totalCount: total,
                        detail: "已读取 \(index + 1) / \(total) 张照片元数据"
                    ))
                }
            }

            return items
        }.value
    }

    // MARK: - Delete from Apple Photos (Moves to Recently Deleted / 30 days)

    public func deletePhotoLibraryAssets(localIdentifiers: [String]) async throws -> [String] {
        guard !localIdentifiers.isEmpty else { return [] }
        let status = photoLibraryAuthorizationStatus()
        guard status.canReadPhotos else {
            throw PhotoSourceError.photoLibraryAccessDenied
        }

        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: nil)
        guard fetchResult.count > 0 else { return [] }

        var foundIDs: [String] = []
        fetchResult.enumerateObjects { asset, _, _ in
            foundIDs.append(asset.localIdentifier)
        }
        let idsToRemove = foundIDs

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: idsToRemove, options: nil)
                PHAssetChangeRequest.deleteAssets(assets)
            }
            return idsToRemove
        } catch {
            throw PhotoSourceError.deletionFailed(error.localizedDescription)
        }
    }

    // MARK: - Fetch Local Folder Photos

    public func fetchLocalFolderItems(
        rootURL: URL,
        includeSubfolders: Bool = true,
        exclusions: ExclusionStore? = nil,
        isCancelled: @Sendable () -> Bool = { false },
        onProgress: (@Sendable (PhotoScanProgress) -> Void)? = nil
    ) -> [PhotoItem] {
        let fm = FileManager.default
        let standardizedRoot = rootURL.standardizedFileURL
        var urls: [URL] = []

        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
        let enumOptions: FileManager.DirectoryEnumerationOptions = includeSubfolders
            ? [.skipsHiddenFiles, .skipsPackageDescendants]
            : [.skipsHiddenFiles, .skipsPackageDescendants, .skipsSubdirectoryDescendants]

        if let enumerator = fm.enumerator(
            at: standardizedRoot,
            includingPropertiesForKeys: keys,
            options: enumOptions
        ) {
            for case let fileURL as URL in enumerator {
                if isCancelled() { break }
                if let exclusions, exclusions.isPathExcluded(fileURL) {
                    if (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                let ext = fileURL.pathExtension.lowercased()
                guard Self.supportedImageExtensions.contains(ext) else { continue }
                guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                urls.append(fileURL.standardizedFileURL)
            }
        }

        let total = urls.count
        var items: [PhotoItem] = []
        items.reserveCapacity(total)

        onProgress?(PhotoScanProgress(
            phase: .loadingLibrary,
            processedCount: 0,
            totalCount: total,
            detail: "在文件夹中发现 \(total) 张图片，正在读取 EXIF…"
        ))

        for (index, url) in urls.enumerated() {
            if isCancelled() { break }
            let values = try? url.resourceValues(forKeys: Set(keys))
            let size = Int64(values?.fileSize ?? 0)
            let fallbackDate = values?.creationDate ?? values?.contentModificationDate ?? Date.distantPast
            let meta = Self.readImageMetadata(url: url, fallbackDate: fallbackDate)

            items.append(PhotoItem(
                id: url.path,
                source: .localFolder,
                localIdentifier: nil,
                fileURL: url,
                filename: url.lastPathComponent,
                creationDate: meta.captureDate,
                pixelWidth: meta.width,
                pixelHeight: meta.height,
                fileSize: size,
                isFavorite: false,
                isCloudAsset: false
            ))

            if (index + 1) % 200 == 0 || index + 1 == total {
                onProgress?(PhotoScanProgress(
                    phase: .loadingLibrary,
                    processedCount: index + 1,
                    totalCount: total,
                    detail: "已读取 \(index + 1) / \(total) 张图片信息"
                ))
            }
        }

        return items.sorted { $0.creationDate < $1.creationDate }
    }

    // MARK: - Fast EXIF Metadata Reader (No pixel decoding)

    private struct ImageMetadata {
        let width: Int
        let height: Int
        let captureDate: Date
    }

    private static func parseExifDate(_ raw: String) -> Date? {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return df.date(from: raw)
    }

    private static func readImageMetadata(url: URL, fallbackDate: Date) -> ImageMetadata {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return ImageMetadata(width: 0, height: 0, captureDate: fallbackDate)
        }

        let width = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let height = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0

        var captureDate = fallbackDate
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let dateStr = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String),
           let parsed = parseExifDate(dateStr) {
            captureDate = parsed
        } else if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
                  let dateStr = tiff[kCGImagePropertyTIFFDateTime] as? String,
                  let parsed = parseExifDate(dateStr) {
            captureDate = parsed
        }

        return ImageMetadata(width: width, height: height, captureDate: captureDate)
    }
}

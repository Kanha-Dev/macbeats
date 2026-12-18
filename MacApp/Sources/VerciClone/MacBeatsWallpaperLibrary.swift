import AppKit
import ImageIO
import UniformTypeIdentifiers

struct WallpaperLibraryImage: Identifiable, Equatable, Sendable {
    let id: String, name: String
    let url: URL
    let width: Int, height: Int, byteCount: Int
    let modified: TimeInterval
    var resolution: String { "\(width) × \(height)" }
}

struct WallpaperFolderScan: Sendable {
    let folder: LyricWallpaperFolder
    let images: [WallpaperLibraryImage]
    let message: String
}

/// Immutable decoded pixels cross the worker boundary; NSImage stays on main.
struct WallpaperThumbnail: @unchecked Sendable { let image: CGImage }

enum WallpaperLibraryError: LocalizedError {
    case unsupported, tooLarge, missing, folderLimit
    var errorDescription: String? {
        switch self {
        case .unsupported: "Choose a readable PNG, JPEG, HEIC, TIFF, GIF, BMP, WebP or AVIF image."
        case .tooLarge: "Choose an image smaller than 64 MB and 300 megapixels."
        case .missing: "That image or folder is unavailable. Reconnect its drive or choose another one."
        case .folderLimit: "You can keep up to 32 wallpaper folders. Remove one before adding another."
        }
    }
}

enum WallpaperLibraryFiles {
    static let maximumBytes = 64 * 1024 * 1024
    static let maximumPixels = 300_000_000
    static let supportedExtensions: Set<String> = ["png","jpg","jpeg","heic","heif","tif","tiff","gif","bmp","webp","avif"]

    static func bookmark(_ url: URL) -> Data? {
        // Mac Beats is a local, non-sandboxed app. A relocation bookmark tracks
        // a moved original without opening a lasting access lease or any UI.
        try? url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
    }

    static func inspect(_ url: URL) throws -> WallpaperLibraryImage {
        guard url.isFileURL else { throw WallpaperLibraryError.unsupported }
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.contentModificationDateKey])
        guard values.isRegularFile == true else { throw WallpaperLibraryError.missing }
        let bytes = values.fileSize ?? 0
        guard bytes > 0, bytes <= maximumBytes else { throw WallpaperLibraryError.tooLarge }
        guard supportedExtensions.contains(url.pathExtension.lowercased()),
              let source = CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let type = CGImageSourceGetType(source),UTType(type as String)?.conforms(to:.image) == true,
              let properties=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width=(properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height=(properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width>0,height>0 else { throw WallpaperLibraryError.unsupported }
        guard width <= maximumPixels / max(1,height) else { throw WallpaperLibraryError.tooLarge }
        let rotated = [5,6,7,8].contains((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1)
        return .init(id:url.standardizedFileURL.path,name:url.deletingPathExtension().lastPathComponent,url:url,
            width:rotated ? height : width,height:rotated ? width : height,byteCount:bytes,
            modified:values.contentModificationDate?.timeIntervalSince1970 ?? 0)
    }

    static func decode(_ url: URL, maximumPixelSize: Int) -> CGImage? {
        guard (try? inspect(url)) != nil,
              let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:min(4096,max(64,maximumPixelSize)),
            kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
    }
}

/// Header scans and pixel decoding never run on the UI thread. Enumeration and
/// decoded storage are bounded even when a user chooses a very large folder.
actor WallpaperLibraryWorker {
    static let shared = WallpaperLibraryWorker()
    private var thumbnails: [String: WallpaperThumbnail] = [:]
    private var recency: [String] = []
    private var costs: [String: Int] = [:]
    private var totalCost=0
    private(set) var decodeCount=0
    var cacheCount: Int { thumbnails.count }
    var cacheBytes: Int { totalCost }

    func scan(_ folder: LyricWallpaperFolder) -> WallpaperFolderScan {
        guard let url=folder.resolvedURL,
              (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true,
              FileManager.default.isReadableFile(atPath:url.path),
              let enumerator=FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in false}) else {
            return .init(folder:folder,images:[],message:"Folder unavailable · reconnect its drive or remove it")
        }
        var images:[WallpaperLibraryImage]=[],visited=0
        for case let file as URL in enumerator {
            if Task.isCancelled { break }
            visited+=1
            if visited>2000 || images.count>=300 { break }
            let values=try? file.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            if values?.isSymbolicLink == true || enumerator.level>4 { enumerator.skipDescendants();continue }
            if values?.isDirectory == true { continue }
            if let image=try? WallpaperLibraryFiles.inspect(file) { images.append(image) }
        }
        images.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let limited=visited>2000 || images.count>=300
        return .init(folder:folder,images:images,message:limited ? "Showing up to 300 images; use smaller folders to see more" : images.isEmpty ? "No supported images in this folder" : "\(images.count) images · originals stay in this folder")
    }

    func thumbnail(_ image: WallpaperLibraryImage, pixels: Int = 512) -> WallpaperThumbnail? {
        let bounded=min(512,max(128,pixels))
        let key="\(image.id)|\(image.modified)|\(image.byteCount)|\(bounded)"
        if let cached=thumbnails[key] { touch(key);return cached }
        guard !Task.isCancelled,let decoded=WallpaperLibraryFiles.decode(image.url,maximumPixelSize:bounded) else { return nil }
        let value=WallpaperThumbnail(image:decoded),cost=decoded.bytesPerRow*decoded.height
        decodeCount+=1;thumbnails[key]=value;costs[key]=cost;totalCost+=cost;touch(key)
        while thumbnails.count>64 || totalCost>32*1024*1024 {
            guard let oldest=recency.first else { break };recency.removeFirst()
            thumbnails.removeValue(forKey:oldest);totalCost-=costs.removeValue(forKey:oldest) ?? 0
        }
        return value
    }
    private func touch(_ key:String) {recency.removeAll{$0==key};recency.append(key)}
}

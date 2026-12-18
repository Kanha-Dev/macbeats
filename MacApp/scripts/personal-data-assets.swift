import Foundation
import ImageIO
import UniformTypeIdentifiers

// Read-only filesystem helper. It resolves the app's ordinary relocation
// bookmarks without UI/mounting and validates image headers without decoding.
struct Request: Decodable { let id: String; let path: String; let bookmark: String?; let folder: Bool }
struct Image: Encodable { let path: String; let relative: String; let bytes: Int }
struct Result: Encodable {
    let id: String; let resolvedPath: String?; let images: [Image]
    let available: Bool; let limited: Bool; let error: String?
}
let allowed: Set<String> = ["png","jpg","jpeg","heic","heif","tif","tiff","gif","bmp","webp","avif"]
func image(_ url: URL, relative: String) -> Image? {
    guard allowed.contains(url.pathExtension.lowercased()),
          let values = try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
          values.isRegularFile == true, values.isSymbolicLink != true,
          let bytes = values.fileSize, bytes > 0, bytes <= 64 * 1024 * 1024,
          let source = CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
          let type = CGImageSourceGetType(source), UTType(type as String)?.conforms(to:.image) == true,
          let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
          let w = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
          let h = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
          w > 0, h > 0, w <= 300_000_000 / max(1,h) else { return nil }
    return Image(path:url.standardizedFileURL.path,relative:relative,bytes:bytes)
}
func resolve(_ request: Request) -> URL? {
    if let text = request.bookmark, let data = Data(base64Encoded:text), data.count <= 65_536 {
        var stale = false
        if let url = try? URL(resolvingBookmarkData:data,options:[.withoutUI,.withoutMounting],bookmarkDataIsStale:&stale), url.isFileURL { return url.standardizedFileURL.resolvingSymlinksInPath() }
    }
    return request.path.isEmpty ? nil : URL(fileURLWithPath:request.path,isDirectory:request.folder).standardizedFileURL.resolvingSymlinksInPath()
}
func inspect(_ request: Request) -> Result {
    guard let url = resolve(request) else { return .init(id:request.id,resolvedPath:nil,images:[],available:false,limited:false,error:"No image path") }
    if !request.folder {
        let found = image(url,relative:url.lastPathComponent)
        return .init(id:request.id,resolvedPath:url.path,images:found.map{[$0]} ?? [],available:found != nil,limited:false,error:found == nil ? "Selected image is unavailable or unsupported" : nil)
    }
    guard (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true,
          FileManager.default.isReadableFile(atPath:url.path),
          let enumerator = FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in false}) else {
        return .init(id:request.id,resolvedPath:url.path,images:[],available:false,limited:false,error:"Wallpaper folder is unavailable")
    }
    var images:[Image] = [], visited = 0, limited = false
    for case let file as URL in enumerator {
        visited += 1
        if visited > 2000 || images.count >= 300 { limited = true; break }
        let values = try? file.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        if values?.isSymbolicLink == true || enumerator.level > 4 { enumerator.skipDescendants(); continue }
        if values?.isDirectory == true { continue }
        let canonical = file.standardizedFileURL.resolvingSymlinksInPath()
        guard canonical.path.hasPrefix(url.path + "/") else { continue }
        let relative = String(canonical.path.dropFirst(url.path.count + 1))
        if let found = image(canonical,relative:relative) { images.append(found) }
    }
    images.sort { $0.relative.localizedStandardCompare($1.relative) == .orderedAscending }
    return .init(id:request.id,resolvedPath:url.path,images:images,available:true,limited:limited,error:nil)
}
do {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    let requests = try JSONDecoder().decode([Request].self,from:input)
    guard requests.count <= 78,requests.filter(\.folder).count <= 12,
          requests.filter({!$0.folder}).count <= 66,
          Set(requests.map(\.id)).count == requests.count else {
        throw NSError(domain:"MacBeatsData",code:1,userInfo:[NSLocalizedDescriptionKey:"At most twelve folders, sixty-four display images, one shared display image and one selected lock image are accepted."])
    }
    let data = try JSONEncoder().encode(requests.map(inspect))
    FileHandle.standardOutput.write(data)
} catch {
    FileHandle.standardError.write(Data("Image inspection failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}

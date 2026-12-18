import Foundation
import CoreGraphics
import ImageIO
import Vision
import CryptoKit

// A fresh, UI-free process for one OCR model attempt. The caller keeps its
// preference suite isolated; only this process uses the normal framework home.
@main enum ThemeOCRChild {
    static func main() throws {
        guard CommandLine.arguments.count == 4 else { throw failure("Expected image, revision and report paths") }
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let requested = CommandLine.arguments[2]
        let output = URL(fileURLWithPath: CommandLine.arguments[3])
        let data = try Data(contentsOf: input)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw failure("Unreadable image") }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        if requested != "default" {
            guard let revision = Int(requested), VNRecognizeTextRequest.supportedRevisions.contains(revision) else {
                throw failure("Requested revision is not advertised")
            }
            request.revision = revision
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        var report: [String: Any] = ["status": "started", "requestedRevision": requested,
            "usedRevision": request.revision, "defaultRevision": VNRecognizeTextRequest.defaultRevision,
            "currentRevision": VNRecognizeTextRequest.currentRevision,
            "supportedRevisions": VNRecognizeTextRequest.supportedRevisions.map { $0 },
            "recognitionLevel": "accurate", "recognitionLanguages": ["en-US"], "usesLanguageCorrection": false,
            "inputSHA256": digest(data), "inputPixelsSHA256": try pixelDigest(image),
            "imageWidth": image.width, "imageHeight": image.height,
            "helperSHA256": digest(try Data(contentsOf: executable)),
            "cfFixedUserHome": ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? "unset",
            "resolvedHome": NSHomeDirectory()]
        func save() throws {
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output, options: .atomic)
        }
        try save()
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            report["status"] = "success"
            report["text"] = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        } catch {
            report["status"] = "executionError"
            report["error"] = String(reflecting: error)
        }
        try save()
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func pixelDigest(_ image: CGImage) throws -> String {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(data: nil,
            width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            let bytes = context.data else { throw failure("Cannot verify exact OCR pixels") }
        context.setBlendMode(.copy); context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return digest(Data(bytes: bytes, count: context.bytesPerRow * context.height))
    }
    static func failure(_ text: String) -> NSError { NSError(domain: "MacBeatsThemeOCR", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
}

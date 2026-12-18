import AppKit
import CryptoKit
import ImageIO

/// Pure CGContext/geometry fixture: never creates NSApplication or a window.
/// Installed compositor performance is outside this fixture's scope.
@main @MainActor enum BlueLockPuzzleTests {
    private static var checks = 0
    private static var failures: [String] = []
    private static func check(_ condition: Bool, _ message: String) {
        checks += 1
        if !condition, failures.count < 40 { failures.append(message) }
    }
    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x-b.x, a.y-b.y) }
    private static func poseTransform(_ p: BeatsBlueLockPuzzleArtwork.PieceSample) -> CGAffineTransform {
        let angle = CGFloat(p.turn) * .pi / 2, a = cos(angle), b = sin(angle)
        let c = cos(p.rotation), d = sin(p.rotation), sx = p.scaleX, sy = p.scaleY, h = p.shear, s = p.size
        return .init(a: s*(c*(sx*a+h*b)-d*sy*b), b: s*(d*(sx*a+h*b)+c*sy*b),
                     c: s*(c*(-sx*b+h*a)-d*sy*a), d: s*(d*(-sx*b+h*a)+c*sy*a), tx: p.center.x, ty: p.center.y)
    }
    private static func pathBounds(_ p: BeatsBlueLockPuzzleArtwork.PieceSample) -> CGRect {
        var transform = poseTransform(p)
        return BeatsBlueLockPuzzleArtwork.piecePath.copy(using: &transform)!.boundingBoxOfPath
    }
    private static func bitmap(size: CGSize, time: Double, alpha: CGFloat = 1) -> CGContext {
        let width = Int(size.width*2), height = Int(size.height*2)
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width*4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: 2, y: 2); c.setAlpha(alpha)
        let before = c.ctm
        BeatsBlueLockPuzzleArtwork.draw(context: c, size: size, time: time)
        check(c.ctm == before, "Painter restores caller transform")
        return c
    }
    private static func pixels(_ c: CGContext) -> Data { c.flush(); return Data(bytes: c.data!, count: c.bytesPerRow*c.height) }
    private static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/blue-lock-puzzle-tests")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let sizes: [(String, CGSize)] = [("main", .init(width: 1120, height: 760)), ("narrow", .init(width: 744, height: 700)), ("mini", .init(width: 300, height: 200))]
        check(BeatsBlueLockPuzzleArtwork.loopDuration == 24, "Ego drift retains24s loop")
        check(BeatsBlueLockPuzzleArtwork.samples(time: .nan, size: sizes[0].1).isEmpty, "Reject NaN time")
        check(BeatsBlueLockPuzzleArtwork.samples(time: .infinity, size: sizes[0].1).isEmpty, "Reject infinite time")
        check(BeatsBlueLockPuzzleArtwork.samples(time: 0, size: .zero).isEmpty, "Reject empty canvas")
        var maxStep: CGFloat = 0, maxLoopError: CGFloat = 0, maxVelocityError: CGFloat = 0
        var eyeIntersections = 0, canvasEscapes = 0, nativeImages = 0
        var imageHashes: [String: String] = [:]
        for (name, size) in sizes {
            let portrait = BeatsBlueLockSketchArtwork.bounds(size: size)
            let eye = CGRect(x: portrait.minX+portrait.width*0.376, y: portrait.minY+portrait.height*0.08, width: portrait.width*0.14, height: portrait.height*0.275)
            let u = min(size.width, size.height), dt = 1.0/60
            var previous = BeatsBlueLockPuzzleArtwork.samples(time: -dt, size: size)
            for frame in 0...1440 {
                let samples = BeatsBlueLockPuzzleArtwork.samples(time: Double(frame)*dt, size: size)
                check(samples.count == 24 && samples.map(\.id) == Array(0..<24), "Stable24 Ego drift IDs")
                for (id, piece) in samples.enumerated() {
                    let values = [piece.center.x, piece.center.y, piece.size, piece.rotation, piece.scaleX, piece.scaleY, piece.shear, piece.depth, piece.opacity]
                    check(values.allSatisfy(\.isFinite) && piece.size > 0 && piece.scaleX > 0 && piece.scaleY > 0 && piece.opacity > 0 && piece.opacity <= 1, "Finite positive pose")
                    let bounds = pathBounds(piece)
                    check(bounds.width > 1 && bounds.height > 1, "Readable native jigsaw")
                    if bounds.intersects(eye) { eyeIntersections += 1 }
                    if !CGRect(origin: .zero, size: size).contains(bounds) { canvasEscapes += 1 }
                    maxStep = max(maxStep, distance(piece.center, previous[id].center)/u)
                }
                previous = samples
            }
            let start = BeatsBlueLockPuzzleArtwork.samples(time: 0, size: size), end = BeatsBlueLockPuzzleArtwork.samples(time: 24, size: size)
            let epsilon = 0.0001
            let before = BeatsBlueLockPuzzleArtwork.samples(time: -epsilon, size: size), after = BeatsBlueLockPuzzleArtwork.samples(time: epsilon, size: size)
            let loopBefore = BeatsBlueLockPuzzleArtwork.samples(time: 24-epsilon, size: size), loopAfter = BeatsBlueLockPuzzleArtwork.samples(time: 24+epsilon, size: size)
            for id in 0..<24 {
                maxLoopError = max(maxLoopError, distance(start[id].center, end[id].center), abs(start[id].rotation-end[id].rotation))
                let incoming = CGPoint(x: (loopAfter[id].center.x-loopBefore[id].center.x)/(2*epsilon), y: (loopAfter[id].center.y-loopBefore[id].center.y)/(2*epsilon))
                let outgoing = CGPoint(x: (after[id].center.x-before[id].center.x)/(2*epsilon), y: (after[id].center.y-before[id].center.y)/(2*epsilon))
                maxVelocityError = max(maxVelocityError, distance(incoming, outgoing)/u)
            }
            var movingHashes = Set<String>()
            for time in [0.0, 3, 6, 9, 12, 15, 18, 21] {
                let context = bitmap(size: size, time: time), key = "ego-drift-\(name)-t\(Int(time))"
                let hash = digest(pixels(context)); movingHashes.insert(hash); imageHashes[key] = hash
                let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent(key+"-2x.png") as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(destination, context.makeImage()!, nil)
                check(CGImageDestinationFinalize(destination), "Native PNG export"); nativeImages += 1
            }
            check(movingHashes.count == 8, "\(name) eight actually moving puzzle phases")
            let full = pixels(bitmap(size: size, time: 3.25)), faded = pixels(bitmap(size: size, time: 3.25, alpha: 0.4))
            let fullAlpha = stride(from: 3, to: full.count, by: 4).reduce(UInt64(0)) { $0+UInt64(full[$1]) }
            let fadedAlpha = stride(from: 3, to: faded.count, by: 4).reduce(UInt64(0)) { $0+UInt64(faded[$1]) }
            check(fullAlpha > 0 && fadedAlpha > 0 && fadedAlpha < fullAlpha*8/10, "Painter honors caller fade")
        }
        check(eyeIntersections == 0, "No pieces cross portrait eye")
        check(canvasEscapes == 0, "All pieces fit all3 canvases")
        check(maxStep < 0.0025, "Bounded60Hz motion increments")
        check(maxLoopError < 0.000001, "Periodic pose closure")
        check(maxVelocityError < 0.000001, "Continuous loop velocity")
        let report: [String: Any] = ["checks": checks, "failures": failures, "treatment": "Ego drift only", "pieceCount": 24, "loopSeconds": 24, "poseFramesPerCanvas": 1441, "canvases": sizes.map(\.0), "native2xImages": nativeImages, "max60HzStepNormalized": Double(maxStep), "maxLoopPoseError": Double(maxLoopError), "maxLoopVelocityErrorNormalized": Double(maxVelocityError), "eyeIntersections": eyeIntersections, "canvasEscapes": canvasEscapes, "imageHashes": imageHashes, "scope": "Pure geometry and CGContext; no NSApplication, native window, GUI automation or installed compositor measurement."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("verification.json"))
        print("\(failures.isEmpty ? "PASS" : "FAIL") \(checks) Ego drift checks, \(nativeImages) native2x CGImages; \(failures.count) failures; no GUI")
        for failure in failures { print(failure) }
        if !failures.isEmpty { exit(1) }
    }
}

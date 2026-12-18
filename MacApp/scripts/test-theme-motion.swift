import AppKit
import SwiftUI
import CryptoKit
import Darwin

@MainActor private final class WeakMotionBox { weak var view: BeatsThemeMotionView? }
@MainActor private final class ThemeCompositeView: NSView { override var isFlipped: Bool { true } }

private struct NativeMotionRaster {
    let file: String
    let pngSHA256: String
    let pixelSHA256: String
    let sampledAlphaPixels: Int
    let maximumSampledAlpha: UInt8
    let pixelBytes: Data
    let pixelWidth: Int, pixelHeight: Int, bytesPerRow: Int, alphaIndex: Int
    var report: [String: Any] {
        ["file": file, "pngSHA256": pngSHA256, "pixelSHA256": pixelSHA256,
         "sampledAlphaPixels": sampledAlphaPixels, "maximumSampledAlpha": Int(maximumSampledAlpha),
         "alphaSampleStride": 2, "scale": 1]
    }
}

@main @MainActor enum ThemeMotionTests {
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/theme-motion-1.21")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var gates = 0, samples = 0, results: [[String: Any]] = [], compositeCount = 0
        var channelCaptures = 0, combinedRevisionCaptures = 0, channelChecks = 0
        var channelFailures: [String] = []
        let size = CGSize(width: 1120, height: 790)
        for theme in MacBeatsAppTheme.allCases {
            for bits in 0..<256 {
                let flags = (0..<8).map { bits & (1 << $0) != 0 }
                let expected = flags[0] && theme != .original && flags[1] && flags[2] && flags[3] && !flags[4] && flags[5] && !flags[6] && !flags[7]
                let actual = BeatsThemeMotionView.shouldAnimate(enabled: flags[0], theme: theme, attached: flags[1], visible: flags[2], windowVisible: flags[3], occluded: flags[4], appActive: flags[5], reduceMotion: flags[6], reduceTransparency: flags[7])
                precondition(actual == expected, "Motion gate mismatch \(theme) \(bits)"); gates += 1
            }
            // This retained finite-anchor diagnostic predates the independent
            // drawing channels. It is not an assertion of their drawn positions.
            var last: BeatsThemeMotionSample?, changing = false
            for step in 0...1000 {
                let sample = BeatsThemeMotionView.sample(theme: theme, time: Double(step) / 30, size: size)
                precondition(sample.center.x.isFinite && sample.center.y.isFinite && sample.rotation.isFinite && sample.pulse.isFinite)
                precondition(sample.center.x >= 0 && sample.center.x <= size.width && sample.center.y >= 0 && sample.center.y <= size.height)
                precondition(sample.pulse >= 0 && sample.pulse <= 1)
                if let last, last != sample { changing = true }
                last = sample; samples += 1
            }
            precondition(changing == (theme != .original), "Original has a quiet legacy diagnostic; illustrated legacy samples change")
            let lifetime = WeakMotionBox()
            try autoreleasepool {
            var motion: BeatsThemeMotionView? = BeatsThemeMotionView(frame: NSRect(origin: .zero, size: size))
            lifetime.view = motion
            motion!.configure(theme: theme, enabled: true)
            precondition(!motion!.animationRunning, "Detached scenes cannot start clocks")
            precondition(motion!.hitTest(NSPoint(x: 10, y: 10)) == nil, "Artwork must not steal input")
            var hashes = Set<String>(), files: [String] = []
            for time in [0.0, 1.7, 5.3] {
                motion!.render(at: time)
                precondition(!motion!.animationRunning && motion!.sampleTime == time)
                let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2240, pixelsHigh: 1580, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                image.size = size; motion!.cacheDisplay(in: motion!.bounds, to: image)
                let data = image.representation(using: .png, properties: [:])!
                hashes.insert(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
                let file = theme.rawValue.replacingOccurrences(of: " ", with: "-") + "-phase-\(time)-2x.png"
                try data.write(to: out.appendingPathComponent(file)); files.append(file)
            }
            precondition(hashes.count == (theme == .original ? 1 : 3), "Each sampled illustration must visibly move: \(theme)")
            let independent = try independentChannelEvidence(theme: theme, motion: motion!, size: size, out: out)
            channelCaptures += independent.channelCaptures
            combinedRevisionCaptures += independent.combinedCaptures
            channelChecks += independent.checks
            channelFailures.append(contentsOf: independent.failures)
            let composite = theme == .original ? [:] : try compositeEvidence(theme: theme, motion: motion!, size: size, out: out)
            if theme != .original { compositeCount += 4 }
            // Process CPU spent submitting the real AppKit vector drawing,
            // not WindowServer presentation rate or an FPS claim.
            let bench = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1120, pixelsHigh: 790, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            bench.size = size
            var drawCPU: [Double] = []
            for frame in 0..<60 {
                motion!.render(at: Double(frame) / 30)
                let began = Double(clock()) / Double(CLOCKS_PER_SEC)
                motion!.cacheDisplay(in: motion!.bounds, to: bench)
                drawCPU.append((Double(clock()) / Double(CLOCKS_PER_SEC) - began) * 1000)
            }
            let sortedCPU = drawCPU.sorted()
            let ticks = motion!.tickCount
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            precondition(motion!.tickCount == ticks && !motion!.animationRunning, "Deterministic sampling cannot leave a timer")
            motion!.resumeLiveMotion(); precondition(!motion!.animationRunning, "Detached live mode cannot run")
            motion!.isHidden = true; motion!.refreshAnimationState(); precondition(!motion!.animationRunning)
            motion!.configure(theme: theme, enabled: false); precondition(!motion!.animationRunning)
            motion!.isHidden = false
            let cleared = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1120, pixelsHigh: 790, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            cleared.size = size; motion!.cacheDisplay(in: motion!.bounds, to: cleared)
            let alphaIndex = cleared.bitmapFormat.contains(.alphaFirst) ? 0 : 3
            var remainingInk = 0
            if let data = cleared.bitmapData {
                for y in 0..<cleared.pixelsHigh { for x in 0..<cleared.pixelsWide {
                    if data[y * cleared.bytesPerRow + x * 4 + alphaIndex] != 0 { remainingInk += 1 }
                } }
            }
            precondition(remainingInk == 0, "Turning theme motion off must clear its native drawing")
            motion = nil
            results.append(["theme": theme.rawValue, "legacyAnchorDiagnosticChanges": changing, "independentChannelEvidence": independent.report, "phaseRasters": files, "uniquePhaseRasters": hashes.count, "staticAndMotionComposition": composite, "releasedAfterTeardown": true, "nativeDrawCPU": ["frames": 60, "meanMilliseconds": drawCPU.reduce(0,+)/Double(drawCPU.count), "p95Milliseconds": sortedCPU[Int(Double(sortedCPU.count - 1)*0.95)], "scope": "clock() process CPU during 1x AppKit cacheDisplay submission; excludes WindowServer/compositor; not display FPS"]])
            }
            // AppKit cacheDisplay retains temporary drawing objects until the
            // autorelease pool drains; only then is weak lifetime meaningful.
            precondition(lifetime.view == nil, "No notification/timer retain cycle after AppKit drawing autoreleases drain")
        }
        let report: [String: Any] = ["passed": channelFailures.isEmpty, "motionGateChecks": gates, "finiteMotionSamples": samples,
            "finiteMotionSampleScope": "Retained legacy anchor diagnostics only; actual per-channel positions and visible changes are established by the independent native rasters.",
            "themes": results, "staticAndMotionCompositeCaptures": compositeCount,
            "independentChannel1xCaptures": channelCaptures, "combinedRevision1xCaptures": combinedRevisionCaptures,
            "independentChannelChecks": channelChecks, "independentChannelFailures": channelFailures,
            "productionPreferencesChanged": false, "scope": "Exhaustive pure lifecycle gates, actual native deterministic vector drawing, all independent channels across five revisions and three times, detached/sampled/hidden/disabled no-clock behavior and deallocation. Raw pixel hashes and sampled alpha establish drawn changes, not aesthetic superiority or acoustic beat accuracy. Active-window cadence and WindowServer smoothness are not established by this fixture; installed observations are recorded separately. This fixture does not activate or operate the installed app."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        precondition(channelFailures.isEmpty, "Independent motion evidence failed; see verification.json: " + channelFailures.joined(separator: "; "))
        print("PASS theme motion: \(gates) gates, \(samples) legacy diagnostic samples, 27 native2x phases + \(compositeCount) static/motion composites; \(channelCaptures) independent1x channel phases, \(combinedRevisionCaptures) revision composites and \(channelChecks) channel/state checks; teardown/input pass. \(out.path)")
    }

    /// Keep the channel matrix separate from legacy anchor diagnostics. Every
    /// channel is drawn by the actual production NSView, without a live clock.
    /// Failures are collected before assertion so a bad first channel cannot
    /// hide regressions in the rest of a newly authored theme batch.
    static func independentChannelEvidence(theme: MacBeatsAppTheme, motion: BeatsThemeMotionView, size: CGSize, out: URL)
        throws -> (report: [String: Any], channelCaptures: Int, combinedCaptures: Int, checks: Int, failures: [String]) {
        let elements = BeatsThemeMotionArtwork.elements(for: theme)
        let slug = theme.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
        let folder = out.appendingPathComponent("independent-channels/" + slug)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var failures: [String] = [], checks = 0, channelCaptures = 0, combinedCaptures = 0
        func expect(_ condition: Bool, _ message: String) {
            checks += 1
            if !condition { failures.append(theme.rawValue + ": " + message) }
        }
        expect(Set(elements).count == elements.count, "Channel identifiers must be unique")
        expect(theme == .original ? elements.isEmpty : (3...4).contains(elements.count), "Original has zero channels; each illustrated theme has three or four")
        var revisions: [[String: Any]] = [], combinedHashes = Set<String>()
        var productionCombinedHash: String?
        if theme != .original {
            for revision in 1...5 {
                let revisionFolder = folder.appendingPathComponent("revision-\(revision)")
                try FileManager.default.createDirectory(at: revisionFolder, withIntermediateDirectories: true)
                motion.render(at: 1.7, revision: revision)
                let combined = try autoreleasepool { try captureMotion1x(motion, file: "combined-1.7-1x.png", folder: revisionFolder) }
                combinedCaptures += 1
                expect(combined.sampledAlphaPixels > 0, "R\(revision) combined motion must paint actual alpha")
                expect(!motion.animationRunning, "R\(revision) combined deterministic raster must not start a timer")
                combinedHashes.insert(combined.pixelSHA256)
                if revision == 5 { productionCombinedHash = combined.pixelSHA256 }
                var channels: [[String: Any]] = []
                for element in elements {
                    let channelFolder = revisionFolder.appendingPathComponent(element)
                    try FileManager.default.createDirectory(at: channelFolder, withIntermediateDirectories: true)
                    var phases: [[String: Any]] = [], hashes = Set<String>()
                    for time in [0.0, 1.7, 5.3] {
                        motion.render(at: time, revision: revision, element: element)
                        let raster = try autoreleasepool { try captureMotion1x(motion, file: "phase-\(time)-1x.png", folder: channelFolder) }
                        channelCaptures += 1
                        expect(motion.sampleTime == time && !motion.animationRunning, "R\(revision) \(element) at \(time)s remains deterministic without a timer")
                        let fadeBoundary = theme == .superman && element == "rising-flight" && revision <= 3 && time == 0
                        expect(fadeBoundary ? raster.sampledAlphaPixels == 0 : raster.sampledAlphaPixels > 0,
                            "R\(revision) \(element) at \(time)s must follow its visible passage or intentional transparent cycle boundary")
                        hashes.insert(raster.pixelSHA256)
                        var phase = raster.report; phase["time"] = time
                        phase["expectedTransparentCycleBoundary"] = fadeBoundary; phases.append(phase)
                    }
                    expect(hashes.count == 3, "R\(revision) \(element) must produce three different actual pixel rasters")
                    channels.append(["element": element, "phases": phases, "uniquePixelRasters": hashes.count])
                }
                revisions.append(["revision": revision, "combined": combined.report, "channels": channels])
            }
            expect(combinedHashes.count == 5, "All five combined motion revisions must be visibly different at 1.7s")
        } else {
            motion.render(at: 1.7)
            let quiet = try autoreleasepool { try captureMotion1x(motion, file: "original-quiet-1x.png", folder: folder) }
            expect(quiet.sampledAlphaPixels == 0, "Original must remain completely quiet")
        }
        // Unknown identifiers must not accidentally fall through to all channels.
        let invalidElement = "__not-a-production-motion-element__"
        expect(!elements.contains(invalidElement), "Invalid-channel sentinel must remain invalid")
        motion.render(at: 1.7, revision: 1, element: invalidElement)
        let invalid = try autoreleasepool { try captureMotion1x(motion, file: "invalid-channel-1x.png", folder: folder) }
        expect(invalid.sampledAlphaPixels == 0, "An invalid channel must paint no alpha")
        expect(!motion.animationRunning, "Invalid deterministic channel cannot start a clock")
        // Omitting revision and element must clear both prior fixture overrides.
        motion.render(at: 1.7)
        let defaultRender = try autoreleasepool { try captureMotion1x(motion, file: "default-render-reset-1x.png", folder: folder) }
        if let productionCombinedHash {
            expect(defaultRender.pixelSHA256 == productionCombinedHash, "render(at:) must clear channel/revision overrides and draw configured R5")
        } else { expect(defaultRender.sampledAlphaPixels == 0, "Original stays quiet after resetting a filter") }
        // The sampled view has never advanced its detached phase. Resuming live
        // therefore must match the same configured R5 drawing sampled at zero.
        motion.render(at: 0)
        let zero = try autoreleasepool { try captureMotion1x(motion, file: "configured-zero-1x.png", folder: folder) }
        motion.render(at: 1.7, revision: 1, element: invalidElement)
        motion.resumeLiveMotion()
        let resumed = try autoreleasepool { try captureMotion1x(motion, file: "resume-live-reset-1x.png", folder: folder) }
        expect(motion.sampleTime == nil && !motion.animationRunning, "Detached resume clears deterministic time without starting a clock")
        expect(motion.revision == 5, "Fixture overrides must not mutate configured production revision")
        expect(resumed.pixelSHA256 == zero.pixelSHA256, "resumeLiveMotion() must clear channel/revision overrides, matching configured R5 at its untouched zero phase")
        var continuity: [[String: Any]] = []
        if theme == .superman {
            for (lane, boundary) in [(0, 7.0), (1, 4.06)] {
                let epsilon = 0.001
                motion.render(at: boundary-epsilon, revision: 5, element: "rising-flight")
                let before = try autoreleasepool { try captureMotion1x(motion, file: "flight-wrap-lane-\(lane)-before-1x.png", folder: folder) }
                motion.render(at: boundary+epsilon, revision: 5, element: "rising-flight")
                let after = try autoreleasepool { try captureMotion1x(motion, file: "flight-wrap-lane-\(lane)-after-1x.png", folder: folder) }
                let difference = normalizedPixelL1(before.pixelBytes, after.pixelBytes)
                expect(difference <= 0.0005, "R5 rising-flight lane \(lane) must fade continuously across \(boundary)s wrap; normalized raw RGBA L1=\(difference)")
                let exit = BeatsSupermanArtwork.flightPoint(progress: 1, size: size)
                let exitRegion = CGRect(x: exit.x-90, y: exit.y-75, width: 180, height: 150)
                let beforeExit = maximumAlpha(before, in: exitRegion), afterExit = maximumAlpha(after, in: exitRegion)
                // A registered positive control makes a wrong/empty ROI fail.
                // The other lane is spatially separate from this exit region.
                motion.render(at: boundary-0.7, revision: 5, element: "rising-flight")
                let reference = try autoreleasepool { try captureMotion1x(motion, file: "flight-wrap-lane-\(lane)-visible-reference-1x.png", folder: folder) }
                let visibleExit = maximumAlpha(reference, in: exitRegion)
                expect(visibleExit >= 32, "The exit ROI must contain the visible reference passage")
                expect(beforeExit <= 3 && afterExit <= 3, "Wrapping lane must be invisible at its actual endpoint, without full-canvas dilution")
                expect(!motion.animationRunning, "Wrap-boundary sampling cannot create a timer")
                continuity.append(["element": "rising-flight", "revision": 5, "lane": lane,
                    "boundaryTime": boundary, "epsilonSeconds": epsilon,
                    "before": before.report, "after": after.report,
                    "visibleReference": reference.report, "exitROI": [exitRegion.minX,exitRegion.minY,exitRegion.width,exitRegion.height],
                    "maximumExitAlphaBefore": Int(beforeExit), "maximumExitAlphaAfter": Int(afterExit), "maximumReferenceExitAlpha": Int(visibleExit),
                    "normalizedMeanRGBAL1": difference, "maximumAcceptedMean": 0.0005,
                    "scope": "Raw bitmap mean absolute byte difference normalized by255 across the complete transparent canvas. Focused disappearance/wrap guard; not WindowServer frame cadence."])
            }
        }
        return (["elements": elements, "canvas": [size.width, size.height], "scale": 1,
                 "revisions": revisions, "uniqueCombinedRevisionPixelRasters": combinedHashes.count,
                 "stateChecks": ["invalidChannel": invalid.report, "defaultRender": defaultRender.report,
                                 "configuredZero": zero.report, "resumed": resumed.report],
                 "wrapContinuity": continuity, "checks": checks, "failures": failures,
                 "scope": "Actual transparent production NSView at 1x; alpha sampled every two pixels and raw bitmap bytes hashed independently of PNG metadata. Phase differences establish actual drawing, not a quality ranking."],
                channelCaptures, combinedCaptures, checks, failures)
    }

    /// Fresh, zeroed storage prevents an unknown/empty channel from inheriting
    /// earlier ink. A 2px alpha stride keeps the large channel matrix inexpensive.
    private static func captureMotion1x(_ view: BeatsThemeMotionView, file: String, folder: URL) throws -> NativeMotionRaster {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width), pixelsHigh: Int(view.bounds.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size
        let bytes = bitmap.bytesPerRow * bitmap.pixelsHigh
        guard let storage = bitmap.bitmapData else { throw CocoaError(.fileReadUnknown) }
        storage.initialize(repeating: 0, count: bytes)
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let alphaIndex = bitmap.bitmapFormat.contains(.alphaFirst) ? 0 : 3
        var alphaPixels = 0, maximumAlpha: UInt8 = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                let alpha = storage[y * bitmap.bytesPerRow + x * 4 + alphaIndex]
                if alpha != 0 { alphaPixels += 1 }
                maximumAlpha = max(maximumAlpha, alpha)
            }
        }
        let pixels = Data(bytes: storage, count: bytes)
        let png = bitmap.representation(using: .png, properties: [:])!
        try png.write(to: folder.appendingPathComponent(file))
        func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        return NativeMotionRaster(file: file, pngSHA256: hash(png), pixelSHA256: hash(pixels), sampledAlphaPixels: alphaPixels, maximumSampledAlpha: maximumAlpha, pixelBytes: pixels,
                                  pixelWidth: bitmap.pixelsWide, pixelHeight: bitmap.pixelsHigh, bytesPerRow: bitmap.bytesPerRow, alphaIndex: alphaIndex)
    }

    private static func maximumAlpha(_ raster: NativeMotionRaster, in rect: CGRect) -> UInt8 {
        let x0=max(0,Int(rect.minX)),x1=min(raster.pixelWidth,Int(rect.maxX.rounded(.up)))
        let y0=max(0,Int(rect.minY)),y1=min(raster.pixelHeight,Int(rect.maxY.rounded(.up)))
        guard x0<x1,y0<y1 else{return 0}
        return raster.pixelBytes.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var result:UInt8=0
            for y in y0..<y1 {for x in x0..<x1 {result=max(result,bytes[y*raster.bytesPerRow+x*4+raster.alphaIndex])}}
            return result
        }
    }

    private static func normalizedPixelL1(_ before: Data, _ after: Data) -> Double {
        precondition(before.count == after.count && !before.isEmpty, "Comparable native bitmap sizes required")
        return before.withUnsafeBytes { (a: UnsafeRawBufferPointer) in
            after.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                var sum: UInt64 = 0
                for index in 0..<a.count { sum += UInt64(abs(Int(a[index])-Int(b[index]))) }
                return Double(sum) / (Double(a.count)*255)
            }
        }
    }

    /// Overlay the same sampled production NSView on its actual static backdrop.
    /// Both receive identical canvas bounds, so orbit/thread/net registration can
    /// be reviewed directly without a second timer or a stand-in drawing.
    static func compositeEvidence(theme: MacBeatsAppTheme, motion: BeatsThemeMotionView, size: CGSize, out: URL) throws -> [String: Any] {
#if MACBEATS_ART_DIRECTION_122
        let light = theme.prefersLightInterface
#else
        let light = false
#endif
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        let root = ThemeCompositeView(frame: NSRect(origin: .zero, size: size))
        let background = NSHostingView(rootView: BeatsThemeBackdrop(theme: theme).environment(\.macBeatsTheme, theme).environment(\.beatsThemeArtPass, 0).preferredColorScheme(light ? .light : .dark))
        background.frame = root.bounds; background.autoresizingMask = [.width, .height]
        root.addSubview(background); window.contentView = root
        defer { motion.removeFromSuperview(); window.contentView = nil; window.close() }
        root.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.12)); root.layoutSubtreeIfNeeded()
        let slug = theme.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
        let staticFile = "\(slug)-static-backdrop-2x.png"
        let still = try capture(root, to: out.appendingPathComponent(staticFile))
        var phases: [[String: Any]] = [], images: [(NSBitmapImageRep, String)] = [(still.0, "Static backdrop")], hashes = Set<String>()
        motion.frame = root.bounds; motion.autoresizingMask = [.width, .height]; root.addSubview(motion)
        for time in [0.0, 1.7, 5.3] {
            motion.render(at: time)
            precondition(!motion.animationRunning, "Composition review must not create a live timer")
            let file = "\(slug)-static-plus-motion-\(time)-2x.png"
            let result = try capture(root, to: out.appendingPathComponent(file))
            precondition(result.1 != still.1, "The sampled production motion must paint over its backdrop")
            hashes.insert(result.1); images.append((result.0, "Static + motion · \(time)s"))
            phases.append(["time": time, "file": file, "sha256": result.1])
        }
        precondition(hashes.count == 3, "Composite phases must visibly change")
        let contactFile = "\(slug)-static-motion-contact.png"
        try contact(images, to: out.appendingPathComponent(contactFile))
        return ["canvas": [size.width, size.height], "nativeAppearance": light ? "Aqua" : "DarkAqua", "staticFile": staticFile, "staticSHA256": still.1,
            "phases": phases, "contactFile": contactFile, "sampledMotionClocks": 0,
            "scope": "Actual static SwiftUI backdrop plus the same deterministic production motion view at identical bounds. Spatial registration and drawn changes; not live frame cadence."]
    }

    static func capture(_ view: NSView, to url: URL) throws -> (NSBitmapImageRep, String) {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: Int(view.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = bitmap.representation(using: .png, properties: [:])!; try data.write(to: url)
        return (bitmap, SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    static func contact(_ images: [(NSBitmapImageRep, String)], to url: URL) throws {
        let cell = NSSize(width: 560, height: 419), size = NSSize(width: CGFloat(images.count) * cell.width, height: cell.height)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.black.setFill(); NSRect(origin: .zero, size: size).fill()
        for (index, item) in images.enumerated() {
            let x = CGFloat(index) * cell.width, image = NSImage(size: item.0.size); image.addRepresentation(item.0)
            image.draw(in: NSRect(x: x, y: 24, width: cell.width, height: cell.height - 24))
            (item.1 as NSString).draw(in: NSRect(x: x + 8, y: 3, width: cell.width - 16, height: 18), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState(); try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}

import AppKit
import ImageIO

@MainActor private final class ResourceFixtureWindow: NSWindow {
    override var isVisible: Bool { true }
    override var occlusionState: NSWindow.OcclusionState { [] }
}

@main struct RenderQualityTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard LyricVisualStyle.allCases.count == 17, LyricVisualStyle.allCases.first == .simple,
            LyricVisualStyle.stackedType.rendererIndex == 14,
            LyricVisualStyle.waveform.rendererIndex == 15,
            LyricVisualStyle.simple.rendererIndex == 16,
            LyricVisualStyle.afterHours.rendererIndex == 17,
            LyricVisualStyle.punkRocker.rendererIndex == 18, LyricVisualStyle.jjk.rendererIndex == 24,
            !LyricVisualStyle.allCases.contains(.fisheye), !LyricVisualStyle.allCases.contains(.orbit),
            !LyricVisualStyle.allCases.contains(.cascade), !LyricVisualStyle.allCases.contains(.ripple),
            !LyricVisualStyle.allCases.contains(.waveform), !LyricVisualStyle.allCases.contains(.stackedType),
            !LyricVisualStyle.allCases.contains(.afterHours), !LyricVisualStyle.allCases.contains(.jjk), LyricVisualStyle.allCases.contains(.fisheyeVisual) else { throw failure("Style slots changed") }
        for (legacy, expected) in [("Cutout", LyricVisualStyle.sunflower), ("Neon Sign", .spiderVerse), ("Cinema", .sharks),
            ("Fisheye", .visual), ("Orbit", .constellation), ("Cascade", .ribbon), ("Ripple", .ribbon),
            ("Waveform", .moonwalk), ("Stacked Type", .punkRocker), ("After Hours", .shinobi), ("JJK", .visual)] {
            let encoded = try JSONEncoder().encode(legacy)
            guard LyricVisualStyle(rawValue: legacy) == expected,
                try JSONDecoder().decode(LyricVisualStyle.self, from: encoded) == expected else { throw failure("Legacy style migration") }
        }
        print("PASS17 styles: Simple first, JJK retired, liked slots preserved, legacy raw/Codable values migrate to replacement scenes")
        let destination = CommandLine.arguments.first { $0.hasPrefix("--output-directory=") }
            .map { String($0.dropFirst("--output-directory=".count)) } ?? "build/render-quality-1.9"
        let directory = URL(fileURLWithPath: destination)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if CommandLine.arguments.contains("--geometry-coalescing-only") { try auditGeometryCoalescing(directory); return }
        if CommandLine.arguments.contains("--alpha-masks-only") { try auditAlphaSymbolMasks(directory); return }
        if CommandLine.arguments.contains("--symbol-masks-only") { try auditCanonicalSymbolMasks(directory); return }
        if CommandLine.arguments.contains("--retired-resources-only") { try auditRetiredRasterResources(directory); return }
        if CommandLine.arguments.contains("--hidden-viewport-only") { try auditHiddenNativeViewport(directory); return }
        try auditInitialResources(directory)
        try auditHiddenNativeViewport(directory)
        try auditRetiredRasterResources(directory)
        try auditCanonicalSymbolMasks(directory)
        try auditAlphaSymbolMasks(directory)
        try auditGeometryCoalescing(directory)
        if CommandLine.arguments.contains("--resources-only") { return }
        if CommandLine.arguments.contains("--all-native") { try auditNativeResolution(directory); return }
        let frame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let view = LyricRendererView(frame: frame)
        var state = LyricRenderState(words: [.init(text: "wait"), .init(text: "another"), .init(text: "minute")],
            activeIndex: 2, style: .visual, animationIntensity: 0, playing: false)
        let paintOnly = CommandLine.arguments.contains("--paint-only")
        var styleFailures: [String] = []
        for style in (paintOnly ? [] : LyricVisualStyle.allCases) {
            do {
            state.style = style
            view.setDisplayScale(1); view.update(state); view.setRenderingEnabled(true)
            try settleStyleHandoff(view)
            guard let one = view.renderDisplaySnapshot(), one.width == 1728, one.height == 1117 else { throw failure("1x physical raster dimensions") }
            let nativeLayer = view.subviews.compactMap { $0 as? ConstellationRendererView }.first!.layer!
            let geometryOne = glyphGeometry(nativeLayer)
            let nativeVectorsOne = vectorGeometry(nativeLayer)
            let vectorsOne = vectorGeometry(view.layer!)
            let nativeColorsOne = layerColors(nativeLayer), parentColorsOne = layerColors(view.layer!)
            let glyphOne = style.usesNativeScene
                ? typographySnapshot(view.subviews.compactMap { $0 as? ConstellationRendererView }.first!, style: style, width: 1728, height: 1117) : one
            view.setDisplayScale(2)
            guard let two = view.renderDisplaySnapshot(), two.width == 3456, two.height == 2234 else { throw failure("Retina physical raster dimensions") }
            if style.usesNativeScene {
                guard geometryOne == glyphGeometry(nativeLayer), nativeVectorsOne == vectorGeometry(nativeLayer),
                      vectorsOne == vectorGeometry(view.layer!) else { throw failure("\(style.rawValue): backing scale altered actual layer geometry") }
                guard nativeColorsOne == layerColors(nativeLayer), parentColorsOne == layerColors(view.layer!) else {
                    throw failure("\(style.rawValue): backing scale altered actual color/gradient/opacity properties")
                }
            }
            let glyphTwo = style.usesNativeScene
                ? typographySnapshot(view.subviews.compactMap { $0 as? ConstellationRendererView }.first!, style: style, width: 3456, height: 2234) : two
            let report = view.qualityDiagnostics
            if !style.usesNativeScene {
                guard report["rasterWidth"] as? Int == report["targetSourceWidth"] as? Int, report["rasterHeight"] as? Int == report["targetSourceHeight"] as? Int,
                    report["drawableWidth"] as? Int == 3456, report["drawableHeight"] as? Int == 2234 else { throw failure("Texture/drawable did not use actual 2x pixels") }
            }
            // Soft Core Animation shadows can cross a low alpha threshold at
            // different sample densities. Compare the opaque glyph core.
            let threshold: UInt8 = style.usesNativeScene ? 220 : 32
            // Measure the glyph scene independently: crossing translucent prop
            // strokes can exceed an alpha cutoff at different sample densities.
            // Their actual vector geometry is asserted above and the complete
            // composition's pixel dimensions/tint/clear margins remain checked.
            let a = occupied(glyphOne, minimumAlpha: threshold), pixels = occupied(glyphTwo, minimumAlpha: threshold)
            // Use the SAME eroded opaque glyph-core locations at both scales.
            // Independent chromatic/opacity thresholds select different AA
            // outline populations at1x and2x, despite unchanged actual colors.
            let core = try sameCoreTint(glyphOne, glyphTwo, style: style.rawValue)
            guard zip(core.first, core.second).allSatisfy({ abs($0 - $1) < 0.025 }) else {
                throw failure("\(style.rawValue): same-core glyph tint \(core.first) → \(core.second)")
            }
            let tintA = foregroundTint(one), tintB = foregroundTint(two)
            guard zip(tintA.colors, tintB.colors).allSatisfy({ abs($0 - $1) < 0.025 }),
                  abs(tintA.coverage - tintB.coverage) < 0.025 else {
                throw failure("\(style.rawValue): full alpha-weighted composition tint/coverage changed")
            }
            let b = CGRect(x: pixels.minX / 2, y: pixels.minY / 2, width: pixels.width / 2, height: pixels.height / 2)
            let originTolerance: CGFloat = style.usesNativeScene ? 4 : 2
            let sizeTolerance: CGFloat = style.usesNativeScene ? 5 : 3
            guard abs(a.minX - b.minX) <= originTolerance, abs(a.minY - b.minY) <= originTolerance,
                abs(a.width - b.width) <= sizeTolerance, abs(a.height - b.height) <= sizeTolerance else { throw failure("\(style.rawValue): Retina changed logical bounds \(a) → \(b)") }
            guard alpha(two, x: 1728, y: 20) == 0, alpha(two, x: 1728, y: 2214) == 0 else { throw failure("Transparent clock/login margins") }
            let name = style.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
            try save(one, directory.appendingPathComponent("\(name)-1x.png")); try save(two, directory.appendingPathComponent("\(name)-2x.png"))
            guard let reference = view.renderSnapshot(), reference.width == 1600 else { throw failure("Reference resolution changed") }
            view.update(state)
            if !style.usesNativeScene {
                guard view.qualityDiagnostics["rasterWidth"] as? Int == view.qualityDiagnostics["targetSourceWidth"] as? Int else { throw failure("Reference capture left a low-resolution on-screen texture") }
            } else {
                view.setDisplayScale(1)
                let first = view.qualityDiagnostics["maximumTextContentsScale"] as? Double ?? 0
                view.setDisplayScale(2)
                let second = view.qualityDiagnostics["maximumTextContentsScale"] as? Double ?? 0
                guard first >= 1.5, abs(second - first * 2) < 0.001 else { throw failure("\(style.rawValue) animated glyph cache is not Retina-scaled") }
                let native = view.subviews.compactMap { $0 as? ConstellationRendererView }.first!
                var large = state; large.fontScale = 1.8; view.update(large)
                _ = view.renderDisplaySnapshot()
                guard adequateGlyphCaches(native.layer!, displayScale: 2) else { throw failure("\(style.rawValue) magnifies glyph/vector layers beyond their backing resolution") }
                view.update(state)
            }
            for invalidIndex in [-1, state.words.count] {
                var missing = state; missing.activeIndex = invalidIndex
                if invalidIndex == -1 { missing.words = [] }
                view.update(missing)
                guard let blank = view.renderDisplaySnapshot(), occupied(blank, minimumAlpha: 0) == .zero else {
                    throw failure("\(style.rawValue): missing/invalid lyric state retained text or motifs")
                }
                let native = view.subviews.compactMap { $0 as? ConstellationRendererView }.first!
                guard !native.animationClockRunning else { throw failure("Missing lyrics retained animation clock") }
            }
            view.update(state)
            guard let restored = view.renderDisplaySnapshot(), occupied(restored, minimumAlpha: 0) != .zero else {
                throw failure("\(style.rawValue): available lyrics did not recover after clear")
            }
            print("PASS \(style.rawValue): 1728×1117 points → 3456×2234 pixels; logical geometry, tint, margins, glyph backing and empty-state clearing preserved")
            fflush(stdout)
            } catch {
                styleFailures.append("\(style.rawValue): \(error)")
                print("FAIL \(style.rawValue): \(error)"); fflush(stdout)
            }
        }
        guard styleFailures.isEmpty else { throw failure("All-style density audit failed: \(styleFailures.joined(separator: "; "))") }
        let paintView = LyricRendererView(frame: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        paintView.setDisplayScale(1)
        var paint = LyricRenderState(words: ["carry", "every", "feeling", "home"].map { RenderedWord(text: $0) },
            activeIndex: 1, progress: 0.12, style: .divideInk, animationIntensity: 0, playing: false)
        paintView.update(paint)
        let blue = NSColor(srgbRed: 0.25, green: 0.59, blue: 0.72, alpha: 1)
        let firstPaint = paintView.renderDisplaySnapshot(background: blue)!
        let paintedLayer = paintView.subviews.compactMap { $0 as? ConstellationRendererView }.first!.layer!
        let firstReveal = maskWidths(paintedLayer).max() ?? 0
        paint.progress = 0.88; paintView.update(paint)
        let lastPaint = paintView.renderDisplaySnapshot(background: blue)!
        try save(firstPaint, directory.appendingPathComponent("divide-ink-paint-12.png"))
        try save(lastPaint, directory.appendingPathComponent("divide-ink-paint-88.png"))
        let lastReveal = maskWidths(paintedLayer).max() ?? 0
        let paintDifference = foregroundDifference(firstPaint, lastPaint)
        guard lastReveal > firstReveal, paintDifference > 0.0001 else {
            throw failure("Paint strip does not reveal with lyric timing (mask \(firstReveal)→\(lastReveal), pixels \(paintDifference))")
        }
        paintView.setRenderingEnabled(false)
        print("PASS Divide Ink: actual timed strip reveal over a colored wallpaper; frayed paint snapshots saved")
        if paintOnly { return }
        for style in [LyricVisualStyle.punkRocker, .moonwalk, .simple] {
            let region = LyricRendererView(frame: CGRect(x: 0, y: 0, width: 1600, height: 450))
            let words = (0..<75).map { RenderedWord(text: ["let", "the", "light", "stay", "near"][$0 % 5], lineID: $0 / 5) }
            let sizing = LyricRenderState(words: words, activeIndex: 32, style: style, animationIntensity: 0, playing: false,
                typographyReferenceSize: CGSize(width: 1600, height: 900))
            region.setDisplayScale(2); region.update(sizing)
            _ = region.renderDisplaySnapshot()
            let native = region.subviews.compactMap { $0 as? ConstellationRendererView }.first!
            let initialSizes = nativeTextSizes(native.layer!)
            let smallCount = (native.sceneDiagnostics["selectedIndexes"] as? [Int])?.count ?? 0
            region.frame.size.height = 900; region.layoutSubtreeIfNeeded(); region.update(sizing)
            _ = region.renderDisplaySnapshot()
            let largerSizes = nativeTextSizes(native.layer!)
            let largeCount = (native.sceneDiagnostics["selectedIndexes"] as? [Int])?.count ?? 0
            guard initialSizes.max() == largerSizes.max(), largeCount > smallCount else {
                throw failure("\(style.rawValue): larger area changed base font or failed to add context (\(smallCount)→\(largeCount))")
            }
            region.frame.size.width = 1100; region.layoutSubtreeIfNeeded(); region.update(sizing)
            _ = region.renderDisplaySnapshot()
            guard nativeTextSizes(native.layer!).max() == initialSizes.max() else { throw failure("\(style.rawValue): region width changed base font") }
            guard adequateGlyphCaches(native.layer!, displayScale: 2) else { throw failure("Region glyph cache backing") }
            region.setRenderingEnabled(false)
            print("PASS \(style.rawValue): region resize adds context without enlarging base font; Retina glyph caches preserved")
        }
        for style in [LyricVisualStyle.visual, .fisheyeVisual] {
            var rapid = LyricRenderState(words: "let these little lights carry every feeling across the quiet room tonight".split(separator: " ").map { RenderedWord(text: String($0)) }, activeIndex: 0, style: style)
            view.update(rapid); _ = view.renderDisplaySnapshot()
            rapid.activeIndex = 1; view.update(rapid)
            for index in 2...6 {
                Thread.sleep(forTimeInterval: 0.12)
                let before = view.renderDisplaySnapshot()!
                rapid.activeIndex = index; view.update(rapid)
                let after = view.renderDisplaySnapshot()!
                let difference = foregroundDifference(before, after)
                guard difference < 0.05 else { throw failure("Rapid \(style.rawValue) retarget snapped (foreground difference \(difference))") }
            }
            print("PASS \(style.rawValue): interrupted 120 ms adjacent-word transitions preserve composed geometry/alpha")
        }
        let highlights: [(String, NSColor, Bool)] = [
            ("light-cream", NSColor(srgbRed: 0.97, green: 0.94, blue: 0.82, alpha: 1), true),
            ("neutral-gray", NSColor(white: 0.62, alpha: 1), true),
            ("dark-violet", NSColor(srgbRed: 0.16, green: 0.12, blue: 0.25, alpha: 1), false)
        ]
        for style in LyricVisualStyle.allCases where !style.usesNativeScene {
            for (name, highlight, expectsDark) in highlights {
                let contrast = LyricRenderState(words: [.init(text: "clarity")], activeIndex: 0, style: style,
                    primary: NSColor(srgbRed: 0.4, green: 0.7, blue: 0.6, alpha: 1), highlight: highlight,
                    animationIntensity: 0, playing: false)
                view.update(contrast)
                guard let image = view.renderDisplaySnapshot() else { throw failure("Contrast render") }
                let inks = inkPixels(image)
                guard expectsDark ? (inks.dark > 100 && inks.light < 10) : (inks.light > 100 && inks.dark < 10) else {
                    throw failure("\(style.rawValue) \(name): unreadable active ink (dark \(inks.dark), light \(inks.light))")
                }
                let styleName = style.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
                try save(image, directory.appendingPathComponent("contrast-\(styleName)-\(name).png"))
            }
            print("PASS \(style.rawValue): actual light/neutral highlights use dark glyphs; dark highlights retain white glyphs")
        }
        state.style = .constellation; view.setDisplayScale(1); view.update(state)
        let firstScale = view.qualityDiagnostics["maximumTextContentsScale"] as? Double ?? 0
        view.setDisplayScale(2)
        let secondScale = view.qualityDiagnostics["maximumTextContentsScale"] as? Double ?? 0
        guard firstScale >= 2.4, abs(secondScale - firstScale * 2) < 0.001 else { throw failure("Native glyph caches did not track the display scale and word magnification") }
        guard let native = view.renderDisplaySnapshot(), native.width == 3456, native.height == 2234 else { throw failure("Native 2x output") }
        try save(native, directory.appendingPathComponent("constellation-2x.png"))
        let huge = LyricRenderQuality.pixelSize(bounds: CGSize(width: 16000, height: 9000), scale: 4)
        guard max(huge.width, huge.height) <= 8192, huge.width * huge.height <= 24_000_000 else { throw failure("Texture allocation cap") }
        view.setRenderingEnabled(false)
        print("PASS native text scale: \(firstScale) → \(secondScale); transparent Retina renders; bounded large-display allocation")
    }

    /// Mirror the production ordering: a full-size overlay is activated before
    /// its first playback state arrives. Empty activation must not paint the
    /// default lens or capture that nonexistent frame as a style transition.
    @MainActor private static func auditInitialResources(_ directory: URL) throws {
        let size = NSSize(width: 1728, height: 1117)
        let window = ResourceFixtureWindow(contentRect: NSRect(origin: NSPoint(x: -18000, y: -18000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let words = (0..<40).map { RenderedWord(text: ["hold", "every", "bright", "moment"][$0 % 4], lineID: $0 / 4) }
        var checks = 0, failures: [String] = [], rows: [[String: Any]] = []
        func check(_ condition: Bool, _ message: String) {
            checks += 1
            if !condition { failures.append(message) }
        }
        func fresh() -> LyricRendererView {
            let renderer = LyricRendererView(frame: NSRect(origin: .zero, size: size))
            renderer.setExternalFrameDriving(true)
            renderer.setDisplayScale(2)
            window.contentView = renderer
            renderer.setRenderingEnabled(true)
            renderer.setDisplayScale(1); renderer.setDisplayScale(2)
            return renderer
        }
        func checkTransparent(_ image: CGImage?, _ message: String) throws -> Int {
            guard let image, let data=image.dataProvider?.data, let bytes=CFDataGetBytePtr(data) else {
                throw failure("Missing retained-presentation snapshot")
            }
            let alphaOffset=image.alphaInfo == .premultipliedFirst || image.alphaInfo == .first ? 0 : 3
            var occupied=0
            for y in 0..<image.height {
                for x in 0..<image.width where bytes[y*image.bytesPerRow+x*4+alphaOffset] != 0 { occupied += 1 }
            }
            check(occupied == 0,message)
            return occupied
        }
        for style in LyricVisualStyle.allCases where style.usesNativeScene {
            autoreleasepool {
                let renderer = fresh()
                let empty = renderer.qualityDiagnostics
                check(empty["bitmapAllocations"] as? Int == 0, "\(style.rawValue): empty activation allocates no CPU raster")
                check(empty["textureAllocations"] as? Int == 0, "\(style.rawValue): empty activation allocates no source texture")
                renderer.update(.init(words: words, activeIndex: 5, progress: 0.4, style: style, animationIntensity: 0, playing: false))
                let populated = renderer.qualityDiagnostics
                check(populated["bitmapAllocations"] as? Int == 0, "\(style.rawValue): native entry never allocates the unused lens bitmap")
                check(populated["textureAllocations"] as? Int == 0, "\(style.rawValue): native entry never allocates the unused lens texture")
                check(populated["styleHandoffCaptures"] as? Int == 0 && populated["styleBitmapCaptures"] as? Int == 0,
                    "\(style.rawValue): first scene does not capture an empty outgoing frame")
                check(populated["presentedCueIndex"] as? Int == 5, "\(style.rawValue): valid native cue is still presented")
                renderer.setRenderingEnabled(false)
                renderer.update(.init(words: [], activeIndex: -1, style: style, animationIntensity: 0, playing: false))
                renderer.setRenderingEnabled(true)
                let cleared = try? checkTransparent(renderer.renderTransitionSnapshot(includeHandoff:false),
                    "\(style.rawValue): disabled empty update is cleared on activation without forcing a new snapshot render")
                check(cleared != nil,"\(style.rawValue): retained native snapshot remains available")
                rows.append(["style": style.rawValue, "empty": empty, "populated": populated, "reactivatedEmptyPixels":cleared ?? -1])
                renderer.setRenderingEnabled(false); window.contentView = nil
            }
        }
        for style in [LyricVisualStyle.ship, .fisheyeVisual, .visual] {
            try autoreleasepool {
                let renderer = fresh()
                renderer.update(.init(words: words, activeIndex: 5, progress: 0.4, style: style, animationIntensity: 0, playing: false))
                let populated = renderer.qualityDiagnostics
                check(populated["bitmapAllocations"] as? Int == 1, "\(style.rawValue): first real raster allocates exactly one correctly sized CPU bitmap")
                check(populated["rasterWidth"] as? Int == populated["targetSourceWidth"] as? Int &&
                      populated["rasterHeight"] as? Int == populated["targetSourceHeight"] as? Int,
                    "\(style.rawValue): real source retains its full Retina and style oversampling resolution")
                check(populated["drawableWidth"] as? Int == 3456 && populated["drawableHeight"] as? Int == 2234,
                    "\(style.rawValue): drawable remains full Retina resolution")
                check(populated["styleHandoffCaptures"] as? Int == 0, "\(style.rawValue): first real raster has no empty outgoing crossfade")
                if renderer.subviews.compactMap({ $0 as? RuntimeMetalView }).first?.hasMetalRenderer == true {
                    check(populated["textureAllocations"] as? Int == 1, "\(style.rawValue): only the first useful source texture is allocated")
                }
                let nextStyle: LyricVisualStyle = style == .visual ? .ship : .visual
                renderer.update(.init(words: words, activeIndex: 5, progress: 0.4, style: nextStyle, animationIntensity: 0, playing: false))
                check(renderer.qualityDiagnostics["styleHandoffCaptures"] as? Int == 1,
                    "\(style.rawValue): populated outgoing raster still captures its real crossfade")
                renderer.update(.init(words: [], activeIndex: -1, style: nextStyle, animationIntensity: 0, playing: false))
                let occupied = try checkTransparent(renderer.renderTransitionSnapshot(includeHandoff:false),
                    "\(style.rawValue): explicit empty update still clears every retained pixel")
                renderer.update(.init(words:words,activeIndex:5,style:nextStyle,animationIntensity:0,playing:false))
                // Completion handlers release upload-pool readers on MainActor.
                // This synchronous readback-heavy fixture must drain those
                // handlers before checking an ordinary paused clear; otherwise
                // it intentionally exercises the pre-existing busy-pool fallback.
                RunLoop.main.run(until:Date().addingTimeInterval(0.02))
                let skippedBefore = renderer.qualityDiagnostics["skippedBusyUploads"] as? Int
                renderer.setRenderingEnabled(false)
                renderer.update(.init(words:[],activeIndex:-1,style:nextStyle,animationIntensity:0,playing:false))
                renderer.setRenderingEnabled(true)
                let reactivated = try checkTransparent(renderer.renderTransitionSnapshot(includeHandoff:false),
                    "\(style.rawValue): disabled empty update is cleared when rendering resumes")
                check(renderer.qualityDiagnostics["skippedBusyUploads"] as? Int == skippedBefore,
                    "\(style.rawValue): paused clear runs without upload-pool backpressure")
                rows.append(["style": style.rawValue, "populated": populated, "clearedVisiblePixels": occupied, "reactivatedEmptyPixels":reactivated])
                renderer.setRenderingEnabled(false); window.contentView = nil
            }
        }
        let report: [String: Any] = ["passed": failures.isEmpty, "checks": checks, "failures": failures,
            "nativeStyles": LyricVisualStyle.allCases.filter(\.usesNativeScene).count, "rasterStyles": 3,
            "rows": rows, "windowsPresented": false, "productionSettingsChanged": false,
            "scope": "Real native renderer resources and full Retina source dimensions; synthetic window visibility. This is not compositor FPS or process memory measurement."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: directory.appendingPathComponent("renderer-resource-verification.json"))
        guard failures.isEmpty else { throw failure(failures.joined(separator: "; ")) }
        print("PASS renderer resources: \(checks) checks, native cold entry zero unused raster/texture/capture; real Retina raster, populated handoff and explicit empty clear preserved")
    }
    @MainActor private static func auditHiddenNativeViewport(_ directory: URL) throws {
        let size=NSSize(width:1728,height:1117)
        let words=["hold","every","electroencephalographically","bright","moment","tonight","over","the","city"]
            .enumerated().map { RenderedWord(text:$0.element,lineID:$0.offset/3) }
        let window=ResourceFixtureWindow(contentRect:NSRect(origin:NSPoint(x:-18000,y:-18000),size:size),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;defer {window.contentView=nil;window.close()}
        var checks=0,failures:[String]=[],rows:[[String:Any]]=[]
        func check(_ condition:Bool,_ message:String) {checks += 1;if !condition {failures.append(message)}}
        for nativeStyle in [LyricVisualStyle.simple,.blueLock,.alchemy] {
            for rasterStyle in [LyricVisualStyle.ship,.fisheyeVisual,.visual] {
                for fixedTypography in [false,true] {
                    autoreleasepool {
                        let renderer=LyricRendererView(frame:NSRect(origin:.zero,size:size))
                        renderer.setExternalFrameDriving(true);renderer.setDisplayScale(2)
                        window.contentView=renderer;renderer.setRenderingEnabled(true)
                        var state=LyricRenderState(words:words,activeIndex:5,progress:0.4,style:nativeStyle,
                            animationIntensity:0,playing:false,typographyReferenceSize:fixedTypography ? size:.zero)
                        renderer.update(state)
                        let native=renderer.subviews.compactMap{$0 as? ConstellationRendererView}.first!
                        state.style=rasterStyle;renderer.update(state)
                        renderer.layoutSubtreeIfNeeded()
                        RunLoop.main.run(until:Date().addingTimeInterval(0.03))
                        let before=native.sceneDiagnostics["rowLayoutPasses"] as? Int ?? -1
                        check(before >= 0,"Native layout counter is available")
                        var target=NSRect.zero
                        for step in 0...7 {
                            let progress=Double(step)/7
                            target=NSRect(x:80+30*progress,y:180+30*progress,width:1400-300*progress,height:780-120*progress)
                            renderer.setPresentationViewport(target,expandedContext:false)
                            RunLoop.main.run(until:Date().addingTimeInterval(0.02))
                        }
                        let after=native.sceneDiagnostics["rowLayoutPasses"] as? Int ?? -1
                        check(after==before,"\(nativeStyle.rawValue)→\(rasterStyle.rawValue): moving Metal viewport never relayouts the hidden native scene")
                        let raster=renderer.qualityDiagnostics
                        check(raster["rasterWidth"] as? Int == raster["targetSourceWidth"] as? Int &&
                              raster["rasterHeight"] as? Int == raster["targetSourceHeight"] as? Int,
                            "\(rasterStyle.rawValue): viewport movement preserves exact full source resolution")
                        state.style=nativeStyle;renderer.update(state)
                        // The native font/bounds can have a separate default Core Animation
                        // transaction when a paused scene reflows after being hidden.
                        // Compare its settled presentation, not an intermediate font size.
                        try! settleStyleHandoff(renderer)
                        RunLoop.main.run(until:Date().addingTimeInterval(0.3))
                        let actualGlyphs=glyphGeometry(native.typographyLayerSnapshot()).sorted()
                        let actualVectors=vectorGeometry(native.typographyLayerSnapshot()).sorted()
                        let expected=LyricRendererView(frame:NSRect(origin:.zero,size:size))
                        expected.setExternalFrameDriving(true);expected.setDisplayScale(2);expected.update(state)
                        expected.setPresentationViewport(target,expandedContext:false)
                        let expectedNative=expected.subviews.compactMap{$0 as? ConstellationRendererView}.first!
                        check(!actualGlyphs.isEmpty || !actualVectors.isEmpty,"\(nativeStyle.rawValue): return checks real populated glyphs or vector typography")
                        check(actualGlyphs==glyphGeometry(expectedNative.typographyLayerSnapshot()).sorted(),
                            "\(nativeStyle.rawValue): return from Metal adopts exact current viewport glyph geometry")
                        check(actualVectors==vectorGeometry(expectedNative.typographyLayerSnapshot()).sorted(),
                            "\(nativeStyle.rawValue): return from Metal preserves exact word-paper/vector geometry")
                        rows.append(["native":nativeStyle.rawValue,"rasterStyle":rasterStyle.rawValue,"fixedTypography":fixedTypography,
                            "hiddenLayoutPasses":after-before,"returnedGlyphs":actualGlyphs.count,
                            "returnedVectors":actualVectors.count,"actualGlyphGeometry":actualGlyphs,"expectedGlyphGeometry":glyphGeometry(expectedNative.typographyLayerSnapshot()).sorted(),"raster":raster])
                        renderer.setRenderingEnabled(false);expected.setRenderingEnabled(false);window.contentView=nil
                    }
                }
            }
        }
        let report:[String:Any]=["passed":failures.isEmpty,"checks":checks,"failures":failures,"trajectories":rows,
            "nativeStyles":3,"rasterStyles":3,"typographyModes":2,"windowsPresented":false,"productionSettingsChanged":false,
            "scope":"Native→Metal viewport→native real layout counters and exact glyph/vector geometry; full Retina raster dimensions preserved. Not process CPU or compositor FPS measurement."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("hidden-native-viewport-verification.json"))
        guard failures.isEmpty else {throw failure(failures.joined(separator:"; "))}
        print("PASS hidden native viewport: \(checks) checks across eighteen native→raster→native trajectories")
    }

    @MainActor private static func auditRetiredRasterResources(_ directory: URL) throws {
        let size=NSSize(width:1728,height:1117)
        let window=ResourceFixtureWindow(contentRect:NSRect(origin:NSPoint(x:-18000,y:-18000),size:size),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;defer{window.contentView=nil;window.close()}
        var checks=0,failures:[String]=[],rows:[[String:Any]]=[]
        func check(_ condition:Bool,_ message:String){checks+=1;if !condition{failures.append(message)}}
        func drain(_ seconds:Double=0.12){let end=Date().addingTimeInterval(seconds);while Date()<end{autoreleasepool{RunLoop.main.run(until:Date().addingTimeInterval(0.01))}}}
        func member<T>(_ object:Any,_ key:String,as type:T.Type)->T?{Mirror(reflecting:object).children.first{$0.label==key}?.value as? T}
        func bitmapBytes(_ renderer:LyricRendererView)->Int{let bitmap=member(renderer,"displayBitmap",as:CGContext?.self) ?? nil;return bitmap.map{$0.bytesPerRow*$0.height} ?? 0}
        func readerCount(_ metal:RuntimeMetalView)->Int{(member(metal,"textureReaders",as:[ObjectIdentifier:Int].self) ?? [:]).values.reduce(0,+)}
        func pending(_ metal:RuntimeMetalView)->Bool{member(metal,"sourceRetirementRequested",as:Bool.self) ?? false}
        func samePixels(_ a:CGImage?,_ b:CGImage?)->Bool{
            guard let a,let b,a.width==b.width,a.height==b.height,a.bytesPerRow==b.bytesPerRow,
                let first=a.dataProvider?.data,let second=b.dataProvider?.data else{return false}
            return (first as Data)==(second as Data)
        }
        for style in [LyricVisualStyle.ship,.fisheyeVisual,.visual]{
            autoreleasepool{
                let renderer=LyricRendererView(frame:NSRect(origin:.zero,size:size))
                renderer.setExternalFrameDriving(true);renderer.setDisplayScale(2);window.contentView=renderer;renderer.setRenderingEnabled(true)
                let metal=renderer.subviews.compactMap{$0 as? RuntimeMetalView}.first!
                let words=(0..<40).map{RenderedWord(text:["hold","every","bright","moment"][$0%4],lineID:$0/4)}
                var state=LyricRenderState(words:words,activeIndex:5,progress:0.4,style:style,animationIntensity:0,playing:false)
                for sample in 0...2{state.fontScale=sample==1 ? 1.001:1;renderer.update(state)}
                check(readerCount(metal)>0,"\(style.rawValue): real GPU completion callbacks remain queued before drain")
                check(metal.uploadTexturePoolSize==3,"\(style.rawValue): representative three-source pool is populated")
                let reference=metal.renderSnapshot(width:3456,height:2234,background:.clear)
                check(reference != nil,"\(style.rawValue): initial real source produces a full Retina image")
                let beforeAllocations=metal.textureAllocations
                state.style = .simple;renderer.update(state)
                check(renderer.qualityDiagnostics["styleHandoffActive"] as? Bool == true,"\(style.rawValue): native entry retains real outgoing handoff")
                check(bitmapBytes(renderer)>0 && metal.uploadTexturePoolSize>0,"\(style.rawValue): active handoff preserves CPU/GPU sources")
                Thread.sleep(forTimeInterval:0.22);renderer.update(state)
                check(renderer.qualityDiagnostics["styleHandoffActive"] as? Bool == false,"\(style.rawValue): handoff has fully retired")
                check(bitmapBytes(renderer)==0,"\(style.rawValue): retired native scene releases CPU source bitmap")
                check(readerCount(metal)>0 && pending(metal),"\(style.rawValue): retirement waits queued MainActor reader bookkeeping")
                check(metal.uploadTexturePoolSize==3 && metal.sourceResourceRetirements==0,"\(style.rawValue): in-flight sources remain strongly retained")
                state.style=style;renderer.update(state)
                check(!pending(metal),"\(style.rawValue): rapid Metal return cancels pending retirement")
                drain()
                check(metal.uploadTexturePoolSize==3 && metal.sourceResourceRetirements==0,"\(style.rawValue): cancelled retirement never frees reused source IDs")
                check(metal.textureAllocations==beforeAllocations,"\(style.rawValue): rapid return reuses bounded sources")
                state.style = .simple;renderer.update(state)
                Thread.sleep(forTimeInterval:0.22);renderer.update(state);drain()
                check(readerCount(metal)==0,"\(style.rawValue): real GPU readers fully complete")
                check(bitmapBytes(renderer)==0 && metal.uploadTexturePoolSize==0 && metal.sourcePixelSize == .zero,
                    "\(style.rawValue): settled native handoff releases all full-display CPU/GPU sources")
                check(metal.sourceResourceRetirements==1 && !pending(metal),"\(style.rawValue): one completed retirement, no pending work")
                let captures=renderer.qualityDiagnostics["styleBitmapCaptures"] as? Int ?? -1
                drain(0.04)
                check(renderer.qualityDiagnostics["styleBitmapCaptures"] as? Int == captures,"\(style.rawValue): retirement does no extra GPU readback")
                state.style=style;renderer.update(state);drain()
                let quality=renderer.qualityDiagnostics
                check(quality["rasterWidth"] as? Int == quality["targetSourceWidth"] as? Int && quality["rasterHeight"] as? Int == quality["targetSourceHeight"] as? Int,
                    "\(style.rawValue): resumed source is rebuilt at exact oversampled Retina dimensions")
                check(metal.drawableSize == NSSize(width:3456,height:2234),"\(style.rawValue): drawable remains full physical Retina size")
                let rebuilt=metal.renderSnapshot(width:3456,height:2234,background:.clear)
                check(samePixels(reference,rebuilt),"\(style.rawValue): rebuilt source produces exact pre-retirement Retina pixels")
                // This rebuild has its own native→Metal handoff. Its drain and
                // full Retina readback must not consume the next independent
                // chain's absolute deadline; rapid retargets intentionally keep
                // the remaining deadline rather than extending it.
                drain(0.22);renderer.update(state)
                check(renderer.qualityDiagnostics["styleHandoffActive"] as? Bool == false,
                    "\(style.rawValue): preceding rebuild handoff settles before independent rapid chain")
                let retired=metal.sourceResourceRetirements
                let chainStarted=ProcessInfo.processInfo.systemUptime
                var chainDeadline=0.0
                for (index,next) in [LyricVisualStyle.simple,.blueLock,.alchemy,style].enumerated(){
                    state.style=next;renderer.update(state)
                    if index==0{
                        chainDeadline=member(renderer,"styleHandoffDeadline",as:Double.self) ?? 0
                        check(chainDeadline>chainStarted && renderer.qualityDiagnostics["styleHandoffActive"] as? Bool == true,
                            "\(style.rawValue): independent rapid chain starts with a fresh finite deadline")
                    }
                }
                let chainFinished=ProcessInfo.processInfo.systemUptime
                check(chainFinished<chainDeadline,"\(style.rawValue): rapid chain completes before its original fresh deadline")
                check(metal.sourceResourceRetirements==retired && metal.uploadTexturePoolSize>0,
                    "\(style.rawValue): rapid native/native/Metal chain retains raster source before deadline")
                drain(0.3);renderer.update(state)
                let paused=metal.renderSnapshot(width:3456,height:2234,background:.clear)
                let retainedBytes=bitmapBytes(renderer),pool=metal.uploadTexturePoolSize
                renderer.setRenderingEnabled(false);drain(0.6)
                check(bitmapBytes(renderer)==retainedBytes && retainedBytes>0 && metal.uploadTexturePoolSize==pool,
                    "\(style.rawValue): paused/disabled raster retains final CPU/GPU buffers for parent fade")
                check(samePixels(paused,metal.renderSnapshot(width:3456,height:2234,background:.clear)),
                    "\(style.rawValue): paused/disabled raster endpoint remains pixel exact")
                renderer.setRenderingEnabled(true)
                check(renderer.qualityDiagnostics["rasterWidth"] as? Int == renderer.qualityDiagnostics["targetSourceWidth"] as? Int,
                    "\(style.rawValue): resumed paused raster remains full quality")
                rows.append(["style":style.rawValue,"retirements":metal.sourceResourceRetirements,"quality":renderer.qualityDiagnostics,
                    "independentChainElapsedMs":(chainFinished-chainStarted)*1000,
                    "independentChainRemainingMs":(chainDeadline-chainFinished)*1000])
                renderer.setRenderingEnabled(false);window.contentView=nil
            }
        }
        let report:[String:Any]=["passed":failures.isEmpty,"checks":checks,"failures":failures,"styles":rows,
            "scope":"Actual three-source GPU upload pool and queued MainActor completions; native retirement, cancellation, rapid chains, exact Retina rebuild and frozen paused pixels. No installed preferences or presented windows."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("retired-raster-resource-verification.json"))
        guard failures.isEmpty else{throw failure(failures.joined(separator:"; "))}
        print("PASS retired raster resources: \(checks) checks across all three Retina Metal styles")
    }

    @MainActor private static func auditCanonicalSymbolMasks(_ directory: URL) throws {
        var checks=0,failures:[String]=[],rows:[[String:Any]]=[]
        func check(_ condition:Bool,_ message:String){checks+=1;if !condition{failures.append(message)}}
        for style in [LyricVisualStyle.fisheyeVisual,.visual]{
            for size in [NSSize(width:640,height:414),NSSize(width:1728,height:1117)]{
                autoreleasepool{
                    let renderer=LyricRendererView(frame:NSRect(origin:.zero,size:size));renderer.setExternalFrameDriving(true);renderer.setDisplayScale(2);renderer.setRenderingEnabled(true)
                    var state=LyricRenderState(words:[RenderedWord(text:"I",symbol:"heart.fill")],activeIndex:0,style:style,animationIntensity:0,playing:false)
                    for frame in 0..<10{
                        state.fontScale=0.9+Double(frame)*0.0001;renderer.update(state)
                    }
                    let quality=renderer.qualityDiagnostics
                    check(quality["symbolImageBuilds"] as? Int == 1,"\(style.rawValue) \(size): fractional sizes reuse one canonical runtime mask")
                    check((quality["symbolImageHits"] as? Int ?? 0)>=9,"\(style.rawValue) \(size): later fractional frames hit the same high-density mask")
                    let bytes=quality["retainedSymbolBytes"] as? Int ?? 0
                    check(bytes>0 && bytes<=24*1024*1024,"\(style.rawValue) \(size): actual representation bytes remain within budget")
                    let first=renderer.renderSnapshot()?.dataProvider?.data
                    renderer.update(state)
                    let second=renderer.renderSnapshot()?.dataProvider?.data
                    check(first != nil && second != nil && (first! as Data)==(second! as Data),"\(style.rawValue) \(size): exact reference namespace remains stable around runtime rendering")
                    renderer.update(state)
                    let restored=renderer.qualityDiagnostics
                    check(restored["rasterWidth"] as? Int == restored["targetSourceWidth"] as? Int && restored["rasterHeight"] as? Int == restored["targetSourceHeight"] as? Int,
                        "\(style.rawValue) \(size): runtime returns to full oversampled Retina source after reference")
                    rows.append(["style":style.rawValue,"size":[Double(size.width),Double(size.height)],"initialRuntime":quality,"restoredRuntime":restored])
                    renderer.setRenderingEnabled(false)
                }
            }
        }
        let report:[String:Any]=["passed":failures.isEmpty,"checks":checks,"failures":failures,"rows":rows,"scope":"Actual production runtime-mask reuse over fractional sizes, bounded actual bytes, separate exact-reference round trip and full Retina source restoration. Crop/density and unchanged typography are independently verified against frozen baseline fixtures."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("canonical-symbol-mask-verification.json"))
        guard failures.isEmpty else{throw failure(failures.joined(separator:"; "))}
        print("PASS canonical symbol masks: \(checks) checks across two styles/two Retina canvases")
    }

    @MainActor private static func auditAlphaSymbolMasks(_ directory: URL) throws {
        var checks=0,failures:[String]=[],rows:[[String:Any]]=[]
        func check(_ value:Bool,_ message:String){checks+=1;if !value{failures.append(message)}}
        func compose(_ source:CGImage,_ rect:CGRect,_ tint:NSColor,_ background:NSColor)->Data{
            let c=CGContext(data:nil,width:128,height:128,bitsPerComponent:8,bytesPerRow:512,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(background.cgColor);c.fill(CGRect(x:0,y:0,width:128,height:128));c.setAllowsAntialiasing(true);c.setShouldAntialias(true);c.interpolationQuality = .high
            let ratio=CGFloat(source.width)/CGFloat(source.height);var r=rect
            if ratio>1{r.size.height=rect.width/ratio;r.origin.y+=(rect.height-r.height)*0.5}else{r.size.width=rect.height*ratio;r.origin.x+=(rect.width-r.width)*0.5}
            c.clip(to:r,mask:source);c.setFillColor(tint.cgColor);c.fill(r)
            return Data(bytes:c.data!,count:128*512)
        }
        // IEEE binary16 constants keep the fixture available to Intel Swift,
        // where the Float16 type itself is unavailable in the macOS SDK.
        let seeds:[UInt16]=[0x0000,0x0001,0x03ff,0x0400,0x1400,0x1800,0x1808,0x1c00,0x2400,0x3000,0x3400,0x3555,0x3800,0x3bfe,0x3bff,0x3c00]
        let width=17,height=13,stride=160
        var words=[UInt16](repeating:0x7e00,count:stride/2*height)
        for y in 0..<height{for x in 0..<width{let i=y*stride/2+x*4;words[i]=0;words[i+1]=0;words[i+2]=0;words[i+3]=seeds[(x*5+y*3)%seeds.count].littleEndian}}
        let data=words.withUnsafeBytes{Data($0)}
        let info=CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue).union(.floatComponents).union(.byteOrder16Little)
        guard let provider=CGDataProvider(data:data as CFData),let seeded=CGImage(width:width,height:height,bitsPerComponent:16,bitsPerPixel:64,bytesPerRow:stride,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info,provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)else{throw failure("Seeded paddedRGBA16F image")}
        let sources:[(String,CGImage)]=[("padded binary16 array",seeded)] + ["heart.fill","wind","sparkles"].compactMap{name in
            let image=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:160,weight:.bold));var proposed=CGRect(x:0,y:0,width:160,height:160)
            return image?.cgImage(forProposedRect:&proposed,context:nil,hints:nil).map{(name,$0)}
        }
        let tints=[NSColor.white,NSColor(srgbRed:0.9,green:0.2,blue:0.4,alpha:0.73),NSColor(srgbRed:0.05,green:0.1,blue:0.2,alpha:0.27)]
        let backgrounds=[NSColor.clear,NSColor(srgbRed:0.07,green:0.08,blue:0.1,alpha:1)]
        for(name,source)in sources{
            let mask=autoreleasepool{LyricRendererView.alphaOnlySymbolMask(source)}
            let supported=source.bitsPerComponent==16 && source.bitsPerPixel==64 && source.alphaInfo == .premultipliedLast && source.bitmapInfo.contains(.floatComponents) && source.bitmapInfo.intersection(.byteOrderMask) == .byteOrder16Little && !source.isMask
            check(mask.width==source.width && mask.height==source.height,"\(name): exact source dimensions")
            if supported{
                check(mask.isMask && mask.bitsPerComponent==8 && mask.bitsPerPixel==8,"\(name): known template becomesAlpha8")
                check(mask.bytesPerRow*mask.height*4<=source.bytesPerRow*source.height,"\(name): compact representation uses at most one quarter of source bytes")
            }else{check(ObjectIdentifier(source)==ObjectIdentifier(mask),"\(name): unknown layout remains the original object")}
            for rect in [CGRect(x:7.125,y:11.375,width:39.75,height:53.5),CGRect(x:7.875,y:11.125,width:63.125,height:63.125)]{
                for tint in tints{for background in backgrounds{
                    check(compose(source,rect,tint,background)==compose(mask,rect,tint,background),"\(name): copied mask retains exact fractional tinted output after temporary context lifetime")
                }}
            }
            check(ObjectIdentifier(mask)==ObjectIdentifier(LyricRendererView.alphaOnlySymbolMask(mask)),"\(name): existing mask is not converted again")
            rows.append(["source":name,"knownFormat":supported,"sourceBytes":source.bytesPerRow*source.height,"maskBytes":mask.bytesPerRow*mask.height])
        }
        let unknown=CGContext(data:nil,width:16,height:16,bitsPerComponent:8,bytesPerRow:64,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        check(ObjectIdentifier(unknown)==ObjectIdentifier(LyricRendererView.alphaOnlySymbolMask(unknown)),"UnknownRGBA8 fallback retains original image")
        let report:[String:Any]=["passed":failures.isEmpty,"checks":checks,"failures":failures,"sources":rows,"scope":"Actual module-internal production helper. Portable half-bit array, padded input rows, actual AppKit masks, source lifetime, inverse decode, fractional tint/background bit identity and unknown-format fallback. Exact reference namespace has its own canonical round-trip audit."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("alpha-symbol-mask-verification.json"))
        guard failures.isEmpty else{throw failure(failures.joined(separator:"; "))}
        print("PASS Alpha8 symbol masks: \(checks) portable format/padding/pixel/lifetime checks")
    }

    @MainActor private static func auditGeometryCoalescing(_ directory: URL) throws {
        let size=NSSize(width:640,height:414)
        let window=ResourceFixtureWindow(contentRect:NSRect(origin:NSPoint(x:-18000,y:-18000),size:size),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;defer{window.contentView=nil;window.close()}
        var checks=0,failures:[String]=[],rows:[[String:Any]]=[]
        func check(_ condition:Bool,_ message:String){checks+=1;if !condition{failures.append(message)}}
        func member<T>(_ object:Any,_ key:String,as type:T.Type)->T?{Mirror(reflecting:object).children.first{$0.label==key}?.value as? T}
        func rasterCount(_ view:LyricRendererView)->Int{view.qualityDiagnostics["recentRasterCount"] as? Int ?? -1}
        func pixels(_ view:LyricRendererView)->Data?{guard let bitmap=member(view,"displayBitmap",as:CGContext?.self) ?? nil,let bytes=bitmap.data else{return nil};return Data(bytes:bytes,count:bitmap.bytesPerRow*bitmap.height)}
        for style in [LyricVisualStyle.ship,.fisheyeVisual,.visual]{
            autoreleasepool{
                let words=[RenderedWord(text:"hold",symbol:"heart.fill"),RenderedWord(text:"every",symbol:"wind"),RenderedWord(text:"light",symbol:"sparkles")]
                var state=LyricRenderState(words:words,activeIndex:2,progress:0.37,style:style,animationIntensity:1,playing:true)
                let initial=NSRect(x:22,y:40,width:530,height:320)
                let view=LyricRendererView(frame:NSRect(origin:.zero,size:size));view.setDisplayScale(2);view.setRenderingEnabled(false);window.contentView=view
                view.update(state);view.setPresentationViewport(initial)
                check(view.qualityDiagnostics["bitmapAllocations"] as? Int == 0,"\(style.rawValue): disabled first geometry never paints")
                view.setRenderingEnabled(true)
                check(rasterCount(view)==1,"\(style.rawValue): first enabled frame paints immediately")
                guard let clock=member(view,"timer",as:BeatsDisplayFrameClock?.self) ?? nil else{failures.append("Missing retained display clock");return}
                check(clock.isRunning,"\(style.rawValue): test exercises an active real display-clock owner")
                let before=rasterCount(view),oldPixels=pixels(view)
                var latest=initial
                for index in 0..<5{latest=NSRect(x:40+index*5,y:64+index*5,width:500-index*20,height:280-index*10);view.setPresentationViewport(latest)}
                check(rasterCount(view)==before,"\(style.rawValue): five live geometry updates defer all redundant paints")
                check(oldPixels != nil && pixels(view)==oldPixels,"\(style.rawValue): pending target retains current presented raster")
                let transition=view.renderTransitionSnapshot(includeHandoff:false)
                check(transition != nil && rasterCount(view)==before && pixels(view)==oldPixels,"\(style.rawValue): current-presentation handoff snapshot never flushes pending geometry")
                clock.fire()
                check(rasterCount(view)==before+1,"\(style.rawValue): one actual clock callback paints the whole geometry burst once")
                check(pixels(view) != oldPixels,"\(style.rawValue): next callback adopts latest geometry")
                let external=LyricRendererView(frame:NSRect(origin:.zero,size:size));external.setDisplayScale(2);external.setExternalFrameDriving(true);external.setRenderingEnabled(false);external.update(state);external.setPresentationViewport(latest);external.setRenderingEnabled(true)
                check(pixels(external)==pixels(view),"\(style.rawValue): coalesced frame exactly matches synchronous final target pixels")
                let externalBefore=rasterCount(external)
                for index in 0..<3{external.setPresentationViewport(NSRect(x:70+index,y:80+index,width:400,height:220))}
                check(rasterCount(external)==externalBefore+3,"\(style.rawValue): external frame driver keeps every geometry update synchronous")
                external.setRenderingEnabled(false)
                let snapshotBefore=rasterCount(view)
                view.setPresentationViewport(NSRect(x:90,y:90,width:390,height:210))
                check(rasterCount(view)==snapshotBefore,"\(style.rawValue): live snapshot target waits for owner")
                let display=view.renderDisplaySnapshot()
                check(display != nil && rasterCount(view)==snapshotBefore+1,"\(style.rawValue): explicit display snapshot flushes pending geometry immediately")
                clock.fire()
                check(rasterCount(view)==snapshotBefore+1,"\(style.rawValue): next callback does not repaint an already flushed snapshot target")
                _=view.renderSnapshot()
                let referenceBefore=rasterCount(view)
                view.setPresentationViewport(NSRect(x:95,y:95,width:385,height:205))
                check(rasterCount(view)==referenceBefore+1,"\(style.rawValue): reference-to-display restoration remains synchronous")
                let restored=view.qualityDiagnostics
                check(restored["rasterWidth"] as? Int == restored["targetSourceWidth"] as? Int && restored["rasterHeight"] as? Int == restored["targetSourceHeight"] as? Int,"\(style.rawValue): restored texture retains full oversampled Retina source")
                let contextBefore=rasterCount(view)
                view.setPresentationViewport(NSRect(x:95,y:95,width:385,height:205),expandedContext:false)
                check(rasterCount(view)==contextBefore+1,"\(style.rawValue): context-changing update keeps original synchronous path")
                state.playing=false;state.animationIntensity=0;view.update(state)
                check(!clock.isRunning,"\(style.rawValue): stopped clock is actually paused")
                RunLoop.main.run(until:Date().addingTimeInterval(0.02))
                let stoppedBefore=rasterCount(view)
                view.setPresentationViewport(NSRect(x:100,y:100,width:380,height:200),expandedContext:false)
                check(rasterCount(view)==stoppedBefore+1,"\(style.rawValue): stopped geometry paints synchronously")
                state.playing=true;state.animationIntensity=1;view.update(state)
                view.frame.size=NSSize(width:700,height:450);view.layoutSubtreeIfNeeded()
                let resizedBefore=rasterCount(view)
                view.setPresentationViewport(NSRect(x:110,y:105,width:400,height:220),expandedContext:false)
                check(rasterCount(view)==resizedBefore+1,"\(style.rawValue): size-mismatched source paints synchronously before first new-size callback")
                let resized=view.qualityDiagnostics
                check(resized["rasterWidth"] as? Int == resized["targetSourceWidth"] as? Int && resized["rasterHeight"] as? Int == resized["targetSourceHeight"] as? Int,"\(style.rawValue): resized frame uses exact source dimensions")
                rows.append(["style":style.rawValue,"quality":resized,"initialRasterCount":before,"finalRasterCount":rasterCount(view)])
                view.setRenderingEnabled(false);window.contentView=nil
            }
        }
        let report:[String:Any]=["passed":failures.isEmpty,"checks":checks,"failures":failures,"styles":rows,"scope":"Real retained clock via its existing explicit fire() fixture API; five geometry inputs coalesce to one callback. Exact final-target bitmap, current-presentation snapshot, explicit snapshot flush, stopped/external/first/reference/resize paths. Never-presented window; not compositorFPS."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("geometry-coalescing-verification.json"))
        guard failures.isEmpty else{throw failure(failures.joined(separator:"; "))}
        print("PASS geometry coalescing: \(checks) actual clock/snapshot/lifecycle checks")
    }

    @MainActor static func auditNativeResolution(_ directory: URL) throws {
        let full = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let region = NSRect(x: 172.8, y: 223.4, width: 864, height: 446.8)
        let words = (0..<72).map { RenderedWord(text: ["small", "bright", "lights", "言葉", "流れる", "home"][$0 % 6], lineID: $0 / 6) }
        var reports: [[String: Any]] = []
        for style in LyricVisualStyle.allCases {
            let view = LyricRendererView(frame: full)
            var state = LyricRenderState(words: words, activeIndex: 32, style: style, animationIntensity: 0, playing: false,
                typographyReferenceSize: full.size)
            view.setDisplayScale(1); view.update(state)
            let one = view.renderDisplaySnapshot()!
            guard one.width == 1728, one.height == 1117 else { throw failure("\(style) 1x output") }
            view.setDisplayScale(2)
            let two = view.renderDisplaySnapshot()!
            guard two.width == 3456, two.height == 2234 else { throw failure("\(style) full native output") }
            let native = view.subviews.compactMap { $0 as? ConstellationRendererView }.first!
            // Offscreen AppKit subview layers are not guaranteed to attach to
            // their parent's layer tree. Inspect the native scene directly.
            let densityRoot = style.usesNativeScene ? native.layer! : view.layer!
            let fullCoverage = layerCoverage(densityRoot, displayScale: 2)
            guard fullCoverage.layers > 0 else { throw failure("\(style) density audit inspected no glyph/vector layers") }
            guard fullCoverage.minimum >= 0.99 else { throw failure("\(style) undersampled native layer/mask in full display: \(fullCoverage)") }
            let beforeAllocations = view.qualityDiagnostics["bitmapAllocations"] as? Int ?? 0
            let beforeTextures = view.qualityDiagnostics["textureAllocations"] as? Int ?? 0
            let beforeGlyphs = native.sceneDiagnostics["glyphConfigurations"] as? Int ?? 0
            var minimum = fullCoverage.minimum, minimumMask = fullCoverage.minimumMask
            var maxRasterMs = 0.0
            view.setPresentationViewport(region, expandedContext: false)
            let regionImage = view.renderDisplaySnapshot()!
            for step in 0...12 {
                let progress = Double(step) / 12
                let rect = NSRect(x: region.minX * (1 - progress), y: region.minY * (1 - progress),
                    width: region.width + (full.width - region.width) * progress, height: region.height + (full.height - region.height) * progress)
                view.setPresentationViewport(rect, expandedContext: progress >= 0.5)
                let image = view.renderDisplaySnapshot()!
                guard image.width == 3456, image.height == 2234 else { throw failure("\(style) viewport changed physical output") }
                let coverage = layerCoverage(densityRoot, displayScale: 2)
                minimum = min(minimum, coverage.minimum); minimumMask = min(minimumMask, coverage.minimumMask)
                guard coverage.minimum >= 0.99 else { throw failure("\(style) undersampled viewport layer/mask at \(step): \(coverage)") }
                guard view.layer!.affineTransform() == .identity, native.layer!.affineTransform() == .identity else { throw failure("\(style) viewport magnifies the lyric canvas") }
                maxRasterMs = max(maxRasterMs, view.qualityDiagnostics["lastRasterMs"] as? Double ?? 0)
                if step == 6 { try save(image, directory.appendingPathComponent("native-\(style.rendererIndex)-midpoint-2x.png")) }
            }
            let afterAllocations = view.qualityDiagnostics["bitmapAllocations"] as? Int ?? 0
            let afterTextures = view.qualityDiagnostics["textureAllocations"] as? Int ?? 0
            guard afterAllocations == beforeAllocations else { throw failure("\(style) viewport allocated a new full bitmap") }
            guard afterTextures - beforeTextures <= 2, (view.qualityDiagnostics["uploadTexturePoolSize"] as? Int ?? 0) <= 3 else { throw failure("\(style) viewport creates an unbounded source texture chain") }
            let morphGlyphConfigurations = (native.sceneDiagnostics["glyphConfigurations"] as? Int ?? 0) - beforeGlyphs
            let diagnostics = view.qualityDiagnostics
            if !style.usesNativeScene {
                guard diagnostics["drawableWidth"] as? Int == 3456, diagnostics["drawableHeight"] as? Int == 2234,
                      (diagnostics["rasterWidth"] as? Int ?? 0) >= 3456, (diagnostics["rasterHeight"] as? Int ?? 0) >= 2234 else { throw failure("\(style) source/drawable physical density") }
            }
            try save(one, directory.appendingPathComponent("native-\(style.rendererIndex)-full-1x.png"))
            try save(two, directory.appendingPathComponent("native-\(style.rendererIndex)-full-2x.png"))
            try save(regionImage, directory.appendingPathComponent("native-\(style.rendererIndex)-region-2x.png"))
            state.fontScale = 1.8; view.update(state); _ = view.renderDisplaySnapshot()
            let largeCoverage = layerCoverage(densityRoot, displayScale: 2)
            guard largeCoverage.minimum >= 0.99 else { throw failure("\(style) large text exceeds native cache density") }
            var report = diagnostics
            report["minimumLayerDensityRatio"] = minimum; report["minimumMaskDensityRatio"] = minimumMask
            report["densityLayersInspected"] = fullCoverage.layers
            report["largeTextMinimumDensityRatio"] = largeCoverage.minimum
            report["glyphConfigurationsDuringMorph"] = morphGlyphConfigurations
            report["bitmapAllocationsDuringMorph"] = afterAllocations - beforeAllocations
            report["sourceTextureAllocationsDuringMorph"] = afterTextures - beforeTextures
            report["maximumMeasuredRasterMsDuringMorph"] = maxRasterMs
            report["canvasTransformIdentity"] = true
            reports.append(report); view.setRenderingEnabled(false)
            print("PASS \(style.rawValue): native1x/2x, full/custom/13 viewport samples, masks+projected glyph density, stable full canvas/buffer"); fflush(stdout)
        }
        let huge = LyricRenderQuality.pixelSize(bounds: CGSize(width: 16000, height: 9000), scale: 4)
        guard max(huge.width, huge.height) <= 8192, huge.width * huge.height <= 24_000_000 else { throw failure("Large-display allocation cap") }
        let report: [String: Any] = ["styles": reports, "styleCount": reports.count,
            "physicalCanvas": [3456, 2234], "logicalCanvas": [1728, 1117],
            "scope": "Original mixed Latin/Japanese fixture at actual built-in display geometry. Native 1x/2x PNGs, custom region and13 full-canvas viewport samples per style. Density includes projected CALayer geometry and mask branches; fixed bitmap allocation is checked. CPU timings are diagnostics, not WindowServer FPS or perceptual sung-word accuracy."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("all-visible-native-resolution.json"))
    }
    @MainActor static func layerCoverage(_ root: CALayer, displayScale: CGFloat) -> (minimum: Double, minimumMask: Double, layers: Int) {
        var minimum = Double.greatestFiniteMagnitude, minimumMask = Double.greatestFiniteMagnitude, count = 0
        func visit(_ layer: CALayer, maskOwner: CALayer? = nil) {
            guard !layer.isHidden else { return }
            if layer is CATextLayer || layer is CAShapeLayer || maskOwner != nil {
                let target = maskOwner ?? layer
                let box = (target as? CAShapeLayer)?.path?.boundingBoxOfPath ?? target.bounds
                let points = [CGPoint(x: box.midX, y: box.midY), CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY)]
                var magnification: CGFloat = 0
                for point in points {
                    let p = target.convert(point, to: root), x = target.convert(CGPoint(x: point.x + 0.1, y: point.y), to: root), y = target.convert(CGPoint(x: point.x, y: point.y + 0.1), to: root)
                    let a = (x.x - p.x) * 10, b = (x.y - p.y) * 10, c = (y.x - p.x) * 10, d = (y.y - p.y) * 10
                    let sum = a*a + b*b + c*c + d*d, determinant = a*d - b*c
                    magnification = max(magnification, sqrt(max(0, (sum + sqrt(max(0, sum*sum - 4*determinant*determinant))) / 2)))
                }
                if magnification > 0 {
                    let ratio = Double(layer.contentsScale / (displayScale * magnification))
                    minimum = min(minimum, ratio); count += 1
                    if maskOwner != nil { minimumMask = min(minimumMask, ratio) }
                }
            }
            for child in layer.sublayers ?? [] { visit(child) }
            if let mask = layer.mask { visit(mask, maskOwner: layer) }
        }
        visit(root)
        return (minimum.isFinite && minimum < Double.greatestFiniteMagnitude ? minimum : 1,
                minimumMask.isFinite && minimumMask < Double.greatestFiniteMagnitude ? minimumMask : 1, count)
    }
    static func occupied(_ image: CGImage, minimumAlpha: UInt8 = 32) -> CGRect {
        let data = image.dataProvider!.data! as Data
        var minX = image.width, minY = image.height, maxX = -1, maxY = -1
        data.withUnsafeBytes { raw in
            let pixels = raw.bindMemory(to: UInt8.self)
            for y in 0..<image.height { for x in 0..<image.width where pixels[y * image.bytesPerRow + x * 4 + 3] > minimumAlpha {
                minX = min(minX, x); minY = min(minY, y); maxX = max(maxX, x); maxY = max(maxY, y)
            } }
        }
        return maxX < 0 ? .zero : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
    static func alpha(_ image: CGImage, x: Int, y: Int) -> UInt8 {
        let data = image.dataProvider!.data! as Data
        return data[y * image.bytesPerRow + x * 4 + 3]
    }
    @MainActor static func adequateGlyphCaches(_ layer: CALayer, displayScale: CGFloat, inheritedMagnification: CGFloat = 1) -> Bool {
        if layer.isHidden { return true }
        let transform = layer.transform
        let magnification = inheritedMagnification * max(hypot(transform.m11, transform.m12), hypot(transform.m21, transform.m22))
        if let text = layer as? CATextLayer {
            if text.contentsScale + 0.001 < displayScale * magnification { return false }
        }
        if layer is CAShapeLayer, layer.contentsScale + 0.001 < displayScale * magnification { return false }
        return (layer.sublayers ?? []).allSatisfy { adequateGlyphCaches($0, displayScale: displayScale, inheritedMagnification: magnification) }
    }
    @MainActor static func maskWidths(_ layer: CALayer) -> [CGFloat] {
        let own = layer.mask.map { mask in [(mask as? CAShapeLayer)?.path?.boundingBoxOfPath.width ?? mask.frame.width] } ?? []
        return own + (layer.sublayers ?? []).flatMap(maskWidths)
    }
    @MainActor static func nativeTextSizes(_ layer: CALayer) -> [CGFloat] {
        let own = (layer as? CATextLayer).map { [$0.fontSize] } ?? []
        return own + (layer.sublayers ?? []).flatMap(nativeTextSizes)
    }
    @MainActor static func settleStyleHandoff(_ view: LyricRendererView) throws {
        // Density changes are the single variable here. A finite outgoing
        // vector clone must not retire halfway between the1x and2x samples.
        // Interrupted animation continuity has its own style-handoff fixture.
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        while view.qualityDiagnostics["styleHandoffActive"] as? Bool == true,
              ProcessInfo.processInfo.systemUptime < deadline {
            _ = view.renderDisplaySnapshot()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard view.qualityDiagnostics["styleHandoffActive"] as? Bool == false else {
            throw failure("Style handoff did not retire before density baseline")
        }
    }
    @MainActor static func glyphGeometry(_ layer: CALayer, parent: CGPoint = .zero) -> [String] {
        if layer.isHidden { return [] }
        let origin = CGPoint(x: parent.x + layer.position.x, y: parent.y + layer.position.y)
        var values: [String] = []
        if let text = layer as? CATextLayer {
            values.append("\(text.string ?? "")|\(origin)|\(text.bounds)|\(text.fontSize)|\(text.transform.m11)|\(text.transform.m22)")
        }
        return values + (layer.sublayers ?? []).flatMap { glyphGeometry($0, parent: origin) }
    }
    @MainActor static func vectorGeometry(_ layer: CALayer) -> [String] {
        if layer.isHidden { return [] }
        let own = (layer as? CAShapeLayer).map { ["\($0.position)|\($0.path?.boundingBoxOfPath ?? .zero)|\($0.transform)|\($0.lineWidth)"] } ?? []
        return own + (layer.sublayers ?? []).flatMap(vectorGeometry)
    }
    @MainActor static func typographySnapshot(_ view: ConstellationRendererView, style: LyricVisualStyle, width: Int, height: Int) -> CGImage {
        // Editorial typography includes real vector letter/word-paper shapes.
        // The older scene's labels also own star/halo siblings; only its actual
        // text branches belong in a glyph-density raster.
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: CGFloat(width) / view.bounds.width, y: CGFloat(height) / view.bounds.height)
        let activeRoot = view.layer!.sublayers!.first { !$0.isHidden }!
        func refresh(_ layer: CALayer) { layer.displayIfNeeded(); layer.sublayers?.forEach(refresh) }
        refresh(activeRoot)
        let branch: CALayer
        if style.usesEditorialScene {
            branch = CALayer(); copyModelProperties(activeRoot, to: branch)
            branch.addSublayer(view.typographyLayerSnapshot())
        } else {
            branch = textModelSnapshot(activeRoot)!
        }
        let canvas = CALayer(); canvas.frame = view.bounds; canvas.addSublayer(branch)
        canvas.render(in: context)
        return context.makeImage()!
    }
    @MainActor static func textModelSnapshot(_ source: CALayer) -> CALayer? {
        let children = (source.sublayers ?? []).compactMap(textModelSnapshot)
        guard source is CATextLayer || !children.isEmpty else { return nil }
        let result: CALayer
        if let text = source as? CATextLayer {
            let copy = CATextLayer()
            copy.string = text.string; copy.font = text.font; copy.fontSize = text.fontSize
            copy.foregroundColor = text.foregroundColor; copy.alignmentMode = text.alignmentMode
            copy.isWrapped = text.isWrapped; copy.truncationMode = text.truncationMode
            copy.allowsFontSubpixelQuantization = text.allowsFontSubpixelQuantization
            copy.contents = text.contents; result = copy
        } else {
            precondition(source.contents == nil, "Unexpected cached non-text container in glyph-density adapter")
            result = CALayer()
        }
        copyModelProperties(source, to: result)
        children.forEach(result.addSublayer)
        return result
    }
    @MainActor static func copyModelProperties(_ source: CALayer, to result: CALayer) {
        result.bounds = source.bounds; result.position = source.position; result.anchorPoint = source.anchorPoint
        result.anchorPointZ = source.anchorPointZ; result.zPosition = source.zPosition
        result.transform = source.transform; result.sublayerTransform = source.sublayerTransform; result.isGeometryFlipped = source.isGeometryFlipped
        result.opacity = source.opacity; result.isHidden = source.isHidden; result.masksToBounds = source.masksToBounds
        result.contentsRect = source.contentsRect; result.contentsCenter = source.contentsCenter; result.contentsGravity = source.contentsGravity
        result.contentsScale = source.contentsScale; result.rasterizationScale = source.rasterizationScale
        result.minificationFilter = source.minificationFilter; result.magnificationFilter = source.magnificationFilter
        result.backgroundColor = source.backgroundColor; result.borderColor = source.borderColor; result.borderWidth = source.borderWidth
        result.cornerRadius = source.cornerRadius; result.shadowColor = source.shadowColor; result.shadowOffset = source.shadowOffset
        result.shadowRadius = source.shadowRadius; result.shadowOpacity = source.shadowOpacity; result.shadowPath = source.shadowPath
        result.allowsEdgeAntialiasing = source.allowsEdgeAntialiasing; result.isOpaque = source.isOpaque
        if let mask = source.mask { result.mask = ConstellationRendererView.copyPresentation(mask) }
    }
    @MainActor static func layerColors(_ layer: CALayer) -> [String] {
        guard !layer.isHidden else { return [] }
        func key(_ color: CGColor?) -> String {
            guard let color else { return "nil" }
            let normalized = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? color
            return String(describing: normalized.components ?? [])
        }
        var fields = ["opacity=\(layer.opacity)", "background=\(key(layer.backgroundColor))",
                      "border=\(key(layer.borderColor))", "shadow=\(key(layer.shadowColor))"]
        if let text = layer as? CATextLayer { fields.append("foreground=\(key(text.foregroundColor))") }
        if let shape = layer as? CAShapeLayer { fields += ["fill=\(key(shape.fillColor))", "stroke=\(key(shape.strokeColor))"] }
        if let gradient = layer as? CAGradientLayer {
            fields += ["gradient=\((gradient.colors as? [CGColor] ?? []).map { key($0) })", "locations=\(gradient.locations ?? [])",
                       "start=\(gradient.startPoint)", "end=\(gradient.endPoint)"]
        }
        return [String(describing: type(of: layer)) + "|" + fields.joined(separator: "|")]
            + (layer.sublayers ?? []).flatMap(layerColors)
            + (layer.mask.map { ["mask"] + layerColors($0) } ?? [])
    }
    static func foregroundTint(_ image: CGImage) -> (colors: [Double], coverage: Double) {
        let data = image.dataProvider!.data! as Data
        var red: UInt64 = 0, green: UInt64 = 0, blue: UInt64 = 0, alpha: UInt64 = 0
        data.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: UInt8.self)
            for y in 0..<image.height { for x in 0..<image.width {
                let i = y * image.bytesPerRow + x * 4
                red += UInt64(p[i]); green += UInt64(p[i + 1]); blue += UInt64(p[i + 2]); alpha += UInt64(p[i + 3])
            } }
        }
        return ([red, green, blue].map { Double($0) / max(1, Double(alpha)) },
                Double(alpha) / (Double(image.width * image.height) * 255))
    }
    static func sameCoreTint(_ one: CGImage, _ two: CGImage, style: String) throws -> (first: [Double], second: [Double]) {
        let context = CGContext(data: nil, width: one.width, height: one.height, bitsPerComponent: 8, bytesPerRow: one.width * 4,
            space: one.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(two, in: CGRect(x: 0, y: 0, width: one.width, height: one.height))
        let resized = context.makeImage()!, first = one.dataProvider!.data! as Data, second = resized.dataProvider!.data! as Data
        var r1: UInt64 = 0, g1: UInt64 = 0, b1: UInt64 = 0, r2: UInt64 = 0, g2: UInt64 = 0, b2: UInt64 = 0, count: UInt64 = 0
        first.withUnsafeBytes { aa in second.withUnsafeBytes { bb in
            let a = aa.bindMemory(to: UInt8.self), b = bb.bindMemory(to: UInt8.self)
            for y in 1..<(one.height - 1) { for x in 1..<(one.width - 1) {
                let i = y * one.bytesPerRow + x * 4
                guard a[i + 3] >= 250, a[i - 1] >= 250, a[i + 7] >= 250,
                      a[i - one.bytesPerRow + 3] >= 250, a[i + one.bytesPerRow + 3] >= 250 else { continue }
                let j = y * resized.bytesPerRow + x * 4
                r1 += UInt64(a[i]); g1 += UInt64(a[i + 1]); b1 += UInt64(a[i + 2])
                r2 += UInt64(b[j]); g2 += UInt64(b[j + 1]); b2 += UInt64(b[j + 2]); count += 1
            } }
        } }
        guard count > 0 else { throw failure("\(style): glyph-core tint audit found no opaque interior pixels") }
        let denominator = Double(count) * 255
        return ([r1, g1, b1].map { Double($0) / denominator }, [r2, g2, b2].map { Double($0) / denominator })
    }
    static func foregroundDifference(_ first: CGImage, _ second: CGImage) -> Double {
        let a = first.dataProvider!.data! as Data, b = second.dataProvider!.data! as Data
        var difference = 0.0, foreground = 0.0
        a.withUnsafeBytes { aa in b.withUnsafeBytes { bb in
            let x = aa.bindMemory(to: UInt8.self), y = bb.bindMemory(to: UInt8.self)
            for row in 0..<first.height { for column in 0..<first.width {
                let i = row * first.bytesPerRow + column * 4
                if x[i + 3] > 16 || y[i + 3] > 16 {
                    foreground += 4
                    for c in 0..<4 { difference += Double(abs(Int(x[i + c]) - Int(y[i + c]))) / 255 }
                }
            } }
        } }
        return difference / max(1, foreground)
    }
    static func inkPixels(_ image: CGImage) -> (dark: Int, light: Int) {
        let data = image.dataProvider!.data! as Data
        var dark = 0, light = 0
        data.withUnsafeBytes { raw in
            let pixels = raw.bindMemory(to: UInt8.self)
            for y in stride(from: 0, to: image.height, by: 2) { for x in stride(from: 0, to: image.width, by: 2) {
                let index = y * image.bytesPerRow + x * 4
                guard pixels[index + 3] > 250 else { continue }
                if pixels[index] < 8 && pixels[index + 1] < 8 && pixels[index + 2] < 8 { dark += 1 }
                if pixels[index] > 247 && pixels[index + 1] > 247 && pixels[index + 2] > 247 { light += 1 }
            } }
        }
        return (dark, light)
    }
    static func save(_ image: CGImage, _ url: URL) throws {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { throw failure("PNG destination") }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw failure("PNG write") }
    }
    static func failure(_ message: String) -> NSError { NSError(domain: "RenderQuality", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

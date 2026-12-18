import AppKit
import CoreText
import ImageIO

@main struct ThemedScenesTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: "build/themed-scenes")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let japanese = "同じ夜に Tokyo の光を見つけた。"
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: japanese, attributes: [.font: NSFont.systemFont(ofSize: 42)]))
        var fallbackFonts = Set<String>(), glyphCount = 0
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run), font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count); CTRunGetGlyphs(run, CFRange(), &glyphs)
            guard !glyphs.contains(0) else { throw failure("Mixed-script CoreText shaping emitted a missing glyph") }
            glyphCount += count; fallbackFonts.insert(CTFontCopyPostScriptName(font) as String)
        }
        guard glyphCount > 12, fallbackFonts.count >= 2 else { throw failure("Japanese/Latin fallback was not exercised") }
        let words = ["同じ", "夜に", "Tokyo", "光を", "見つけた", "we", "keep", "歩いている", "夜明け"].enumerated().map { RenderedWord(text: $0.element, lineID: $0.offset / 3) }
        var reports: [String: Any] = [:]
        for style in LyricVisualStyle.allCases {
            let view = LyricRendererView(frame: CGRect(x: 0, y: 0, width: 1200, height: 800)); view.setDisplayScale(2)
            var state = LyricRenderState(words: words, activeIndex: 4, progress: 0.4, style: style,
                energy: 0.4, animationIntensity: 0, playing: false, expandedContext: true)
            view.update(state)
            guard let timed = view.renderDisplaySnapshot(background: NSColor(white: 0.025, alpha: 1)), timed.width == 2400 else { throw failure("Mixed-script Retina capture") }
            try save(timed, directory.appendingPathComponent("\(slug(style.rawValue))-japanese-2x.png"))
            guard view.qualityDiagnostics["expressiveMotifLayers"] as? Int == (style == .simple ? 0 : style.hasExpressiveRefinement ? 6 : 4) else { throw failure("\(style.rawValue): final motif bound") }
            view.setRenderingEnabled(true)
            guard view.qualityDiagnostics["decorativeClockRunning"] as? Bool == false,
                view.qualityDiagnostics["nativeClockRunning"] as? Bool == false else { throw failure("Zero motion retained a clock") }

            let originalLines = ["同じ夜に Tokyo の光を見つけた。", "雨の中でも we keep walking、東京の街をずっと歩いている。光が差すまで、同じ空を見上げて。", "いつかまた会える、the morning comes."]
            state.words = originalLines.enumerated().map { RenderedWord(text: $0.element, lineID: $0.offset) }
            state.isUntimed = true; state.playing = true; state.animationIntensity = 1; state.activeIndex = 2
            view.update(state)
            guard let first = view.renderDisplaySnapshot() else { throw failure("Untimed capture") }
            state.activeIndex = 0; state.progress = 0.95; state.playbackTime = 90; state.energy = 1
            view.update(state)
            guard let second = view.renderDisplaySnapshot(), bytes(first) == bytes(second),
                view.qualityDiagnostics["style"] as? String == "Simple",
                view.qualityDiagnostics["expressiveMotifLayers"] as? Int == 0,
                view.qualityDiagnostics["decorativeClockRunning"] as? Bool == false,
                view.qualityDiagnostics["nativeClockRunning"] as? Bool == false else { throw failure("\(style.rawValue): untimed lyrics fabricated emphasis/motion") }
            let native = view.subviews.compactMap { $0 as? ConstellationRendererView }.first!
            let labels = textLayers(native.layer!)
            let visible = labels.filter { !$0.isHidden && string($0) != nil }
            guard originalLines.allSatisfy({ source in visible.contains { string($0) == source } }),
                visible.contains(where: { $0.isWrapped && $0.bounds.height > $0.fontSize * 2 }) else { throw failure("Exact untimed text or Japanese wrapping lost") }
            if style == .simple {
                try save(first, directory.appendingPathComponent("untimed-japanese-static-2x.png"))
                state.primary = NSColor(white: 0.08, alpha: 1); view.update(state)
                let white = view.renderDisplaySnapshot(background: .white)!
                guard textLayers(native.layer!).filter({ !$0.isHidden }).allSatisfy({ item in
                    guard let color = item.foregroundColor else { return false }
                    return NSColor(cgColor: color)?.usingColorSpace(.sRGB)?.redComponent ?? 1 < 0.1
                }) else { throw failure("Untimed white-canvas ink override was lost") }
                try save(white, directory.appendingPathComponent("untimed-japanese-white-canvas-2x.png"))
            }
            view.setRenderingEnabled(false)
            print("PASS \(style.rawValue): mixed-script Retina; exact untimed lines wrap without fake cue, highlight, prop or clock")
            fflush(stdout)
        }
        // Measure the bounded cached vector motif composition.
        // This is CPU work, not compositor/GPU presented-frame telemetry.
        for style in LyricVisualStyle.allCases where style != .simple {
            let scene = LyricMotifScene(), bounds = CGRect(x: 0, y: 0, width: 1728, height: 1117)
            let state = LyricRenderState(words: words, activeIndex: 4, style: style, energy: 0.4)
            var timings: [Double] = []
            for i in 0..<180 {
                let began = ProcessInfo.processInfo.systemUptime
                scene.update(state, bounds: bounds, time: Double(i) / 60, displayScale: 2)
                timings.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
            }
            let sorted = timings.sorted(), p95 = sorted[Int(Double(sorted.count - 1) * 0.95)]
            guard scene.visibleCount == (style.hasExpressiveRefinement ? 6 : 4), p95 < 4 else { throw failure("\(style.rawValue): bounded motif CPU composition cost \(p95)ms") }
            reports[style.rawValue] = ["medianMs": sorted[sorted.count / 2], "p95Ms": p95, "samples": sorted.count, "layers": scene.visibleCount]
        }
        try JSONSerialization.data(withJSONObject: ["motifModelCPU": reports, "fallbackFonts": fallbackFonts.sorted(), "glyphCount": glyphCount,
            "scope": "Isolated CPU vector composition and headless raster checks, not presented FPS or subjective lock-screen confirmation"], options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("verification.json"))
        print("PASS actual Japanese/Latin fallback fonts: \(fallbackFonts.sorted()); bounded motif CPU timings saved")
    }
    @MainActor static func textLayers(_ layer: CALayer) -> [CATextLayer] { (layer as? CATextLayer).map { [$0] } ?? [] + (layer.sublayers ?? []).flatMap(textLayers) }
    static func string(_ text: CATextLayer) -> String? { (text.string as? String) ?? (text.string as? NSAttributedString)?.string }
    static func slug(_ value: String) -> String { value.lowercased().replacingOccurrences(of: " ", with: "-") }
    static func bytes(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
    static func save(_ image: CGImage, _ url: URL) throws {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { throw failure("PNG destination") }
        CGImageDestinationAddImage(target, image, nil); guard CGImageDestinationFinalize(target) else { throw failure("PNG write") }
    }
    static func failure(_ message: String) -> NSError { NSError(domain: "ThemedScenes", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

import AppKit
import ImageIO

/// Native vector regression: source time, glyph pixels, three transition
/// stages, retained Ego Strike geometry, three source samples and four areas.
@main @MainActor enum BlueLockDesignTests {
    static var checks = 0
    static func check(_ condition: Bool, _ note: String) {
        checks += 1
        if !condition { fputs("FAIL: \(note)\n", stderr); exit(1) }
    }
    static func field(_ value: Any, _ name: String) -> Any? {
        Mirror(reflecting: value).children.first { $0.label == name }?.value
    }
    static func entries(_ value: Any) -> [(Int, Any)] {
        Mirror(reflecting: value).children.compactMap { entry in
            let pair = Array(Mirror(reflecting: entry.value).children)
            guard pair.count == 2, let index = pair[0].value as? Int else { return nil }
            return (index, pair[1].value)
        }
    }
    static func optional(_ value: Any) -> Any? { Mirror(reflecting: value).children.first?.value }
    static func ink(_ word: Any, in root: CALayer) -> CGRect {
        let layer = field(word, "outline") as! CAShapeLayer
        return layer.convert(layer.path!.boundingBoxOfPath, to: root)
    }
    static func save(_ image: CGImage, _ url: URL) {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        check(CGImageDestinationFinalize(destination), "PNG evidence is complete")
    }
    static func glyphPixels(_ owner: Any, selected: Set<Int>) -> [String: Double] {
        let original = field(owner, "root") as! CALayer
        let words = entries(field(owner, "nodes")!).filter { selected.contains($0.0) }
        let box = words.reduce(CGRect.null) { $0.union(ink($1.1, in: original)) }.insetBy(dx: -2, dy: -2)
        let layer = CALayer(); layer.opacity = original.opacity
        for (_, word) in words { layer.addSublayer(ConstellationRendererView.copyPresentation(field(word, "root") as! CALayer)) }
        let width = max(1, Int(ceil(box.width * 2))), height = max(1, Int(ceil(box.height * 2)))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2); context.translateBy(x: -box.minX, y: -box.minY); layer.render(in: context)
        let image = context.makeImage()!, data = image.dataProvider!.data! as Data
        var count = 0, maxAlpha = 0.0, luminance = 0.0
        data.withUnsafeBytes { bytes in
            let raw = bytes.bindMemory(to: UInt8.self)
            for y in 0..<height { for x in 0..<width {
                let offset = y * image.bytesPerRow + x * 4, alpha = Double(raw[offset + 3]) / 255
                guard alpha > 0.50 else { continue }
                count += 1; maxAlpha = max(maxAlpha, alpha)
                luminance += (Double(raw[offset]) * 0.2126 + Double(raw[offset+1]) * 0.7152 + Double(raw[offset+2]) * 0.0722) / (255 * alpha)
            } }
        }
        return ["pixels": Double(count), "maxAlpha": maxAlpha, "meanLuminance": luminance / Double(max(1, count)), "width": box.width, "height": box.height]
    }
    static func assertSingleInk(_ word: Any) {
        let root = field(word, "root") as! CALayer, outline = field(word, "outline") as! CAShapeLayer
        check(!outline.isHidden && outline.path != nil && outline.strokeColor == nil, "One native fill glyph is visible")
        for name in ["text", "fill", "glow", "echo", "charge", "paper"] {
            check((field(word, name) as! CALayer).isHidden, "Blue \(name) cannot duplicate or blur the glyph")
        }
        check(!root.shouldRasterize && root.bounds.width < 2000 && root.bounds.height < 500, "Glyphs retain tight native vector bounds")
    }
    static func assertFrame(_ view: ConstellationRendererView, _ state: LyricRenderState, area: CGSize, first: Bool) {
        let owner = field(view, "editorial")!, root = field(owner, "root") as! CALayer
        let hero = optional(field(owner, "blueHero")!)!, heroRoot = field(hero, "root") as! CALayer
        let diagnostics = view.sceneDiagnostics
        let slots = diagnostics["blueHeroSlots"] as! [[String: Any]]
        let current = slots.first { $0["role"] as? String == "current" }!
        check(current["index"] as? Int == state.activeIndex, "The displayed source word is current, including the first frame")
        check(heroRoot.opacity >= 0.899, "The current word never waits for an outgoing fade")
        check(abs((field(hero, "cueProgress") as! Double) - state.progress) < 0.000001, "Motion uses the supplied word timestamp phase")
        let heroBox = ink(hero, in: root), safe = CGRect(origin: .zero, size: area).insetBy(dx: 3, dy: 3)
        check(safe.contains(heroBox), "Current glyph ink fits the selected safe area")
        check(view.artTextExclusionRects.contains { $0.contains(heroBox) }, "Stable art exclusion protects the full animated glyph")
        assertSingleInk(hero)
        let selected = Set(diagnostics["selectedIndexes"] as! [Int])
        var footer: [CGRect] = []
        for (index, word) in entries(field(owner, "nodes")!) where selected.contains(index) {
            let nodeRoot = field(word, "root") as! CALayer, box = ink(word, in: root)
            check(nodeRoot.opacity >= 0.70, "Current footer page is readable from its first frame")
            check(safe.contains(box), "Footer glyph ink remains inside the safe area")
            check(box.height >= 14, "Footer preserves readable glyph height in a shallow area")
            check(!box.intersects(heroBox), "Footer never crosses the active hero")
            for other in footer { check(!box.intersects(other), "Footer words are measured without collisions") }
            footer.append(box); assertSingleInk(word)
        }
        for (_, word) in entries(field(owner, "blueSatellites")!) where (field(word, "root") as! CALayer).opacity > 0.01 {
            let box = ink(word, in: root)
            check(safe.contains(box) && !box.intersects(heroBox), "Adjacent words fit and never overlap the current word")
            check(!footer.contains { $0.intersects(box) }, "Adjacent words never obscure the footer")
            assertSingleInk(word)
        }
        if first {
            let pixels = glyphPixels(owner, selected: selected)
            check(pixels["pixels"]! > 50 && pixels["maxAlpha"]! >= 0.85, "Actual incoming footer glyph pixels are visible immediately")
            check(state.lightBackground ? pixels["meanLuminance"]! < 0.18 : pixels["meanLuminance"]! > 0.75, "Footer ink contrast adapts to light and dark wallpaper")
        }
    }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath: CommandLine.arguments[1]); try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        check(BlueLockDesign.allCases == [.egoStrike], "Only the final Ego Strike treatment is compiled")
        check(BlueLockDesign.egoStrike.typefaceName == "HelveticaNeue-CondensedBlack", "Final typography remains unchanged")
        for legacy in ["Clean Strike", "Kinetic Type", "Ego Focus", "Metavision", "unknown future design"] {
            let data = try JSONEncoder().encode(legacy)
            check(try JSONDecoder().decode(BlueLockDesign.self, from: data) == .egoStrike, "Saved alternative migrates to Ego Strike")
        }
        check(String(data: try JSONEncoder().encode(BlueLockDesign.egoStrike), encoding: .utf8) == "\"Ego Strike\"", "Canonical persisted value remains compatible")
        let canvas = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let ordinary = CGRect(x: 172.8, y: 154.956, width: 1382.4, height: 944.464)
        let areas = [ordinary, CGRect(x: 24, y: 24, width: 1680, height: 703), CGRect(x: 24, y: 24, width: 1000, height: 435), CGRect(x: 24, y: 24, width: 1650, height: 300)]
        let languages = ["Chase the light keep your dreams alive tonight we can break beyond the world together again".split(separator: " ").map(String.init), ["君", "and", "僕", "keep", "夢", "alive", "tonight", "二人", "一緒", "に", "go", "home", "when", "the", "sun", "rises"], "Extraordinary constellations illuminate unforgettable memories throughout intercontinental adventures beyond imagination every impossible possibility becomes beautifully extraordinary tonight".split(separator: " ").map(String.init)]
        var cases: [[String: Any]] = []
        for design in BlueLockDesign.allCases { for (mode, area) in areas.enumerated() { for (language, text) in languages.enumerated() { for rate in [60, 120] {
            let view = ConstellationRendererView(frame: canvas); view.setDisplayScale(2); view.setExternalFrameDriving(true); view.setRenderingEnabled(true)
            view.setPresentationViewport(area, focusReference: mode == 0 ? nil : .init(canvas: canvas, ordinary: ordinary, preferred: ordinary, safe: area, progress: 1))
            let words = text.enumerated().map { RenderedWord(text: $0.element, lineID: $0.offset / 8) }
            var state = LyricRenderState(words: words, activeIndex: 6, progress: 0.99, style: .blueLock, primary: .white, highlight: .systemCyan, playing: true, typographyReferenceSize: canvas.size, expandedContext: mode > 0)
            state.blueLockDesign = design; state.lightBackground = language == 1; state.animationIntensity = rate == 60 ? 1.6 : 1
            view.update(state); view.sampleFixtureFrame(delta: 0, settled: true, time: 0)
            var clock = 0.0
            // Stage 1: returning from another style while paused keeps the same source cue.
            state.playing = false; state.style = .haikyuu; view.update(state); view.sampleFixtureFrame(delta: 0, settled: true, time: clock)
            state.style = .blueLock; view.update(state); view.sampleFixtureFrame(delta: 0, settled: true, time: clock)
            check(view.sceneDiagnostics["blueLockDesign"] as? String == design.rawValue, "Paused style switching returns to final Ego Strike ink")
            state.playing = true
            // Stages 2 and 3: a115ms word advance and a180ms source-line advance.
            for cue in [7, 8] {
                state.activeIndex = cue; state.progress = 0; view.update(state)
                let duration = cue == 7 ? 0.115 : 0.18
                for frame in 0...Int(ceil(duration * Double(rate))) {
                    state.progress = min(1, Double(frame) / (duration * Double(rate))); state.playbackTime = clock + Double(frame) / Double(rate)
                    view.updatePlaybackSample(state); view.sampleFixtureFrame(delta: frame == 0 ? 0 : 1 / Double(rate), settled: false, time: state.playbackTime)
                    assertFrame(view, state, area: area.size, first: frame == 0)
                }
                clock += duration
            }
            // A stable cue changes transforms, never its outline or the art mask.
            view.sampleFixtureFrame(delta: 0.1, settled: false, time: clock + 0.1)
            let baseline = view.sceneDiagnostics, backdrop = LyricBackdropScene()
            backdrop.update(state, size: area.size, time: clock, scale: 2, protectedRects: view.artTextExclusionRects, sample: false)
            let rectangles = view.artTextExclusionRects, maskBuilds = backdrop.maskRebuilds
            for frame in 0..<rate {
                state.progress = Double(frame) / Double(rate - 1); view.updatePlaybackSample(state)
                view.sampleFixtureFrame(delta: 1 / Double(rate), settled: false, time: clock + Double(frame) / Double(rate))
                assertFrame(view, state, area: area.size, first: false)
                check(view.artTextExclusionRects == rectangles, "Cue progress reuses stable exact art-mask geometry")
                backdrop.update(state, size: area.size, time: clock + Double(frame) / Double(rate), scale: 2, protectedRects: view.artTextExclusionRects, sample: false)
            }
            let settled = view.sceneDiagnostics
            check(backdrop.maskRebuilds == maskBuilds, "The retained backdrop does not rebuild its mask every cue frame")
            for key in ["glyphPathBuilds", "glyphConfigurations", "rowLayoutPasses", "blueDecorBuilds"] { check((baseline[key] as! NSNumber) == (settled[key] as! NSNumber), "Steady playback reuses \(key)") }
            check((baseline["blueAccent"] as! [String: Any])["pathBuilds"] as? Int == (settled["blueAccent"] as! [String: Any])["pathBuilds"] as? Int, "Accents retain native geometry")
            state.isLyricRest = true; view.update(state); view.sampleFixtureFrame(delta: 0, settled: true, time: clock + 2)
            let resting = field(view, "editorial")!, restingRoot = field(resting, "root") as! CALayer
            let footerBefore = Dictionary(uniqueKeysWithValues: entries(field(resting, "nodes")!).map { ($0.0, ink($0.1, in: restingRoot)) })
            state.isLyricRest = false; state.activeIndex = 9; state.progress = 0.01; view.update(state); view.sampleFixtureFrame(delta: 1 / Double(rate), settled: false, time: clock + 2 + 1 / Double(rate))
            assertFrame(view, state, area: area.size, first: true)
            let resumed = field(view, "editorial")!
            for (index, word) in entries(field(resumed, "nodes")!) { if let old = footerBefore[index] { check(ink(word, in: restingRoot) == old, "Gap resumption preserves the pinned footer lane") } }
            if rate == 120 && mode < 2 {
                save(view.renderPresentationSnapshot(width: 3456, height: 2234, background: state.lightBackground ? .white : .black)!, out.appendingPathComponent("\(design.rawValue)-\(mode)-\(language == 0 ? "en" : language == 1 ? "jp" : "long").png"))
            }
            cases.append(["design": design.rawValue, "mode": mode, "language": language, "refreshRate": rate, "footerPixels": glyphPixels(resumed, selected: Set(view.sceneDiagnostics["selectedIndexes"] as! [Int])), "maskBuilds": maskBuilds])
            view.setRenderingEnabled(false)
        } } } }
        let report: [String: Any] = ["passed": true, "checks": checks, "cases": cases, "scope": "Native Ego Strike glyph pixels and geometry; four areas, English/mixedJapanese/longLatin,60/120Hz source sampling, word/line/style transitions, light/dark ink, rest resumption, compatibility decoding and stable retained art masks. Physical display FPS and provider cue accuracy are not asserted."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        print("PASS Blue Lock final Ego Strike: \(checks) checks across \(cases.count) cases")
    }
}

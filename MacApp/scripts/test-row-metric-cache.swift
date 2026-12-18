import AppKit

@main @MainActor enum RowMetricCacheTests {
    static var checks = 0
    static func check(_ value: Bool, _ message: String) {
        checks += 1; precondition(value, message)
    }
    static let canvas = NSRect(x: 0, y: 0, width: 1600, height: 1000)
    static func view(_ state: LyricRenderState, viewport: NSRect) -> ConstellationRendererView {
        let result = ConstellationRendererView(frame: canvas)
        result.setRenderingEnabled(false); result.setDisplayScale(2)
        result.setPresentationViewport(viewport)
        result.update(state)
        return result
    }
    static func integer(_ view: ConstellationRendererView, _ key: String) -> Int {
        view.sceneDiagnostics[key] as! Int
    }
    static func geometry(_ view: ConstellationRendererView) -> Data {
        // Settling is an existing deterministic reference path. Compare actual
        // selected glyph bounds and logical rows to a fresh uncached scene.
        _ = view.renderSnapshot(width: 320, height: 200, background: .clear)
        let d = view.sceneDiagnostics
        return try! JSONSerialization.data(withJSONObject: [
            "rows": d["logicalRows"]!, "selected": d["selectedIndexes"]!,
            "layers": d["wordLayers"]!, "hero": d["blueHeroSlots"]!, "focusedSize": d["focusedWordSize"]!
        ], options: [.sortedKeys])
    }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/row-metric-cache")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let vocabulary = ["every", "moment", "東京", "हवा", "gökyüzü", "星", "football", "hope", "über", "dance", "ありがとう", "keep", "moving", "through", "the", "night"]
        let words = (0..<640).map { RenderedWord(text: vocabulary[$0 % vocabulary.count], lineID: $0 / 8) }
        let styles = LyricVisualStyle.allCases.filter(\.usesEditorialScene)
        var report: [[String: Any]] = []
        for style in styles {
            autoreleasepool {
                var state = LyricRenderState(words: words, activeIndex: 321, progress: 0.42,
                    style: style, playbackTime: 120, animationIntensity: 0, playing: false)
                state.typographyReferenceSize = canvas.size
                let scene = view(state, viewport: canvas)
                check(integer(scene, "rowMetricWordsMeasured") == words.count, "Initial layout measures exactly one timeline")
                check(scene.maximumTextContentsScale >= 2, "The cache preserves Retina glyph density")
                for step in 0..<120 {
                    let fraction = CGFloat(step) / 119
                    let viewport = NSRect(x: 30 + fraction * 120, y: 20 + fraction * 180,
                        width: 1450 - fraction * 930, height: 930 - fraction * 430)
                    scene.setPresentationViewport(viewport)
                    check(integer(scene, "rowMetricWordsMeasured") == words.count, "Viewport-only motion must not reshape the song")
                    check(integer(scene, "retainedRowMetricCount") == words.count, "Metric storage is bounded to this timeline")
                    if [0, 31, 63, 95, 119].contains(step) {
                        let fresh = view(state, viewport: viewport)
                        check(geometry(scene) == geometry(fresh), "Cached row packing and glyph geometry equal a fresh native scene")
                    }
                }
                check(integer(scene, "rowMetricCacheHits") >= 120, "Changing viewport reuses exact native advances")
                let viewport = NSRect(x: 60, y: 120, width: 610, height: 520)
                @MainActor func compare(_ label: String) {
                    scene.update(state); scene.setPresentationViewport(viewport)
                    check(geometry(scene) == geometry(view(state, viewport: viewport)), label)
                }
                let beforeSize = integer(scene, "rowMetricWordsMeasured")
                state.fontScale = 1.3; compare("Font size invalidates metrics without changing native geometry")
                check(integer(scene, "rowMetricWordsMeasured") >= beforeSize + words.count, "A new point size must reshape")
                state.fontName = "Courier"; compare("Custom font agrees with a fresh scene")
                state.fontName = "SF Rounded"; compare("Designed font agrees with a fresh scene")
                state.typographyReferenceSize = NSSize(width: 1280, height: 800)
                compare("Typography reference changes agree with a fresh scene")
                state.styleRefinement = 2; compare("Punk heights and tracking recipe invalidate correctly")
                state.designIteration = 1; compare("Mixed font and case recipe invalidate correctly")
                state.words = words.enumerated().map { RenderedWord(text: $0.offset == 321 ? "different-wide-word" : $0.element.text, lineID: $0.element.lineID) }
                let beforeSong = integer(scene, "rowMetricWordsMeasured")
                compare("A same-count replacement timeline agrees with a fresh scene")
                check(integer(scene, "rowMetricWordsMeasured") >= beforeSong + words.count, "Same-count song changes do not reuse old advances")
                state.typographyReferenceSize = .zero; compare("Viewport-based font sizing remains exact")
                let beforeResize = integer(scene, "rowMetricWordsMeasured")
                let resized = NSRect(x: 20, y: 40, width: 420, height: 460)
                scene.setPresentationViewport(resized)
                check(geometry(scene) == geometry(view(state, viewport: resized)), "Unreferenced resize uses the new font size")
                check(integer(scene, "rowMetricWordsMeasured") > beforeResize, "A resized unreferenced font is remeasured")
                state.isUntimed = true
                state.words = [RenderedWord(text: "夜のTokyoで踊ろう · mixed original text", lineID: 0), RenderedWord(text: "हवा and gökyüzü stay readable in full lines", lineID: 1)]
                state.activeIndex = 0; compare("Untimed line heights still use the actual wrapping width")
                check(integer(scene, "retainedRowMetricCount") == 0, "A changed untimed timeline retains no timed metric array")
                state.words = []; state.activeIndex = -1; scene.update(state)
                check(integer(scene, "retainedRowMetricCount") == 0, "Empty content releases timeline metrics")
                report.append(["style": style.rawValue, "words": words.count,
                    "viewportSamples": 120, "measuredWords": integer(scene, "rowMetricWordsMeasured"),
                    "cacheHits": integer(scene, "rowMetricCacheHits")])
            }
        }
        let result: [String: Any] = ["passed": true, "checks": checks, "styles": styles.map(\.rawValue),
            "rows": report, "sourceWords": 640, "viewportSamplesPerStyle": 120,
            "comparesActualNativeGlyphGeometry": true, "windowsPresented": false,
            "productionPreferencesChanged": false]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("verification.json"))
        print("PASS exact native row metrics: \(checks) checks")
    }
}

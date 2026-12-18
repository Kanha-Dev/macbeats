import AppKit

@main @MainActor enum NarutoRenderingTests {
    static var checks = 0
    static func check(_ value: Bool, _ message: String) {
        checks += 1; precondition(value, message)
    }
    static func integer(_ scene: ConstellationRendererView, _ key: String) -> Int {
        scene.sceneDiagnostics[key] as! Int
    }
    static func render(_ scene: ConstellationRendererView, _ state: LyricRenderState) {
        scene.update(state)
        _ = scene.renderSnapshot(width: 320, height: 200, background: .clear)
    }
    static func ink(_ scene: ConstellationRendererView) -> [String] {
        (scene.sceneDiagnostics["wordLayers"] as! [[String: Any]]).map { $0["ink"] as! String }
    }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/naruto-rendering")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let frame = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let scene = ConstellationRendererView(frame: frame)
        scene.setRenderingEnabled(false); scene.setDisplayScale(2)
        var state = LyricRenderState(words: ["everything", "DON'T!", "君の名前", "दिल", "GÖZLERİN"].enumerated().map {
            RenderedWord(text: $0.element, lineID: $0.offset / 3)
        }, activeIndex: 2, progress: 0.4, style: .shinobi, animationIntensity: 0, playing: false,
            typographyReferenceSize: frame.size)
        render(scene, state)
        let originalBuilds = integer(scene, "narutoOriginalGlyphBuilds")
        check(originalBuilds > 0, "Naruto retains original native CoreText outlines")
        check(scene.maximumTextContentsScale >= 2, "Native glyphs retain Retina density")
        for step in 0..<30 {
            state.progress = Double(step) / 30
            render(scene, state)
        }
        check(integer(scene, "narutoOriginalGlyphBuilds") == originalBuilds, "Word progress never rebuilds unchanged glyph outlines")
        check(integer(scene, "narutoPaletteBuilds") == 1, "A stable palette resolves once across word progress")
        state.highlight = .systemPink; render(scene, state)
        check(integer(scene, "narutoPaletteBuilds") == 2, "Album accent changes invalidate cached ink")
        state.lightBackground = true; render(scene, state)
        check(integer(scene, "narutoPaletteBuilds") == 3, "Light wallpaper contrast invalidates cached ink")

        let adaptive = NSColor(name: "NarutoRenderingTest") { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .orange : .blue
        }
        state.primary = adaptive; state.highlight = adaptive
        var darkInk: [String] = [], lightInk: [String] = []
        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
            render(scene, state); darkInk = ink(scene)
        }
        let darkBuilds = integer(scene, "narutoPaletteBuilds")
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            render(scene, state); lightInk = ink(scene)
        }
        check(integer(scene, "narutoPaletteBuilds") == darkBuilds + 1, "Same dynamic NSColor resolves again when appearance changes")
        check(darkInk != lightInk, "Dynamic appearance changes actual retained glyph ink")

        let view = LyricRendererView(frame: frame)
        view.setRenderingEnabled(false); view.setDisplayScale(2)
        state.primary = .orange; state.highlight = .yellow; state.lightBackground = false
        view.update(state); _ = view.renderSnapshot()
        let first = view.qualityDiagnostics["doodle"] as! [String: Any]
        for _ in 0..<12 { _ = view.renderSnapshot() }
        let final = view.qualityDiagnostics["doodle"] as! [String: Any]
        check((final["narutoStaticMarkBuilds"] as! Int) > 0, "Naruto caches native static motif geometry")
        check(final["narutoStaticMarkBuilds"] as! Int == first["narutoStaticMarkBuilds"] as! Int, "Repeated presentation retains the same motif paths")
        check((final["narutoStaticMarkHits"] as! Int) > (first["narutoStaticMarkHits"] as! Int), "Retained motifs are reused while the scene presents")
        view.setRenderingEnabled(false)
        let report: [String: Any] = ["passed": true, "checks": checks,
            "glyphBuilds": originalBuilds, "staticMarkBuilds": final["narutoStaticMarkBuilds"]!,
            "staticMarkHits": final["narutoStaticMarkHits"]!, "windowsPresented": false,
            "productionPreferencesChanged": false]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("verification.json"))
        print("PASS Naruto native rendering: \(checks) checks")
    }
}

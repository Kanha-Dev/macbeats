import AppKit

@MainActor enum EditorialPerfProbe {
    static var recording = false
    static var render: [Double] = [], updates: [Double] = []
    static func record(_ started: Double) { if recording { render.append((ProcessInfo.processInfo.systemUptime - started) * 1000) } }
    static func summary(_ samples: [Double]) -> [String: Any] {
        let sorted = samples.sorted()
        return ["count": sorted.count, "medianMs": sorted.isEmpty ? 0 : sorted[sorted.count / 2],
            "p95Ms": sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))],
            "over16_7ms": sorted.filter { $0 > 16.7 }.count]
    }
}

@main struct EditorialScenesTest {
    @MainActor static func main() throws { try Runner().run() }
}

@MainActor private final class Runner {
    let styles = LyricVisualStyle.allCases.filter(\.usesEditorialScene)
    let words = Array(repeating: "let these little lights carry every feeling across the quiet room tonight", count: 12)
        .joined(separator: " ").split(separator: " ").enumerated().map { RenderedWord(text: String($0.element), lineID: $0.offset / 6) }
    var view = ConstellationRendererView(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117))
    var state = LyricRenderState(words: [], activeIndex: -1)
    var started = 0.0, reports: [String: Any] = [:]
    func run() throws {
        _ = NSApplication.shared
        for style in styles {
            view = ConstellationRendererView(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117)); view.setDisplayScale(2)
            state = LyricRenderState(words: words, activeIndex: 4, progress: 0.35, style: style, energy: 0.45, bass: 0.4, beat: 0.3, playbackTime: 3)
            view.update(state); _ = view.renderSnapshot(width: 1600, height: 1034, background: .clear); view.setRenderingEnabled(true)
            try retarget(5); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12)); try retarget(6)
            EditorialPerfProbe.render.removeAll(); EditorialPerfProbe.updates.removeAll()
            started = ProcessInfo.processInfo.systemUptime
            let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(timer, forMode: .common)
            EditorialPerfProbe.recording = true; RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.6))
            EditorialPerfProbe.recording = false; timer.invalidate()
            let scene = view.sceneDiagnostics
            guard view.animationClockRunning, view.retainedNodeCount <= 96,
                EditorialPerfProbe.render.count >= 70,
                EditorialPerfProbe.render.filter({ $0 > 16.7 }).count < 3 else { throw failure("\(style.rawValue) cadence/resource bounds") }
            let positions = view.nodePresentation
            view.setRenderingEnabled(false); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
            guard !view.animationClockRunning,
                positions.allSatisfy({ distance($0.value.position, view.nodePresentation[$0.key]!.position) < 0.001 }) else { throw failure("Hidden \(style.rawValue) advances") }
            state.animationIntensity = 0; view.update(state); view.setRenderingEnabled(true)
            let still = view.renderSnapshot(width: 1200, height: 776, background: .clear)!
            state.playbackTime += 5; view.update(state)
            guard !view.animationClockRunning, bytes(still) == bytes(view.renderSnapshot(width: 1200, height: 776, background: .clear)!) else { throw failure("Zero-motion \(style.rawValue) drifts") }
            state.animationIntensity = 1; state.playing = false; view.update(state)
            guard !view.animationClockRunning else { throw failure("Paused \(style.rawValue) clock") }
            state.words = [.init(text: "同じ"), .init(text: "दिल"), .init(text: "clarity"), .init(text: String(repeating: "long", count: 40))]
            state.activeIndex = 2; view.update(state)
            guard view.renderSnapshot(width: 1200, height: 776, background: .clear) != nil else { throw failure("Unicode/long \(style.rawValue)") }
            reports[style.rawValue] = ["renderCPU": EditorialPerfProbe.summary(EditorialPerfProbe.render), "sourceUpdateCPU": EditorialPerfProbe.summary(EditorialPerfProbe.updates), "scene": scene]
            print("PASS \(style.rawValue): rapid retarget continuity, bounded scene, native60Hz clock, hide/pause/zero motion, Unicode/long words")
            fflush(stdout); view.setRenderingEnabled(false)
        }
        let output = URL(fileURLWithPath: "build/editorial-scenes/timings.json")
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: reports, options: [.prettyPrinted, .sortedKeys]).write(to: output)
        print("CPU timings at1728×1117@2x: \(output.path)")
    }
    func retarget(_ index: Int) throws {
        let before = view.nodePresentation; state.activeIndex = index; view.update(state)
        let after = view.nodePresentation
        guard before.allSatisfy({ prior in
            guard let next = after[prior.key] else { return prior.value.visibility < 0.004 }
            return distance(prior.value.position, next.position) < 0.001 && abs(prior.value.visibility - next.visibility) < 0.001
        }) else { throw failure("\(state.style.rawValue) retarget snapped") }
    }
    func tick() {
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        state.activeIndex = min(words.count - 1, 6 + Int(elapsed / 0.12)); state.progress = (elapsed / 0.12).truncatingRemainder(dividingBy: 1)
        state.playbackTime = 3 + elapsed; state.energy = 0.35 + sin(elapsed * 4) * 0.2
        let began = ProcessInfo.processInfo.systemUptime; view.update(state)
        EditorialPerfProbe.updates.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
    }
    func bytes(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
    func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    func failure(_ message: String) -> NSError { NSError(domain: "EditorialScenes", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

import AppKit
import ImageIO

@MainActor enum ConstellationPerfProbe {
    static var recording = false
    static var frames: [Double] = [], gaps: [Double] = []
    static var last = 0.0
    static func record(_ began: Double) {
        guard recording else { return }
        let now = ProcessInfo.processInfo.systemUptime
        frames.append((now - began) * 1000)
        if last > 0 { gaps.append((now - last) * 1000) }
        last = now
    }
    static func summary(_ samples: [Double]) -> [String: Any] {
        let sorted = samples.sorted()
        func percentile(_ fraction: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction))] }
        return ["count": sorted.count, "medianMs": percentile(0.5), "p95Ms": percentile(0.95), "over16_7ms": sorted.filter { $0 > 16.7 }.count]
    }
}

@main struct ConstellationTransitionTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: "build/constellation-transition")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let view = ConstellationRendererView(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117))
        view.setDisplayScale(2)
        let phrase = "let these little lights carry every feeling across the quiet room tonight and hold each memory while the stars move gently through the sky"
        let words = (phrase + " " + phrase + " " + phrase).split(separator: " ").map { RenderedWord(text: String($0)) }
        var state = LyricRenderState(words: words, activeIndex: 9, style: .constellation,
            primary: NSColor(srgbRed: 0.91, green: 0.64, blue: 0.44, alpha: 1),
            highlight: NSColor(srgbRed: 1, green: 0.29, blue: 0.21, alpha: 1), energy: 0.4, beat: 0.3)
        view.update(state)
        _ = view.renderSnapshot(width: 1728, height: 1117, background: .clear)
        view.setRenderingEnabled(true)
        let before = view.nodePresentation
        try capture(view, "before", directory)
        state.activeIndex = 10; view.update(state)
        let initial = view.nodePresentation
        for (index, prior) in before {
            guard let next = initial[index], distance(prior.position, next.position) < 0.001,
                abs(prior.visibility - next.visibility) < 0.001 else { throw failure("Boundary replaced or jumped an existing node") }
        }
        runLoop(0.20)
        let middle = view.nodePresentation
        guard view.sceneDiagnostics["outgoingNodes"] as? Int == 6,
              (view.sceneDiagnostics["outgoingEdges"] as? Int ?? 0) > 0 else { throw failure("Outgoing group/path overlap was lost") }
        let sharedMovement = (6...17).map { distance(before[$0]!.position, middle[$0]!.position) }.max()!
        guard sharedMovement > 20 else { throw failure("Set transition has no substantial flowing movement") }
        guard (18...23).allSatisfy({ middle[$0]!.visibility > 0.1 && middle[$0]!.visibility < 0.95 }) else { throw failure("Incoming group did not gradually appear") }
        let labels = view.labelPresentation
        guard let activeLabel = labels[10], activeLabel.opacity > 0.85,
            labels.filter({ $0.key != 10 && $0.value.opacity > 0.20 }).allSatisfy({ !activeLabel.bounds.intersects($0.value.bounds) }) else {
            throw failure("Moving labels obscure the current word")
        }
        try capture(view, "overlap-200ms", directory)
        // Retarget another page while the first is still moving. Shared nodes
        // must keep their currently composed positions and opacity.
        for index in 11...19 { state.activeIndex = index; view.update(state) }
        let interrupted = view.nodePresentation
        state.activeIndex = 20; view.update(state)
        let retargeted = view.nodePresentation
        for index in 16...23 {
            guard distance(interrupted[index]!.position, retargeted[index]!.position) < 0.001,
                  abs(interrupted[index]!.visibility - retargeted[index]!.visibility) < 0.001 else { throw failure("Interrupted group transition snapped") }
        }
        runLoop(0.45); try capture(view, "retarget-650ms", directory)
        runLoop(1.5); try capture(view, "settled", directory)
        guard view.retainedNodeCount == 18, view.sceneDiagnostics["outgoingNodes"] as? Int == 0,
            view.sceneDiagnostics["outgoingEdges"] as? Int == 0 else { throw failure("Outgoing scene resources did not expire") }
        let stable = view.nodePresentation
        view.setRenderingEnabled(false); runLoop(0.08)
        guard !view.animationClockRunning,
            stable.allSatisfy({ distance($0.value.position, view.nodePresentation[$0.key]!.position) < 0.001 }) else { throw failure("Hidden constellation keeps advancing") }
        view.setRenderingEnabled(true)
        let started = ProcessInfo.processInfo.systemUptime
        let ticker = Timer(timeInterval: 1 / 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                var next = state
                next.activeIndex = min(words.count - 1, 20 + Int(elapsed / 0.12))
                next.progress = (elapsed / 0.12).truncatingRemainder(dividingBy: 1)
                next.playbackTime = elapsed
                view.update(next)
            }
        }
        RunLoop.main.add(ticker, forMode: .common)
        ConstellationPerfProbe.recording = true; runLoop(4)
        ConstellationPerfProbe.recording = false; ticker.invalidate(); view.setRenderingEnabled(false)
        let report: [String: Any] = ["bounds": "1728×1117", "backingScale": 2,
            "wordIntervalSeconds": 0.12, "renderCPU": ConstellationPerfProbe.summary(ConstellationPerfProbe.frames),
            "frameCompletionGaps": ConstellationPerfProbe.summary(ConstellationPerfProbe.gaps), "scene": view.sceneDiagnostics]
        let encoded = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        try encoded.write(to: directory.appendingPathComponent("timings.json"))
        guard ConstellationPerfProbe.frames.count > 180,
            ConstellationPerfProbe.frames.filter({ $0 > 16.7 }).count < 3,
            view.retainedNodeCount <= 48 else { throw failure("Constellation frame cost or retained group bound") }
        print(String(decoding: encoded, as: UTF8.self))
        print("PASS overlapping set transitions, unobscured active label, substantial smooth movement, interrupted retarget continuity, old path retention/cleanup, Retina snapshots and visible-only clock")
    }
    @MainActor static func runLoop(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    @MainActor static func capture(_ view: ConstellationRendererView, _ name: String, _ directory: URL) throws {
        guard let image = view.renderPresentationSnapshot(width: 3456, height: 2234, background: .black),
            let target = CGImageDestinationCreateWithURL(directory.appendingPathComponent(name + ".png") as CFURL,
                "public.png" as CFString, 1, nil) else { throw failure("Presentation PNG") }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw failure("Write PNG") }
    }
    static func failure(_ message: String) -> NSError { NSError(domain: "ConstellationTransition", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

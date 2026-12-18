import AppKit
import ImageIO

@main struct PerimeterLightTests {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/perimeter-light")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let view = AmbientLightView(frame: NSRect(x: 0, y: 0, width: 1600, height: 1000))
        guard view.rendererAvailable else { throw failure("Runtime Metal pipeline") }
        guard AmbientAnimationMode(rawValue: "Perimeter Orbit") == .perimeter,
              AmbientAnimationMode.perimeter.reactsToAudio, AmbientAnimationMode.musicSync.reactsToAudio,
              !AmbientAnimationMode.idle.reactsToAudio else { throw failure("Distinct mode/audio eligibility") }
        var state = AmbientRenderState(primary: NSColor(srgbRed: 1, green: 0.04, blue: 0.24, alpha: 1),
            secondary: NSColor(srgbRed: 0.65, green: 0.04, blue: 0.42, alpha: 1), intensity: 0.5,
            bass: 0.4, treble: 0.3, beat: 0.6, thickness: 0.38, glow: 0.72, mode: .perimeter)
        var edgeResults: [[String: Any]] = []
        for (name, phase, expected) in [("top", 0.12, 0), ("right", 0.40, 1), ("bottom", 0.62, 2), ("left", 0.90, 3)] {
            state.time = phase / 0.075; view.update(state)
            guard let image = view.renderSnapshot(width: 1600, height: 1000) else { throw failure("Perimeter \(name) output") }
            let edges = edgePeaks(image)
            let winner = edges.enumerated().max { $0.element < $1.element }!.offset
            guard winner == expected, edges[winner] > 0.70, edges.min()! > 0.11,
                  edges.max()! / edges.min()! > 2.5 else { throw failure("Head/tail continuity on \(name): \(edges)") }
            guard alpha(image, x: 800, y: 500) == 0 else { throw failure("Transparent center") }
            edgeResults.append(["phase": phase, "leadingEdge": name, "edgePeakAlpha": edges])
            try save(image, to: directory.appendingPathComponent("perimeter-\(name).png"))
            if name == "top", let dark = view.renderSnapshot(width: 1600, height: 1000, background: .black) {
                try save(dark, to: directory.appendingPathComponent("perimeter-top-on-black.png"))
            }
        }
        state.notchWidth = 180; state.notchDepth = 32; state.time = 1.8
        view.update(state)
        let notched = view.renderSnapshot(width: 1600, height: 1000)!
        guard alpha(notched, x: 800, y: 10) == 0, alpha(notched, x: 800, y: 500) == 0,
              alpha(notched, x: 800, y: 33) > 0.10 else { throw failure("Notch wrap/center transparency") }
        try save(notched, to: directory.appendingPathComponent("perimeter-notch.png"))
        if let dark = view.renderSnapshot(width: 1600, height: 1000, background: .black) {
            try save(dark, to: directory.appendingPathComponent("perimeter-notch-on-black.png"))
        }
        let entry = (32.0-0.65)*0.25, lower = (32.0-0.65)*0.3
        let vertical = 32.0-0.65-entry-lower, notchFloor = 180.0-2*lower
        let outerLength = 2*(1600.0-1.3-26)+2*(1000.0-1.3-26)+2*Double.pi*13
        let notchSpan = Double.pi*(entry+lower)+2*vertical+notchFloor
        let floorCenterPhase = (710-entry-0.65-13+Double.pi*entry*0.5+vertical+Double.pi*lower*0.5+notchFloor*0.5) / (outerLength+notchSpan-180-2*entry)
        state.time = floorCenterPhase/0.075; view.update(state)
        guard alpha(view.renderSnapshot(width: 1600, height: 1000)!, x: 800, y: 32) > 0.75 else {
            throw failure("Leading arc did not follow the notch floor")
        }

        // The head crosses a rounded corner through adjacent points, with no
        // discontinuity from choosing different straight-edge projections.
        state.notchWidth = 0; state.notchDepth = 0
        let radius = 13.0, w = 1600-1.3-2*radius, h = 1000-1.3-2*radius
        let cornerPhase = (w + .pi*radius*0.25) / (2*w+2*h+2*Double.pi*radius)
        var centers: [CGPoint] = []
        for phase in [cornerPhase-0.001, cornerPhase+0.001] {
            state.time = phase/0.075; view.update(state)
            centers.append(brightCentroid(view.renderSnapshot(width: 1600, height: 1000)!, rect: CGRect(x: 1520, y: 0, width: 80, height: 80)))
        }
        let cornerDistance = hypot(centers[1].x-centers[0].x, centers[1].y-centers[0].y)
        guard cornerDistance > 1, cornerDistance < 20 else { throw failure("Rounded-corner movement jumped: \(cornerDistance)") }

        state.animationIntensity = 0; state.time = 1; view.update(state)
        let still = raw(view.renderSnapshot(width: 1600, height: 1000)!)
        state.time = 8; view.update(state)
        guard raw(view.renderSnapshot(width: 1600, height: 1000)!) == still else { throw failure("Zero-motion perimeter changed") }
        state.animationIntensity = 1; state.playing = false; view.update(state)
        let paused = raw(view.renderSnapshot(width: 1600, height: 1000)!)
        state.time = 12; view.update(state)
        guard raw(view.renderSnapshot(width: 1600, height: 1000)!) == paused else { throw failure("Paused perimeter moved") }
        view.setRenderingEnabled(true)
        guard view.qualityDiagnostics["animationClockRunning"] as? Bool == false else { throw failure("Paused GPU clock") }
        state.playing = true; view.update(state)
        guard view.qualityDiagnostics["animationClockRunning"] as? Bool == true else { throw failure("Playing GPU clock") }
        view.setRenderingEnabled(false)
        guard view.qualityDiagnostics["animationClockRunning"] as? Bool == false else { throw failure("Hidden GPU clock") }

        state.mode = .musicSync; state.time = 2; view.update(state)
        let legacy = view.renderSnapshot(width: 1600, height: 1000)!
        let legacyEdges = edgePeaks(legacy)
        guard legacyEdges.min()! > 0.5, legacyEdges.max()! / legacyEdges.min()! < 1.5 else { throw failure("Music Sync should retain an even reactive rim") }
        try save(legacy, to: directory.appendingPathComponent("music-sync.png"))
        if let dark = view.renderSnapshot(width: 1600, height: 1000, background: .black) {
            try save(dark, to: directory.appendingPathComponent("music-sync-on-black.png"))
        }

        view.frame.size = NSSize(width: 1728, height: 1117); view.layoutSubtreeIfNeeded()
        view.setDisplayScale(1); state.mode = .perimeter; state.time = 3; view.update(state)
        let one = view.renderDisplaySnapshot()!
        view.setDisplayScale(2)
        let diagnostics = view.qualityDiagnostics
        guard diagnostics["drawableWidth"] as? Int == 3456, diagnostics["drawableHeight"] as? Int == 2234,
              let retina = view.renderDisplaySnapshot(), retina.width == 3456, retina.height == 2234,
              alpha(retina, x: 1728, y: 1117) == 0 else { throw failure("Actual Retina drawable/output pixels") }
        for y in [1,5,15,40] {
            let oneAlpha = alpha(one,x: 200,y: y)
            let twoAlpha = (alpha(retina,x: 400,y: y*2)+alpha(retina,x: 401,y: y*2)+alpha(retina,x: 400,y: y*2+1)+alpha(retina,x: 401,y: y*2+1))*0.25
            guard abs(oneAlpha-twoAlpha) < 0.08 else { throw failure("Retina changed the logical rim thickness/glow") }
        }
        try save(retina, to: directory.appendingPathComponent("perimeter-retina.png"))
        let result: [String: Any] = ["passed": true, "scope": "Isolated actual GPU snapshots and scheduling; no live display FPS or installed visual claim",
            "edges": edgeResults, "roundedCornerMovementPoints": cornerDistance,
            "musicSyncEdgePeaks": legacyEdges, "retina": diagnostics,
            "checks": ["Distinct audio-reactive mode", "Clockwise head on all four edges", "Dim continuous outline and multi-edge tail", "Rounded-corner continuity", "Notch wrap and transparent center", "Pause/hide/zero-motion scheduling", "Music Sync remains an even reactive rim", "3456×2234 actual Retina drawable/output"]]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("result.json"))
        print("PASS: Perimeter Orbit distinct mode, four-edge head/tail, rounded corners/notch, transparent center, pause/hide/zero motion, Music Sync isolation, 3456×2234 Retina drawable")
    }
    static func raw(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
    static func alpha(_ image: CGImage, x: Int, y: Int) -> Double { Double(raw(image)[y*image.bytesPerRow+x*4+3])/255 }
    static func edgePeaks(_ image: CGImage) -> [Double] {
        let bytes = raw(image), width = image.width, height = image.height
        var values = [Double](repeating: 0, count: 4)
        for x in 40..<(width-40) { for inset in 1...4 {
            values[0] = max(values[0],Double(bytes[inset*image.bytesPerRow+x*4+3])/255)
            values[2] = max(values[2],Double(bytes[(height-1-inset)*image.bytesPerRow+x*4+3])/255)
        } }
        for y in 40..<(height-40) { for inset in 1...4 {
            values[1] = max(values[1],Double(bytes[y*image.bytesPerRow+(width-1-inset)*4+3])/255)
            values[3] = max(values[3],Double(bytes[y*image.bytesPerRow+inset*4+3])/255)
        } }
        return values
    }
    static func brightCentroid(_ image: CGImage, rect: CGRect) -> CGPoint {
        let bytes = raw(image); var total = 0.0, xSum = 0.0, ySum = 0.0
        for y in Int(rect.minY)..<Int(rect.maxY) { for x in Int(rect.minX)..<Int(rect.maxX) {
            let weight = max(0,Double(bytes[y*image.bytesPerRow+x*4+3])/255-0.45)
            total += weight; xSum += Double(x)*weight; ySum += Double(y)*weight
        } }
        return CGPoint(x: xSum/max(0.001,total), y: ySum/max(0.001,total))
    }
    static func save(_ image: CGImage, to url: URL) throws {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { throw failure("PNG destination") }
        CGImageDestinationAddImage(target,image,nil)
        guard CGImageDestinationFinalize(target) else { throw failure("PNG write") }
    }
    static func failure(_ text: String) -> NSError { NSError(domain: "PerimeterLightTests", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
}

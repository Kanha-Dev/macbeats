import AppKit

@main @MainActor enum DesktopLayoutTests {
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/desktop-layout")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), message); checks += 1
        }
        let sizes = [NSSize(width: 1728, height: 1117), NSSize(width: 1440, height: 900),
                     NSSize(width: 1024, height: 768), NSSize(width: 800, height: 600),
                     NSSize(width: 640, height: 480), NSSize(width: 600, height: 1024),
                     NSSize(width: 800, height: 500)]
        let nominal = NSSize(width: 460, height: 174)
        var frames: [[String: Any]] = []
        for size in sizes {
            for origin in [NSPoint.zero, NSPoint(x: -1280, y: 117)] {
                let bounds = NSRect(origin: origin, size: size)
                let auth = NSRect(x: bounds.midX - min(180, bounds.width * 0.175) - 12, y: bounds.minY,
                                  width: min(360, bounds.width * 0.35) + 24, height: bounds.height * 0.24 + 16)
                let player = LockControlsGeometry.frame(in: bounds, safeAreaTop: 0, collapsed: false, lyricMode: true)
                    .insetBy(dx: -16, dy: -16)
                for x in [CGFloat(-0.3), 0, 0.18, 0.5, 0.84, 1, 1.3, .nan] {
                    for y in [CGFloat(-0.3), 0, 0.24, 0.5, 0.84, 1, 1.3, .nan] {
                        let frame = LockLyricLayout.clockFrame(in: bounds, center: NSPoint(x: x, y: y), size: nominal)
                        expect(bounds.contains(frame) && frame.width > 0 && frame.height > 0, "Clock stays wholly inside \(bounds)")
                        expect(!frame.intersects(auth) && !frame.intersects(player), "Clock cannot return to sign-in/player space after another avoidance step: \(size) \(x),\(y) -> \(frame)")
                        expect(abs(frame.width / frame.height - nominal.width / nominal.height) < 0.000_001, "Face is scaled proportionally, not squashed")
                        if size.width >= 1024 && size.height >= 768 {
                            expect(frame.size == nominal, "Ordinary displays retain full clock size")
                        }
                    }
                }
                let safe = LockLyricLayout.clockFrame(in: bounds, center: NSPoint(x: 0.18, y: 0.84), size: nominal)
                frames.append(["display": [size.width, size.height], "origin": [origin.x, origin.y],
                               "clock": [safe.minX, safe.minY, safe.width, safe.height]])
            }
        }
        let ordinary = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let position = NSPoint(x: 0.18, y: 0.84)
        let unchanged = LockLyricLayout.clockFrame(in: ordinary, center: position, size: nominal)
        expect(unchanged == NSRect(x: ordinary.width * position.x - 230, y: ordinary.height * position.y - 87,
                                  width: 460, height: 174), "Already-safe saved position remains exact")
        expect(LockLyricLayout.clockFrame(in: .zero, center: position, size: nominal) == .zero, "Empty canvases have no invalid clock frame")
        expect(LockLyricLayout.clockFrame(in: ordinary, center: position, size: .zero) == .zero, "Invalid nominal faces are rejected")

        let mode = MacBeatsLyricModeView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        let theme = LockControlsTheme(style: .visual, primary: .white, accent: .systemCyan, secondary: .systemBlue)
        let styles: [LyricModeClockStyle] = [.minimal, .rounded, .brush, .digital, .manga, .alchemy]
        var captures: [String] = []
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        for style in LyricModeClockStyle.allCases {
            mode.update(active: true, theme: theme, artwork: nil, displayScale: 2,
                        presentation: .init(clockStyle: style, clockPosition: position, wallpaper: .charcoal), animated: false)
            mode.renderTransition(progress: 1, transitioning: false, reduceMotion: true)
            mode.needsLayout = true; mode.layoutSubtreeIfNeeded()
            expect(mode.bounds.contains(mode.clockFrame) && mode.clockFrame.width < 460, "Native small-display clock uses the safe scaled frame")
            for label in descendants(mode).compactMap({ $0 as? NSTextField }) where !label.isHidden {
                guard let parent = label.superview else { continue }
                expect(parent.bounds.insetBy(dx: -1, dy: -1).contains(label.frame), "\(style.rawValue) text frame remains inside its scaled face: \(label.frame)")
            }
            let passes = mode.clockLayoutPassCount
            for step in 0..<1_000 { mode.renderTransition(progress: Double(step % 100) / 100, transitioning: true, reduceMotion: true) }
            expect(mode.clockLayoutPassCount == passes, "Transition ticks reuse the same obstacle geometry")
            mode.renderTransition(progress: 1, transitioning: false, reduceMotion: true)
            if styles.contains(style) {
                for scale in [CGFloat(1), CGFloat(2)] {
                    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(mode.bounds.width * scale), pixelsHigh: Int(mode.bounds.height * scale),
                                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                  bytesPerRow: 0, bitsPerPixel: 0)!
                    bitmap.size = mode.bounds.size; mode.cacheDisplay(in: mode.bounds, to: bitmap)
                    let name = "small-\(style.rawValue.replacingOccurrences(of: " ", with: "-"))-\(Int(scale))x.png"
                    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
                    captures.append(name)
                }
            }
        }
        mode.suspendTransition()
        let report: [String: Any] = ["passed": true, "checks": checks, "displays": frames,
                                     "captures": captures, "clockStyles": LyricModeClockStyle.allCases.count,
                                     "transitionSamplesPerStyle": 1_000,
                                     "scope": "Actual production clock layout/view; synthetic monitor bounds and native1x/2x captures. No installed playback, secure lock authentication or physical multi-monitor interaction."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("verification.json"))
        print("PASS \(checks) desktop/clock geometry, safe placement, text bounds and retained-layout checks across\(sizes.count) display sizes;\(captures.count) native captures")
    }
}

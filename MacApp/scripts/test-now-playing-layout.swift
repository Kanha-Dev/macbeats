import AppKit
import SwiftUI
import CryptoKit

@MainActor private final class NowPlayingFixtureWindow: NSWindow {
    var available = true
    var fixtureScale: CGFloat = 2
    override var backingScaleFactor: CGFloat { fixtureScale }
    override var isVisible: Bool { available }
    override var occlusionState: NSWindow.OcclusionState { [] }
}

@main @MainActor enum NowPlayingLayoutTests {
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let arguments = Array(CommandLine.arguments.dropFirst())
        let baseline = arguments.contains("--baseline")
        let output = URL(fileURLWithPath: arguments.first(where: { !$0.hasPrefix("--") }) ?? "build/now-playing-layout")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let suite = "MacBeats.NowPlayingLayout.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.appTheme = .spiderman; settings.style = .sunflower
        let source = LiveLyricsPresentation()
        let words = ["Morning", "window", "glow", "夜空", "の", "向こう", "City", "lights", "awaken"].enumerated().map {
            RenderedWord(text: $0.element, lineID: $0.offset / 3)
        }
        func refresh(playing: Bool = false, position: Double = 450) {
            source.update(.init(trackID: "now-playing-fixture", words: words,
                timing: words.enumerated().map { LyricWord(text: $0.element.text, start: Double($0.offset)*100, end: Double($0.offset+1)*100) },
                position: position, sampledAt: ProcessInfo.processInfo.systemUptime, playing: playing, energy: 0, bass: 0, beat: 0), ambient: nil)
        }
        refresh()
        let controller = MacBeatsWindowController(settings: settings, livePresentation: source,
            control: { _ in }, audioAccess: {}, setup: {}, connect: {}, retry: {}, importLyrics: {})
        let window = NowPlayingFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1120, height: 790),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = controller.window!.contentView
        defer { window.available = false; window.contentView = nil; window.close(); controller.window?.close() }
        let host = window.contentView!
        let art = NSImage(size: NSSize(width: 240, height: 240), flipped: false) { rect in
            NSGradient(starting: NSColor(srgbRed: 0.96, green: 0.32, blue: 0.23, alpha: 1), ending: NSColor(srgbRed: 0.99, green: 0.76, blue: 0.35, alpha: 1))!.draw(in: rect, angle: 35)
            NSColor.white.withAlphaComponent(0.22).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 35, dy: 35)).fill()
            ("MAC\nBEATS" as NSString).draw(in: rect.insetBy(dx: 40, dy: 75), withAttributes: [.font: NSFont.systemFont(ofSize: 29, weight: .black), .foregroundColor: NSColor.white])
            return true
        }
        controller.update(.init(title: "Across the skyline · 夜空の向こう", artist: "Mac Beats · Original preview",
            artwork: art, position: 86, duration: 215, paused: true, lyricLine: "Morning window glow", isConnected: true, sourceLabel: "Exact word by word sync · Native fixture", trackIdentifier: "now-playing-fixture"))
        controller.model.navigate(to: .styles); controller.model.navigate(to: .listen)
        var sceneActionChecks: [[String: Any]] = []
        var samples: [[String: Any]] = []
        var firstHeight: CGFloat = 0, tallHeight: CGFloat = 0
        for (width, height) in [(980,700), (980,790), (1120,790), (1120,1000), (1728,1117)] {
            window.setContentSize(NSSize(width: CGFloat(width), height: CGFloat(height))); refresh(); settle(host)
            let previews = descendants(host).compactMap { $0 as? BeatsLyricsPreviewView }
            precondition(previews.count == 1 && previews[0].rendering, "Now Playing owns exactly one visible live lyric renderer")
            let preview = previews[0]
            let renderer = descendants(preview).compactMap { $0 as? LyricRendererView }.first!
            let sceneFrame = preview.convert(preview.bounds, to: host)
            precondition(sceneFrame.minX >= 0 && sceneFrame.maxX <= host.bounds.maxX + 1, "Scene must stay in its content column")
            if !baseline {
                precondition(renderer.frame == preview.bounds, "The active canvas must occupy the entire scene instead of letterboxing")
                precondition(!renderer.isOpaque && renderer.layer?.backgroundColor?.alpha == 0, "Scene canvas must remain transparent")
                precondition(sceneFrame.height >= 200, "Compact windows keep a useful lyric canvas")
                if width == 1728 { precondition(sceneFrame.height > 450, "Tall windows must devote their remaining height to the scene") }
            }
            if width == 1120 && height == 790 { firstHeight = sceneFrame.height }
            if width == 1120 && height == 1000 { tallHeight = sceneFrame.height }
            let name = "\(baseline ? "before" : "after")-now-playing-\(width)x\(height)"
            for scale: CGFloat in [1,2] {
                try raster(host, to: output.appendingPathComponent(name + "-\(Int(scale))x.png"), scale: scale)
            }
            samples.append(["window": [width,height], "scene": rect(sceneFrame), "activeCanvas": rect(renderer.frame),
                            "previewBounds": rect(preview.bounds), "file": name + "-2x.png"])
            if !baseline && (width == 980 && height == 700 || width == 1120 && height == 790) {
                sceneActionChecks.append(verifySceneActions(controller: controller, host: host, window: window, size: [width,height]))
            }
        }
        if !baseline { precondition(tallHeight - firstHeight > 180, "Scene must grow with window height") }
        var styles: [[String: Any]] = []
        if !baseline {
            window.setContentSize(NSSize(width: 1120, height: 1000))
            for scale: CGFloat in [1,2] {
                window.fixtureScale = scale
                for style in LyricVisualStyle.allCases {
                    controller.model.chooseStyle(style, locked: false); refresh(); settle(host)
                    let preview = descendants(host).compactMap { $0 as? BeatsLyricsPreviewView }.first!
                    let renderer = descendants(preview).compactMap { $0 as? LyricRendererView }.first!
                    let quality = renderer.qualityDiagnostics
                    precondition(renderer.frame == preview.bounds, "Every style uses the active scene bounds")
                    precondition(quality["backingScale"] as? Double == Double(scale), "Every style follows the requested backing density")
                    precondition(abs(Double(quality["targetRasterWidth"] as! Int) - renderer.bounds.width * scale) <= 1
                        && abs(Double(quality["targetRasterHeight"] as! Int) - renderer.bounds.height * scale) <= 1,
                        "Full native raster extent must track the canvas at each scale")
                    let viewport = quality["viewport"] as! [Double]
                    precondition(viewport == [0,0,Double(renderer.bounds.width),Double(renderer.bounds.height)],
                        "No style may retain a smaller presentation viewport")
                    styles.append(["style": style.rawValue, "scale": Double(scale), "canvas": rect(renderer.frame),
                                   "targetPixels": [quality["targetRasterWidth"]!,quality["targetRasterHeight"]!]])
                    if scale == 2 && [.simple,.visual,.constellation].contains(style) {
                        try raster(host, to: output.appendingPathComponent("after-style-\(style.rawValue)-2x.png"), scale: 2)
                    }
                }
            }
            controller.model.chooseStyle(.sunflower, locked: false); refresh(); settle(host)
        }
        window.setContentSize(NSSize(width: 1120, height: 790))
        controller.update(.init(title: String(repeating: "A long original song title · 世界 ", count: 4), artist: String(repeating: "A long performer credit ", count: 3),
            artwork: art, position: 86, duration: 215, paused: true, isConnected: true,
            sourceLabel: "Estimated word by word sync · Community TTML · supplied reading", trackIdentifier: "now-playing-fixture"))
        settle(host)
        try raster(host, to: output.appendingPathComponent("\(baseline ? "before" : "after")-long-metadata-2x.png"), scale: 2)
        controller.model.navigate(to: .settings); settle(host)
        precondition(descendants(host).compactMap { $0 as? BeatsLyricsPreviewView }.isEmpty, "Leaving Now Playing retires its scene")
        controller.model.navigate(to: .listen); refresh(); settle(host)
        let active = descendants(host).compactMap { $0 as? BeatsLyricsPreviewView }
        precondition(active.count == 1 && active[0].rendering && !active[0].samplingClockRunning,
                     "Visible paused lyrics remain rendered without a sampling clock")
        let liveRenderer = descendants(active[0]).compactMap { $0 as? LyricRendererView }.first!
        let paused = liveRenderer.qualityDiagnostics
        precondition(paused["presentedCueIndex"] as? Int == 4 && paused["presentedPlaybackTime"] as? Double == 450
                     && paused["presentedPlaying"] as? Bool == false,
                     "Paused scene must present the source's actual word and position")
        var lifecycle: [[String: Any]] = []
        func recordLifecycle(_ phase: String) {
            let quality = liveRenderer.qualityDiagnostics
            lifecycle.append(["phase": phase, "rendering": active[0].rendering,
                              "samplingClockRunning": active[0].samplingClockRunning,
                              "presentedCueIndex": quality["presentedCueIndex"]!,
                              "presentedPlaybackTime": quality["presentedPlaybackTime"]!,
                              "presentedPlaying": quality["presentedPlaying"]!])
        }
        recordLifecycle("paused-visible")
        refresh(playing: true); settle(host)
        precondition(active[0].rendering && active[0].samplingClockRunning
                     && liveRenderer.qualityDiagnostics["presentedPlaying"] as? Bool == true,
                     "Resuming a visible timed source starts its sampling clock")
        recordLifecycle("resumed")
        refresh(); settle(host)
        precondition(active[0].rendering && !active[0].samplingClockRunning,
                     "Pausing stops the sampler while retaining the visible scene")
        recordLifecycle("paused-again")
        refresh(position: 650); settle(host)
        let sought = liveRenderer.qualityDiagnostics
        precondition(active[0].rendering && !active[0].samplingClockRunning
                     && sought["presentedCueIndex"] as? Int == 6
                     && sought["presentedPlaybackTime"] as? Double == 650
                     && sought["presentedPlaying"] as? Bool == false,
                     "A paused seek refreshes the visible word and position without restarting a sampler")
        recordLifecycle("paused-seek")
        refresh(playing: true, position: 650); settle(host)
        precondition(active[0].rendering && active[0].samplingClockRunning,
                     "A second resume must restart sampling before the hide test")
        recordLifecycle("resumed-before-hide")
        window.available = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        precondition(active.allSatisfy { !$0.rendering && !$0.samplingClockRunning }, "Hidden scene must stop native work")
        recordLifecycle("hidden-after-resume")
        let report: [String: Any] = ["passed": true, "mode": baseline ? "baseline" : "responsive", "layouts": samples, "stylesAtBackingScales": styles,
            "sceneGrowth": Double(tallHeight - firstHeight), "liveOnly": true, "hiddenClockStopped": true,
            "sceneActionAccessibility": sceneActionChecks,
            "previewLifecycle": lifecycle,
            "scope": "Actual native AppKit/SwiftUI hierarchy with original paused mixed-script lyric fixture,1x/2x images. No installed preferences/music, physical FPS or acoustic accuracy claim."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: output.appendingPathComponent("verification.json"))
        print("PASS Now Playing layout: \(samples.count) sizes, live paused canvas, long metadata, scene teardown; output \(output.path)")
    }
    static func descendants(_ root: NSView) -> [NSView] { root.subviews.flatMap { [$0] + descendants($0) } }
    static func verifySceneActions(controller: MacBeatsWindowController, host: NSView, window: NSWindow, size: [Int]) -> [String: Any] {
        let buttons = accessibleButtons(host)
        func named(_ text: String) -> (any NSAccessibilityProtocol)? {
            buttons.first { node in [node.accessibilityLabel(), node.accessibilityTitle()].compactMap { $0 }.contains { $0.contains(text) } }
        }
        guard let edit = named("Edit style"), let mode = named("Lyric Mode") else {
            return ["window": size, "nativeAXAvailable": false, "installedCuaCheckRequired": true,
                    "scope": "Prohibited offscreen SwiftUI can omit Button AX nodes; no child-ID/input claim from this sample."]
        }
        let editID = edit.accessibilityIdentifier() ?? "", modeID = mode.accessibilityIdentifier() ?? ""
        guard !editID.isEmpty, !modeID.isEmpty else {
            return ["window": size, "nativeAXAvailable": true, "nativeIdentifiersAvailable": false, "installedCuaCheckRequired": true,
                    "observedEditStyleIdentifier": editID, "observedLyricModeIdentifier": modeID,
                    "scope": "Offscreen AX exposed buttons without both identifiers; installed child-ID/input verification remains required."]
        }
        precondition(editID == "now-playing-edit-style" && modeID == "now-playing-lyric-mode" && editID != modeID,
            "Scene container must not overwrite the two action identifiers: \(editID), \(modeID)")
        let counter = NowPlayingFeedbackCounter()
        let observer = NotificationCenter.default.addObserver(forName: BeatsThemeActivation.notification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { counter.value += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        precondition(edit.accessibilityPerformPress()); settle(host)
        precondition(controller.model.page == .styles && counter.value == 0,
            "General Edit Style action must reach Styles without sidebar feedback")
        controller.model.navigate(to: .listen); settle(host)
        return ["window": size, "nativeAXAvailable": true, "editStyleIdentifier": editID, "lyricModeIdentifier": modeID,
                "editStyleDispatchVerified": true, "generalActionFeedbackCount": counter.value]
    }
    static func accessibleButtons(_ root: Any) -> [any NSAccessibilityProtocol] {
        var visited = Set<ObjectIdentifier>(), result: [any NSAccessibilityProtocol] = []
        func visit(_ value: Any, depth: Int) {
            guard depth < 24, visited.insert(ObjectIdentifier(value as AnyObject)).inserted else { return }
            if let node = value as? any NSAccessibilityProtocol {
                if node.accessibilityRole() == .button { result.append(node) }
                for child in node.accessibilityChildren() ?? [] { visit(child, depth: depth + 1) }
            }
            if let view = value as? NSView { for child in view.subviews { visit(child, depth: depth + 1) } }
        }
        visit(root, depth: 0); return result
    }
    static func settle(_ root: NSView) { root.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.30)); root.layoutSubtreeIfNeeded() }
    static func rect(_ value: NSRect) -> [Double] { [value.minX,value.minY,value.width,value.height].map(Double.init) }
    static func raster(_ view: NSView, to file: URL, scale: CGFloat) throws {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width*scale), pixelsHigh: Int(view.bounds.height*scale), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}

@MainActor private final class NowPlayingFeedbackCounter { var value = 0 }

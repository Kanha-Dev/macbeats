import AppKit

/// An actual offscreen NSWindow/NSHostingView hierarchy with controlled window
/// visibility. False occlusion matches the observed transparent-overlay case;
/// it is a fixture, not a claim about on-screen WindowServer presentation.
private final class PreviewFixtureWindow: NSWindow {
    var reportedVisible = true
    override var isVisible: Bool { reportedVisible }
    override var occlusionState: NSWindow.OcclusionState { [] }
}

@main struct HostedPreviewTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/hosted-preview-tests")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try testEmptyLivePreview(output: output)
        if ProcessInfo.processInfo.environment["MAC_BEATS_EMPTY_PREVIEW_ONLY"] == "1" { return }
        try testPlacementEditor(output: output)
        try testSongProgress(output: output)
        let suite = "HostedPreviewTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.style = .visual; settings.autoSync = false; settings.ambientMode = .perimeter; settings.ambientEnabled = true
        let source = LiveLyricsPresentation()
        let words = "little lights carry original preview words".split(separator: " ").map { RenderedWord(text: String($0)) }
        func refresh() {
            let now = ProcessInfo.processInfo.systemUptime
            source.update(.init(trackID: "generated-preview", words: words,
                timing: words.enumerated().map { LyricWord(text: $0.element.text, start: Double($0.offset)*10, end: Double($0.offset + 1)*10) },
                position: 22.5, sampledAt: now, playing: true, energy: 0.5, bass: 0.3, beat: 0.25),
                ambient: AmbientRenderState(primary: .systemPink, secondary: .systemPurple, intensity: 0.5, bass: 0.3, treble: 0.3,
                    beat: 0.3, time: now, mode: .perimeter))
        }
        refresh()
        let controller = MacBeatsWindowController(settings: settings, livePresentation: source, control: { _ in },
            audioAccess: {}, setup: {}, connect: {}, retry: {}, importLyrics: {})
        controller.model.navigate(to: .lock)
        controller.model.navigate(to: .lock, appearance: .typography)
        precondition(controller.model.canGoBack && controller.model.appearanceSection == .typography)
        controller.model.goBack()
        precondition(controller.model.page == .lock && controller.model.appearanceSection == .overview)
        controller.model.navigate(to: .settings, settings: .playback)
        controller.model.navigate(to: .browser)
        controller.model.goBack()
        precondition(controller.model.page == .settings && controller.model.settingsSection == .playback,
            "Back must restore the previous leaf, not only its sidebar page")
        controller.model.music = LumnDashboardModel(title: "Generated hosting test", artist: "Original test words", paused: false, isConnected: true)
        controller.model.page = .styles
        let originalWindow = controller.window!
        let window = PreviewFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1120, height: 790),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = originalWindow.contentView
        defer { window.reportedVisible = false; window.close(); originalWindow.close() }
        let host = window.contentView!
        func settle() {
            host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()
        }
        refresh(); settle()
        precondition(!window.occlusionState.contains(.visible), "regression must exercise false window occlusion")
        var preview = descendants(host).compactMap { $0 as? BeatsLyricsPreviewView }.first!
        precondition(preview.wantsLayer && preview.rendering, "visible hosted preview must run even beneath a transparent overlay")
        var renderer = descendants(preview).compactMap { $0 as? LyricRendererView }.first!
        try verifyLyrics(renderer, name: "live", output: output)
        let initialWidth = renderer.bounds.width
        let initialContainerWidth = preview.bounds.width
        window.setContentSize(NSSize(width: 1360, height: 900)); refresh(); settle()
        precondition(preview.bounds.width == initialContainerWidth, "pinned inspector retains its readable width when the main column grows")
        precondition(renderer.bounds.width == initialWidth, "wider containers must retain the full height-fitted canvas instead of cropping")
        try verifyLyrics(renderer, name: "live-resized", output: output)
        let originalSize = preview.bounds.size
        preview.setFrameSize(NSSize(width: 600, height: 180)); preview.tick()
        precondition(renderer.bounds.size == NSSize(width: 288, height: 180))
        try verifyLyrics(renderer, name: "live-shorter", output: output)
        preview.setFrameSize(originalSize)

        // SwiftUI constrains its internal HostingClipView's bounds. Exercise
        // scroll notifications in a deterministic native clip hierarchy too.
        let scrollWindow = PreviewFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 600, height: 250),
            styleMask: [.borderless], backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 250))
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 1000))
        let scrollPreview = BeatsLyricsPreviewView(source: source)
        scrollPreview.frame = NSRect(x: 0, y: 0, width: 600, height: 180)
        scrollPreview.configure(live: true, style: .visual, primary: .white, highlight: .systemPink, secondary: .systemPurple,
            fontName: "SF Pro", fontScale: 1, intensity: 1, opacity: 1)
        document.addSubview(scrollPreview); scroll.documentView = document; scrollWindow.contentView = scroll
        scroll.layoutSubtreeIfNeeded(); refresh(); scrollPreview.updateVisibility()
        precondition(scrollPreview.rendering)
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: 500))
        NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: clip)
        precondition(!scrollPreview.rendering, "scrolling out must stop native preview clock")
        clip.scroll(to: .zero); refresh()
        NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: clip)
        precondition(scrollPreview.rendering, "scrolling back must resume native preview clock")
        scrollWindow.reportedVisible = false; scrollWindow.close()
        window.reportedVisible = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        precondition(!preview.rendering)
        window.reportedVisible = true; refresh()
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        precondition(preview.rendering)

        source.update(nil, ambient: nil)
        controller.model.previewContent = .demo; controller.model.revision += 1; settle()
        preview = descendants(host).compactMap { $0 as? BeatsLyricsPreviewView }.first!
        renderer = descendants(preview).compactMap { $0 as? LyricRendererView }.first!
        try verifyLyrics(renderer, name: "explicit-demo", output: output)
        controller.model.previewContent = .live; controller.model.music.sourceLabel = "No matching synced lyrics"; settle()
        preview.tick()
        guard let cleared = renderer.renderDisplaySnapshot() else { preconditionFailure("Missing cleared live texture") }
        precondition(visiblePixels(cleared) == 0, "no-match live mode must not retain Demo text")

        refresh(); controller.model.page = .lighting; controller.model.revision += 1; settle()
        let lightPreview = descendants(host).compactMap { $0 as? BeatsLightPreviewView }.first!
        precondition(lightPreview.rendering)
        let light = descendants(lightPreview).compactMap { $0 as? AmbientLightView }.first!
        precondition(light.bounds.width > 100 && light.bounds.height > 100)
        let quality = light.qualityDiagnostics
        precondition((quality["drawableWidth"] as? Int ?? 0) > 100)
        guard let rim = light.renderDisplaySnapshot() else { preconditionFailure("Missing hosted GPU rim") }
        precondition(visiblePixels(rim) > 100, "hosted rim must contain rendered pixels")
        try save(rim, output.appendingPathComponent("perimeter-hosted.png"))
        source.update(nil, ambient: AmbientRenderState(primary: .systemPink, secondary: .systemPurple,
            intensity: 0.5, bass: 0.3, treble: 0.3, beat: 0.3, time: ProcessInfo.processInfo.systemUptime,
            mode: .perimeter, playing: false))
        lightPreview.tick()
        precondition(light.isHidden && light.qualityDiagnostics["renderingEnabled"] as? Bool == false,
            "paused music must stop and hide the GPU rim; the lightweight source watcher may remain active")
        refresh(); lightPreview.tick()
        precondition(lightPreview.rendering && !light.isHidden, "playing music must resume the hosted rim")
        print("PASS hosted previews: native placement draw/drag/all-corner resize/create callbacks and bounds, false-occlusion Live/Demo glyph pixels, actual uploaded Retina dimensions, resize, scroll/window suspension+resume, missing-live clear, real GPU rim pixels; offscreen NSWindow fixture")
    }
    @MainActor static func testEmptyLivePreview(output: URL) throws {
        var checks = 0, failures: [String] = [], rows: [[String: Any]] = []
        func check(_ value: Bool, _ message: String) { checks += 1; if !value { failures.append(message) } }
        let source = LiveLyricsPresentation()
        let preview = BeatsLyricsPreviewView(source: source)
        let window = PreviewFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 640, height: 400),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = preview
        defer { preview.stop(); window.reportedVisible = false; window.close() }
        let renderer = descendants(preview).compactMap { $0 as? LyricRendererView }.first!
        let words = "STAR TREK ROOF IN THAT WRAITH KHAN".split(separator: " ").enumerated().map { RenderedWord(text: String($0.element), lineID: $0.offset/4) }
        let timing = words.enumerated().map { LyricWord(text: $0.element.text, start: Double($0.offset), end: Double($0.offset+1)) }
        func frame(age: Double = 0, position: Double = 2.35, playing: Bool = false) -> LiveLyricsPresentation.Frame {
            .init(trackID: "empty-preview-regression", words: words, timing: timing, position: position,
                sampledAt: ProcessInfo.processInfo.systemUptime-age, playing: playing, energy: 0, bass: 0, beat: 0)
        }
        func configure(_ style: LyricVisualStyle, live: Bool) {
            preview.configure(live: live, style: style, primary: .white, highlight: .systemOrange, secondary: .systemBlue,
                fontName: "System", fontScale: 1, intensity: 1, opacity: 1, fillsAvailableCanvas: true)
            preview.layoutSubtreeIfNeeded(); preview.tick()
        }
        func finishSubmittedFrames() {
            // These synthetic source/coverage changes run synchronously, unlike
            // separate real display events. Let completed Metal readers retire
            // before checking the ordinary clear path; do not fill its bounded
            // three-texture upload pool with fixture-only backpressure.
            RunLoop.main.run(until: Date().addingTimeInterval(0.025))
        }
        func verifyEmpty(_ style: LyricVisualStyle, scenario: String) {
            let diagnostic = renderer.qualityDiagnostics
            let rootHidden = renderer.isHidden
            check(rootHidden, "\(style.rawValue) \(scenario): whole native renderer bridge is hidden")
            check(diagnostic["renderingEnabled"] as? Bool == false, "\(style.rawValue) \(scenario): empty content disables rendering")
            check(diagnostic["presentedCueIndex"] as? Int == -1, "\(style.rawValue) \(scenario): no retained presented cue")
            check(diagnostic["nativeClockRunning"] as? Bool == false && diagnostic["metalClockRunning"] as? Bool == false &&
                  diagnostic["decorativeClockRunning"] as? Bool == false,
                  "\(style.rawValue) \(scenario): empty native, Metal and decorative visual clocks stop")
            check(renderer.subviews.allSatisfy(\.isHiddenOrHasHiddenAncestor), "\(style.rawValue) \(scenario): actual native glyph/Metal subtree is invisible")
            let cleared = renderer.renderDisplaySnapshot()!
            let emptyPixels = visiblePixels(cleared)
            check(emptyPixels == 0, "\(style.rawValue) \(scenario): retained glyph and art pixels are actually cleared")
            let rasters = diagnostic["recentRasterCount"] as! Int
            for _ in 0..<5 { preview.tick() }
            check(renderer.qualityDiagnostics["recentRasterCount"] as? Int == rasters,
                  "\(style.rawValue) \(scenario): source watcher never repaints an empty frame")
            rows.append(["style": style.rawValue, "scenario": scenario, "rendererHidden": rootHidden,
                "renderingEnabled": diagnostic["renderingEnabled"]!, "nativeClockRunning": diagnostic["nativeClockRunning"]!,
                "metalClockRunning": diagnostic["metalClockRunning"]!, "presentedCueIndex": diagnostic["presentedCueIndex"]!, "emptyPixelCount": emptyPixels])
        }
        for style in LyricVisualStyle.allCases {
            source.update(frame(), ambient: nil); configure(style, live: true)
            check(!renderer.isHidden && renderer.qualityDiagnostics["renderingEnabled"] as? Bool == true,
                  "\(style.rawValue): valid paused live cue remains visible and enabled")
            check(!preview.samplingClockRunning, "\(style.rawValue): valid paused preview has no source sampling clock")
            source.update(frame(position: 3.2), ambient: nil)
            check(renderer.qualityDiagnostics["presentedCueIndex"] as? Int == 3 && !preview.samplingClockRunning,
                  "\(style.rawValue): paused external seek updates the actual cue without a display clock")
            source.update(frame(playing: true), ambient: nil)
            check(preview.samplingClockRunning && preview.rendering, "\(style.rawValue): resuming restarts the actual sampler")
            source.setPreviewCoverage(locked: true, opaqueScreenFrames: [])
            check(!preview.rendering && !preview.samplingClockRunning,
                  "\(style.rawValue): lock suspends the Studio sampler")
            check(renderer.qualityDiagnostics["nativeClockRunning"] as? Bool == false && renderer.qualityDiagnostics["metalClockRunning"] as? Bool == false,
                  "\(style.rawValue): covered renderer releases both native and Metal clocks")
            source.setPreviewCoverage(locked: false, opaqueScreenFrames: [])
            check(preview.rendering && preview.samplingClockRunning, "\(style.rawValue): unlock resumes the same preview")
            let visibleFrame = window.convertToScreen(preview.convert(preview.visibleRect, to: nil))
            source.setPreviewCoverage(locked: false, opaqueScreenFrames: [visibleFrame.insetBy(dx: -4, dy: -4)])
            check(!preview.rendering && !preview.samplingClockRunning, "\(style.rawValue): full manual coverage suspends the preview")
            source.setPreviewCoverage(locked: false, opaqueScreenFrames: [visibleFrame.offsetBy(dx: 2000, dy: 0)])
            check(preview.rendering && preview.samplingClockRunning, "\(style.rawValue): a different monitor's scene leaves this preview live")
            source.setPreviewCoverage(locked: false, opaqueScreenFrames: [])
            finishSubmittedFrames()
            source.update(frame(), ambient: nil)
            guard let pixels = renderer.renderDisplaySnapshot() else { preconditionFailure("Missing paused glyph snapshot") }
            check(visiblePixels(pixels) > 20, "\(style.rawValue): actual valid paused glyph/art pixels exist before clearing")
            finishSubmittedFrames()
            let skippedBeforeClear = renderer.qualityDiagnostics["skippedBusyUploads"] as! Int
            source.update(nil, ambient: nil); preview.tick(); verifyEmpty(style, scenario: "paused-live-to-nil")
            check(renderer.qualityDiagnostics["skippedBusyUploads"] as? Int == skippedBeforeClear,
                  "\(style.rawValue): the ordinary empty clear was actually uploaded")
            configure(style, live: false)
            check(!renderer.isHidden && renderer.qualityDiagnostics["presentedCueIndex"] as! Int >= 0,
                  "\(style.rawValue): explicit Demo has real content")
            finishSubmittedFrames()
            configure(style, live: true); verifyEmpty(style, scenario: "demo-to-empty-live")
            source.update(frame(), ambient: nil); preview.tick()
            finishSubmittedFrames()
            source.update(frame(age: 4.1), ambient: nil); preview.tick(); verifyEmpty(style, scenario: "stale-live-expiry")
            source.update(frame(position: 8), ambient: nil); preview.tick()
            check(!renderer.isHidden && renderer.qualityDiagnostics["cueEndHold"] as? Bool == true && renderer.qualityDiagnostics["lyricRest"] as? Bool == false,
                  "\(style.rawValue): a short gap retains the exact completed word scene")
            check(renderer.qualityDiagnostics["presentedCueIndex"] as? Int == -1 &&
                  renderer.qualityDiagnostics["renderingEnabled"] as? Bool == true,
                  "\(style.rawValue): held presentation remains enabled without claiming a source-active word")
            check(renderer.qualityDiagnostics["presentedWordProgress"] as? Double == 1 && renderer.qualityDiagnostics["presentedLayoutAnchorIndex"] as? Int == words.count-1,
                  "\(style.rawValue): end hold preserves last word and final progress")
            check(visiblePixels(renderer.renderDisplaySnapshot()!) > 20,
                  "\(style.rawValue): actual held word/art pixels remain visible")
            source.update(frame(position: 9), ambient: nil); preview.tick()
            check(renderer.qualityDiagnostics["lyricRest"] as? Bool == true && renderer.qualityDiagnostics["cueEndHold"] as? Bool == false && renderer.qualityDiagnostics["presentedCueIndex"] as? Int == -1,
                  "\(style.rawValue): exactly two seconds after the source end switches to symbols")
            source.update(frame(), ambient: nil); preview.tick()
            check(!renderer.isHidden && renderer.qualityDiagnostics["presentedCueIndex"] as? Int == 2,
                  "\(style.rawValue): valid paused content resumes after empty/gap without a new preview")
            finishSubmittedFrames()
            preview.stop(); source.update(nil, ambient: nil); preview.tick(); verifyEmpty(style, scenario: "stopped-live-to-nil")
            preview.updateVisibility()
        }
        let report: [String: Any] = ["passed": failures.isEmpty, "checks": checks, "styles": LyricVisualStyle.allCases.count,
            "scenarios": rows, "failures": failures, "windowsPresented": false,
            "scope": "Actual preview and native renderer subtree visibility, valid paused glyph/art pixel snapshots, and empty visual-clock/raster suspension. Offscreen synthetic window visibility; real compositor cache presentation remains an installed UI check."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("empty-live-preview-verification.json"))
        precondition(failures.isEmpty, failures.prefix(6).joined(separator: "\n"))
        print("PASS \(checks) Live preview lifecycle/hold checks across \(LyricVisualStyle.allCases.count) styles: paused→nil, Demo→empty, stale expiry, endpoint hold then symbols, stopped preview and valid paused resumption")
    }
    @MainActor static func testSongProgress(output: URL) throws {
        let view = BeatsSongProgressView(frame: NSRect(x: 0, y: 0, width: 500, height: 45))
        let window = PreviewFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 500, height: 45),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        defer { view.suspend(); window.close() }
        let now = ProcessInfo.processInfo.systemUptime
        var model = LumnDashboardModel(title: "Progress fixture", artist: "Mac Beats", position: 20, duration: 100,
            paused: false, sampledUptime: now)
        var commands: [String] = []
        view.update(model, accent: .systemPurple, control: { commands.append($0) }); view.layoutSubtreeIfNeeded()
        view.tick(at: now + 1)
        precondition(abs(view.displayedPosition - 21) < 0.001 && abs(view.progress.fraction - 0.21) < 0.001)
        precondition(view.animationRunning && view.elapsed.stringValue == "0:21" && view.duration.stringValue == "1:40")
        model.position = 30; model.paused = true; model.sampledUptime = now + 2
        view.update(model, accent: .systemPurple, control: { commands.append($0) }); view.tick(at: now + 3)
        precondition(view.displayedPosition == 30 && !view.animationRunning)
        model.paused = false; model.playbackRate = 2
        view.update(model, accent: .systemPurple, control: { commands.append($0) }); view.tick(at: now + 3)
        precondition(view.displayedPosition == 32)
        func event(_ type: NSEvent.EventType, _ fraction: CGFloat) -> NSEvent {
            let local = NSPoint(x: view.progress.bounds.width * fraction, y: view.progress.bounds.midY)
            return NSEvent.mouseEvent(with: type, location: view.progress.convert(local, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        model.paused = true
        view.update(model, accent: .systemPurple, control: { commands.append($0) })
        view.progress.mouseDown(with: event(.leftMouseDown, 0.25))
        view.update(model, accent: .systemPurple, control: { commands.append($0) })
        precondition(view.progress.isDragging, "a same-track paused heartbeat must preserve the user's active drag")
        view.progress.mouseDragged(with: event(.leftMouseDragged, 0.75))
        precondition(commands.isEmpty && abs(view.displayedPosition - 75) < 0.001)
        view.progress.mouseUp(with: event(.leftMouseUp, 0.75))
        precondition(commands.count == 1 && commands[0] == "seek:75.0")
        model.sampledUptime = ProcessInfo.processInfo.systemUptime
        view.update(model, accent: .systemPurple, control: { commands.append($0) })
        precondition(view.displayedPosition >= 75, "a stale pre-seek sample must not snap the scrubber backward")
        model.title = "Different track"; model.position = 10; model.paused = true
        view.update(model, accent: .systemPurple, control: { commands.append($0) })
        precondition(view.displayedPosition == 10 && !view.animationRunning)
        model.duration = 0; model.isConnected = false
        view.update(model, accent: .systemPurple, control: { commands.append($0) })
        precondition(!view.progress.isEnabled && view.progress.fraction == 0)
        view.isHidden = true; precondition(!view.animationRunning)
        print("PASS song progress: monotonic fill/time, pause/rate, real native drag preview+one seek, stale-source seek stability, track reset, disconnected state and hidden teardown")
    }

    @MainActor static func testPlacementEditor(output: URL) throws {
        let editor = BeatsPlacementEditorView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        let fixture = PreviewFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 640, height: 400),
            styleMask: [.borderless], backing: .buffered, defer: false)
        fixture.contentView = editor
        defer { fixture.reportedVisible = false; fixture.close() }
        editor.wallpaper = NSImage(size: NSSize(width: 640, height: 400), flipped: false) { rect in
            NSGradient(starting: NSColor(srgbRed: 0.04, green: 0.13, blue: 0.2, alpha: 1),
                       ending: NSColor(srgbRed: 0.2, green: 0.1, blue: 0.3, alpha: 1))!.draw(in: rect, angle: 35)
            return true
        }
        editor.lyricLine = "Original placement test words"
        let initial = LockLyricsRegion(x: 0.2, y: 0.3, width: 0.5, height: 0.4)
        var changes: [LockLyricsRegion] = []
        editor.changed = { changes.append($0) }
        func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            let location = editor.convert(NSPoint(x: point.x * editor.bounds.width, y: point.y * editor.bounds.height), to: nil)
            return NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: fixture.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        func drag(from: NSPoint, to: NSPoint) {
            let before = changes.count
            editor.mouseDown(with: event(.leftMouseDown, from))
            editor.mouseDragged(with: event(.leftMouseDragged, to))
            editor.mouseUp(with: event(.leftMouseUp, to))
            precondition(changes.count == before + 1 && changes.last == editor.region, "native drag must publish exactly its changed geometry")
            precondition(NSRect(x: 0, y: 0, width: 1, height: 1).contains(editor.region.rect), "editor must publish normalized in-display bounds")
        }
        func close(_ a: Double, _ b: Double) { precondition(abs(a - b) < 0.000001, "\(a) differs from \(b)") }
        editor.region = initial
        drag(from: NSPoint(x: 0.45, y: 0.5), to: NSPoint(x: 0.55, y: 0.575))
        close(editor.region.x, 0.3); close(editor.region.y, 0.375)
        close(editor.region.width, 0.5); close(editor.region.height, 0.4)
        editor.region = initial
        drag(from: NSPoint(x: 0.45, y: 0.5), to: NSPoint(x: -0.5, y: 1.5))
        close(editor.region.x, 0); close(editor.region.y, 0.6)
        close(editor.region.width, 0.5); close(editor.region.height, 0.4)
        let corners: [(NSPoint, NSPoint, LockLyricsRegion)] = [
            (.init(x: 0.2, y: 0.3), .init(x: 0.1, y: 0.2), .init(x: 0.1, y: 0.2, width: 0.6, height: 0.5)),
            (.init(x: 0.7, y: 0.3), .init(x: 0.85, y: 0.15), .init(x: 0.2, y: 0.15, width: 0.65, height: 0.55)),
            (.init(x: 0.2, y: 0.7), .init(x: 0.1, y: 0.85), .init(x: 0.1, y: 0.3, width: 0.6, height: 0.55)),
            (.init(x: 0.7, y: 0.7), .init(x: 0.9, y: 0.9), .init(x: 0.2, y: 0.3, width: 0.7, height: 0.6))
        ]
        for (start, end, expected) in corners {
            editor.region = initial; drag(from: start, to: end)
            close(editor.region.x, expected.x); close(editor.region.y, expected.y)
            close(editor.region.width, expected.width); close(editor.region.height, expected.height)
        }
        editor.region = initial
        drag(from: .init(x: 0.2, y: 0.3), to: .init(x: 0.9, y: 0.85))
        close(editor.region.x, 0.7); close(editor.region.y, 0.7)
        close(editor.region.width, 0.2); close(editor.region.height, 0.15)
        editor.region = initial
        drag(from: .init(x: 0.7, y: 0.7), to: .init(x: 0.21, y: 0.31))
        close(editor.region.width, 0.12); close(editor.region.height, 0.10)
        editor.region = initial
        drag(from: .init(x: 0.025, y: 0.10), to: .init(x: 0.18, y: 0.24))
        close(editor.region.x, 0.025); close(editor.region.y, 0.1)
        close(editor.region.width, 0.155); close(editor.region.height, 0.14)
        editor.region = initial
        let beforeClick = changes.count
        editor.mouseDown(with: event(.leftMouseDown, .init(x: 0.45, y: 0.5)))
        editor.mouseUp(with: event(.leftMouseUp, .init(x: 0.45, y: 0.5)))
        precondition(changes.count == beforeClick, "a plain click must not modify placement")
        editor.needsDisplay = true; editor.layoutSubtreeIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 800,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = editor.bounds.size; editor.cacheDisplay(in: editor.bounds, to: bitmap)
        for point in [NSPoint(x: 0.2, y: 0.3), NSPoint(x: 0.7, y: 0.3), NSPoint(x: 0.2, y: 0.7), NSPoint(x: 0.7, y: 0.7)] {
            let pixel = bitmap.colorAt(x: Int(point.x * 1280), y: Int((1 - point.y) * 800))!.usingColorSpace(.deviceRGB)!
            precondition(pixel.redComponent > 0.9 && pixel.greenComponent > 0.9 && pixel.blueComponent > 0.9,
                "actual native corner handles must be drawn at the published region")
        }
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("placement-editor-2x.png"))
        print("PASS placement editor: actual native2x handle pixels, center drag/clamp, four corner resizes, crossing/minimum size, create-area gesture, normalized callbacks and click stability")
    }
    @MainActor static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    @MainActor static func verifyLyrics(_ renderer: LyricRendererView, name: String, output: URL) throws {
        let quality = renderer.qualityDiagnostics
        let scale = quality["backingScale"] as! Double
        let expectedWidth = Int(renderer.bounds.width * scale), expectedHeight = Int(renderer.bounds.height * scale)
        precondition(quality["rasterWidth"] as? Int == quality["targetSourceWidth"] as? Int && quality["rasterHeight"] as? Int == quality["targetSourceHeight"] as? Int,
            "hosted source texture must use its native or lens-oversampled target")
        precondition((quality["rasterWidth"] as? Int ?? 0) >= expectedWidth && (quality["rasterHeight"] as? Int ?? 0) >= expectedHeight &&
            quality["drawableWidth"] as? Int == expectedWidth && quality["drawableHeight"] as? Int == expectedHeight,
            "source density must cover the native drawable from the actual laid-out renderer")
        precondition((quality["composedWords"] as? Int ?? 0) > 0)
        guard let metal = descendants(renderer).compactMap({ $0 as? RuntimeMetalView }).first,
              let image = metal.renderSnapshot(width: expectedWidth, height: expectedHeight, background: .clear) else {
            preconditionFailure("Missing actual uploaded GPU texture")
        }
        precondition(abs(renderer.bounds.width / renderer.bounds.height - 1.6) < 0.0001)
        precondition(renderer.superview!.bounds.contains(renderer.frame), "full lyric canvas must fit without cropping")
        precondition(visiblePixels(image) > 100, "actual fitted hosted canvas must contain glyph pixels")
        try save(image, output.appendingPathComponent("\(name)-hosted.png"))
    }
    static func visiblePixels(_ image: CGImage) -> Int {
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return stride(from: 0, to: image.width * image.height * 4, by: 4).reduce(0) { $0 + (bytes[$1 + 3] > 8 ? 1 : 0) }
    }
    static func save(_ image: CGImage, _ url: URL) throws {
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
    }
}

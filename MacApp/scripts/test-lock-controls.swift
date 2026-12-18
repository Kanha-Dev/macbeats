import AppKit
import QuartzCore

@MainActor private final class LockControlsFixtureWindow: NSWindow {
    override var isVisible: Bool { true }
}

@MainActor private final class WallpaperFixtureView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(colors: [NSColor(srgbRed: 0.05, green: 0.11, blue: 0.22, alpha: 1),
                            NSColor(srgbRed: 0.15, green: 0.29, blue: 0.32, alpha: 1),
                            NSColor(srgbRed: 0.34, green: 0.25, blue: 0.30, alpha: 1)])!.draw(in: bounds, angle: 40)
        for index in 0..<3 {
            let ridge = NSBezierPath(); ridge.move(to: .zero)
            for step in 0...80 {
                let x = CGFloat(step) / 80 * bounds.width
                let y = bounds.height * (0.08 + CGFloat(index) * 0.055) + sin(x / bounds.width * .pi * 2.2 + CGFloat(index)) * bounds.height * 0.04
                ridge.line(to: NSPoint(x: x, y: y))
            }
            ridge.line(to: NSPoint(x: bounds.width, y: 0)); ridge.close()
            NSColor(srgbRed: 0.03, green: 0.09 + CGFloat(index) * 0.015, blue: 0.14, alpha: 0.55).setFill(); ridge.fill()
        }
    }
}

@MainActor private final class WritingVisibilityWindow: NSWindow {
    var shown = true
    var unoccluded = true
    override var isVisible: Bool { shown }
    override var occlusionState: NSWindow.OcclusionState { unoccluded && shown ? .visible : [] }
}

@main
struct LockControlsTests {
    @MainActor static func verifyLabeledActions(_ view: NSView) {
        let buttons = descendants(view).compactMap { $0 as? NSButton }.filter {
            $0.imagePosition == .imageLeading && !$0.isHiddenOrHasHiddenAncestor && $0.alphaValue > 0.01
        }
        for button in buttons {
            let icon = button.cell!.imageRect(forBounds: button.bounds)
            let title = button.cell!.titleRect(forBounds: button.bounds)
            precondition(button.bounds.contains(icon) && button.bounds.contains(title), "Labeled action content must stay within its hit target")
            precondition(icon.size == NSSize(width: 16, height: 16) && icon.minX == 4,
                "Zoom, return, restore and clock actions share one icon column")
            precondition(title.minX - icon.maxX == 6 && title.maxX == button.bounds.maxX - 4,
                "Every labeled action uses the same icon/text gap and trailing inset")
            precondition(abs(icon.midY - button.bounds.midY) < 0.001 && abs(title.midY - icon.midY) < 0.001,
                "Icon and text are vertically centered together")
            precondition(button.bounds.height == 28, "Labeled action hit height stays consistent")
            if button.frame.minX == 12 {
                precondition(button.convert(icon, to: view).minX == 16 && button.convert(title, to: view).minX == 38,
                    "Left toolbar actions align to the card's shared content grid")
            }
        }
    }

    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "/tmp/mac-beats-lock-controls")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let expanded = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: false)
        let compact = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: true)
        let restoreFrame = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: true, hidden: true)
        precondition(expanded.maxX == compact.maxX && expanded.maxY == compact.maxY, "collapse must preserve top-right anchor")
        precondition(restoreFrame.maxX == compact.maxX && restoreFrame.maxY == compact.maxY && restoreFrame.size == LockControlsGeometry.restoreSize,
            "restore chip must preserve the same top-right anchor")
        precondition(screen.contains(expanded) && expanded.minX > screen.midX, "player belongs on the right")
        precondition(screen.maxY - expanded.maxY >= 79, "notch/top controls need clearance")
        let signIn = NSRect(x: screen.midX - 150, y: 70, width: 300, height: 160)
        let clock = NSRect(x: screen.midX - 300, y: screen.maxY - 260, width: 600, height: 230)
        precondition(!expanded.intersects(signIn) && !expanded.intersects(clock))
        let secondary = LockControlsGeometry.frame(in: NSRect(x: -1920, y: -200, width: 1920, height: 1080), safeAreaTop: 0, collapsed: false)
        precondition(secondary.maxX == -24 && secondary.maxY == 802, "secondary display origin must be preserved")

        let suite = "MacBeatsLockControlsTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        precondition(!settings.lockControlsCollapsed && !settings.lockControlsHidden)
        settings.lockPlayer = false
        precondition(settings.lockControlsCollapsed && !settings.lockControlsHidden, "former style-only state becomes compact")
        settings.lockStyleButton = false
        precondition(settings.lockControlsHidden, "former fully hidden state remains hidden")
        settings.lockControlsHidden = false; settings.lockControlsCollapsed = false
        precondition(!settings.lockControlsHidden && !settings.lockControlsCollapsed)
        precondition(!settings.lockPlayer && !settings.lockStyleButton, "new preferences must not rewrite legacy keys")
        let restored = AppSettings(defaults: defaults)
        precondition(!restored.lockControlsHidden && !restored.lockControlsCollapsed, "new state persists")

        var actions: [String] = []
        let view = MacBeatsLockControlsView { actions.append($0) }
        let artwork = NSImage(size: NSSize(width: 80, height: 80), flipped: false) { rect in
            NSGradient(starting: .systemOrange, ending: .systemPurple)!.draw(in: rect, angle: -45); return true
        }
        let model = LumnDashboardModel(title: "A little closer to the music", artist: "Mac Beats · Original preview", artwork: artwork,
            position: 86, duration: 215, paused: false, isConnected: true)
        let amber = LockControlsTheme(style: .constellation, primary: .white, accent: NSColor(srgbRed: 1, green: 0.64, blue: 0.32, alpha: 1), secondary: .systemPurple)
        let pink = LockControlsTheme(style: .visual, primary: .white, accent: .systemPink, secondary: .systemIndigo)
        let presentation = LockControlsPresentation(model: model, theme: amber, collapsed: false)
        view.frame = NSRect(origin: .zero, size: expanded.size)
        view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        verifyLabeledActions(view)
        let initialUpdates = view.contentUpdateCount
        for _ in 0..<1_000 { view.update(presentation, animated: false) }
        precondition(view.contentUpdateCount == initialUpdates, "unchanged ticks cannot recreate content/artwork/symbols")
        try save(view, to: output.appendingPathComponent("expanded-amber-2x.png"))
        let buttons = descendants(view).compactMap { $0 as? NSButton }
        let clockStyleButton = buttons.first { $0.accessibilityIdentifier() == "cycleLockClockStyle" }!
        precondition(clockStyleButton.isHidden && !clockStyleButton.isEnabled, "clock switching belongs to Lyric Mode")
        clockStyleButton.performClick(nil)
        precondition(actions.isEmpty, "normal-mode clock actions must be disabled")
        for label in ["Previous lyric style", "Next lyric style", "Hide lock-screen controls", "Collapse player", "Back 15 seconds", "Forward 15 seconds", "Pause"] {
            precondition(buttons.contains { $0.toolTip == label }, "Missing accessible control: \(label)")
        }
        buttons.first { $0.toolTip == "Next lyric style" }!.performClick(nil)
        buttons.first { $0.toolTip == "Hide lock-screen controls" }!.performClick(nil)
        buttons.first { $0.toolTip == "Pause" }!.performClick(nil)
        precondition(actions == ["cycleLockStyle", "hideLockControls", "playPause"])
        let writingButton = buttons.first { $0.accessibilityIdentifier() == "toggleLyricTextMode" }!
        precondition(!writingButton.isHiddenOrHasHiddenAncestor && writingButton.title == "Original", "Normal lock player exposes the lyric writing switch")
        writingButton.performClick(nil)
        precondition(actions.last == "toggleLyricTextMode", "Writing changes use the global lyric display action, without playback commands")
        var romanizedPresentation = presentation
        romanizedPresentation.textMode = .romanized; romanizedPresentation.readingOrigin = "local"
        romanizedPresentation.readingStatus = "Locally converted"
        view.update(romanizedPresentation, animated: false); view.layoutSubtreeIfNeeded()
        precondition(writingButton.title == "Latin" && writingButton.toolTip?.contains("Locally converted") == true)
        precondition(writingButton.toolTip?.contains("Switch lyrics to Original") == true)
        precondition(writingButton.frame.minX > 0 && writingButton.frame.maxX <= view.bounds.maxX)
        let writingPoint = writingButton.convert(NSPoint(x: writingButton.bounds.midX, y: writingButton.bounds.midY), to: view)
        precondition(view.hitTest(writingPoint) === writingButton, "Writing switch must retain its native hit target")
        precondition(writingButton.frame.width == 76 && writingButton.frame.height == 28, "The writing pill stays small without growing the player")
        precondition(writingButton.state == .on && writingButton.accessibilityValue() as? String == "romanized", "The selected state is available without depending on colour")
        precondition(!descendants(view).compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("Locally converted") }, "Provenance belongs in the tooltip, keeping visible lock labels minimal")
        romanizedPresentation.lyricMode = true
        view.frame.size = LockControlsGeometry.lyricModeExpandedSize
        view.update(romanizedPresentation, animated: false); view.layoutSubtreeIfNeeded()
        precondition(!writingButton.isHiddenOrHasHiddenAncestor && writingButton.title == "Latin", "Lyric Mode exposes the same global writing switch")
        try save(view, to: output.appendingPathComponent("romanized-lyric-mode-2x.png"))
        view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        try save(view, to: output.appendingPathComponent("writing-original-1x.png"), scale: 1)
        try save(view, to: output.appendingPathComponent("writing-original-2x.png"))
        view.update(romanizedPresentation, animated: false); view.layoutSubtreeIfNeeded()
        try save(view, to: output.appendingPathComponent("writing-latin-2x.png"))
        let indicator = writingButton as! LockWritingModeButton
        let feedbackWindow = WritingVisibilityWindow(contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 300),
            styleMask: [.borderless], backing: .buffered, defer: false)
        feedbackWindow.contentView = view
        var searchingState = romanizedPresentation; searchingState.readingStatus = "Searching for Latin-letter lyrics…"
        view.update(searchingState, animated: false); view.layoutSubtreeIfNeeded()
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        precondition(indicator.searching && (indicator.searchAnimationRunning != reduceMotion))
        let started = indicator.searchAnimationStarts
        for _ in 0..<1_000 { view.update(searchingState, animated: false) }
        precondition(indicator.searchAnimationStarts == started, "Unchanged presentation ticks never restart the pending animation")
        let feedbackBefore = indicator.feedbackCount
        writingButton.performClick(nil)
        precondition(indicator.feedbackCount == feedbackBefore+1 && actions.last == "toggleLyricTextMode", "A click gives one bounded acknowledgement and one preference action")
        view.update(romanizedPresentation, animated: true)
        precondition(!indicator.searching && !indicator.searchAnimationRunning)
        let transitions = indicator.selectionTransitionCount
        view.update(romanizedPresentation, animated: true)
        precondition(indicator.selectionTransitionCount == transitions, "Unchanged mode or lookup status cannot replay selection motion")
        view.update(searchingState, animated: false)
        let collapsedReading = LockControlsPresentation(model: model, theme: amber, collapsed: true, lyricMode: true,
            textMode: .romanized, readingOrigin: "local", readingStatus: searchingState.readingStatus)
        view.update(collapsedReading, animated: false)
        precondition(indicator.searchAnimationRunning != reduceMotion && view.writingControlDiagnostics["availableInLayout"] as? Bool == true, "Compact keeps the writing control and its pending state reachable")
        view.update(searchingState, animated: false)
        feedbackWindow.shown = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: feedbackWindow)
        precondition(!indicator.searchAnimationRunning, "Ordering the window out retires pending animation")
        feedbackWindow.shown = true; feedbackWindow.unoccluded = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: feedbackWindow)
        precondition(!indicator.searchAnimationRunning, "An occluded window cannot continue pending animation")
        feedbackWindow.unoccluded = true
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: feedbackWindow)
        precondition(indicator.searchAnimationRunning != reduceMotion)
        view.removeFromSuperview()
        precondition(!indicator.searchAnimationRunning, "Detaching the card stops pending animation")
        view.update(romanizedPresentation, animated: false)
        let report: [String: Any] = ["buttonPoints":[76,28], "persistentToolbar":true,
            "checks":["global action", "mode value", "fixed frame", "native hit target", "minimal labels", "unchanged ticks", "pending completion", "compact availability", "order out", "occlusion", "detach", "Reduce Motion"],
            "productionContainsHistoricalVariants":false]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: output.appendingPathComponent("writing-control-review.json"))
        print("PASS persistent writing control: Original/Latin indicators, one-action feedback, pending lifecycle and minimal labels")
        view.frame = NSRect(origin: .zero, size: compact.size)
        view.update(LockControlsPresentation(model: model, theme: pink, collapsed: true), animated: false)
        view.layoutSubtreeIfNeeded()
        precondition(buttons.contains { $0.toolTip == "Expand player" })
        precondition(view.contentUpdateCount > initialUpdates)
        try save(view, to: output.appendingPathComponent("compact-pink-2x.png"))
        view.frame = NSRect(origin: .zero, size: restoreFrame.size)
        view.update(LockControlsPresentation(model: model, theme: pink, collapsed: true, hidden: true), animated: false)
        view.layoutSubtreeIfNeeded()
        let visibleButtons = buttons.filter { !$0.isHiddenOrHasHiddenAncestor }
        precondition(view.isShowingRestore && visibleButtons.count == 2, "Hidden controls retain restore and writing actions")
        let restoreButton = visibleButtons.first { $0.accessibilityIdentifier() == "restoreLockControls" }!
        precondition(restoreButton.toolTip == "Show lock-screen controls" && restoreButton.accessibilityIdentifier() == "restoreLockControls")
        precondition(view.hitTest(restoreButton.convert(NSPoint(x: restoreButton.bounds.midX, y: restoreButton.bounds.midY), to: view)) === restoreButton, "The restore action must retain its own hit target alongside writing")
        restoreButton.performClick(nil)
        precondition(actions.last == "showLockControls", "restore must use the existing show action")
        try save(view, to: output.appendingPathComponent("restore-pink-2x.png"))
        view.frame = NSRect(origin: .zero, size: compact.size)
        view.update(LockControlsPresentation(model: model, theme: pink, collapsed: true), animated: false)
        view.layoutSubtreeIfNeeded()
        precondition(!view.isShowingRestore && restoreButton.isHidden,
            "restoring must return to the requested compact presentation")
        precondition(buttons.contains { $0.toolTip == "Expand player" && !$0.isHiddenOrHasHiddenAncestor })
        view.frame = NSRect(origin: .zero, size: expanded.size)
        view.update(LockControlsPresentation(model: nil, theme: pink, collapsed: false), animated: false)
        view.layoutSubtreeIfNeeded()
        precondition(buttons.filter { ["Pause", "Play", "Previous track", "Next track", "Back 15 seconds", "Forward 15 seconds"].contains($0.toolTip ?? "") }.allSatisfy { !$0.isEnabled })
        try save(view, to: output.appendingPathComponent("disconnected-pink-2x.png"))
        let progressClock = LockPlaybackClock(position: 40, duration: 200, sampledUptime: 100, playbackRate: 2, playing: true)
        precondition(progressClock.position(at: 100.5) == 41 && progressClock.position(at: 110) == 48 && progressClock.position(at: 99) == 40)
        let pausedClock = LockPlaybackClock(position: 40, duration: 200, sampledUptime: 100, playbackRate: 2, playing: false)
        precondition(pausedClock.position(at: 160) == 40, "paused/buffering models must not extrapolate")
        let endClock = LockPlaybackClock(position: 199, duration: 200, sampledUptime: 100, playbackRate: 2, playing: true)
        precondition(endClock.position(at: 102) == 200)

        let seekView = MacBeatsLockControlsView { actions.append($0) }
        let fixture = LockControlsFixtureWindow(contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 264), styleMask: [.borderless], backing: .buffered, defer: false)
        fixture.contentView = seekView
        let measured = ProcessInfo.processInfo.systemUptime
        let seekModel = LumnDashboardModel(title: "Seeking fixture", artist: "Test", position: 40, duration: 200, paused: false, isConnected: true)
        seekView.update(.init(model: seekModel, theme: amber, collapsed: false, positionSampledUptime: measured, playbackRate: 2), animated: false)
        seekView.layoutSubtreeIfNeeded(); seekView.advanceProgress(at: measured + 0.5)
        precondition(abs(seekView.displayedPosition - 41) < 0.0001 && seekView.progressAnimationRunning)
        precondition(seekView.progress.frame.height >= 24 && !seekView.progress.acceptsFirstResponder && !seekView.progress.needsPanelToBecomeKey)
        let hit = seekView.progress.convert(NSPoint(x: seekView.progress.bounds.midX, y: seekView.progress.bounds.midY), to: seekView)
        precondition(seekView.hitTest(hit) === seekView.progress, "progress must be hit-testable at native size")
        func mouse(_ type: NSEvent.EventType, _ fraction: Double) -> NSEvent {
            let location = seekView.progress.convert(NSPoint(x: seekView.progress.bounds.width * fraction, y: 12), to: nil)
            return NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: measured,
                windowNumber: fixture.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let actionCount = actions.count
        seekView.progress.mouseDown(with: mouse(.leftMouseDown, 0.25))
        seekView.progress.mouseDragged(with: mouse(.leftMouseDragged, 0.75))
        precondition(seekView.progress.isDragging && seekView.displayedPosition == 150 && actions.count == actionCount)
        seekView.progress.mouseUp(with: mouse(.leftMouseUp, 0.75))
        precondition(!seekView.progress.isDragging && actions.count == actionCount + 1 && actions.last == "seek:150.000")
        seekView.progress.mouseDown(with: mouse(.leftMouseDown, 0.2))
        seekView.update(.init(model: seekModel, theme: amber, collapsed: false, positionSampledUptime: measured, trackIdentifier: "new-recording"), animated: false)
        seekView.progress.mouseUp(with: mouse(.leftMouseUp, 0.8))
        precondition(!seekView.progress.isDragging && actions.count == actionCount + 1, "a track change must cancel an old drag")
        var pausedModel = seekModel; pausedModel.paused = true; pausedModel.position = 150
        seekView.update(.init(model: pausedModel, theme: amber, collapsed: false, positionSampledUptime: measured), animated: false)
        seekView.advanceProgress(at: measured + 10)
        precondition(seekView.displayedPosition == 150 && !seekView.progressAnimationRunning)
        var movingModel = seekModel; movingModel.position = 20
        seekView.update(.init(model: movingModel, theme: amber, collapsed: false,
            positionSampledUptime: ProcessInfo.processInfo.systemUptime), animated: false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        precondition(seekView.progressAnimationRunning && seekView.displayedPosition > 20 && seekView.displayedPosition <= 24, "the actual native progress timer must advance")
        seekView.suspendAnimations(); precondition(!seekView.progressAnimationRunning)
        let keyboardSafePanel = MacBeatsControlsPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        precondition(!keyboardSafePanel.canBecomeKey && !keyboardSafePanel.canBecomeMain)

        let hiddenMode = LockControlsPresentation(model: model, theme: amber, collapsed: true, hidden: true, lyricMode: true)
        view.frame.size = LockControlsGeometry.lyricModeRestoreSize
        view.update(hiddenMode, animated: false); view.layoutSubtreeIfNeeded()
        let hiddenActions = descendants(view).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor }
        precondition(hiddenActions.count == 4 && hiddenActions.contains { $0.toolTip == "Return to wallpaper to show sign-in controls" }, "hidden mode must preserve a direct exit")
        hiddenActions.first { $0.toolTip == "Return to wallpaper to show sign-in controls" }!.performClick(nil)
        precondition(actions.last == "toggleLockLyricMode")
        try save(view, to: output.appendingPathComponent("hidden-lyric-mode-2x.png"))

        // The same small clock control stays available across all three player
        // presentations, independently of music connectivity or playback state.
        for (variant,collapsed,hidden) in [("expanded",false,false),("compact",true,false),("hidden",true,true)] {
            for clockStyle in LyricModeClockStyle.allCases {
                let frame = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: collapsed, hidden: hidden, lyricMode: true)
                let normalFrame = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: collapsed, hidden: hidden, lyricMode: false)
                precondition(frame.maxX == normalFrame.maxX && frame.maxY == normalFrame.maxY && screen.contains(frame),
                    "clock row must retain the top-right anchor and safe display bounds")
                view.frame.size = frame.size
                view.update(.init(model: nil, theme: amber, collapsed: collapsed, hidden: hidden, lyricMode: true,
                    lyricModePresentation: .init(clockStyle: clockStyle)), animated: false)
                view.layoutSubtreeIfNeeded()
                verifyLabeledActions(view)
                precondition(!clockStyleButton.isHiddenOrHasHiddenAncestor && clockStyleButton.isEnabled)
                precondition(clockStyleButton.title == "Clock · " + clockStyle.rawValue && clockStyleButton.accessibilityLabel()!.contains(clockStyle.rawValue))
                let clockFrame = clockStyleButton.convert(clockStyleButton.bounds, to: view)
                precondition(view.bounds.contains(clockFrame) && clockFrame.height >= 28)
                precondition(view.hitTest(NSPoint(x: clockFrame.midX, y: clockFrame.midY)) === clockStyleButton,
                    "the native clock button must own its hit region even with the player hidden")
                let visible = descendants(view).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor }
                for item in visible where item !== clockStyleButton {
                    let other = item.convert(item.bounds, to: view)
                    precondition(!other.intersects(clockFrame), "clock control overlaps \(item.toolTip ?? "a control") in \(variant)")
                }
                let count = actions.count
                clockStyleButton.performClick(nil)
                precondition(actions.count == count + 1 && actions.last == "nextLockClockStyle")
                if [.automatic,.splitFlap,.noir].contains(clockStyle) {
                    for scale: CGFloat in [1,2] {
                        let snapshot = try save(view, to: output.appendingPathComponent("clock-cycle-\(variant)-\(clockStyle.rawValue)-\(Int(scale))x.png"), scale: scale)
                        precondition(snapshot.pixelsWide == Int(frame.width * scale) && snapshot.pixelsHigh == Int(frame.height * scale))
                    }
                }
            }
        }
        for (collapsed,hidden) in [(false,false),(true,false),(true,true)] {
            let ordinary = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: collapsed, hidden: hidden)
            let immersive = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: collapsed, hidden: hidden, lyricMode: true)
            for entering in [true,false] {
                view.update(.init(model: model, theme: amber, collapsed: collapsed, hidden: hidden, lyricMode: entering), animated: false)
                for step in 0...36 {
                    let progress = CGFloat(entering ? step : 36 - step) / 36
                    view.frame.size = NSSize(width: ordinary.width + (immersive.width - ordinary.width) * progress,
                        height: ordinary.height + (immersive.height - ordinary.height) * progress)
                    view.needsLayout = true; view.layoutSubtreeIfNeeded()
                    if !clockStyleButton.isHidden {
                        let clockFrame = clockStyleButton.convert(clockStyleButton.bounds, to: view)
                        let visibleFields = descendants(view).filter { ($0 is NSButton || $0 is NSTextField) && $0 !== clockStyleButton && !$0.isDescendant(of: clockStyleButton) && !$0.isHiddenOrHasHiddenAncestor }
                        for field in visibleFields {
                            precondition(!clockFrame.intersects(field.convert(field.bounds, to: view)),
                                "clock row \(clockFrame) overlaps \((field as? NSButton)?.toolTip ?? (field as? NSTextField)?.stringValue ?? "content") \(field.convert(field.bounds, to: view)) at morph step \(step), hidden=\(hidden), collapsed=\(collapsed)")
                        }
                    }
                    if !entering { precondition(!clockStyleButton.isEnabled, "the fading exit row cannot dispatch after leaving Lyric Mode") }
                }
            }
        }
        view.frame.size = LockControlsGeometry.collapsedSize
        view.update(.init(model: model, theme: amber, collapsed: true, lyricMode: false), animated: false)
        view.layoutSubtreeIfNeeded()
        precondition(clockStyleButton.isHidden && !clockStyleButton.isEnabled)
        let normalActionCount = actions.count
        clockStyleButton.performClick(nil)
        precondition(actions.count == normalActionCount, "leaving Lyric Mode must retire its cycle action")

        // Surplus height in an ordinary player collapse/hide is not a clock
        // row: only a real Lyric Mode enter/exit chain grants that context.
        for (from,to) in [((false,false),(true,false)),((true,false),(false,false)),((false,false),(true,true)),((true,true),(false,false))] {
            let sourceFrame = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: from.0, hidden: from.1)
            let targetFrame = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: to.0, hidden: to.1)
            view.frame.size = sourceFrame.size
            view.update(.init(model: model, theme: amber, collapsed: from.0, hidden: from.1), animated: false)
            view.needsLayout = true; view.layoutSubtreeIfNeeded()
            view.update(.init(model: model, theme: amber, collapsed: to.0, hidden: to.1), animated: false)
            for step in 0...40 {
                let progress = CGFloat(step) / 40
                view.frame.size = NSSize(width: sourceFrame.width + (targetFrame.width - sourceFrame.width) * progress,
                    height: sourceFrame.height + (targetFrame.height - sourceFrame.height) * progress)
                view.needsLayout = true; view.layoutSubtreeIfNeeded()
                precondition(clockStyleButton.isHidden && !clockStyleButton.isEnabled,
                    "ordinary player collapse/expand/hide cannot reveal the Lyric Mode clock row")
            }
        }

        // Production uses a fixed native envelope and a card-driven visual
        // phase, rather than target flags plus a resizing native window.
        let motionView = MacBeatsLockControlsView { actions.append($0) }
        let motionEnvelope = LockControlsGeometry.frame(in:screen,safeAreaTop:37,collapsed:false,lyricMode:true)
        let motionHost = MacBeatsControlsHostingView(controls:motionView,frame:NSRect(origin:.zero,size:motionEnvelope.size))
        let motionPanel = MacBeatsControlsPanel(contentRect:motionEnvelope,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        motionPanel.contentView = motionHost
        let motionTitle = { descendants(motionView).compactMap { $0 as? NSTextField }.first { $0.stringValue == model.title }! }
        let expandedMotion = LockControlsGeometry.frame(in:screen,safeAreaTop:37,collapsed:false,lyricMode:true)
        let compactMotion = LockControlsGeometry.frame(in:screen,safeAreaTop:37,collapsed:true,lyricMode:true)
        motionView.update(.init(model:model,theme:amber,collapsed:true,lyricMode:true),animated:false,externallyAnimated:true)
        var initialTitleY: CGFloat?, initialProgressY: CGFloat?
        for step in 0...40 {
            let p = Double(step)/40
            let card = LockModeTransitionMath.frame(from:expandedMotion,to:compactMotion,progress:p)
            motionHost.present(cardFrame:card,modeProgress:1,collapsedProgress:p,hiddenProgress:0)
            let titleY = motionTitle().convert(motionTitle().bounds,to:motionHost).minY
            let progressY = motionView.progress.convert(motionView.progress.bounds,to:motionHost).minY
            if initialTitleY == nil { initialTitleY = titleY; initialProgressY = progressY }
            precondition(abs(titleY-initialTitleY!)<0.000001 && abs(progressY-initialProgressY!)<0.000001,
                "collapsing the card must not move its progress bar through title/artwork")
        }
        motionView.update(.init(model:model,theme:amber,collapsed:false,hidden:true,lyricMode:true),animated:false,externallyAnimated:true)
        let hiddenMotion = LockControlsGeometry.frame(in:screen,safeAreaTop:37,collapsed:false,hidden:true,lyricMode:true)
        for step in 0...40 {
            let p = Double(step)/40
            let card = LockModeTransitionMath.frame(from:expandedMotion,to:hiddenMotion,progress:p)
            motionHost.present(cardFrame:card,modeProgress:1,collapsedProgress:0,hiddenProgress:p)
            let returns = descendants(motionView).compactMap { $0 as? NSButton }.filter {
                !$0.isHiddenOrHasHiddenAncestor && $0.alphaValue>0.1 && ($0.accessibilityLabel()?.contains("Return to wallpaper") == true)
            }
            precondition(!returns.isEmpty,"Lyric Mode must retain a visible Return action throughout player hide")
            let directReturns = descendants(motionView).compactMap { $0 as? NSButton }.filter {
                $0.superview === motionView && !$0.isHidden && $0.accessibilityLabel()?.contains("Return to wallpaper") == true
            }
            precondition(directReturns.reduce(0) { $0+$1.alphaValue } <= 1.000001,
                "native enabled-state refresh must not override Return crossfade opacity and duplicate icons")
            let point = NSPoint(x:card.midX,y:card.midY)
            motionPanel.updatePointerDisposition(at:point); precondition(!motionPanel.ignoresMouseEvents)
        }
        motionPanel.updatePointerDisposition(at:NSPoint(x:motionEnvelope.minX+4,y:motionEnvelope.minY+4))
        precondition(motionPanel.ignoresMouseEvents && motionHost.hitTest(NSPoint(x:4,y:4)) == nil,
            "the stable native window cannot swallow input in empty envelope padding")
        precondition(!motionPanel.pointerMonitorsRunning,"nonpresenting fixtures cannot install a real global pointer monitor")
        // Real fixed-envelope composition must preserve both writing state
        // and its native hit target beyond the direct-view appearance preview.
        let productionWriting = descendants(motionView).compactMap { $0 as? LockWritingModeButton }.first!
        for mode in [false, true] {
            for (name, collapsed, hidden) in [("expanded",false,false),("compact",true,false),("restore",true,true)] {
                var state = LockControlsPresentation(model: model, theme: amber, collapsed: collapsed,
                    hidden: hidden, lyricMode: mode, textMode: .romanized,
                    readingOrigin: "local", readingStatus: "Locally converted")
                motionView.update(state, animated: false, externallyAnimated: true)
                let card = LockControlsGeometry.frame(in: screen, safeAreaTop: 37,
                    collapsed: collapsed, hidden: hidden, lyricMode: mode)
                motionHost.present(cardFrame: card, modeProgress: mode ? 1 : 0,
                    collapsedProgress: collapsed ? 1 : 0, hiddenProgress: hidden ? 1 : 0)
                let diagnostic = motionView.writingControlDiagnostics
                precondition(diagnostic["mode"] as? String == "romanized" && diagnostic["origin"] as? String == "local")
                precondition(diagnostic["availableInLayout"] as? Bool == true,
                    "Writing is reachable in actual hosting path: \(name), mode=\(mode)")
                let buttonFrame = productionWriting.convert(productionWriting.bounds, to: motionView)
                precondition(motionView.bounds.contains(buttonFrame), "Persistent writing toolbar cannot be clipped by the card")
                let p = productionWriting.convert(NSPoint(x: productionWriting.bounds.midX, y: productionWriting.bounds.midY), to: motionHost)
                precondition(motionHost.hitTest(p) === productionWriting, "The real card must deliver the writing hit target")
                let before = actions.count; productionWriting.performClick(nil)
                precondition(actions.count == before + 1 && actions.last == "toggleLyricTextMode")
                try save(motionHost, to: output.appendingPathComponent("hosted-\(mode ? "lyric" : "wallpaper")-\(name)-latin-2x.png"))
                try save(motionHost, to: output.appendingPathComponent("hosted-\(mode ? "lyric" : "wallpaper")-\(name)-latin-1x.png"), scale: 1)
                state.textMode = .original
                motionView.update(state, animated: false, externallyAnimated: true)
                motionHost.present(cardFrame: card, modeProgress: mode ? 1 : 0,
                    collapsedProgress: collapsed ? 1 : 0, hiddenProgress: hidden ? 1 : 0)
                precondition(productionWriting.title == "Original" && productionWriting.state == .off)
                try save(motionHost, to: output.appendingPathComponent("hosted-\(mode ? "lyric" : "wallpaper")-\(name)-2x.png"))
            }
        }
        for width in [200.0, 256.0, 288.0, 320.0] {
            let narrow = MacBeatsLockControlsView { _ in }
            for hidden in [false, true] {
                let size = NSSize(width: width, height: hidden ? 80 : 300)
                narrow.frame = NSRect(origin: .zero, size: size)
                narrow.update(.init(model: .init(title: "A long title that must stay on its own line without colliding with icons", artist: "An equally long performer credit with a readable tooltip", paused: false),
                    theme: .init(style: .alchemy, primary: .white, accent: .systemCyan, secondary: .systemBlue),
                    collapsed: false, hidden: hidden, lyricMode: true, textMode: .romanized), animated: false)
                narrow.layoutSubtreeIfNeeded()
                verifyLabeledActions(narrow)
                let writing = descendants(narrow).compactMap { $0 as? LockWritingModeButton }.first!
                precondition(narrow.bounds.contains(writing.frame))
                let targets = descendants(narrow).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor && $0.alphaValue > 0.01 }
                for button in targets {
                    let frame = button.convert(button.bounds, to: narrow)
                    precondition(narrow.bounds.contains(frame), "Narrow player controls cannot paint outside their card")
                    for other in targets where other !== button {
                        let otherFrame = other.convert(other.bounds, to: narrow)
                        precondition(!frame.intersects(otherFrame), "Each icon/action must own a non-overlapping hit region")
                    }
                }
                if width == 320 {
                    let raster = try save(narrow, to: output.appendingPathComponent("long-text-\(hidden ? "restore" : "expanded")-2x.png"))
                    if !hidden {
                        let artwork = descendants(narrow).first { String(describing: type(of: $0)) == "LockControlsArtwork" }!
                        let rect = artwork.convert(artwork.bounds, to: narrow)
                        var lightInk = 0
                        for y in Int((narrow.bounds.height-rect.maxY)*2)..<Int((narrow.bounds.height-rect.minY)*2) {
                            for x in Int(rect.minX*2)..<Int(rect.maxX*2) {
                                if let color = raster.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                                   color.redComponent > 0.65 && color.greenComponent > 0.65 && color.blueComponent > 0.65 { lightInk += 1 }
                            }
                        }
                        precondition(lightInk > 20, "Missing artwork must retain a visible light music symbol on dark glass")
                    }
                }
            }
        }
        for mode in [false, true] {
            let ordinary = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: false, lyricMode: mode)
            let compact = LockControlsGeometry.frame(in: screen, safeAreaTop: 37, collapsed: true, lyricMode: mode)
            motionView.update(.init(model: model, theme: amber, collapsed: true, lyricMode: mode,
                textMode: .romanized, readingOrigin: "source"), animated: false, externallyAnimated: true)
            var priorWritingY: CGFloat?
            for step in 0...40 {
                let phase = Double(step)/40
                let card = LockModeTransitionMath.frame(from: ordinary, to: compact, progress: phase)
                motionHost.present(cardFrame: card, modeProgress: mode ? 1 : 0, collapsedProgress: phase, hiddenProgress: 0)
                let y = productionWriting.convert(productionWriting.bounds, to: motionHost).minY
                if let priorWritingY { precondition(abs(y - priorWritingY) < 0.000001, "Toolbar anchor cannot sweep through retiring media") }
                priorWritingY = y
                precondition(motionView.writingControlDiagnostics["availableInLayout"] as? Bool == true)
            }
        }
        motionPanel.close()

        let darkInkTheme = LockControlsTheme(style: .simple, primary: .black,
            accent: NSColor(srgbRed: 0.43, green: 0.12, blue: 0.18, alpha: 1), secondary: .darkGray)
        view.frame.size = LockControlsGeometry.lyricModeExpandedSize
        view.update(.init(model: model, theme: darkInkTheme, collapsed: false, lyricMode: true,
            lyricModePresentation: .init(wallpaper: .whitePaint)), animated: false)
        view.layoutSubtreeIfNeeded()
        let whitePaintTitle = descendants(view).compactMap { $0 as? NSTextField }.first { $0.stringValue == model.title }!
        precondition(whitePaintTitle.textColor!.usingColorSpace(.deviceRGB)!.redComponent > 0.9,
            "dark lyric ink on white paint must not make text disappear inside dark glass controls")
        precondition(view.progress.accent.usingColorSpace(.deviceRGB)!.greenComponent > 0.75)
        try save(view, to: output.appendingPathComponent("white-paint-controls-2x.png"))
        view.update(.init(model: model, theme: darkInkTheme, collapsed: false, lyricMode: false,
            lyricModePresentation: .init(wallpaper: .whitePaint)), animated: false)
        precondition(whitePaintTitle.textColor!.usingColorSpace(.deviceRGB)!.redComponent < 0.9,
            "white-paint contrast override must leave with temporary lyric mode even when palette is unchanged")

        let full = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let region = LockLyricLayout.region(in: full, normalized: NSRect(x: 0.1, y: 0.3, width: 0.8, height: 0.15), lyricMode: false)
        let fitted = LockLyricLayout.fittedCanvas(in: NSRect(origin: .zero, size: region.size))
        precondition(abs(fitted.width / fitted.height - 1.6) < 0.00001 && NSRect(origin: .zero, size: region.size).contains(fitted))
        precondition(LockLyricLayout.region(in: full, normalized: nil, lyricMode: false) == full)
        let modeRegion = LockLyricLayout.region(in: full, normalized: nil, lyricMode: true)
        precondition(modeRegion == full, "temporary lyric mode must use the full-screen canvas")
        let fullModeCanvas = LockLyricLayout.fittedCanvas(in: modeRegion)
        precondition(fullModeCanvas.width == full.width && fullModeCanvas.height > full.height * 0.95,
            "full lyric mode must expand the renderer rather than retaining its normal custom region")
        for size in [NSSize(width: 1728, height: 1117), NSSize(width: 960, height: 620), NSSize(width: 1440, height: 900)] {
            for x in [0.0, 0.1, 0.5, 0.9, 1.0] { for y in [0.0, 0.1, 0.24, 0.5, 1.0] {
                precondition(LockLyricLayout.backgroundOpacity(x: x, y: y, size: size) == 1,
                    "immersive background must not reveal a login aperture or any screen edge")
            } }
        }
        let mode = MacBeatsLyricModeView(frame: NSRect(x: 0, y: 0, width: 960, height: 620))
        let modeFixture = LockControlsFixtureWindow(contentRect: NSRect(x: -5000, y: -5000, width: 960, height: 620), styleMask: [.borderless], backing: .buffered, defer: false)
        modeFixture.contentView = mode
        mode.update(active: true, theme: amber, artwork: artwork, displayScale: 2, animated: false)
        mode.layoutSubtreeIfNeeded(); mode.displayIfNeeded()
        precondition(mode.active && !mode.isHidden && mode.alphaValue == 1 && mode.hitTest(NSPoint(x: 100, y: 100)) == nil)
        let modePixels = try layerSnapshot(mode, to: output.appendingPathComponent("lyric-mode-2x.png"))
        precondition(modePixels.width == 1920 && modePixels.height == 1240)
        func alpha(_ x: Int, _ y: Int) -> UInt8 { modePixels.bytes[(y * modePixels.width + x) * 4 + 3] }
        precondition(alpha(960, modePixels.height - 60) == 255, "bottom-center background must be fully covered")
        for (x, y) in [(0, 0), (1919, 0), (0, 1239), (1919, 1239), (960, 1239), (960, 400)] {
            precondition(alpha(x, y) == 255, "all corners and bottom must render opaque")
        }
        let charcoalOffset = (400 * modePixels.width + 80) * 4
        precondition((0..<3).allSatisfy { modePixels.bytes[charcoalOffset + $0] < 64 },
            "dark composition must remain strongly charcoal")
        let nativeMode = try save(mode, to: output.appendingPathComponent("lyric-mode-appkit-2x.png"))
        var clockInk = 0
        for y in stride(from: 0, to: nativeMode.pixelsHigh, by: 4) { for x in stride(from: 0, to: nativeMode.pixelsWide, by: 4) {
            if let color = nativeMode.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.8,
               color.redComponent > 0.8, color.greenComponent > 0.8, color.blueComponent > 0.8 { clockInk += 1 }
        } }
        precondition(clockInk > 100, "actual native date/time must be visibly composited above artwork")
        let loadCount = mode.wallpaperLoadCount
        for _ in 0..<300 { mode.update(active: true, theme: amber, artwork: artwork, displayScale: 2, animated: false) }
        precondition(mode.wallpaperLoadCount == loadCount, "unchanged ticks must not reload or repaint wallpapers")
        for (name, expected): (String, LyricModeClockStyle) in [("Sunflower", .brush), ("Spider-Verse", .comic), ("Sharks", .editorial),
                ("After Hours", .brush), ("Fisheye Visual", .rounded), ("Constellation", .minimal),
                ("Punk Rocker", .stencil), ("Michael Jackson", .noir), ("Blue Lock", .condensed),
                ("Fullmetal Alchemist", .alchemy), ("Naruto", .shinobi), ("Haikyuu", .varsity), ("JJK", .manga)] {
            precondition(MacBeatsLyricModeView.clockStyle(.automatic, lyricStyle: name) == expected)
        }
        precondition(LyricModeClockStyle.allCases.count == 17 && LyricModeWallpaper.allCases.count == 35)
        let wallpaperScenes = LyricModeWallpaper.allCases.compactMap(\.sceneStyle)
        precondition(wallpaperScenes.count == 17 && Set(wallpaperScenes.map(\.rawValue)) == Set(LyricVisualStyle.allCases.map(\.rawValue)))
        var clockRasters = Set<Data>()
        for (index, mood) in LyricModeClockStyle.allCases.enumerated() {
            let requested = NSPoint(x: 0.96, y: 0.96)
            mode.update(active: true, theme: amber, artwork: artwork, displayScale: 2,
                presentation: .init(clockStyle: mood, clockPosition: requested), animated: false)
            mode.layoutSubtreeIfNeeded()
            precondition(mode.bounds.contains(mode.clockFrame), "whole clock blocks must remain onscreen")
            let auth = NSRect(x: mode.bounds.midX - min(180, mode.bounds.width * 0.175), y: 0,
                              width: min(360, mode.bounds.width * 0.35), height: mode.bounds.height * 0.24)
            let controlRegion = LockControlsGeometry.frame(in: mode.bounds, safeAreaTop: 0, collapsed: false)
            precondition(!mode.clockFrame.intersects(auth) && !mode.clockFrame.intersects(controlRegion), "clock positions must preserve auth and player readability")
            precondition(mode.resolvedClockStyle == (mood == .automatic ? .minimal : mood) && !mode.clockFontName.isEmpty)
            let image = try save(mode, to: output.appendingPathComponent("clock-mood-\(index)-2x.png"))
            if mood != .automatic { clockRasters.insert(image.representation(using: .png, properties: [:])!) }
        }
        precondition(clockRasters.count == 16, "every selectable manual clock must produce a distinct native composition")
        for localized in ["午前12:59", "오후 12:59", "23:59", "١٢:٥٩ مساءً"] {
            let base = NSFont.systemFont(ofSize: 82, weight: .bold)
            let fitted = MacBeatsLyricModeView.fittingFont(base, text: localized, width: 220, kern: 0)
            let width = (localized as NSString).size(withAttributes: [.font: fitted]).width
            precondition(width <= 220 && fitted.pointSize > 18, "localized clock strings must fit without truncation")
        }
        for style: LyricVisualStyle in [.afterHours, .sharks, .spiderVerse, .sunflower, .punkRocker, .moonwalk, .blueLock, .alchemy, .shinobi, .haikyuu, .jjk] {
            let styleName = style.rawValue
            let themed = LockControlsTheme(style: style, primary: .white, accent: amber.accent, secondary: amber.secondary)
            mode.update(active: true, theme: themed, artwork: artwork, displayScale: 2, presentation: .init(), animated: false)
            mode.layoutSubtreeIfNeeded()
            precondition(mode.resolvedClockStyle == MacBeatsLyricModeView.clockStyle(.automatic, lyricStyle: styleName))
            if style == .afterHours { precondition(mode.clockFontName.contains("Noteworthy")) }
            if style == .sharks { precondition(mode.clockFontName.contains("AvenirNextCondensed")) }
            try save(mode, to: output.appendingPathComponent("clock-auto-\(styleName.replacingOccurrences(of: " ", with: "-"))-2x.png"))
        }
        let customURL = output.appendingPathComponent("custom-wallpaper-fixture.png")
        let customBitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let customContext = NSGraphicsContext(bitmapImageRep: customBitmap)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = customContext
        NSColor.systemTeal.setFill(); NSRect(x: 0, y: 0, width: 64, height: 64).fill()
        NSGraphicsContext.restoreGraphicsState()
        try customBitmap.representation(using: .png, properties: [:])!.write(to: customURL)
        for wallpaper in LyricModeWallpaper.allCases {
            let bundled = wallpaper.resourceName.map { URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/\($0).png") }
            if let bundled { precondition(FileManager.default.fileExists(atPath: bundled.path), "every painted wallpaper must have a bundled original asset") }
            mode.update(active: true, theme: amber, artwork: artwork, displayScale: 2,
                presentation: .init(wallpaper: wallpaper, wallpaperURL: wallpaper == .custom ? customURL : bundled), animated: false)
            mode.layoutSubtreeIfNeeded()
            precondition(mode.active && !mode.isHidden)
            if wallpaper == .charcoal { precondition(!mode.animationRunning, "solid charcoal must not run an invisible wallpaper animation") }
            let image = try save(mode, to: output.appendingPathComponent("wallpaper-\(wallpaper.rawValue.replacingOccurrences(of: " ", with: "-"))-2x.png"))
            if wallpaper == .whitePaint {
                let background = image.colorAt(x: 20, y: 20)!.usingColorSpace(.deviceRGB)!
                precondition(background.redComponent > 0.75 && background.greenComponent > 0.75 && background.blueComponent > 0.70,
                    "white paint must stay ivory rather than receive the dark-wallpaper wash")
                var darkInk = 0
                let frame = mode.clockFrame
                for y in stride(from: Int((mode.bounds.height-frame.maxY)*2), to: Int((mode.bounds.height-frame.minY)*2), by: 2) {
                    for x in stride(from: Int(frame.minX*2), to: Int(frame.maxX*2), by: 2) {
                        if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.redComponent < 0.3 && color.greenComponent < 0.3 && color.blueComponent < 0.3 { darkInk += 1 }
                    }
                }
                precondition(darkInk > 100, "white paint must render dark, visible clock glyphs and motifs")
            }
        }
        mode.update(active: true, theme: amber, artwork: artwork, displayScale: 2,
            presentation: .init(clockPosition: NSPoint(x: CGFloat.nan, y: CGFloat.infinity), wallpaper: .custom,
                wallpaperURL: URL(string: "https://example.invalid/not-local.png")), animated: false)
        mode.layoutSubtreeIfNeeded(); precondition(mode.bounds.contains(mode.clockFrame))
        mode.update(active: false, theme: amber, artwork: artwork, displayScale: 2, animated: false)
        precondition(!mode.active && mode.isHidden && mode.alphaValue == 0 && !mode.animationRunning)
        mode.update(active: true, theme: amber, artwork: artwork, displayScale: 2, animated: true)
        mode.update(active: false, theme: amber, artwork: artwork, displayScale: 2, animated: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        precondition(!mode.active && mode.isHidden && !mode.isTransitioning, "rapid mode reversal must finish hidden")
        let wallpaper = WallpaperFixtureView(frame: mode.bounds)
        wallpaper.wantsLayer = true
        let wallpaperWindow = LockControlsFixtureWindow(contentRect: NSRect(x: -5000, y: -5000, width: 960, height: 620), styleMask: [.borderless], backing: .buffered, defer: false)
        wallpaperWindow.contentView = wallpaper
        mode.removeFromSuperview(); wallpaper.addSubview(mode)
        mode.frame = wallpaper.bounds
        mode.update(active: true, theme: amber, artwork: artwork, displayScale: 2, animated: false)
        wallpaper.layoutSubtreeIfNeeded(); wallpaper.displayIfNeeded()
        try save(wallpaper, to: output.appendingPathComponent("lyric-mode-wallpaper-2x.png"))
        try save(wallpaper, to: output.appendingPathComponent("lyric-mode-wallpaper-1x.png"), scale: 1)
        mode.update(active: false, theme: amber, artwork: artwork, displayScale: 2, animated: false)
        print("PASS lock controls: all17 clock-style cycle labels/actions/hit regions in expanded/compact/hidden Lyric Mode at1x/2x, normal-mode disabled, native seek/clock lifecycle, all clock moods + automatic matching, normalized clock safety, cached wallpaper modes + local custom image, actual2x clock/background pixels + opaque full display, mode off, aspect-fit placement, migration and update caching; PNGs at \(output.path)")
    }

    @MainActor static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    @discardableResult @MainActor static func save(_ view: NSView, to url: URL, scale: CGFloat = 2) throws -> NSBitmapImageRep {
        let size = view.bounds.size
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: url)
        return rep
    }
    @MainActor static func layerSnapshot(_ view: NSView, to url: URL) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        let width = Int(view.bounds.width * 2), height = Int(view.bounds.height * 2)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: 2, y: 2)
        view.layer!.render(in: context)
        let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        let bytes = Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
        return (width, height, bytes)
    }
}

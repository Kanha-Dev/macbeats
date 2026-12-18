import AppKit
import SwiftUI
import Combine

@main struct UIResponsivenessTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let baseline = CommandLine.arguments.contains("--baseline")
        let suite = "MacBeatsUIResponsiveness.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let controller = MacBeatsWindowController(settings: settings, livePresentation: LiveLyricsPresentation(), control: {_ in}, audioAccess: {}, setup: {}, connect: {}, retry: {}, importLyrics: {})
        let window = controller.window!
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000)); window.orderFront(nil); window.makeKey()
        defer { window.close() }
        settings.appTheme = .jjk
        if !baseline {
            guard settings.appTheme == .visual, MacBeatsAppTheme.allCases.count == 9,
                  !MacBeatsAppTheme.allCases.contains(.jjk), LyricVisualStyle.allCases.count == 17,
                  LyricVisualStyle.allCases.first == .simple else {
                throw failure("Retired JJK or Simple-first picker migration is inconsistent")
            }
        }
        controller.model.navigate(to: .settings, settings: .appAppearance)
        let host = window.contentView!
        settle(host)
        if CommandLine.arguments.contains("--style-input") {
            try verifyStyleInput(controller, host: host)
            return
        }
        if CommandLine.arguments.contains("--source-capabilities") {
            try verifyNavigationAndSourceOrder(controller.model)
            var report = try verifySourceInput(controller, host: host)
            controller.model.advancedSourcesExpanded = true; settle(host)
            for policy in LyricSourcePolicy.allCases {
                // Lower cards are lazy native representables: materialize and
                // scroll each one before checking its actual accessibility label.
                guard let button = locate(host, identifier: "lyric-source-choice-\(policy.rawValue)") as? NSButton,
                      button.accessibilityLabel() == policy.menuTitle else {
                    throw failure("Native source card omits timing capability: \(policy.title)")
                }
                guard button.accessibilityPerformPress() else { throw failure("Native source choice refused its accessible action: \(policy.title)") }
                settle(host)
                guard controller.model.settings.lyricSourcePolicy == policy else { throw failure("A saved source policy became unreachable: \(policy.rawValue)") }
            }
            try snapshot(host, name: "source-capabilities-expanded")
            controller.model.advancedSourcesExpanded = false
            controller.model.sourceChecksExpanded = false
            for scroll in scrollViews(host) { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }
            settle(host)
            try snapshot(host, name: "source-capabilities-ranked")
            let sourceWords = LyricsParser.yrc("[1000,3000](1000,1000,0)Morning (2000,1000,0)window (3000,1000,0)glow")!
                .withProvenance(.init(provider: .netEase, format: "YRC", recordID: "fixture", verification: .catalogMetadata))
            controller.model.settings.lyricSourcePolicy = .bestAutomatic
            let sourceRequest = LyricsTrackRequest(title: "Source report fixture", artist: "Mac Beats", duration: 100)
            let native = TimedLyrics(lines: [LyricLine(words: [], start: 0, end: 0, originalText: "A different native description")], source: "YouTube Music", isWordSynced: false, isUntimed: true)
            controller.model.sourceChecksExpanded = true
            var music = LumnDashboardModel(title: sourceRequest.title, artist: sourceRequest.artist, paused: false, sourceLabel: "Live timing fixture", trackIdentifier: "source-report-fixture",
                lyricSources: .make(for: sourceRequest, policy: .bestAutomatic, native: native, nativeObserved: true, candidates: [], checkedProviders: [], phase: .checking, selected: native))
            controller.update(music); settle(host)
            let publications = controller.model.musicPublications
            music.lyricSources = .make(for: sourceRequest, policy: .bestAutomatic, native: native, nativeObserved: true,
                candidates: [.init(lyrics: sourceWords, matchScore: 9, recordedDuration: 100, recordingArtist: sourceRequest.artist, recordingTitle: sourceRequest.title)],
                checkedProviders: [.netEase, .lrclib], phase: .complete, selected: sourceWords)
            controller.update(music); settle(host)
            guard controller.model.musicPublications == publications + 1,
                  controller.model.music.lyricSources.selectedTiming == .sourceWords,
                  controller.model.music.lyricSources.policy == controller.model.settings.lyricSourcePolicy else { throw failure("Source report-only promotion did not refresh the visible page") }
            controller.model.sourceChecksExpanded = true
            for scroll in scrollViews(host) { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }; settle(host)
            try snapshot(host, name: "source-current-song-results")
            // These rows are pure SwiftUI content, unlike the NSButton card
            // overlays. Offscreen hosting does not expose their AX identifiers
            // as NSView children; validate the bound row and retain the native
            // raster for visual review instead of claiming an AX lookup passed.
            guard controller.model.sourceChecksExpanded,
                  let actualRow = controller.model.music.lyricSources.rows.first(where: { $0.provider == .netEase }),
                  actualRow.selected, actualRow.check == .available,
                  actualRow.sourceWordCount == 3, actualRow.estimatedWordCount == 0 else {
                throw failure("Actual provider evidence is missing from the source page model")
            }
            report["reportOnlyPromotionPublished"] = true
            report["labeledNativeCards"] = LyricSourcePolicy.allCases.count
            report["actualProviderRowModelVerified"] = true
            report["actualProviderRowNativeRaster"] = "build/ui-responsiveness/source-current-song-results.png"
            report["providerRowAXLookupClaimed"] = false
            controller.model.sourceChecksExpanded = false
            controller.model.advancedSourcesExpanded = false
            window.setContentSize(NSSize(width: 1120, height: 790))
            for scroll in scrollViews(host) { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }; settle(host)
            try snapshot(host, name: "sources-clean-default")
            guard controller.model.music.lyricSources.selectedTiming?.label == "Exact word by word sync" else { throw failure("Current exact sync label is not the shared presentation label") }
            let mixedWords = sourceWords.lines.map { line in
                LyricLine(words: line.words.enumerated().map { index, word in
                    LyricWord(text: word.text, start: word.start, end: word.end, timing: index == 1 ? .estimated : .sourceWord)
                }, start: line.start, end: line.end, originalText: line.text)
            }
            let mixed = TimedLyrics(lines: mixedWords, source: "Imported TTML", isWordSynced: false,
                provenance: .init(provider: .imported, format: "TTML", verification: .importedRecording))
            music.hasImportedLyrics = true
            music.lyricSources = .make(for: sourceRequest, policy: .bestAutomatic, native: native, nativeObserved: true,
                candidates: [], checkedProviders: [], phase: .complete, selected: mixed)
            controller.update(music); settle(host)
            guard controller.model.music.lyricSources.selectedTiming?.label == "Estimated word by word sync",
                  controller.model.music.lyricSources.selectedTimingDetail?.contains("2 words use source timing; 1 is estimated") == true else { throw failure("Mixed current-song header incorrectly promises exact sync or hides counts") }
            try snapshot(host, name: "sources-clean-mixed")
            music.hasImportedLyrics = false
            music.lyricSources = .make(for: sourceRequest, policy: .bestAutomatic, native: native, nativeObserved: true,
                candidates: [.init(lyrics: sourceWords, matchScore: 9, recordedDuration: 100, recordingArtist: sourceRequest.artist, recordingTitle: sourceRequest.title)],
                checkedProviders: [.netEase, .lrclib], phase: .complete, selected: sourceWords)
            controller.update(music)
            window.setContentSize(NSSize(width: 1120, height: 1040)); controller.model.sourceChecksExpanded = true
            for scroll in scrollViews(host) { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }; settle(host)
            try snapshot(host, name: "sources-clean-checks")
            window.setContentSize(NSSize(width: 1120, height: 790)); controller.model.sourceChecksExpanded = false; controller.model.advancedSourcesExpanded = true; settle(host)
            guard let custom = locate(host, identifier: "lyric-source-choice-netEaseWords") as? NSButton, custom.accessibilityPerformPress() else { throw failure("Advanced exact-provider choice is not reachable") }; settle(host)
            music.lyricSources = .make(for: sourceRequest, policy: .netEaseWords, native: native, nativeObserved: true,
                candidates: [.init(lyrics: sourceWords, matchScore: 9, recordedDuration: 100, recordingArtist: sourceRequest.artist, recordingTitle: sourceRequest.title)],
                checkedProviders: [.netEase], phase: .complete, selected: sourceWords)
            controller.update(music); settle(host)
            try snapshot(host, name: "sources-clean-providers")
            controller.model.advancedSourcesExpanded = false; settle(host)
            for scroll in scrollViews(host) { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }; settle(host)
            try snapshot(host, name: "sources-clean-saved-provider")
            controller.model.navigate(to: .settings, settings: .automaticSources); settle(host)
            try snapshot(host, name: "sources-clean-explanation")
            controller.model.goBack(); settle(host)
            guard controller.model.settingsSection == .lyricSources && controller.model.settings.lyricSourcePolicy == .netEaseWords else { throw failure("Back loses the saved provider preference") }
            report["allSavedPoliciesAcceptNativePress"] = LyricSourcePolicy.allCases.count
            report["mixedUsesEstimatedMainLabel"] = true
            report["defaultPrimaryChoices"] = LyricSourcePolicy.preferenceGroups[0].policies.map(\.title)
            report["sourceCleanupCaptures"] = ["sources-clean-default", "sources-clean-mixed", "sources-clean-checks", "sources-clean-providers", "sources-clean-saved-provider", "sources-clean-explanation"]
            let directory = URL(fileURLWithPath: "build/source-capabilities")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("native-ui.json"))
            print("PASS focused timing-capability UI: all\(LyricSourcePolicy.allCases.count) native card labels; selection/accessibility/feedback and live report-only promotion")
            return
        }
        try snapshot(host, name: "theme-window")
        var notifications = 0
        let observer = controller.model.objectWillChange.sink { _ in notifications += 1 }
        defer { observer.cancel() }
        MacBeatsUIWork.enabled = true; MacBeatsUIWork.shellEvaluations = 0
        let start = ProcessInfo.processInfo.systemUptime
        var samples = 0, updateCosts: [Double] = []
        let timer = Timer(timeInterval: 1 / 15, repeats: true) { _ in MainActor.assumeIsolated {
            let now = ProcessInfo.processInfo.systemUptime
            let sample = LumnDashboardModel(title: "Static track", artist: "Static artist", position: 30 + now - start, duration: 240, paused: false,
                lyricLine: "The same complete lyric line", sourceLabel: "Exact word by word sync · Fixture", sampledUptime: now, trackIdentifier: "static-track")
            let began = ProcessInfo.processInfo.systemUptime; controller.update(sample)
            updateCosts.append((ProcessInfo.processInfo.systemUptime - began) * 1000); samples += 1
        } }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.run(until: Date().addingTimeInterval(2.1)); timer.invalidate(); settle(host)
        let playbackShells = MacBeatsUIWork.shellEvaluations, playbackNotifications = notifications
        print("Playback sample work: \(samples) samples / \(playbackNotifications) model notifications / \(playbackShells) shell evaluations"); fflush(stdout)
        // Cover repeated input in the actual full settings window's visible
        // first row. Installed CUA covers scrolling/lower rows; offscreen
        // SwiftUI lazy-scroll materialization is not reliable evidence.
        let inputHost = host
        var clicks: [[String: Any]] = []
        let themeInputCycles = CommandLine.arguments.contains("--theme-stress") ? 60 : 6
        for theme in (baseline ? [] : Array(repeating: [MacBeatsAppTheme.original, .constellation, .visual], count: themeInputCycles).flatMap { $0 }) {
            guard let marker = locate(inputHost, identifier: "app-theme-hit-\(theme.rawValue)") else {
                throw failure("Missing actual hosted theme card \(theme.rawValue)")
            }
            let point = clickPoint(marker, in: nil)
            let before = themeInputDiagnostic(window, host: inputHost, marker: marker, point: point, selected: settings.appTheme)
            let began = ProcessInfo.processInfo.systemUptime
            try click(window, at: point)
            let actionMs = (ProcessInfo.processInfo.systemUptime - began) * 1000
            settle(inputHost)
            let accepted = settings.appTheme == theme
            clicks.append(["theme": theme.rawValue, "accepted": accepted, "actionMs": actionMs, "settledMs": (ProcessInfo.processInfo.systemUptime - began) * 1000, "input": before])
            if !baseline && !accepted {
                let after = themeInputDiagnostic(window, host: inputHost, marker: marker, point: point, selected: settings.appTheme)
                let diagnostic: [String: Any] = ["theme": theme.rawValue, "clickIndex": clicks.count, "before": before, "after": after, "clicks": clicks]
                let directory = URL(fileURLWithPath: "build/ui-responsiveness")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try JSONSerialization.data(withJSONObject: diagnostic, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("theme-input-failure.json"))
                try snapshot(inputHost, name: "theme-input-failure")
                print("Theme input diagnostic: \(diagnostic)"); fflush(stdout)
                throw failure("Theme card padding missed native input: \(theme.rawValue)")
            }
        }
        var sourceInputReport: [String: Any] = [:]
        if !baseline {
            try verifyMeaningfulAdoption(settings)
            try verifyNavigationAndSourceOrder(controller.model)
            sourceInputReport = try verifySourceInput(controller, host: host)
            window.contentView = host; settle(host)
            for (rawSection, name) in [("Settings", "settings-overview"), ("Lyric sources", "lyric-sources"),
                                       ("How automatic selection works", "automatic-source-priority"), ("Displays", "display-routing")] {
                guard let section = BeatsSettingsSection(rawValue: rawSection) else { continue }
                controller.model.navigate(to: .settings, settings: section); settle(host)
                if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    let output = URL(fileURLWithPath: "build/ui-responsiveness")
                    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                    try bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent(name + ".png"))
                }
            }
        }
        let sorted = updateCosts.sorted()
        let report: [String: Any] = ["mode": baseline ? "baseline" : "optimized", "samples": samples,
            "modelNotifications": playbackNotifications, "shellEvaluations": playbackShells,
            "updateMedianMs": sorted[sorted.count / 2], "updateP95Ms": sorted[Int(Double(sorted.count - 1) * 0.95)],
            "actualWindowMouseClicks": clicks, "clicksAccepted": clicks.filter { $0["accepted"] as? Bool == true }.count,
            "sourceInput": sourceInputReport,
            "scope": baseline ? "Frozen prechange full-settings-window playback work only; no native input claim." : "Synthetic NSEvent mouse down/up through the real full window:\(clicks.count) repeated choices across3 visible theme cards. Isolated preferences. Lower-row scrolling needs installed live UI; CPU/model work is not WindowServer FPS or subjective latency."]
        let directory = URL(fileURLWithPath: "build/ui-responsiveness")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(baseline ? "baseline.json" : "optimized.json")
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: destination)
        if !baseline { precondition(playbackNotifications <= 3 && playbackShells <= 3, "Position-only samples still invalidate the entire settings UI") }
        print("\(baseline ? "BASELINE" : "PASS") \(samples) samples: \(playbackNotifications) notifications, \(playbackShells) shell evaluations; actual native input \(clicks.filter { $0["accepted"] as? Bool == true }.count)/\(clicks.count); \(destination.path)")
    }
    @MainActor static func click(_ window: NSWindow, at point: CGPoint) throws {
        let now = ProcessInfo.processInfo.systemUptime
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: now, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [], timestamp: now + 0.01, windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0)!
        NSApp.postEvent(up, atStart: false); window.sendEvent(down)
        while let event = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
    @MainActor static func themeInputDiagnostic(_ window: NSWindow, host: NSView, marker: NSView, point: CGPoint, selected: MacBeatsAppTheme) -> [String: Any] {
        let hostPoint = host.convert(point, from: nil)
        let hit = host.hitTest(host.convert(hostPoint, to: host.superview))
        return ["selected": selected.rawValue, "windowFrame": NSStringFromRect(window.frame), "windowNumber": window.windowNumber,
                "windowKey": window.isKeyWindow, "windowVisible": window.isVisible, "click": NSStringFromPoint(point),
                "markerIdentifier": marker.identifier?.rawValue ?? "nil", "markerFrame": NSStringFromRect(marker.convert(marker.bounds, to: nil)),
                "markerVisibleRect": NSStringFromRect(marker.convert(marker.visibleRect, to: nil)), "markerAttached": marker.window === window,
                "hitType": hit.map { String(describing: type(of: $0)) } ?? "nil", "hitIdentifier": hit?.identifier?.rawValue ?? "nil"]
    }
    @MainActor static func verifyStyleInput(_ controller: MacBeatsWindowController, host: NSView) throws {
        let model = controller.model, window = controller.window!
        model.navigate(to: .styles); model.previewContent = .demo; settle(host)
        var feedback = 0, samples: [[String: Any]] = []
        let timer = Timer(timeInterval: 0.04, repeats: true) { _ in MainActor.assumeIsolated {
            feedback += 1
            controller.update(LumnDashboardModel(title: "Style input fixture", artist: "Mac Beats", paused: false,
                sourceLabel: feedback.isMultiple(of: 2) ? "Exact word by word sync · Fixture" : "Live style preview", trackIdentifier: "style-input-fixture"))
        } }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        for locked in [false, true] {
            model.previewLocked = locked; settle(host)
            for style in LyricVisualStyle.allCases {
                guard let button = locate(host, identifier: "lyric-style-choice-\(style.rendererIndex)") as? NSButton else {
                    throw failure("Style card cannot receive native input: \(style.rawValue)")
                }
                guard button.acceptsFirstMouse(for: nil) else { throw failure("Inactive-window first click is rejected") }
                window.resignKey()
                let began = ProcessInfo.processInfo.systemUptime
                try click(window, at: clickPoint(button, in: nil))
                let elapsed = (ProcessInfo.processInfo.systemUptime - began) * 1000
                guard (locked ? model.settings.lockStyle : model.settings.style) == style else { throw failure("Style action lost during feedback") }
                let revision = model.revision
                guard button.accessibilityPerformPress(), model.revision == revision else { throw failure("Selecting current style repeats settings work") }
                samples.append(["style": style.rawValue, "locked": locked, "commitMs": elapsed, "firstMouse": true])
                settle(host)
            }
        }
        model.previewLocked = false; model.chooseStyle(.simple, locked: false)
        for scroll in scrollViews(host) { scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView) }; settle(host)
        try snapshot(host, name: "styles-native-input-1.11")
        let output = URL(fileURLWithPath: "build/style-switch-1.12")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let sorted = samples.compactMap { $0["commitMs"] as? Double }.sorted()
        let report: [String: Any] = ["passed": true, "accepted": samples.count, "feedbackUpdates": feedback, "samples": samples,
            "medianCommitMs": sorted[sorted.count/2], "p95CommitMs": sorted[Int(Double(sorted.count-1)*0.95)],
            "scope": "Actual NSWindow native full-card input while preview and feedback update; first mouse and same-choice no-op. Isolated preferences. Commit CPU latency is not visual FPS."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("native-input.json"))
        print("PASS \(samples.count) native style choices, first mouse and repeat no-op during\(feedback) updates")
    }
    @MainActor static func settle(_ view: NSView) {
        view.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.04)); view.layoutSubtreeIfNeeded()
    }
    @MainActor static func clickPoint(_ view: NSView, in target: NSView?) -> CGPoint {
        let rect = view.convert(view.bounds, to: target)
        var clipped = rect.intersection(view.convert(view.visibleRect, to: target))
        if let content = view.window?.contentView { clipped = clipped.intersection(content.convert(content.bounds, to: target)) }
        if let scroll = view.enclosingScrollView { clipped = clipped.intersection(scroll.contentView.convert(scroll.contentView.bounds, to: target)) }
        return CGPoint(x: rect.minX + 7, y: clipped.midY)
    }
    @MainActor static func locate(_ host: NSView, identifier: String) -> NSView? {
        func visibleMatch() -> NSView? {
            guard let view = find(host, identifier: identifier) else { return nil }
            let rect = view.convert(view.bounds, to: host)
            // A sliver of a SwiftUI representable can still answer AppKit's
            // hitTest outside the SwiftUI clip. Materialize the entire card.
            guard host.bounds.insetBy(dx: 0, dy: 8).contains(rect) else { return nil }
            let padding = clickPoint(view, in: host)
            // NSView.hitTest receives a point in its superview's coordinates.
            // The hosting view is flipped, while the titlebar container is not.
            return host.hitTest(host.convert(padding, to: host.superview))?.identifier?.rawValue == identifier ? view : nil
        }
        if let view = visibleMatch() { return view }
        // SwiftUI owns its scroll offset; scrollToVisible on the representable
        // notifies that owner, whereas changing NSClipView alone may not.
        for _ in 0..<5 {
            guard let candidate = find(host, identifier: identifier) else { break }
            candidate.scrollToVisible(candidate.bounds); settle(host)
            if let view = visibleMatch() { return view }
        }
        for scroll in scrollViews(host) {
            let maximum = max(0, (scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height)
            for step in 0...20 {
                scroll.contentView.scroll(to: CGPoint(x: 0, y: maximum * Double(step) / 20)); scroll.reflectScrolledClipView(scroll.contentView)
                settle(host)
                if let view = visibleMatch() { return view }
            }
        }
        return nil
    }
    @MainActor static func scrollViews(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews) }
    @MainActor static func snapshot(_ host: NSView, name: String) throws {
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let output = URL(fileURLWithPath: "build/ui-responsiveness")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent(name + ".png"))
    }
    @MainActor static func find(_ view: NSView, identifier: String) -> NSView? {
        if view.identifier?.rawValue == identifier { return view }
        return view.subviews.lazy.compactMap { find($0, identifier: identifier) }.first
    }
    @MainActor static func verifySourceInput(_ controller: MacBeatsWindowController, host: NSView) throws -> [String: Any] {
        let model = controller.model, window = controller.window!
        model.navigate(to: .settings, settings: .lyricSources)
        model.advancedSourcesExpanded = true; model.sourceChecksExpanded = false; settle(host)
        var feedback = 0
        let timer = Timer(timeInterval: 0.015, repeats: true) { _ in MainActor.assumeIsolated {
            feedback += 1
            model.music = LumnDashboardModel(title: "Source input fixture", artist: "Fixture", paused: false,
                sourceLabel: feedback.isMultiple(of: 2) ? "Checking word timing…" : "Comparing recording evidence…", trackIdentifier: "source-input-fixture")
        } }
        RunLoop.main.add(timer, forMode: .common)
        defer { timer.invalidate() }
        var accepted = 0
        for policy in Array(repeating: [LyricSourcePolicy.trueWordOnly, .nativeYouTube, .bestAutomatic], count: 4).flatMap({ $0 }) {
            let identifier = "lyric-source-choice-\(policy.rawValue)"
            guard let button = locate(host, identifier: identifier) as? NSButton else {
                try snapshot(host, name: "source-input-missing")
                throw failure("Missing native source card \(policy.title)")
            }
            let frame = button.convert(button.bounds, to: nil)
            guard frame.width > 40, frame.height > 20 else { throw failure("Source card has no native geometry: \(policy.title)") }
            // locate() may correctly expose only part of a lazy scroll card.
            // Use its clipped visible geometry rather than the full card's
            // offscreen midpoint when sending the actual mouse event.
            let point = clickPoint(button, in: nil)
            try click(window, at: point); settle(host)
            guard model.settings.lyricSourcePolicy == policy else {
                try snapshot(host, name: "source-input-rejected")
                throw failure("Source card lost input during live feedback: \(policy.title)")
            }
            accepted += 1
        }
        guard let accessibleButton = locate(host, identifier: "lyric-source-choice-trueWordOnly") as? NSButton else { throw failure("Missing visible source accessibility button") }
        guard accessibleButton.accessibilityLabel() == LyricSourcePolicy.trueWordOnly.menuTitle else { throw failure("Source native accessibility label is missing") }
        let pressed = accessibleButton.accessibilityPerformPress(); settle(host)
        guard pressed, model.settings.lyricSourcePolicy == .trueWordOnly else { throw failure("Source native accessibility press did not select (handled:\(pressed))") }
        guard let automaticButton = locate(host, identifier: "lyric-source-choice-bestAutomatic") as? NSButton,
              automaticButton.accessibilityPerformPress(), accessibleButton.accessibilityPerformPress(),
              model.settings.lyricSourcePolicy == .trueWordOnly else { throw failure("Rapid source selections used a stale captured selection before the next redraw") }
        try snapshot(host, name: "ranked-source-window")
        print("PASS ranked source input: \(accepted)/12 native mouse choices during \(feedback) live source-feedback updates; no transient picker")
        return ["nativeMouseChoices": accepted, "attempts": 12, "feedbackUpdates": feedback, "nativeAccessibilityPress": true, "rapidSelectionBeforeRedraw": true,
                "scope": "Isolated full native window, source-feedback churn during NSEvent input, accessible NSButton action. No installed app or user preference mutation."]
    }
    @MainActor static func verifyNavigationAndSourceOrder(_ model: MacBeatsViewModel) throws {
        let grouped = LyricSourcePolicy.preferenceGroups.flatMap(\.policies)
        guard grouped.count == LyricSourcePolicy.allCases.count, Set(grouped) == Set(LyricSourcePolicy.allCases),
              Set(grouped).count == grouped.count else { throw failure("Source grouping loses or duplicates a policy") }
        guard LyricSourcePolicy.preferenceGroups[0].policies.compactMap(\.recommendationRank) == [1, 2],
              LyricSourcePolicy.bestAutomatic.menuTitle.contains("Recommended"),
              LyricSourcePolicy.preferenceGroups.dropFirst().flatMap(\.policies).allSatisfy({ $0.recommendationRank == nil }) else { throw failure("Source recommendations imply a universal provider rank") }
        model.navigate(to: .settings)
        model.navigate(to: .settings, settings: .lyricSources)
        model.navigate(to: .settings, settings: .automaticSources)
        guard model.route.title == BeatsSettingsSection.automaticSources.rawValue, model.route.ancestors.map(\.title) == [BeatsSettingsSection.overview.rawValue, BeatsSettingsSection.lyricSources.rawValue] else { throw failure("Source detail has no hierarchical path") }
        model.goBack()
        guard model.settingsSection == .lyricSources else { throw failure("Back skipped the source preference layer") }
        model.navigate(to: .settings, settings: .automaticSources)
        model.goToAncestor(.init(page: .settings, appearance: .overview, settings: .overview))
        guard model.settingsSection == .overview, !model.history.suffix(2).contains(where: { $0.settings == .automaticSources }) else { throw failure("Breadcrumb added a navigation loop") }
        model.navigate(to: .lock); model.navigate(to: .lock, appearance: .typography)
        guard model.route.title == BeatsAppearanceSection.typography.rawValue, model.route.ancestors.map(\.title) == [BeatsPage.lock.rawValue] else { throw failure("Appearance leaf lost its parent") }
        model.goToAncestor(.init(page: .lock, appearance: .overview, settings: .overview))
        guard model.appearanceSection == .overview else { throw failure("Appearance breadcrumb did not return to overview") }
        for _ in 0..<80 { model.navigate(to: .listen); model.navigate(to: .styles) }
        guard model.history.count == 64 else { throw failure("Navigation history grows without a bound") }
        print("PASS source order and navigation: all\(grouped.count) choices unique; ranked2 recommendations; nested Back/ancestors;64-route bound")
    }
    @MainActor static func verifyMeaningfulAdoption(_ settings: AppSettings) throws {
        let model = MacBeatsViewModel(settings: settings, livePresentation: LiveLyricsPresentation(), control: {_ in}, audioAccess: {}, setup: {}, connect: {}, retry: {}, importLyrics: {})
        var sample = LumnDashboardModel(title: "Adoption", artist: "Fixture", position: 30, duration: 200, paused: false, sampledUptime: 100, trackIdentifier: "one")
        model.music = sample
        var events = 0
        let observer = model.objectWillChange.sink { events += 1 }; defer { observer.cancel() }
        sample.position = 31; sample.sampledUptime = 101; model.music = sample
        guard events == 0, model.music.position == 31 else { throw failure("A smooth clock sample rebuilt the UI or was not retained") }
        sample.paused = true; model.music = sample
        guard events == 1 else { throw failure("Pause did not update promptly") }
        sample.position = 95; model.music = sample
        guard events == 2 else { throw failure("Seek did not update promptly") }
        sample.paused = false; sample.playbackRate = 1.5; model.music = sample
        guard events == 3 else { throw failure("Resume/rate did not update promptly") }
        sample.position = 96.5; sample.sampledUptime = 102; model.music = sample
        guard events == 3 else { throw failure("Rate-adjusted clock heartbeat rebuilt UI") }
        guard let sources = BeatsSettingsSection(rawValue: BeatsSettingsSection.lyricSources.rawValue) else { throw failure("Missing source settings destination") }
        model.navigate(to: .settings, settings: sources); events = 0
        sample.sourceLabel = "True word timing · Fixture"; model.music = sample
        guard events == 1 else { throw failure("Source upgrade is hidden on the source page") }
        sample.position += 1.5; sample.sampledUptime += 1; model.music = sample
        guard events == 1 else { throw failure("Source settings still rebuild for clock-only samples") }
        sample.hasImportedLyrics = true; model.music = sample
        guard events == 2 else { throw failure("Import removal action stayed hidden when its explicit state changed") }
        print("PASS meaningful adoption: latest clock retained; pause/seek/rate/source changes publish; smooth clock samples stay quiet")
    }
    static func failure(_ text: String) -> NSError { NSError(domain: "UIResponsiveness", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
}

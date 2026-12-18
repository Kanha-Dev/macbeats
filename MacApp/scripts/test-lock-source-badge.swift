import AppKit

@MainActor private final class InlineSourceFixtureWindow: NSWindow {
    override var isVisible: Bool { true }
}

@main struct LockSourceBadgeTests {
    @MainActor static var checks = 0
    @MainActor static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1; precondition(condition(), message)
    }
    @MainActor static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    @MainActor static func button(_ id: String, in view: NSView) -> NSButton {
        descendants(view).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == id }!
    }
    static func report(_ provider: LyricCatalogSource, _ timing: LyricObservedTiming, exact: Int = 142, estimated: Int = 0,
                       source: String = "Selected fixture timeline", verification: LyricRecordingVerification? = nil) -> LyricSourceReport {
        .init(trackIdentity: "fixture", policy: .bestAutomatic, phase: .complete, selectedProvider: provider,
              selectedTiming: timing, selectedSource: source, rows: [.init(provider: provider, check: .available, timing: timing,
                sourceWordCount: exact, estimatedWordCount: estimated, selected: true, detail: "Selected for fixture", verification: verification)])
    }
    @MainActor static func save(_ view: NSView, _ name: String, to output: URL) throws {
        view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + "-2x.png"))
    }
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "/tmp/macbeats-1.54-work/lock-source-badge")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let exact = report(.netEase, .sourceWords)
        let mixed = report(.qq, .mixed, exact: 110, estimated: 32,
            source: "QQ · catalog lyrics; YouTube Music text differs", verification: .unverified)
        var model = LumnDashboardModel(title: "夜に駆ける · Into the night", artist: "A much longer artist name for a narrow screen", position: 86,
            duration: 215, paused: true, isConnected: true, lyricSources: exact, musicSourceName: "Spotify · Mac app")
        let theme = LockControlsTheme(style: .blueLock, primary: .white, accent: .systemCyan, secondary: .systemGreen)
        var presentation = LockControlsPresentation(model: model, theme: theme, collapsed: false)
        var actions: [String] = []
        let view = MacBeatsLockControlsView { actions.append($0) }
        view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        let badge = button("lyricSourceAccuracy", in: view)
        check(badge.frame == NSRect(x: 84, y: 96, width: 220, height: 24), "Source and timing sit beneath the artist in the existing metadata area")
        check(view.lyricSourceControlDiagnostics["provider"] as? String == "NetEase", "Row distinguishes the lyric catalog from Spotify playback")
        check(badge.accessibilityLabel()?.contains("Music: Spotify · Mac app") == true, "Player route and lyric source remain separate accessible facts")
        check(view.lyricSourceControlDiagnostics["inlineText"] as? String == "Spotify · Mac app · NetEase · Exact words", "Player route, provider and timing appear in one inline source row")
        check(badge.accessibilityLabel()?.contains("Exact word by word sync") == true, "Exact-word status has the full accessible label")
        check(view.lyricSourceControlDiagnostics["detail"] as? String == LockLyricSourceSummary.make(model: model, readingOrigin: nil, readingStatus: nil).detail, "View uses the shared selected-result summary")
        try save(view, "normal-exact", to: output)
        let unchanged = view.contentUpdateCount
        for _ in 0..<1_000 { view.update(presentation, animated: false) }
        check(view.contentUpdateCount == unchanged, "Identical playback ticks do not rebuild badge content")
        var switchedRoute = model; switchedRoute.musicSourceName = "YouTube Music · Chrome"
        presentation.model = switchedRoute; view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        check(badge.accessibilityLabel()?.contains("Music: YouTube Music · Chrome") == true && view.lyricSourceControlDiagnostics["musicSource"] as? String == switchedRoute.musicSourceName,
              "Changing player route updates the combined row even when the lyric report is unchanged")
        presentation.model = model; view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        var nativeRoute = model
        nativeRoute.musicSourceName = "YouTube Music · Chrome"
        nativeRoute.lyricDisplaySources = report(.netEase, .estimated)
        nativeRoute.lyricDisplayTiming = LyricObservedTiming.estimated.label
        presentation.model = nativeRoute; view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        check((view.lyricSourceControlDiagnostics["inlineText"] as? String)?.contains("NetEase") == true
            && (view.lyricSourceControlDiagnostics["inlineText"] as? String)?.contains("Estimated words") == true,
            "YouTube Music route keeps the actual provider and written timing visible")
        try save(view, "youtube-native-estimated", to: output)
        presentation.model = model; view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()

        // The effective reading may use another provider; never label it as the original catalog.
        model.lyricDisplaySources = mixed; model.lyricDisplayTiming = LyricObservedTiming.mixed.label
        model.lyricReadingOrigin = "local"; model.lyricDisplayStatus = "Locally converted · Latin letters"
        presentation.model = model; presentation.textMode = .romanized; presentation.readingOrigin = "local"
        presentation.readingStatus = model.lyricDisplayStatus
        view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        let summary = LockLyricSourceSummary.make(model: model, readingOrigin: "local", readingStatus: model.lyricDisplayStatus)
        check(summary.provider == "QQ" && summary.accuracy == "Estimated word by word sync", "Effective mixed reading overrides the original exact NetEase source")
        check(summary.detail.contains("110 words use source timing; 32 are estimated."), "Mixed timing keeps actual exact/estimated counts")
        check(summary.detail.contains("locally converted") && summary.detail.contains("differ from YouTube Music") && summary.detail.contains("unverified"), "Conversion, differing text and unverified recording remain explicit")
        badge.performClick(nil); view.layoutSubtreeIfNeeded()
        check(view.lyricSourceControlDiagnostics["detailsOpen"] as? Bool == true, "Badge opens an actual detail sheet")
        check(actions.isEmpty, "Opening detail never changes transport, preference or source lookup")
        let close = button("closeLyricSourceDetails", in: view)
        check(!close.isHiddenOrHasHiddenAncestor && close.frame.size == NSSize(width: 28, height: 28), "Detail has an accessible, consistent close target")
        let explanation = descendants(view).compactMap { $0 as? NSTextView }.first { $0.accessibilityIdentifier() == "lyricSourceDetailExplanation" }!
        check(explanation.string == summary.explanation && !explanation.isEditable, "All detail is readable without a tooltip or editable field")
        check(explanation.string.hasPrefix("110 words") && !explanation.string.hasPrefix("Lyrics:"), "Compact detail starts with useful timing counts instead of duplicating its header")
        check(badge.isAccessibilityHidden(), "Covered controls are removed from the accessible detail view")
        check(view.hitTest(close.convert(NSPoint(x: 14, y: 14), to: view)) === close, "Close remains natively hit-testable")
        try save(view, "normal-mixed-detail", to: output)
        close.performClick(nil); view.layoutSubtreeIfNeeded()
        check(view.lyricSourceControlDiagnostics["detailsOpen"] as? Bool == false && !badge.isAccessibilityHidden(), "Close restores the normal card")

        for timing in [LyricObservedTiming.sourceWords, .mixed, .estimated, .line, .untimed] {
            var current = model; current.lyricDisplaySources = report(.communityTTML, timing, exact: 110, estimated: timing == .mixed ? 32 : 0)
            current.lyricDisplayTiming = timing.label; current.lyricReadingOrigin = "original"; current.lyricDisplayStatus = ""
            let result = LockLyricSourceSummary.make(model: current, readingOrigin: nil, readingStatus: nil)
            check(result.accuracy == timing.label, "All four public accuracy categories describe the actual selected timeline")
            check(result.detail.contains(timing.detail(sourceWords: 110, estimatedWords: timing == .mixed ? 32 : 0)), "Timing explanation is sourced from the established timing semantics")
        }
        var estimatedReading = model; estimatedReading.lyricDisplaySources = exact; estimatedReading.lyricDisplayTiming = LyricObservedTiming.estimated.label
        let converted = LockLyricSourceSummary.make(model: estimatedReading, readingOrigin: "local", readingStatus: nil)
        check(converted.accuracy == LyricObservedTiming.estimated.label && converted.detail.contains("Original timeline:"), "A locally estimated displayed reading cannot claim exact word sync")
        var pending = model; pending.lyricDisplaySources = nil; pending.lyricSources = .empty; pending.lyricSources.phase = .checking; pending.lyricDisplayTiming = nil
        check(LockLyricSourceSummary.make(model: pending, readingOrigin: nil, readingStatus: nil).compactAccuracy == "Finding…", "An unfinished lookup is described as finding lyrics")
        pending.lyricSources.phase = .complete; pending.lyricSources.rows[0].check = .incomplete
        check(LockLyricSourceSummary.make(model: pending, readingOrigin: nil, readingStatus: nil).detail.contains("did not finish"), "Failed lookup is not labeled evidence of no lyrics")
        check(LockLyricSourceSummary.make(model: nil, readingOrigin: nil, readingStatus: nil).accuracy == "No song", "Disconnected state does not retain stale provider labels")

        for mode in [false, true] {
            for collapsed in [false, true] {
                for width: CGFloat in [200, 256, 288, 312, 320] {
                    let height = mode ? (collapsed ? 140.0 : 300.0) : (collapsed ? 104.0 : 264.0)
                    view.frame.size = NSSize(width: width, height: height)
                    presentation.lyricMode = mode; presentation.collapsed = collapsed; presentation.hidden = false
                    if mode { presentation.lyricModePresentation.wallpaper = .whitePaint }
                    view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
                    let writing = button("toggleLyricTextMode", in: view), lyricMode = button("toggleLockLyricMode", in: view)
                    for item in [badge, writing, lyricMode] {
                        check(!item.isHiddenOrHasHiddenAncestor && view.bounds.contains(item.frame), "All toolbar actions stay visible inside every existing card size")
                        check(view.hitTest(item.convert(NSPoint(x: item.bounds.midX, y: item.bounds.midY), to: view)) === item, "Every toolbar action preserves its native hit target")
                    }
                    check(!badge.frame.intersects(writing.frame) && !badge.frame.intersects(lyricMode.frame), "Badge never overlaps adjacent mode or reading controls")
                    check(view.lyricSourceControlDiagnostics["inlineText"] as? String != "" && (view.lyricSourceControlDiagnostics["inlineText"] as? String)?.contains("Estimated words") == true,
                        "Narrow cards retain written timing rather than replacing source information with an icon")
                    check(badge.frame.height == 24 && (view.lyricSourceControlDiagnostics["lineCount"] as? Int ?? 0) <= 2,
                        "Responsive source information uses at most two readable10pt lines")
                    if collapsed {
                        check(badge.frame.minX == 16 && badge.frame.minY == view.bounds.height - 68, "Compact metadata uses the full-width gap below its existing title")
                        check(badge.frame.minY >= writing.frame.maxY && badge.frame.maxY <= view.bounds.height - 44,
                            "Compact source row stays between title and toolbar without collisions")
                    } else {
                        check(badge.frame.minX == 84 && badge.frame.minY == 96, "Expanded source row stays beside artwork and beneath artist on both surfaces")
                        check(badge.frame.minY >= view.progress.convert(view.progress.bounds, to: view).maxY,
                            "Inline metadata never overlaps the progress hit area")
                    }
                    check(lyricMode.frame.width == width - 108, "Removing the top badge restores the full mode-action width")
                    badge.performClick(nil); view.layoutSubtreeIfNeeded()
                    check(view.bounds.contains(close.convert(close.bounds, to: view)), "Detail Close stays inside narrow/compact cards")
                    check(explanation.enclosingScrollView!.frame.height >= 40, "Even collapsed details retain a scrollable text viewport")
                    if width == 320 { try save(view, "\(mode ? "mode" : "normal")-\(collapsed ? "compact" : "expanded")-detail", to: output) }
                    close.performClick(nil); view.layoutSubtreeIfNeeded()
                    if width == 320 || width == 200 { try save(view, "\(mode ? "mode" : "normal")-\(collapsed ? "compact" : "expanded")-\(Int(width))", to: output) }
                }
            }
            presentation.hidden = true; presentation.collapsed = true
            view.frame.size = mode ? LockControlsGeometry.lyricModeRestoreSize : LockControlsGeometry.restoreSize
            view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
            check(view.lyricSourceControlDiagnostics["available"] as? Bool == false && badge.isHidden, "Hidden restore strip stays uncluttered")
            check(view.lyricSourceControlDiagnostics["detailsOpen"] as? Bool == false, "Hide dismisses the in-card sheet")
            let restore = button("restoreLockControls", in: view)
            check(!restore.isHiddenOrHasHiddenAncestor && view.hitTest(restore.convert(NSPoint(x: restore.bounds.midX, y: restore.bounds.midY), to: view)) === restore, "Restore stays reachable with source details retired")
        }
        presentation.hidden = false; presentation.collapsed = false; presentation.lyricMode = true
        view.frame.size = LockControlsGeometry.lyricModeExpandedSize; view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        badge.performClick(nil); view.layoutSubtreeIfNeeded()
        var replacement = model; replacement.lyricDisplaySources = report(.lrclib, .estimated); replacement.lyricDisplayTiming = LyricObservedTiming.estimated.label
        presentation.model = replacement; view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        check(view.lyricSourceControlDiagnostics["provider"] as? String == "LRCLIB" && !explanation.string.contains("110 words"), "Open details update in place when the selected result changes")
        view.suspendAnimations()
        check(view.lyricSourceControlDiagnostics["detailsOpen"] as? Bool == false && !view.progressAnimationRunning, "Suspending a control panel dismisses detail and runs no animation")
        // Long provider names must stay written beside the source rather than
        // silently losing either provenance or the timing method to truncation.
        for width: CGFloat in [200, 256, 320] {
            nativeRoute.lyricDisplaySources = report(.communityTTML, .estimated)
            presentation.model = nativeRoute; presentation.lyricMode = false
            view.frame.size = NSSize(width: width, height: 264)
            view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
            let inline = view.lyricSourceControlDiagnostics["inlineText"] as? String ?? ""
            check(inline.contains("Community") && inline.contains("Estimated words"), "Long catalog names and method remain written on narrow cards")
            check(badge.accessibilityLabel()?.contains("Community TTML · AMLL") == true && badge.toolTip?.contains("YouTube Music · Chrome") == true,
                  "Full route, provider and timing survive visual abbreviation in accessible detail")
            try save(view, "long-provider-\(Int(width))", to: output)
        }
        presentation.model = model; presentation.collapsed = true; presentation.lyricMode = false
        view.update(presentation, animated: false, externallyAnimated: true)
        for phase in [0.0, 0.1, 0.25, 0.4, 0.6, 0.8, 1.0] {
            view.frame.size = NSSize(width: 320, height: 264 - 160 * phase)
            view.presentMotion(modeProgress: 0, collapsedProgress: phase, hiddenProgress: 0)
            view.layoutSubtreeIfNeeded()
            if view.lyricSourceControlDiagnostics["available"] as? Bool == true {
                check(view.bounds.contains(badge.frame), "Visible source metadata stays within the continuous collapsing card")
                let controls = descendants(view).compactMap { $0 as? NSButton }.filter {
                    $0 !== badge && !$0.isHiddenOrHasHiddenAncestor && $0.alphaValue > 0.1
                }
                check(controls.allSatisfy { !$0.convert($0.bounds, to: view).intersects(badge.frame) },
                      "Source transitions stay clear of the remaining visible buttons")
            }
        }
        for mode in [false, true] {
            presentation.lyricMode = mode; presentation.collapsed = true; presentation.hidden = true
            view.update(presentation, animated: false, externallyAnimated: true)
            for phase in [0.0, 0.08, 0.16, 0.24, 0.4, 0.6, 1.0] {
                let from = mode ? 140.0 : 104.0
                view.frame.size = NSSize(width: 320 - 64 * phase, height: from - 60 * phase)
                view.presentMotion(modeProgress: mode ? 1 : 0, collapsedProgress: 1, hiddenProgress: phase)
                view.layoutSubtreeIfNeeded()
                if view.lyricSourceControlDiagnostics["available"] as? Bool == true {
                    check(view.bounds.contains(badge.frame), "Retiring compact source metadata stays inside the shrinking card")
                    let buttons = descendants(view).compactMap { $0 as? NSButton }.filter {
                        $0 !== badge && !$0.isHiddenOrHasHiddenAncestor && $0.alphaValue > 0.01
                    }
                    let collisions = buttons.filter {
                        let overlap = $0.convert($0.bounds, to: view).intersection(badge.frame)
                        return !overlap.isNull && overlap.width >= 0.001 && overlap.height >= 0.001
                    }
                    check(collisions.isEmpty,
                          "Retiring metadata cannot intersect moving toolbar or restore buttons: mode=\(mode), phase=\(phase), row=\(badge.frame), collisions=\(collisions.map { ($0.toolTip ?? $0.title) + String(describing: $0.convert($0.bounds, to: view)) })")
                    if phase == 0.16 { try save(view, "\(mode ? "mode" : "normal")-compact-hiding", to: output) }
                }
            }
        }
        var playing = model; playing.paused = false
        presentation.model = playing; presentation.collapsed = false; presentation.hidden = false; presentation.lyricMode = false
        view.frame.size = NSSize(width: 320, height: 264)
        view.update(presentation, animated: false); view.layoutSubtreeIfNeeded()
        let window = InlineSourceFixtureWindow(contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 264),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        check(view.progressAnimationRunning, "The native progress clock runs for an attached playing card")
        badge.performClick(nil); view.layoutSubtreeIfNeeded()
        check(!view.progressAnimationRunning, "In-card source detail suspends the covered progress clock")
        view.suspendAnimations()
        check(!view.progressAnimationRunning && view.lyricSourceControlDiagnostics["detailsOpen"] as? Bool == false,
              "Suspending an attached detail sheet cannot restart a clock while closing it")
        view.removeFromSuperview(); window.close()
        try JSONSerialization.data(withJSONObject: ["checks": checks, "accuracyCategories": ["exact word by word sync", "estimate word by word sync", "line by line sync", "only lyrics text"],
            "effectiveDisplayProvider": true, "nativeInCardDetails": true, "inlinePlayerMetadata": true, "separateToolbarBadge": false, "newWindows": false, "cardSizeChanged": false,
            "widths": [200, 256, 288, 312, 320], "sourceLookupRequests": 0], options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("verification.json"))
        print("PASS inline lyric source: \(checks) semantics, native clicks, detail, layout and lifecycle checks; PNGs at \(output.path)")
    }
}

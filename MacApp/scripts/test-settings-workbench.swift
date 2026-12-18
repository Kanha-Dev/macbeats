import AppKit
import SwiftUI
import Combine
import CryptoKit

private final class WorkbenchWindow: NSWindow {
    var available = true
    override var isVisible: Bool { available }
    override var occlusionState: NSWindow.OcclusionState { [] }
}

@main @MainActor enum WorkbenchTests {
    static var horizontalChoiceButtons = 0
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/settings-workbench-1.12")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let name = "MacBeats.Workbench.\(UUID())", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        settings.style = .simple; settings.lockStyle = .shinobi; settings.appTheme = .spiderman
        settings.alwaysVisible = true; settings.lockLyricsEnabled = true
        let source = LiveLyricsPresentation()
        let words = "original words in a live settings preview".split(separator: " ").enumerated().map { RenderedWord(text: String($0.element), lineID: $0.offset / 4) }
        func refresh() {
            source.update(.init(trackID: "workbench", words: words,
                timing: words.enumerated().map { LyricWord(text: $0.element.text, start: Double($0.offset)*100, end: Double($0.offset+1)*100) },
                position: 250, sampledAt: ProcessInfo.processInfo.systemUptime, playing: false, energy: 0, bass: 0, beat: 0), ambient: nil)
        }
        let window = WorkbenchWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1120, height: 790), styleMask: [.borderless], backing: .buffered, defer: false)
        defer { window.available = false; window.close() }
        func controller(stage: Int = 10) -> MacBeatsWindowController {
            .init(settings: settings, livePresentation: source, control: { _ in }, audioAccess: {}, setup: {}, connect: {}, retry: {}, importLyrics: {}, previewRefinement: stage)
        }
        var stages: [[String: Any]] = []
        let stageNames = ["Baseline canvas", "Labeled inspector", "Display frame", "Context guidance", "Setting summary", "Explicit live/demo", "Preview checkbox", "Pinned adaptive rail", "Theme finishing", "Smooth toggle handoff"]
        for stage in 1...10 {
            refresh()
            let c = controller(stage: stage); c.model.page = .styles
            window.contentView = c.window!.contentView
            settle(window.contentView!)
            if stage == 10 {
                c.model.showsLivePreview = false; settle(window.contentView!, seconds: 0.30)
                precondition(descendants(window.contentView!).compactMap { $0 as? BeatsVisiblePreview }.allSatisfy { !$0.rendering }, "Preview off must retire every native renderer")
                c.model.showsLivePreview = true; settle(window.contentView!, seconds: 0.10)
            }
            let file = "preview-v\(stage)-2x.png"
            let hash = try raster(window.contentView!, to: out.appendingPathComponent(file))
            stages.append(["stage": stage, "refinement": stageNames[stage-1], "file": file, "sha256": hash])
            window.contentView = nil; c.window?.close()
        }
        let c = controller(); window.contentView = c.window!.contentView
        let host = window.contentView!
        c.model.page = .styles; refresh(); settle(host)
        let initialPreviews = descendants(host).compactMap { $0 as? BeatsVisiblePreview }
        precondition(initialPreviews.count == 1 && initialPreviews[0].rendering)
        let wideFrame = host.convert(initialPreviews[0].bounds, from: initialPreviews[0])
        precondition(wideFrame.minX > 750, "Wide window needs right-side preview")
        window.setContentSize(NSSize(width: 980, height: 790)); settle(host)
        let narrowPreview = descendants(host).compactMap { $0 as? BeatsVisiblePreview }.first!
        let narrowFrame = host.convert(narrowPreview.bounds, from: narrowPreview)
        precondition(narrowFrame.minX < 500 && narrowFrame.maxX <= host.bounds.maxX, "Narrow window needs an uncropped inline preview")
        _ = try raster(host, to: out.appendingPathComponent("preview-narrow-2x.png"))
        window.setContentSize(NSSize(width: 1120, height: 790)); settle(host)
        var routes: [[String: Any]] = []
        let choices: [BeatsRoute] = BeatsPage.allCases.filter { $0 != .listen }.map { .init(page: $0, appearance: .overview, settings: .overview) }
            + BeatsAppearanceSection.allCases.map { .init(page: .lock, appearance: $0, settings: .overview) }
            + BeatsSettingsSection.allCases.map { .init(page: .settings, appearance: .overview, settings: $0) }
        for (index, route) in choices.enumerated() {
            c.model.navigate(to: route.page, appearance: route.appearance, settings: route.settings); refresh(); settle(host)
            let active = descendants(host).compactMap { $0 as? BeatsVisiblePreview }.filter { $0.rendering }
            precondition(active.count <= (route.page == .lighting ? 2 : 1), "Only the active scene (plus its optional rim) may run on a route: \(route.title)")
            for view in active { let box = host.convert(view.bounds, from: view); precondition(box.minX >= 0 && box.maxX <= host.bounds.maxX + 1) }
            let file = "route-\(index)-2x.png"; _ = try raster(host, to: out.appendingPathComponent(file))
            routes.append(["page": route.page.rawValue, "section": route.title, "nativeScenes": active.count, "file": file])
        }
        // A saved category preference is not the active fixed wallpaper. The
        // default native tile must still be actionable while matching is off.
        settings.lockStyle = .shinobi
        settings.lyricModeWallpaper = .chocolate
        settings.lyricModeWallpaperFollowsStyle = false
        settings.setWallpaperSelection(.init(wallpaper: .sceneNaruto, designVariant: 0), for: .shinobi)
        let savedCategory = settings.wallpaperSelection(for: .shinobi)
        c.model.navigate(to: .lock, appearance: .wallpapers); refresh(); settle(host)
        let categoryPicker = descendants(host).compactMap { $0 as? MacBeatsNativeChoiceGroup }
            .first { $0.choiceIDs == MacBeatsWallpaperCategory.all.map(\.id) }!
        precondition(categoryPicker.selectedChoiceID == "original"
            && descendants(host).compactMap { $0 as? MacBeatsWallpaperGalleryView }.first?.galleryItemCount == 14,
            "A fixed Chocolate canvas must open Original with its fourteen paints")
        let narutoCategory = descendants(categoryPicker).compactMap { $0 as? NSButton }
            .first { $0.identifier?.rawValue == "native-choice-" + LyricVisualStyle.shinobi.rawValue }!
        _ = narutoCategory.scrollToVisible(narutoCategory.bounds)
        precondition(narutoCategory.accessibilityPerformPress(), "Choose Naruto through the real native category control")
        settle(host)
        precondition(settings.lyricModeWallpaper == .chocolate && !settings.lyricModeWallpaperFollowsStyle
            && settings.wallpaperSelection(for: .shinobi) == savedCategory,
            "Browsing a category must preserve the fixed canvas, matching policy and saved category preference")
        let fixedGallery = descendants(host).compactMap { $0 as? MacBeatsWallpaperGalleryView }.first!
        let defaultTileID = "gallery-choice-builtin:" + LyricModeWallpaper.sceneNaruto.rawValue
        let defaultTile = descendants(fixedGallery).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == defaultTileID }!
        precondition(defaultTile.accessibilityPerformPress(), "The real fixed-mode category tile must accept native input")
        settle(host)
        precondition(settings.lyricModeWallpaper == .sceneNaruto && settings.lyricModeWallpaperDesignVariant == 0,
            "Clicking the default category tile with Match off must replace the actual Chocolate wallpaper")
        precondition(!settings.lyricModeWallpaperFollowsStyle && settings.wallpaperSelection(for: .shinobi) == savedCategory,
            "A fixed selection must keep matching off and preserve the selected category preference")
        _ = try raster(host, to: out.appendingPathComponent("manual-category-default-applied-2x.png"))
        // External menu changes take the same scalar revision path as bound
        // controls; timing-only heartbeats retain the expensive shell.
        c.model.navigate(to: .lock, appearance: .typography); settle(host)
        let revision = c.model.revision
        settings.lockStyle = .alchemy
        c.update(.init(title: "Fixture", artist: "Mac Beats", paused: false, isConnected: true)); settle(host)
        precondition(c.model.revision == revision + 1 && settings.lockStyle == .alchemy)
        let published = c.model.musicPublications, baselineRevision = c.model.revision
        for i in 0..<1_000 { c.update(.init(title: "Fixture", artist: "Mac Beats", position: Double(i)/10, paused: false, isConnected: true)) }
        precondition(c.model.musicPublications == published && c.model.revision == baselineRevision, "Position-only ticks cannot repaint the settings shell")
        func playerMusic(position: Double, status: String = "Source-supplied workbench reading", origin: String = "source") -> LumnDashboardModel {
            .init(title: "Fixture", artist: "Mac Beats", position: position, duration: 100, paused: false, isConnected: true,
                lyricDisplayStatus: status, lyricReadingOrigin: origin)
        }
        settings.lyricTextMode = .romanized
        c.update(playerMusic(position: 40, status: "Searching for Latin-letter lyrics…", origin: "original"))
        c.model.navigate(to: .lock, appearance: .controls); settle(host)
        let player = descendants(host).compactMap { $0 as? MacBeatsLockControlsView }.first!
        precondition(player.progressAnimationRunning, "Visible playing player preview should interpolate progress")
        let playerPreview = descendants(host).compactMap { $0 as? BeatsPlayerSettingsPreviewView }.first!
        precondition(playerPreview.rendering && !playerPreview.samplingClockRunning, "Player must not add an empty second sampling clock")
        let writing = descendants(player).compactMap { $0 as? LockWritingModeButton }.first!
        precondition(writing.mode == settings.lyricTextMode && writing.title == "Latin" && writing.state == .on && writing.searching,
            "The native player preview must inherit the global Romanized preference and pending status")
        let beforeWritingClock = c.model.musicPublications, beforeWritingRevision = c.model.revision
        let beforeWritingTransition = writing.selectionTransitionCount
        c.update(playerMusic(position: 41))
        precondition(writing.mode == .romanized && writing.title == "Latin" && writing.state == .on && !writing.searching,
            "A pending-to-supplied clock sample must preserve the current writing mode")
        precondition(writing.toolTip?.contains("Supplied reading") == true
            && writing.toolTip?.contains("Source-supplied workbench reading") == true,
            "Clock-only native preview updates must carry fresh origin and reading status")
        precondition(c.model.musicPublications == beforeWritingClock && c.model.revision == beforeWritingRevision
            && writing.selectionTransitionCount == beforeWritingTransition,
            "Reading completion must update the native indicator without repainting the settings shell or replaying mode feedback")
        _ = try raster(host, to: out.appendingPathComponent("player-romanized-live-preview-2x.png"))
        let beforeSeek = c.model.musicPublications
        c.update(playerMusic(position: 67))
        precondition(abs(player.displayedPosition - 67) < 1 && c.model.musicPublications == beforeSeek,
            "Same-track seeks must update the native player without repainting the settings shell")
        let clockStart = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - clockStart < 4.6 {
            let elapsed = ProcessInfo.processInfo.systemUptime - clockStart
            c.update(playerMusic(position: 67 + elapsed))
            RunLoop.main.run(until: Date().addingTimeInterval(0.10))
        }
        precondition(player.displayedPosition > 71.4 && c.model.musicPublications == beforeSeek,
            "Fresh native anchors must keep progress moving beyond the four-second stale-source limit without shell redraws")
        precondition(writing.mode == .romanized && writing.toolTip?.contains("Supplied reading") == true,
            "Repeated progress samples must not reset the player's writing mode or provenance")
        settings.lyricTextMode = .original
        c.update(playerMusic(position: 72, status: "Default source text", origin: "original")); settle(host)
        let originalWriting = descendants(host).compactMap { $0 as? LockWritingModeButton }.first!
        precondition(originalWriting.mode == .original && originalWriting.title == "Original" && originalWriting.state == .off,
            "Changing the global preference back to Original must update the existing player preview")
        settings.lyricTextMode = .romanized
        c.update(playerMusic(position: 72.2)); settle(host)
        precondition(descendants(host).compactMap { $0 as? LockWritingModeButton }.first?.mode == .romanized,
            "Switching the preference again must reliably restore the Latin preview indicator")
        print("PASS player writing preview: global preference, pending-to-supplied clock update, provenance, mode reversal and no shell redraw")
        let callbackRevision = settings.presentationRevision
        c.model.showsLivePreview = false; settle(host, seconds: 0.3)
        precondition(!settings.settingsPreviewEnabled && settings.presentationRevision == callbackRevision)
        precondition(descendants(host).compactMap { $0 as? BeatsVisiblePreview }.allSatisfy { !$0.rendering })
        precondition(!player.progressAnimationRunning, "Removing player preview must stop its progress clock")
        precondition(c.model.playerPreviewSource.observerCount == 0, "Hidden player must stop observing clock samples")
        c.model.showsLivePreview = true; refresh(); settle(host, seconds: 0.30)
        precondition(descendants(host).compactMap { $0 as? BeatsVisiblePreview }.contains { $0.rendering })
        // Exercise the column at the breakpoint where the inspector becomes
        // pinned, as well as the minimum-width inline layout. Long metadata and
        // preset rows must not spill into the inspector or outside a clip view.
        let auditRoutes: [BeatsRoute] = [
            .init(page: .listen, appearance: .overview, settings: .overview),
            .init(page: .lock, appearance: .placement, settings: .overview),
            .init(page: .lock, appearance: .lyricMode, settings: .overview),
            .init(page: .lock, appearance: .wallpapers, settings: .overview),
            .init(page: .settings, appearance: .overview, settings: .automaticSources),
            .init(page: .settings, appearance: .overview, settings: .lyricSources)
        ]
        var layoutMatrix: [[String: Any]] = [], checkedControls = 0
        c.update(.init(title: "A very long song title · 世界の向こうへ · Original extended live recording",
            artist: "A long artist name featuring another performer", position: 67, duration: 348,
            paused: true, isConnected: true, sourceLabel: "Estimated word by word sync · Community TTML · supplied romanization"))
        for width in [CGFloat(980), 1080, 1120] {
            window.setContentSize(NSSize(width: width, height: 790))
            for (index, route) in auditRoutes.enumerated() {
                c.model.navigate(to: route.page, appearance: route.appearance, settings: route.settings); settle(host)
                let count = checkVisibleControlBounds(host)
                checkedControls += count
                let file = "layout-\(Int(width))-\(index)-2x.png"
                _ = try raster(host, to: out.appendingPathComponent(file))
                layoutMatrix.append(["width": width, "page": route.page.rawValue, "section": route.title,
                                     "visibleNativeControls": count, "file": file])
            }
        }
        precondition(checkedControls > 0, "Responsive audit must inspect actual native controls")
        precondition(horizontalChoiceButtons > 0, "Responsive audit must inspect the identified native horizontal wallpaper filters")
        window.available = false; NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        precondition(descendants(host).compactMap { $0 as? BeatsVisiblePreview }.allSatisfy { !$0.rendering })
        c.window?.close()
        let report: [String: Any] = ["passed": true, "iterations": stages, "routes": routes, "wideRightRail": true, "narrowInline": true,
            "previewTogglePersistsWithoutPlaybackRefresh": true, "externalMenuSettingsRefresh": true, "positionHeartbeats": 1_000,
            "hiddenAndOffClocksRetire": true, "playerWritingPreferencePreview": true,
            "nativeDefaultCategoryTileAppliesWhileMatchingOff": true, "fixedCategorySelectionPreservesPreference": true,
            "responsiveLayoutMatrix": layoutMatrix, "boundedVisibleNativeControls": checkedControls,
            "boundedHorizontallyScrollableChoices": horizontalChoiceButtons,
            "playerClockPreservesWritingModeAndFreshProvenance": true, "scope": "Actual native offscreen AppKit/SwiftUI hierarchy and 2x snapshots; controlled source fixture, no physical display FPS claim."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        print("PASS10 preview design iterations,\(routes.count) settings routes, responsive rail, external menu changes,1000 cheap heartbeats, toggle/hidden teardown")
    }
    static func descendants(_ root: NSView) -> [NSView] { root.subviews.flatMap { [$0] + descendants($0) } }
    static func checkVisibleControlBounds(_ host: NSView) -> Int {
        var count = 0
        for view in descendants(host) where view is NSButton || view is NSSlider || view is NSSegmentedControl {
            guard !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 10, view.bounds.height > 10,
                  let clip = view.enclosingScrollView?.contentView else { continue }
            let box = view.convert(view.bounds, to: host), visible = clip.convert(clip.bounds, to: host)
            guard !box.intersection(visible).isEmpty, !visible.intersection(host.bounds).isEmpty else { continue }
            if let scroll = view.enclosingScrollView, scroll.hasHorizontalScroller,
               let owner = scroll.superview as? MacBeatsNativeChoiceGroup,
               ["wallpaper-collection-choices", "wallpaper-folder-choices", "wallpaper-style-categories"].contains(owner.identifier?.rawValue ?? ""),
               scroll.documentView === view.superview {
                // Only these actual row owners intentionally scroll their
                // documents sideways. Their viewport still fits its outer
                // column, and the visible portion of every card is clipped.
                let outer = owner.enclosingScrollView?.contentView
                let column = outer.map { $0.convert($0.bounds, to: host) } ?? host.bounds
                let row = scroll.convert(scroll.bounds, to: host)
                let ink = view.convert(view.visibleRect.intersection(view.bounds), to: host)
                precondition(row.minX >= column.minX - 1 && row.maxX <= column.maxX + 1,
                    "A horizontal wallpaper filter viewport must fit its outer column")
                precondition(ink.minX >= visible.minX - 1 && ink.maxX <= visible.maxX + 1,
                    "Only the clipped portion of a horizontal filter may remain visible")
                horizontalChoiceButtons += 1; count += 1; continue
            }
            precondition(box.minX >= visible.minX - 1 && box.maxX <= visible.maxX + 1,
                "A visible control must fit its scroll column: \(type(of: view)) \(box) outside \(visible)")
            count += 1
        }
        return count
    }
    static func settle(_ host: NSView, seconds: Double = 0.14) { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(seconds)); host.layoutSubtreeIfNeeded() }
    static func raster(_ view: NSView, to url: URL) throws -> String {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width*2), pixelsHigh: Int(view.bounds.height*2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: rep)
        let data = rep.representation(using: .png, properties: [:])!; try data.write(to: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

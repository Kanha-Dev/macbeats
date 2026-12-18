import AppKit
import SwiftUI

/// No windows, playback commands, production preferences or screen capture.
@main enum DisplayModeUITests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let suite = "MacBeatsDisplayModeUI.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let settings = AppSettings(defaults: defaults)
        settings.style = .simple; settings.lockStyle = .spiderVerse
        settings.lyricModeWallpaper = .chocolate; settings.lyricModeClockStyle = .alchemy
        settings.lockFontScale = 1.2; settings.lockAutoSync = false; settings.lockPrimary = .systemOrange
        let lockBefore = settings.appearance(forLocked: true)
        var first = DisplayLyricModeProfile(); first.displayName = "Fixture portrait"; first.style = .shinobi
        var second = DisplayLyricModeProfile(); second.displayName = "Fixture wide"; second.style = .simple; second.wallpaper = .bluePaint
        settings.setDisplayLyricModeProfile(first, for: "fixture-portrait")
        settings.setDisplayLyricModeProfile(second, for: "fixture-wide")
        var commands: [String] = []
        let source = LiveLyricsPresentation()
        let model = MacBeatsViewModel(settings: settings, livePresentation: source, control: { commands.append($0) },
            audioAccess: {}, setup: {}, connect: {}, retry: {}, importLyrics: {})
        model.showsLivePreview = false
        model.updateDisplayLyricProfile("fixture-portrait") {
            $0.style = .alchemy; $0.wallpaper = .blackPaint; $0.clockStyle = .digital
            $0.clockPosition = .init(x: 0.62, y: 0.77); $0.fontScale = 1.35
            $0.autoSync = false; $0.highlight = .init(.systemGreen); $0.showLights = false; $0.controlsCollapsed = true
        }
        let updated = model.displayLyricProfile(for: "fixture-portrait")!
        precondition(updated.style == .alchemy && updated.wallpaper == .blackPaint && updated.clockStyle == .digital)
        precondition(updated.clockPosition == .init(x: 0.62, y: 0.77) && updated.fontScale == 1.35)
        precondition(!updated.autoSync && !updated.showLights && updated.controlsCollapsed)
        precondition(settings.displayLyricModeProfiles["fixture-wide"] == second, "Editing one display must preserve its neighbor")
        precondition(AppSettings(defaults: defaults).displayLyricModeProfiles["fixture-portrait"] == updated)
        precondition(settings.lockStyle == lockBefore.style && settings.lockFontScale == lockBefore.fontScale
            && settings.lockPrimary == lockBefore.primary && settings.lyricModeWallpaper == .chocolate && settings.lyricModeClockStyle == .alchemy,
            "Unlocked display edits must preserve the ordinary lock-screen scene")
        model.editDisplayLyricProfile("fixture-portrait")
        precondition(model.page == .settings && model.settingsSection == .displays && model.displayLyricModeEditorID == "fixture-portrait")
        model.goBack(); precondition(model.page == .listen)
        let stored = settings.displayLyricModeProfiles
        model.updateDisplayLyricProfile("missing-profile") { $0.fontScale = 2 }
        precondition(settings.displayLyricModeProfiles == stored, "A stale target must not create or overwrite another display")
        model.toggleDisplayLyricMode("fixture-portrait")
        precondition(commands.isEmpty, "Disconnected profiles must not start a fallback canvas")

        // Runtime-only session changes must repaint every page even when all
        // song metadata is unchanged. Equal samples remain quiet.
        var activeIDs = Set<String>()
        for page in BeatsPage.allCases {
            model.page = page
            var sample = model.music
            activeIDs = activeIDs.isEmpty ? ["fixture-portrait"] : []
            sample.activeLyricModeDisplayIDs = activeIDs
            let before = model.musicPublications
            model.music = sample
            precondition(model.musicPublications == before + 1, "Session status must publish on \(page)")
            model.music = sample
            precondition(model.musicPublications == before + 1, "Equal session status must not rebuild \(page)")
        }
        if let actual = DisplayTopology.current().renderDisplays.first {
            var sample = model.music; sample.activeLyricModeDisplayIDs = []; model.music = sample
            model.toggleDisplayLyricMode(actual.id)
            precondition(commands.last == "startDisplayLyricMode:" + actual.id)
            sample.activeLyricModeDisplayIDs = [actual.id]; model.music = sample
            model.toggleDisplayLyricMode(actual.id)
            precondition(commands.last == "stopDisplayLyricMode:" + actual.id)
        }
        precondition(settings.displayLyricModeProfiles == stored, "Session routing alone must not rewrite saved appearances")

        // Exercise the real wallpaper import adapter without a window. It
        // validates the file through the existing library worker and bookmarks
        // it into only the selected display profile.
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<32 { for x in 0..<32 {
            let offset = y * image.bytesPerRow + x * 4
            image.bitmapData![offset] = 51; image.bitmapData![offset + 1] = 102
            image.bitmapData![offset + 2] = 204; image.bitmapData![offset + 3] = 255
        } }
        let url = folder.appendingPathComponent("profile-art.png")
        try image.representation(using: .png, properties: [:])!.write(to: url)
        let adapter = MacBeatsWallpaperSelectionAdapter(scopeID: "fixture-portrait", read: {
            var value = model.displayLyricProfile(for: "fixture-portrait")!; let wallpaper = value.wallpaper; value.wallpaper = .custom
            return (wallpaper, value.customImagePath, value.wallpaperURL)
        }, selectWallpaper: { selected in model.updateDisplayLyricProfile("fixture-portrait") { $0.wallpaper = selected } },
           selectImage: { imageURL in model.updateDisplayLyricProfile("fixture-portrait") { $0.setCustomImage(imageURL) } })
        let gallery = MacBeatsWallpaperGalleryView(settings: settings, onChange: {}, selectionAdapter: adapter)
        try await gallery.importImage(url)
        let imported = model.displayLyricProfile(for: "fixture-portrait")!
        precondition(imported.wallpaper == .custom && imported.customImagePath == url.path && imported.customImageBookmark != nil)
        precondition(settings.displayLyricModeProfiles["fixture-wide"] == second && settings.lyricModeWallpaper == .chocolate
            && settings.lyricModeWallpaperPath.isEmpty, "Profile gallery must not import into lock-screen settings")
        precondition(gallery.pendingThumbnailCount == 0, "An unattached gallery must not start thumbnail rendering")
        gallery.suspend()
        let legacyGallery = MacBeatsWallpaperGalleryView(settings: settings, onChange: {})
        try await legacyGallery.importImage(url)
        precondition(settings.lyricModeWallpaper == .custom && settings.lyricModeWallpaperPath == url.path,
            "The adapter default must preserve legacy lock-screen import behavior")
        precondition(settings.displayLyricModeProfiles["fixture-portrait"] == imported)
        legacyGallery.suspend()

        let preview = BeatsModePreviewView(source: source)
        preview.setFrameSize(.init(width: 300, height: 400))
        preview.configure(presentation: .init(reservesAuthenticationArea: false), theme: .init(style: .simple, primary: .white, accent: .systemPink, secondary: .systemBlue),
            artwork: nil, source: source, appearance: lockBefore, clockPositionChanged: { _ in }, displaySize: .init(width: 900, height: 1600))
        precondition(preview.logicalDisplaySize == .init(width: 900, height: 1600))
        precondition(abs(preview.previewSceneFrame.width / preview.previewSceneFrame.height - 900.0 / 1600.0) < 0.0001,
            "A portrait display preview must keep that target's aspect ratio")
        precondition(!preview.samplingClockRunning, "An unattached preview must keep its animation clock off")
        let portrait = NSRect(x: 0, y: 0, width: 900, height: 1600), clockSize = NSSize(width: 460, height: 174)
        let point = NSPoint(x: 0.5, y: 0.08)
        let unlockedClock = LockLyricLayout.clockFrame(in: portrait, center: point, size: clockSize, avoidAuthentication: false)
        let secureClock = LockLyricLayout.clockFrame(in: portrait, center: point, size: clockSize)
        precondition(unlockedClock.midY < secureClock.midY, "Only the unlocked scene may place its clock in the bottom authentication area")
        preview.stop()
        precondition(NSApp.windows.allSatisfy { !$0.isVisible }, "This regression runner must never show a window")
        print("PASS display UI: independent saved profiles, navigation, disconnected safety, every-page session publication, physical-display command routing, real image-import isolation/default compatibility, portrait preview geometry; no visible windows or production preferences")
    }
}

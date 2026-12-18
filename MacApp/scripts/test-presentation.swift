import AppKit

@main struct PresentationChecks {
    @MainActor static func main() {
        let suite = "local.verciclone.presentation-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.alwaysVisible = true
        settings.audioReactive = true
        settings.timingOffset = 0.25
        settings.currentTrackKey = "test-video"
        settings.trackTimingOffset = 0.1
        settings.disabledDisplays = ["test-display"]
        settings.ambientNotch = false

        precondition(settings.lyricModeClockStyle == .automatic && settings.lyricModeWallpaper == .chocolate)
        precondition(settings.lyricModeClockPosition == NSPoint(x: 0.18, y: 0.84) && settings.lyricModeWallpaperPath.isEmpty)
        for point in [NSPoint(x: -2, y: 3), NSPoint(x: CGFloat.nan, y: CGFloat.infinity), NSPoint(x: 0.31, y: 0.72)] {
            settings.lyricModeClockPosition = point
            let stored = settings.lyricModeClockPosition
            precondition(stored.x.isFinite && stored.y.isFinite && (0...1).contains(stored.x) && (0...1).contains(stored.y))
        }
        precondition(LyricModeClockStyle.allCases.count == 17 && LyricModeWallpaper.allCases.count == 35)
        let scenes = LyricModeWallpaper.allCases.compactMap(\.sceneStyle)
        precondition(scenes.count == 17 && Set(scenes.map(\.rawValue)) == Set(LyricVisualStyle.allCases.map(\.rawValue)),
            "Every current lyric style has one distinct wallpaper scene in addition to the17base canvases and Match lyrics")
        for style in LyricModeClockStyle.allCases {
            settings.lyricModeClockStyle = style
            precondition(AppSettings(defaults: defaults).lyricModeClockStyle == style, "all clock choices must persist")
        }
        for wallpaper in LyricModeWallpaper.allCases {
            settings.lyricModeWallpaper = wallpaper
            precondition(AppSettings(defaults: defaults).lyricModeWallpaper == wallpaper, "all wallpaper choices must persist")
        }
        let resources = LyricModeWallpaper.allCases.compactMap(\.resourceName)
        precondition(resources.count == 14 && Set(resources).count == 14)
        precondition(LyricModeWallpaper.whitePaint.resourceName == "WhitePaint")
        settings.lyricModeClockStyle = .brush
        settings.lyricModeWallpaper = .custom
        settings.lyricModeWallpaperPath = "/fixture/copied-custom-wallpaper.png"
        settings.lyricModeClockPosition = NSPoint(x: 0.31, y: 0.72)
        let modeReload = AppSettings(defaults: defaults)
        precondition(modeReload.lyricModeClockStyle == .brush && modeReload.lyricModeWallpaper == .custom)
        precondition(modeReload.lyricModeWallpaperPath == "/fixture/copied-custom-wallpaper.png"
            && modeReload.lyricModeClockPosition == NSPoint(x: 0.31, y: 0.72))
        defaults.set("retired-clock-style", forKey: "lyricModeClockStyle")
        defaults.set("retired-wallpaper", forKey: "lyricModeWallpaper")
        precondition(settings.lyricModeClockStyle == .automatic && settings.lyricModeWallpaper == .chocolate)
        settings.lyricModeClockStyle = .brush; settings.lyricModeWallpaper = .custom
        print("PASS Lyric mode automatic/chocolate defaults, normalized finite clock position, persisted style/wallpaper/path and unknown-value fallback")

        // Simulate an upgrade after the shared preferences already became Amber.
        settings.apply(.amberConstellation)
        precondition(settings.lyricModeClockStyle == .brush && settings.lyricModeWallpaper == .custom
            && settings.lyricModeWallpaperPath == "/fixture/copied-custom-wallpaper.png"
            && settings.lyricModeClockPosition == NSPoint(x: 0.31, y: 0.72), "desktop presets must preserve mode customization")
        let desktop = settings.appearance(forLocked: false)
        let locked = settings.appearance(forLocked: true)
        precondition(desktop.style == .constellation && desktop.darkBackdrop)
        precondition(locked.style == .fisheyeVisual && !locked.darkBackdrop)
        precondition(!sameColor(desktop.primary, locked.primary))
        precondition(locked.autoSync && desktop.autoSync && locked.fontName == "SF Pro" && locked.fontScale == 1)
        print("PASS Existing Amber desktop preferences do not seed the lock-screen appearance")

        settings.lockStyle = .visual
        settings.lockPrimary = .green
        settings.lockHighlight = .blue
        settings.lockSecondary = .orange
        settings.lockFontName = "New York"
        settings.lockFontScale = 1.3
        settings.lockAutoSync = true
        settings.lockDarkListeningBackdrop = true
        settings.lockPlayer = true
        let customLock = settings.appearance(forLocked: true)
        settings.apply(.pinkFisheye)
        let preservedLock = settings.appearance(forLocked: true)
        precondition(preservedLock.style == customLock.style)
        precondition(sameColor(preservedLock.primary, customLock.primary))
        precondition(sameColor(preservedLock.highlight, customLock.highlight))
        precondition(sameColor(preservedLock.secondary, customLock.secondary))
        precondition(preservedLock.fontName == customLock.fontName && preservedLock.fontScale == customLock.fontScale)
        precondition(preservedLock.autoSync && preservedLock.darkBackdrop && settings.lockPlayer)
        print("PASS Desktop presets preserve the independent lock-screen style, palette, font, backdrop and player")

        precondition(!settings.lockCustomRegionEnabled && settings.lockLyricsRegion == LockLyricsRegion(), "placement must stay opt-in on upgrade")
        let unit = NSRect(x: 0, y: 0, width: 1, height: 1)
        let regionCases: [LockLyricsRegion] = [
            .init(x: -2, y: 3, width: 2, height: 2),
            .init(x: 1, y: 1, width: 0, height: -1),
            .init(x: .nan, y: .infinity, width: 1, height: 1),
            .init(x: .infinity, y: -.infinity, width: .nan, height: .infinity),
            .init(x: 0.9, y: 0.9, width: 0.8, height: 0.7)
        ]
        for value in regionCases {
            let fixed = value.clamped
            precondition([fixed.x, fixed.y, fixed.width, fixed.height].allSatisfy(\.isFinite))
            precondition(fixed.width >= 0.12 && fixed.height >= 0.10 && unit.contains(fixed.rect), "placement must clamp every fallback inside the display")
            precondition(fixed == fixed.clamped, "region clamping must be idempotent")
        }
        let minimum = LockLyricsRegion(x: 1, y: 1, width: 0, height: 0).clamped
        precondition(minimum.width == 0.12 && minimum.height == 0.10 && minimum.x == 0.88 && minimum.y == 0.90)
        settings.lockLyricsRegion = .init(x: 0.2, y: 0.35, width: 0.62, height: 0.3)
        settings.lockCustomRegionEnabled = true
        let storedRegion = settings.lockLyricsRegion
        let placementReload = AppSettings(defaults: defaults)
        precondition(placementReload.lockCustomRegionEnabled && placementReload.lockLyricsRegion == storedRegion)
        settings.apply(.pinkFisheye)
        precondition(settings.lockCustomRegionEnabled && settings.lockLyricsRegion == storedRegion, "desktop presets must preserve lock placement")
        settings.lockCustomRegionEnabled = false
        precondition(settings.lockLyricsRegion == storedRegion, "temporarily disabling placement must preserve its editable geometry")
        settings.lockCustomRegionEnabled = true
        print("PASS Lock placement opt-in defaults, finite bounds, minimum size, idempotent clamp, persistence and desktop-preset isolation")

        let beforeRestore = settings.appearance(forLocked: false)
        settings.restoreLockScreenSetup()
        precondition(settings.lyricModeClockStyle == .brush && settings.lyricModeWallpaper == .custom
            && settings.lyricModeWallpaperPath == "/fixture/copied-custom-wallpaper.png"
            && settings.lyricModeClockPosition == NSPoint(x: 0.31, y: 0.72), "restoring wallpaper lock setup must preserve temporary mode customization")
        let restored = settings.appearance(forLocked: true)
        let afterRestore = settings.appearance(forLocked: false)
        precondition(restored.style == .fisheyeVisual && !restored.darkBackdrop && restored.autoSync)
        precondition(restored.fontScale == 1 && restored.fontName == "SF Pro" && settings.lockPlayer)
        precondition(!settings.lockCustomRegionEnabled && settings.lockLyricsRegion == LockLyricsRegion(), "restore must return to default full-canvas placement")
        precondition(afterRestore.style == beforeRestore.style && afterRestore.darkBackdrop == beforeRestore.darkBackdrop)
        precondition(sameColor(afterRestore.primary, beforeRestore.primary))
        precondition(settings.alwaysVisible && settings.audioReactive && !settings.ambientNotch)
        precondition(settings.disabledDisplays == ["test-display"])
        precondition(settings.timingOffset == 0.25 && settings.trackTimingOffset == 0.1)
        print("PASS Restoring the previous lock setup preserves desktop appearance, consent, timing and displays")

        let reloaded = AppSettings(defaults: defaults)
        precondition(reloaded.appearance(forLocked: false).style == .fisheyeVisual)
        precondition(reloaded.appearance(forLocked: true).style == .fisheyeVisual)
        precondition(reloaded.appearance(forLocked: false).darkBackdrop)
        precondition(!reloaded.appearance(forLocked: true).darkBackdrop)
        precondition(!sameColor(reloaded.appearance(forLocked: false).primary, reloaded.appearance(forLocked: true).primary))
        print("PASS Both presentations persist independently across restart")
    }

    static func sameColor(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let a = a.usingColorSpace(.sRGB), let b = b.usingColorSpace(.sRGB) else { return false }
        return abs(a.redComponent - b.redComponent) < 0.00001 &&
            abs(a.greenComponent - b.greenComponent) < 0.00001 &&
            abs(a.blueComponent - b.blueComponent) < 0.00001 &&
            abs(a.alphaComponent - b.alphaComponent) < 0.00001
    }
}

import AppKit
import SwiftUI
import ImageIO

@MainActor private final class AlbumSettingsState {
    let settings: AppSettings
    let displayID: String?
    var changes = 0
    init(_ settings: AppSettings, displayID: String?) { self.settings = settings; self.displayID = displayID }
    var follows: Bool {
        get { displayID.flatMap { settings.effectiveDisplayLyricModeProfile(forSavedID: $0)?.wallpaperFollowsStyle } ?? settings.lyricModeWallpaperFollowsStyle }
        set {
            if let displayID, var p = settings.effectiveDisplayLyricModeProfile(forSavedID: displayID) {
                p.wallpaperFollowsStyle = newValue; settings.setDisplayLyricModeProfile(p, for: displayID)
            } else { settings.lyricModeWallpaperFollowsStyle = newValue }
        }
    }
    var manual: MacBeatsWallpaperSelectionAdapter {
        .init(scopeID: displayID ?? "album-global-test", read: {
            if let displayID = self.displayID, let p = self.settings.effectiveDisplayLyricModeProfile(forSavedID: displayID) {
                return (p.wallpaper, p.customImagePath, p.wallpaperURL)
            }
            return (self.settings.lyricModeWallpaper, self.settings.lyricModeWallpaperPath, self.settings.lyricModeCustomImageURL)
        }, selectWallpaper: { self.select($0, variant: 0) }, selectImage: { _ in },
        lyricStyle: { .shinobi }, selectDesign: { self.select($0, variant: $1) })
    }
    func select(_ wallpaper: LyricModeWallpaper, variant: Int) {
        if let displayID, var p = settings.effectiveDisplayLyricModeProfile(forSavedID: displayID) {
            p.wallpaper = wallpaper; p.wallpaperDesignVariant = variant; settings.setDisplayLyricModeProfile(p, for: displayID)
        } else { settings.lyricModeWallpaper = wallpaper; settings.lyricModeWallpaperDesignVariant = variant }
    }
}

@main @MainActor enum AlbumWallpaperTests {
    static var checks = 0
    static func check(_ result: Bool, _ message: String) {
        checks += 1
        guard result else { fputs("FAIL album wallpaper check \(checks): \(message)\n", stderr); fflush(stderr); fatalError(message) }
    }
    static func field(_ value: Any, _ name: String) -> Any { Mirror(reflecting: value).children.first { $0.label == name }!.value }
    static func image(_ value: CALayer) -> CGImage? {
        guard let contents = value.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return nil }
        return (contents as! CGImage)
    }
    static func art(swapped: Bool = false) -> NSImage {
        let c = CGContext(data: nil, width: 1536, height: 1536, bitsPerComponent: 8, bytesPerRow: 1536 * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor((swapped ? NSColor.systemBlue : .systemRed).cgColor); c.fill(CGRect(x: 0, y: 0, width: 768, height: 1536))
        c.setFillColor((swapped ? NSColor.systemRed : .systemBlue).cgColor); c.fill(CGRect(x: 768, y: 0, width: 768, height: 1536))
        c.setStrokeColor(NSColor.white.cgColor); c.setLineWidth(4)
        for y in stride(from: 24, through: 1530, by: 48) { c.move(to: .init(x: 0, y: y)); c.addLine(to: .init(x: 1536, y: y)); c.strokePath() }
        return NSImage(cgImage: c.makeImage()!, size: NSSize(width: 1536, height: 1536))
    }
    static func snapshot(_ view: MacBeatsLyricModeView) -> CGImage {
        let c = CGContext(data: nil, width: Int(view.bounds.width * 2), height: Int(view.bounds.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: 2, y: 2); view.layer!.render(in: c); return c.makeImage()!
    }
    static func save(_ image: CGImage, _ url: URL) {
        let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, image, nil); check(CGImageDestinationFinalize(d), "Album snapshot exported")
    }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath: CommandLine.arguments[1]); try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let cover = art(), next = art(swapped: true)
        var selectedScopes: [String] = []
        for displayID in [nil, "fixture-album-display"] as [String?] {
            let suite = "MacBeatsAlbumTest." + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let settings = AppSettings(defaults: defaults)
            settings.lockStyle = .shinobi; settings.lyricModeWallpaper = .sceneNaruto; settings.lyricModeWallpaperDesignVariant = 2; settings.lyricModeWallpaperFollowsStyle = true
            settings.setWallpaperSelection(.init(wallpaper: .sceneNaruto, designVariant: 1), for: .shinobi)
            var first = DisplayLyricModeProfile(); first.wallpaper = .sceneNaruto; first.wallpaperFollowsStyle = true
            first.style = .shinobi; first.wallpaperDesignVariant = 2
            var neighbor = DisplayLyricModeProfile(); neighbor.style = .haikyuu; neighbor.wallpaper = .sceneHaikyuu
            settings.setDisplayLyricModeProfile(first, for: "fixture-album-display"); settings.setDisplayLyricModeProfile(neighbor, for: "fixture-neighbor")
            let beforeCategories = settings.styleWallpaperSelections, state = AlbumSettingsState(settings, displayID: displayID)
            let studio = BeatsWallpaperStudio(settings: settings, artwork: cover, lyricStyle: .shinobi,
                followsStyle: Binding(get: { state.follows }, set: { state.follows = $0 }), manual: state.manual, onChange: { state.changes += 1 })
            studio.selectAlbumArtwork()
            check(state.manual.read().wallpaper == .albumArt && !state.follows, "Album action chooses art rather than retaining a matched-style override")
            check(state.changes == 1, "One selection publication")
            studio.selectAlbumArtwork(); check(state.changes == 1, "Selecting active album art again is a no-op")
            check(settings.styleWallpaperSelections == beforeCategories, "Album art does not replace per-style category preferences")
            check(settings.displayLyricModeProfiles["fixture-neighbor"] == neighbor, "Independent neighboring display is untouched")
            let manual = state.manual.read()
            let resolved = settings.resolveWallpaper(style: .shinobi, manual: manual.wallpaper, manualURL: manual.customURL, follows: state.follows)
            check(resolved.wallpaper == .albumArt && resolved.url == nil, "Current album art uses the live cover rather than a file URL")
            let loaded = AppSettings(defaults: defaults)
            if let displayID {
                check(loaded.displayLyricModeProfiles[displayID]?.wallpaper == .albumArt && loaded.displayLyricModeProfiles[displayID]?.wallpaperFollowsStyle == false, "Per-display album wallpaper survives preference reload")
                check(settings.lyricModeWallpaper == .sceneNaruto && settings.lyricModeWallpaperFollowsStyle, "Per-display action leaves lock-screen wallpaper unchanged")
            } else {
                check(loaded.lyricModeWallpaper == .albumArt && !loaded.lyricModeWallpaperFollowsStyle, "Lock-screen album wallpaper survives preference reload")
                check(settings.displayLyricModeProfiles["fixture-album-display"] == first, "Lock-screen action leaves display profiles unchanged")
            }
            selectedScopes.append(displayID ?? "lock-screen")
        }

        let theme = LockControlsTheme(style: .shinobi, primary: .white, accent: .systemOrange, secondary: .systemRed)
        var renderedSizes: [String] = []
        for size in [NSSize(width: 800, height: 600), NSSize(width: 1728, height: 1117), NSSize(width: 900, height: 1600)] {
            let view = MacBeatsLyricModeView(frame: NSRect(origin: .zero, size: size))
            let presentation = LyricModePresentation(wallpaper: .albumArt, reservesAuthenticationArea: false)
            func update(_ artwork: NSImage?) {
                view.update(active: true, theme: theme, artwork: artwork, displayScale: 2, presentation: presentation, animated: false, externallyDriven: true)
                view.layoutSubtreeIfNeeded(); view.renderTransition(progress: 1, transitioning: false, reduceMotion: false)
            }
            update(cover)
            let layer = field(view, "artworkLayer") as! CALayer, wash = field(view, "wash") as! CAGradientLayer
            check(image(layer)?.width == 1536 && image(layer)?.height == 1536, "Album pixels retain source resolution instead of becoming a 512px blurred texture")
            check(layer.contentsGravity == .resizeAspectFill && layer.frame.contains(view.bounds), "Album fills landscape and portrait canvases without letterboxing")
            check(layer.opacity > 0.9 && (wash.colors as! [CGColor]).allSatisfy { $0.alpha >= 0.5 }, "Recognizable cover with a contrast-preserving dark wash")
            let loads = view.wallpaperLoadCount
            for _ in 0..<500 { update(cover) }
            check(view.wallpaperLoadCount == loads, "Playback samples never regenerate an unchanged cover")
            let first = snapshot(view)
            save(first, out.appendingPathComponent("album-\(Int(size.width))-2x.png"))
            let bitmap = NSBitmapImageRep(cgImage: first)
            let left = bitmap.colorAt(x: first.width / 4, y: first.height / 2)!.usingColorSpace(.deviceRGB)!
            let right = bitmap.colorAt(x: first.width * 3 / 4, y: first.height / 2)!.usingColorSpace(.deviceRGB)!
            check(left.redComponent > left.blueComponent && right.blueComponent > right.redComponent, "The actual canvas visibly preserves both halves of album cover")
            update(next)
            check(view.wallpaperLoadCount == loads + 1, "A new track cover updates once")
            let nextBitmap = NSBitmapImageRep(cgImage: snapshot(view))
            let nextLeft = nextBitmap.colorAt(x: first.width / 4, y: first.height / 2)!.usingColorSpace(.deviceRGB)!
            check(nextLeft.blueComponent > nextLeft.redComponent, "A new track actually replaces the visible cover pixels")
            check(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || layer.animation(forKey: kCATransition) is CATransition,
                  "Cover changes use a composited crossfade; keys=\(layer.animationKeys() ?? []), reduceMotion=\(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
            update(nil)
            check(image(layer) == nil && !view.wallpaperUsingStyleFallback && view.currentPresentation?.wallpaper == .albumArt, "Missing art uses dark canvas while retaining automatic album selection")
            update(cover)
            check(image(layer)?.width == 1536, "Late arriving cover replaces the dark fallback")
            view.update(active: false, theme: theme, artwork: cover, displayScale: 2, presentation: presentation, animated: false, externallyDriven: true)
            view.renderTransition(progress: 0.4, transitioning: true)
            check(image(layer) != nil && !view.clockTickRunning, "Pause/exit keeps artwork during its fade without running clock updates")
            view.renderTransition(progress: 0, transitioning: false)
            check(image(layer) == nil && !view.animationRunning && view.contentDiagnostics["prepared"] == 0, "Retired scene releases album pixels and visual work")
            renderedSizes.append(NSStringFromSize(size))
        }
        check(NSApp.windows.allSatisfy { !$0.isVisible }, "No fixture window is presented")
        let report: [String: Any] = ["passed": true, "checks": checks, "selectionScopes": selectedScopes, "retinaCanvasSizes": renderedSizes,
                                    "sourceAlbumPixels": 1536, "unchangedArtworkSamplesPerSize": 500, "productionPreferencesChanged": false,
                                    "scope": "Actual Wallpaper Studio selection action, isolated settings/resolver persistence and full production album-wallpaper layer composition; no visible windows, media commands or network"]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        print("PASS album wallpaper: \(checks) checks; lock/display selection, original cover pixels, full 2x canvas, crossfade, missing/late art and lifecycle")
    }
}

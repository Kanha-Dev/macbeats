import AppKit
import ImageIO

@main @MainActor enum ModeAssetTests {
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        func fixture(_ name: String, width: Int, height: Int, color: NSColor) throws -> URL {
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(color.cgColor); context.fill(.init(x: 0, y: 0, width: width, height: height))
            let url = directory.appendingPathComponent(name)
            let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            precondition(CGImageDestinationFinalize(destination)); return url
        }
        let large = try fixture("large.png", width: 4096, height: 2304, color: .systemBlue)
        let second = try fixture("second.png", width: 256, height: 128, color: .systemOrange)
        let theme = LockControlsTheme(style: .blueLock, primary: .white, accent: .systemBlue, secondary: .systemGreen)
        let dormant = MacBeatsLyricModeView(frame: .init(x: 0, y: 0, width: 1728, height: 1117))
        let fallbackBuilds = dormant.contentDiagnostics["fallbackBuilds"]!
        for paper in LyricModeWallpaper.allCases.filter({ $0.resourceName != nil }) {
            dormant.update(active: false, theme: theme, artwork: nil, displayScale: 2,
                presentation: .init(clockStyle: .stencil, wallpaper: paper, wallpaperURL: large),
                animated: false, externallyDriven: true)
            dormant.layoutSubtreeIfNeeded()
        }
        precondition(dormant.wallpaperLoadCount == 0 && dormant.wallpaperImageRequestCount == 0,
            "A never-visible mode must not prepare or decode wallpaper")
        precondition(dormant.clockContentUpdateCount == 0 && !dormant.clockTickRunning && !dormant.animationRunning,
            "A dormant scene must not shape its hidden clock or run visual work")
        precondition(dormant.contentDiagnostics["fallbackBuilds"] == fallbackBuilds,
            "Inactive real-image updates must not generate procedural fallback canvases")
        let views = (0..<2).map { _ in MacBeatsLyricModeView(frame: .init(x: 0, y: 0, width: 1728, height: 1117)) }
        let frozen = Date(timeIntervalSince1970: 1_800_000_000)
        func update(_ view: MacBeatsLyricModeView, url: URL?, paper: LyricModeWallpaper = .custom, clock: LyricModeClockStyle = .rounded) {
            view.clockDateOverride = frozen
            view.update(active: true, theme: theme, artwork: nil, displayScale: 2,
                presentation: .init(clockStyle: clock, wallpaper: paper, wallpaperURL: url, reservesAuthenticationArea: false), animated: false, externallyDriven: true)
            view.layoutSubtreeIfNeeded(); view.renderTransition(progress: 1, transitioning: false, reduceMotion: true)
        }
        func drain(_ condition: () -> Bool) {
            let deadline = Date(timeIntervalSinceNow: 5)
            while condition(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)) }
            precondition(!condition(), "Asynchronous wallpaper did not complete within 5 seconds")
        }
        func contents(_ node: CALayer?) -> [CGImage] {
            guard let node else { return [] }
            var images: [CGImage] = []
            if let value = node.contents, CFGetTypeID(value as CFTypeRef) == CGImage.typeID { images.append(value as! CGImage) }
            return images + (node.sublayers ?? []).flatMap { contents($0) }
        }
        func wallpaper(_ view: MacBeatsLyricModeView) -> CGImage? { contents(view.layer).first { $0.width == 4096 } }
        let began = ProcessInfo.processInfo.systemUptime
        for view in views { update(view, url: large) }
        let entryMilliseconds = (ProcessInfo.processInfo.systemUptime - began) * 1000
        precondition(views.allSatisfy { $0.wallpaperImageLoading }, "First image decode must be asynchronous")
        drain { views.contains { $0.wallpaperImageLoading } }
        let first = wallpaper(views[0])!, duplicate = wallpaper(views[1])!
        precondition(first === duplicate, "Displays must share identical decoded pixels")
        precondition(first.width == 4096 && first.height == 2304, "Full image resolution must be retained")
        precondition(views[0].contentDiagnostics["fallbackBuilds"] == fallbackBuilds,
            "Real image URLs must bypass procedural fallback generation")
        views[0].update(active: false, theme: theme, artwork: nil, displayScale: 2,
            presentation: .init(clockStyle: .rounded, wallpaper: .custom, wallpaperURL: large, reservesAuthenticationArea: false),
            animated: false, externallyDriven: true)
        views[0].renderTransition(progress: 0.45, transitioning: true)
        precondition(wallpaper(views[0]) === first && !views[0].clockTickRunning,
            "Pause/exit fade must retain full-resolution wallpaper after its clock stops")
        update(views[0], url: large)
        precondition(wallpaper(views[0]) === first && views[0].wallpaperImageRequestCount == 1,
            "Reversing a partial fade must reuse its exact wallpaper without decoding again")
        let baseline = views[0].clockContentUpdateCount
        for index in 0..<1000 {
            views[0].renderTransition(progress: Double(index % 101) / 100, transitioning: index % 101 > 0, reduceMotion: false)
            views[0].layoutSubtreeIfNeeded()
        }
        precondition(views[0].clockContentUpdateCount == baseline, "Clock geometry samples must reuse same-minute glyphs")
        for view in views { update(view, url: nil, paper: .charcoal); update(view, url: large) }
        drain { views.contains { $0.wallpaperImageLoading } }
        precondition(views.allSatisfy { $0.wallpaperImageCacheHitCount == 1 })
        precondition(wallpaper(views[0]) === first, "Warm entry must reuse the original full-resolution CGImage")
        update(views[0], url: second); update(views[0], url: nil, paper: .charcoal)
        let quietDeadline = Date(timeIntervalSinceNow: 0.15)
        while Date() < quietDeadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)) }
        precondition(contents(views[0].layer).isEmpty, "Late file decode must not overwrite a newer charcoal presentation")
        // Metadata lives on the worker and invalidates an edited file at the
        // same URL; the previous image must not be reused after replacement.
        _ = try fixture("large.png", width: 384, height: 192, color: .systemRed)
        update(views[1], url: nil, paper: .charcoal); update(views[1], url: large)
        drain { views[1].wallpaperImageLoading }
        precondition(contents(views[1].layer).contains { $0.width == 384 && $0.height == 192 })
        precondition(views[1].wallpaperImageCacheHitCount == 1)
        let fontBeforeFallback = views[0].clockFontName
        let frameBeforeFallback = views[0].targetClockFrame
        update(views[0], url: directory.appendingPathComponent("disconnected-image.png"))
        drain { views[0].wallpaperImageLoading }
        precondition(views[0].wallpaperUsingStyleFallback)
        precondition(views[0].clockFontName == fontBeforeFallback && views[0].targetClockFrame == frameBeforeFallback)
        update(views[0], url: directory.appendingPathComponent("disconnected-image.png"))
        precondition(views[0].wallpaperUsingStyleFallback, "A normal playback update must retain the native fallback")
        update(views[0], url: nil, paper: .charcoal, clock: .digital)
        precondition(views[0].clockContentUpdateCount > baseline)
        for view in views {
            view.suspendTransition()
            precondition(!view.clockTickRunning && !view.animationRunning)
            precondition(view.contentDiagnostics["prepared"] == 0 && contents(view.layer).isEmpty,
                "Fully retired scenes release their wallpaper image while keeping settings")
        }
        let latest = LyricModePresentation(clockStyle: .stencil, clockPosition: .init(x: 0.72, y: 0.62),
            wallpaper: .custom, wallpaperURL: large, reservesAuthenticationArea: false)
        views[1].update(active: false, theme: theme, artwork: nil, displayScale: 2,
            presentation: latest, animated: false, externallyDriven: true)
        let dormantRequests = views[1].wallpaperImageRequestCount
        views[1].update(active: true, theme: theme, artwork: nil, displayScale: 2,
            presentation: latest, animated: false, externallyDriven: true)
        views[1].layoutSubtreeIfNeeded()
        precondition(views[1].currentPresentation == latest && views[1].resolvedClockStyle == .stencil,
            "Dormant input changes apply before the next entry viewport is calculated")
        precondition(views[1].wallpaperImageRequestCount == dormantRequests + 1,
            "Re-entry rehydrates a retired image through the shared cache")
        views[1].update(active: false, theme: theme, artwork: nil, displayScale: 2,
            presentation: latest, animated: false, externallyDriven: true)
        views[1].renderTransition(progress: 0, transitioning: false)
        let retiredGeneration = views[1].contentRetirementCount
        let lateDeadline = Date(timeIntervalSinceNow: 0.2)
        while Date() < lateDeadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)) }
        precondition(contents(views[1].layer).isEmpty && !views[1].wallpaperImageLoading && views[1].contentRetirementCount == retiredGeneration,
            "A late image completion must not restore fully retired content")
        precondition(!NSApp.windows.contains { $0.isVisible })
        print("PASS async 4096px decode; shared multi-display CGImage; bounded exact cache and file invalidation; stale-result guard;1000 clock samples reuse glyphs; teardown. Entry scheduling \(String(format: "%.2f", entryMilliseconds))ms (not compositor FPS).")
    }
}

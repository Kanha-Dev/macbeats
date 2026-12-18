import AppKit
import SwiftUI
import CryptoKit
import ImageIO
import Darwin

@MainActor private final class AppThemeFixtureWindow: NSWindow {
    override var isVisible: Bool { true }
    override var occlusionState: NSWindow.OcclusionState { [] }
}

@MainActor private final class AppThemeActivationCounter { var value = 0 }

@main enum AppThemeTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        defer { NSApp.appearance = nil }
        let suite = "MacBeatsAppThemes.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        // Saved values for retired options remain harmless compatibility data.
        defaults.set(false, forKey: "macBeatsBlueLockPortraitSketch")
        defaults.set("Web shot", forKey: "macBeatsSpiderSidebarEffect")
        defaults.set("cinematic", forKey: "macBeatsSpiderWebVariant")
        defaults.set("power", forKey: "macBeatsHinataSpikeVariant")
        defaults.set("future-puzzles", forKey: "macBeatsBlueLockPuzzleVariant")
        precondition(BeatsSportsClickArtwork.hinataProfile.duration == 1.05 && BeatsSportsClickArtwork.hinataProfile.contact == 0.46)
        precondition(settings.originalAppearance == .system && settings.appThemeMotionEnabled)
        for appearance in BeatsOriginalAppearance.allCases {
            settings.originalAppearance = appearance
            precondition(AppSettings(defaults: defaults).originalAppearance == appearance)
        }
        settings.originalAppearance = .system
        settings.appThemeMotionEnabled = false
        precondition(!AppSettings(defaults: defaults).appThemeMotionEnabled)
        settings.appThemeMotionEnabled = true
        precondition(settings.appTheme == .original && MacBeatsAppTheme.allCases.count == 9 && !MacBeatsAppTheme.allCases.contains(.jjk))
        defaults.set("JJK", forKey: "macBeatsAppTheme")
        precondition(settings.appTheme == .visual, "Retired JJK theme migrates to Visual")
        settings.style = .constellation; settings.lockStyle = .spiderVerse
        settings.lyricModeWallpaper = .blueLockNoirPaint; settings.lyricModeClockStyle = .alchemy
        settings.lockFontScale = 1.25; settings.timingOffset = 0.3
        settings.primary = .systemPink; settings.lockPrimary = .systemOrange
        let originalPrimary = settings.primary, originalLockPrimary = settings.lockPrimary
        let retainedNativeForeground = MacBeatsAppTheme.original.palette.onAccent
        var retainedForegroundColors: [String] = []
        for name in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                precondition(contrast(retainedNativeForeground, MacBeatsAppTheme.original.palette.accent) >= 4.5,
                    "Retained native on-accent color must continue resolving for the current appearance")
                retainedForegroundColors.append(hex(retainedNativeForeground))
            }
        }
        precondition(retainedForegroundColors[0] == retainedForegroundColors[2] && retainedForegroundColors[0] != retainedForegroundColors[1],
            "Native on-accent dynamic color must follow Aqua → DarkAqua → Aqua without rebuilding the palette")
        var paletteResults: [[String: Any]] = []
        for theme in MacBeatsAppTheme.allCases {
            settings.appTheme = theme
            precondition(AppSettings(defaults: defaults).appTheme == theme)
            precondition(settings.style == .constellation && settings.lockStyle == .spiderVerse && settings.lockFontScale == 1.25)
            precondition(settings.lyricModeWallpaper == .blueLockNoirPaint && settings.lyricModeClockStyle == .alchemy && settings.timingOffset == 0.3)
            precondition(settings.primary == originalPrimary && settings.lockPrimary == originalLockPrimary, "app palettes cannot recolor lyric profiles")
            precondition(theme.design.features.count == 6, "each saved design retains its six original features")
            let appearances: [NSAppearance.Name] = theme == .original ? [.aqua, .darkAqua] : [theme.prefersLightInterface ? .aqua : .darkAqua]
            for appearanceName in appearances {
                let appearance = NSAppearance(named: appearanceName)!
                var row: [String: Any] = [:]
                appearance.performAsCurrentDrawingAppearance {
                    let p = theme.palette
                    let labelBackgrounds = [p.card,p.sidebar,p.top,p.bottom,
                        blend(p.accent, alpha:0.06, over:p.card)]
                    let backgrounds = labelBackgrounds + [
                        blend(p.accent, alpha:0.18, over:p.card),
                        blend(p.selected, alpha:p.selected.alphaComponent*1.3, over:p.sidebar)]
                    for background in backgrounds {
                        // Brighter requested surfaces use normal-text AA;
                        // retain the existing AAA regression guard for themes
                        // that remain intentionally dark. Ratios are recorded.
                        let minimum: Double = [.original, .fullmetalAlchemist, .visual, .superman, .naruto].contains(theme) ? 4.5 : 7
                        precondition(contrast(p.text,background) >= minimum, "\(theme.rawValue)/\(appearanceName): primary text must remain readable")
                    }
                    let mutedBackgrounds = labelBackgrounds + [blend(.white,alpha:0.06,over:p.top)]
                    for background in mutedBackgrounds {
                        precondition(contrast(p.muted,background) >= 4.5, "\(theme.rawValue)/\(appearanceName): secondary text must remain readable")
                    }
                    for background in labelBackgrounds {
                        precondition(contrast(p.accent,background) >= 4.5, "\(theme.rawValue)/\(appearanceName): accent labels must remain readable")
                        // Original's secondary semantic color appears only in
                        // decorative miniatures, borders and swatches; all
                        // readable secondary labels use p.muted above.
                        if theme != .original {
                            precondition(contrast(p.secondary,background) >= 4.5, "\(theme.rawValue)/\(appearanceName): secondary marks must remain readable")
                        }
                    }
                    var sceneContrast: [Double] = []
                    if let ink = theme.sceneInk {
                        for background in [ink.top, ink.bottom,
                            blend(ink.top, alpha: 0.88, over: p.top),
                            blend(ink.bottom, alpha: 0.95, over: p.bottom)] {
                            for foreground in [ink.text, ink.muted, ink.accent] {
                                let ratio = contrast(foreground, background)
                                precondition(ratio >= 4.5, "Ink reading panel labels must remain readable")
                                sceneContrast.append(ratio)
                            }
                        }
                    }
                    row = ["theme":theme.rawValue,"appearance":appearanceName.rawValue,"colors":["top":hex(p.top),"bottom":hex(p.bottom),"sidebar":hex(p.sidebar),"card":hex(p.card),"accent":hex(p.accent),"secondary":hex(p.secondary),"text":hex(p.text),"muted":hex(p.muted)],"minimumPrimaryContrast":backgrounds.map{contrast(p.text,$0)}.min()!,"minimumSecondaryTextContrast":mutedBackgrounds.map{contrast(p.muted,$0)}.min()!,"sixFeatures":theme.design.features,"inkReadingSurfaceContrast":sceneContrast]
                }
                paletteResults.append(row)
            }
        }

        var pairs: [[String: Any]] = []
        let themes = MacBeatsAppTheme.allCases
        for a in themes.indices { for b in themes.indices where b > a {
            let distance = paletteDistance(themes[a].palette,themes[b].palette)
            // A multi-swatch CIELAB separation, independent of titles or motifs.
            // This is a regression guard, not a color-vision accessibility claim.
            precondition(distance >= 20,"\(themes[a].rawValue)/\(themes[b].rawValue) palettes became too similar")
            pairs.append(["themes":[themes[a].rawValue,themes[b].rawValue],"sixSwatchRMSDeltaE76":distance])
        }}
        let spider = MacBeatsAppTheme.spiderman.palette
        precondition(luminance(spider.sidebar) < 0.002 && luminance(spider.card) < 0.008, "Spiderman panels must remain genuinely near-black")
        let red=spider.accent.usingColorSpace(.sRGB)!, blue=spider.secondary.usingColorSpace(.sRGB)!
        precondition(red.redComponent > 0.95 && red.greenComponent < 0.3 && blue.blueComponent > 0.95 && blue.redComponent < 0.4, "Spiderman must use vivid crimson and cobalt rather than pastel rose")
        defaults.set("unknown-theme-from-a-future-version", forKey: "macBeatsAppTheme")
        precondition(settings.appTheme == .original)
        settings.appTheme = .superman; settings.apply(.pinkFisheye)
        precondition(settings.appTheme == .superman, "lyric presets must not overwrite the app theme")
        settings.restoreLockScreenSetup()
        precondition(settings.appTheme == .superman, "wallpaper restore must not overwrite the app theme")
        let paintFiles = LyricModeWallpaper.allCases.compactMap(\.resourceName)
        precondition(paintFiles.count == 14 && Set(paintFiles).count == 14
            && LyricModeWallpaper.allCases.filter { !$0.isStyleScene }.count == 17
            && LyricModeWallpaper.allCases.filter { $0.sceneStyle != nil }.count == 17
            && LyricModeWallpaper.allCases.count == 35,
            "Fourteen actual paints and seventeen legacy choices remain alongside seventeen scenes plus Match lyrics")
        for file in paintFiles {
            let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/\(file).png")
            precondition(FileManager.default.fileExists(atPath:url.path), "missing real generated asset: \(file)")
            precondition(NSImage(contentsOf: url) != nil, "paint must decode: \(file)")
        }
        print("PASS theme settings:9 choices, JJK retirement, default/future fallback, persistence, lyric/preset/wallpaper isolation;14 actual paint assets/17 legacy+18 style wallpaper choices; measured primary/secondary/control contrast")

        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/app-theme-tests")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let source = LiveLyricsPresentation()
        let controller = MacBeatsWindowController(settings:settings,livePresentation:source,control:{_ in},audioAccess:{},setup:{},connect:{},retry:{},importLyrics:{})
        controller.model.navigate(to:.settings)
        let original = controller.window!
        let window = AppThemeFixtureWindow(contentRect:NSRect(x:-10000,y:-10000,width:1120,height:790),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView = original.contentView
        defer { window.close(); original.close() }
        window.appearance = NSAppearance(named: .darkAqua)
        let host = window.contentView!
        var rasters = Set<String>(), shellImages: [NSBitmapImageRep] = []
        for theme in MacBeatsAppTheme.allCases {
            controller.model.binding(\.appTheme).wrappedValue = theme
            host.layoutSubtreeIfNeeded(); RunLoop.main.run(until:Date().addingTimeInterval(0.36)); host.layoutSubtreeIfNeeded()
            let motionLayers = descendants(host).compactMap { $0 as? BeatsThemeMotionView }
            precondition(motionLayers.count == 1 && motionLayers[0].theme == theme, "The full shell has one bounded theme-motion layer")
            let image = try snapshot(host,to:output.appendingPathComponent("app-theme-\(theme.rawValue.replacingOccurrences(of:" ",with:"-"))-2x.png"))
            precondition(image.pixelsWide >= 2200 && image.pixelsHigh >= 1500, "actual hosted theme must retain Retina dimensions")
            let nav = descendants(host).first { $0.identifier?.rawValue == "workspace-navigation-boundary" }!
            let region = nav.convert(nav.bounds, to: host)
            let pixelY = host.isFlipped ? region.minY : host.bounds.height - region.maxY
            let sample = image.colorAt(x:Int((region.minX+8)*2),y:Int((pixelY+8)*2))!.usingColorSpace(.sRGB)!
            let expected = theme.palette.sidebar.usingColorSpace(.sRGB)!
            if theme == .haikyuu {
                // The requested sidebar is the same real charcoal painting,
                // so a flat palette-pixel assertion would reject the feature.
                let painted = (2...18).map { image.colorAt(x: Int((region.minX + region.width * CGFloat($0) / 20)*2), y: Int((pixelY+8)*2))!.usingColorSpace(.sRGB)! }
                let tones = painted.map(luminance)
                precondition(tones.max()! < 0.08 && tones.max()! - tones.min()! > 0.005,
                    "Haikyuu sidebar must carry visible dark charcoal pigment")
                for pixel in painted {
                    precondition(contrast(theme.palette.text, pixel) >= 7 && contrast(theme.palette.muted, pixel) >= 4.5,
                        "Haikyuu sidebar labels must remain readable over the actual painting")
                }
            } else if theme != .original {
                precondition(abs(sample.redComponent-expected.redComponent)<0.05 && abs(sample.greenComponent-expected.greenComponent)<0.05 && abs(sample.blueComponent-expected.blueComponent)<0.05,
                    "\(theme.rawValue): hosted sidebar must actually follow the setting")
            } else {
                precondition(luminance(sample) < 0.2, "Native dark material must resolve to a dark sidebar")
            }
            rasters.insert(SHA256.hash(data:image.representation(using:.png,properties:[:])!).map{String(format:"%02x",$0)}.joined())
            shellImages.append(image)
        }
        precondition(rasters.count == 9, "all app themes must produce distinct actual native UI rasters")
        try contactSheet(shellImages,to:output.appendingPathComponent("app-theme-shells-contact.png"))
        controller.model.binding(\.appTheme).wrappedValue = .blueLock
        controller.model.navigate(to: .settings, settings: .appAppearance)
        host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.12)); host.layoutSubtreeIfNeeded()
        let nativeThemeControls = descendants(host).compactMap { $0.identifier?.rawValue }
        precondition(nativeThemeControls.contains("app-theme-hit-Original"), "The native theme-gallery control positive check is present")
        precondition(!nativeThemeControls.contains(where: { $0.hasPrefix("blue-lock-art-") || $0.hasPrefix("spiderman-effect-") }),
            "Retired artwork/effect choices must not remain as hidden native controls")
        let motion = descendants(host).compactMap { $0 as? BeatsThemeMotionView }
        precondition(motion.count == 1, "Portrait theme retains one existing motion layer")
        motion[0].render(at: 1.7)
        try snapshot(host, to: output.appendingPathComponent("blue-lock-portrait-only-2x.png"))
        let artWindow = AppThemeFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 720, height: 420), styleMask: [.borderless], backing: .buffered, defer: false)
        defer { artWindow.close() }
        var retiredPreferenceHashes: [String] = []
        for oldValue in [false, true, false] {
            defaults.set(oldValue, forKey: "macBeatsBlueLockPortraitSketch")
            let art = NSHostingView(rootView: BeatsThemeBackdrop(theme: .blueLock).frame(width: 720, height: 420))
            artWindow.contentView = art; art.setFrameSize(.init(width: 720, height: 420)); art.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08)); art.layoutSubtreeIfNeeded()
            let image = try snapshot(art, to: output.appendingPathComponent("blue-lock-retired-setting-\(oldValue)-2x.png"))
            retiredPreferenceHashes.append(SHA256.hash(data: image.representation(using: .png, properties: [:])!).map { String(format: "%02x", $0) }.joined())
        }
        precondition(Set(retiredPreferenceHashes).count == 1, "Every former Blue Lock setting now renders the same portrait scene")
        let presentationReport: [String: Any] = ["passed": true, "blueLock": "Portrait sketch only",
            "spiderman": "Snap only", "retiredChoiceControlsRemoved": true,
            "retiredPortraitPreferenceHashes": retiredPreferenceHashes, "oneMotionLayer": true,
            "scope": "Actual root scene and cached Blue Lock background pixels with former saved values. The retired Spider/Web-shot controls remain absent; five spike treatments and the sole Ego drift presentation are tested separately. No installed preference changed."]
        try JSONSerialization.data(withJSONObject: presentationReport, options: [.prettyPrinted,.sortedKeys]).write(to: output.appendingPathComponent("single-presentation-verification.json"))
        let lyricStyleBeforeMotion = settings.style, lockStyleBeforeMotion = settings.lockStyle
        controller.model.binding(\.appThemeMotionEnabled).wrappedValue = false
        host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
        precondition(descendants(host).compactMap { $0 as? BeatsThemeMotionView }.allSatisfy { !$0.enabled && !$0.animationRunning })
        precondition(settings.style == lyricStyleBeforeMotion && settings.lockStyle == lockStyleBeforeMotion, "Theme motion is isolated from lyric profiles")
        controller.model.binding(\.appThemeMotionEnabled).wrappedValue = true
        var retainedProgressLabel: NSColor?
        var nativeAppearanceResults: [[String: Any]] = []
        controller.model.binding(\.appTheme).wrappedValue = .original
        controller.update(.init(title: "Across the skyline · 夜空の向こう", artist: "Mac Beats · Original preview", position: 86, duration: 215, paused: true, isConnected: true, sourceLabel: "Exact word by word sync · Native fixture", trackIdentifier: "original-appearance-fixture"))
        controller.model.navigate(to: .listen)
        for appearance in [BeatsOriginalAppearance.light, .dark] {
            controller.model.binding(\.originalAppearance).wrappedValue = appearance
            host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15)); host.layoutSubtreeIfNeeded()
            guard let progressView = descendants(host).compactMap({ $0 as? BeatsSongProgressView }).first else { preconditionFailure("Now Playing must expose native song progress") }
            precondition(progressView.elapsed.stringValue == "1:26" && progressView.duration.stringValue == "3:35")
            retainedProgressLabel = retainedProgressLabel ?? progressView.elapsed.textColor
            precondition(window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == (appearance == .light ? .aqua : .darkAqua), "Original appearance must apply to the reparented native window immediately")
            precondition(!progressView.animationRunning, "Paused original scene leaves progress clock stopped")
            let native = NSAppearance(named: appearance == .light ? .aqua : .darkAqua)!
            var labelContrast = 0.0, fillContrast = 0.0
            native.performAsCurrentDrawingAppearance {
                labelContrast = min(contrast(progressView.elapsed.textColor!, settings.appTheme.palette.card), contrast(progressView.duration.textColor!, settings.appTheme.palette.card))
                precondition(contrast(retainedProgressLabel!, settings.appTheme.palette.card) >= 4.5, "Existing native progress label color must remain dynamic after appearance changes")
                fillContrast = contrast(progressView.progress.accent, settings.appTheme.palette.card)
            }
            precondition(labelContrast >= 4.5, "Original \(appearance.rawValue) native progress labels must be readable")
            precondition(fillContrast >= 3, "Original \(appearance.rawValue) active progress fill must be distinguishable")
            try snapshot(host, to: output.appendingPathComponent("original-\(appearance.rawValue.lowercased())-now-playing-native-progress-2x.png"))
            nativeAppearanceResults.append(["appearance": appearance.rawValue, "elapsed": progressView.elapsed.stringValue, "duration": progressView.duration.stringValue, "minimumProgressLabelContrast": labelContrast, "activeProgressContrast": fillContrast])
        }
        controller.model.binding(\.originalAppearance).wrappedValue = .system
        controller.model.navigate(to:.settings,settings:.appAppearance)
        controller.model.binding(\.appTheme).wrappedValue = .spiderman
        host.layoutSubtreeIfNeeded(); RunLoop.main.run(until:Date().addingTimeInterval(0.36)); host.layoutSubtreeIfNeeded()
        precondition(!descendants(host).contains { $0.identifier?.rawValue.hasPrefix("spiderman-effect-") == true },
            "The retired Spider/Web-shot selector stays removed")
        precondition(controller.model.page == .settings && controller.model.settingsSection == .appAppearance)
        precondition(settings.appTheme == .spiderman && AppSettings(defaults:defaults).appTheme == .spiderman)
        let motionChoiceResults = try verifyFixedThemeMotion(controller: controller, settings: settings, defaults: defaults,
            host: host, window: window, output: output)
        try snapshot(host,to:output.appendingPathComponent("app-theme-selector-2x.png"))
        window.setContentSize(NSSize(width:980,height:700))
        host.layoutSubtreeIfNeeded(); RunLoop.main.run(until:Date().addingTimeInterval(0.36)); host.layoutSubtreeIfNeeded()
        let minimum = try snapshot(host,to:output.appendingPathComponent("app-theme-minimum-window-2x.png"))
        var shortcutInk = 0
        for y in (minimum.pixelsHigh-185)..<(minimum.pixelsHigh-105) {
            for x in 90..<420 {
                if let pixel = minimum.colorAt(x:x,y:y)?.usingColorSpace(.sRGB), min(pixel.redComponent,pixel.greenComponent,pixel.blueComponent) > 0.6 { shortcutInk += 1 }
            }
        }
        precondition(shortcutInk > 150, "selected theme label must actually render in the sidebar shortcut at minimum window size")
        // The real production picker, with all nine native cards in one frame.
        window.setContentSize(NSSize(width:1120,height:790))
        let picker = NSHostingView(rootView:BeatsAppThemePicker(selection:.constant(.spiderman)).padding(24).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(BeatsThemeBackdrop(theme:.original)).preferredColorScheme(.dark))
        window.contentView=picker
        picker.layoutSubtreeIfNeeded();RunLoop.main.run(until:Date().addingTimeInterval(0.36));picker.layoutSubtreeIfNeeded()
        precondition(descendants(picker).compactMap { $0 as? BeatsThemeMotionView }.isEmpty, "Nine theme thumbnails must not create nine motion layers or clocks")
        try snapshot(picker,to:output.appendingPathComponent("app-theme-native-grid-2x.png"))
        let report: [String: Any] = ["passed":true,"nativeOriginalProgress":nativeAppearanceResults,"themeMotionChoices":motionChoiceResults,"themes":paletteResults,"palettePairs":pairs,"distinctActualShellRasters":rasters.count,"nativeGridCards":9,"nativeScale":2,"productionPreferencesChanged":false,"existingMotionLayerCountPreserved":true,"sourceColorScope":"App shell only; isolated preference suite proves lyric colors, clock and wallpaper are preserved.","measurementScope":"WCAG contrast on resolved Aqua/DarkAqua Original and themed base/blended card, pressed button and selected navigation surfaces; Original vibrancy is sampled separately rather than required to equal an opaque hex; CIELAB RMS of six palette swatches is a regression metric, not user testing or a color-vision guarantee."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("palette-verification.json"))
        print("PASS hosted themes:9 distinct2x shells; sole Whip and Ego drift inspector labels, removed selectors, ignored retired values, inert anchors and quiet appearance work; minimum-window shortcut pixels. Generic SwiftUI sidebar input and compositor motion remain separate live checks. Artifacts: \(output.path)")
    }
    @MainActor static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    @MainActor static func settle(_ view: NSView) {
        view.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.08)); view.layoutSubtreeIfNeeded()
    }
    @MainActor static func verifyFixedThemeMotion(controller: MacBeatsWindowController, settings: AppSettings, defaults: UserDefaults,
                                                    host: NSView, window: NSWindow, output: URL) throws -> [String: Any] {
        let priorMotion = settings.appThemeMotionEnabled
        controller.model.binding(\.appThemeMotionEnabled).wrappedValue = false
        defer { controller.model.binding(\.appThemeMotionEnabled).wrappedValue = priorMotion }
        controller.model.showsLivePreview = true; settle(host)
        let profiles = [settings.style.rawValue, settings.lockStyle.rawValue, settings.lyricModeClockStyle.rawValue, settings.lyricModeWallpaper.rawValue]
        let counter = AppThemeActivationCounter()
        let observer = NotificationCenter.default.addObserver(forName: BeatsThemeActivation.notification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { counter.value += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        var allRows: [[String: Any]] = []
        controller.model.binding(\.appTheme).wrappedValue = .haikyuu
        controller.model.navigate(to: .settings, settings: .appAppearance); settle(host)
        let profile = BeatsSportsClickArtwork.hinataProfile, pose = BeatsSidebarReaction.pose(theme: .haikyuu)
        precondition(profile.duration == 1.05 && profile.contact == 0.46 && profile.recoveryDelay == 0.10
            && pose.scale == profile.scale && pose.offset == profile.offset && pose.pitch == profile.pitch)
        let revision = settings.presentationRevision
        for old in ["reference", "whip", "hangTime", "power", "cinematic", "future-spike"] {
            defaults.set(old, forKey: "macBeatsHinataSpikeVariant"); settle(host)
            precondition(settings.presentationRevision == revision && BeatsThemeActivationView.duration(for: .haikyuu) == 1.05,
                "A retired stored value cannot restore an old renderer or refresh settings")
        }
        let views = descendants(host)
        precondition(!views.contains { $0.identifier?.rawValue.hasPrefix("hinata-spike-") == true }, "The retired Hinata picker is absent")
        precondition(!views.contains { String(reflecting: type(of: $0)).contains("BeatsHinataChoicePreviewView") }, "Unused preview nodes are absent")
        let anchors = views.compactMap { $0.identifier?.rawValue }.filter { $0 == "beats-action-anchor" }
        precondition(anchors.count == 8, "All eight inert sidebar anchors remain")
        let overlays = views.compactMap { $0 as? BeatsThemeActivationView }, motions = views.compactMap { $0 as? BeatsThemeMotionView }
        precondition(overlays.count == 1 && motions.count == 1 && !overlays[0].animationRunning && !motions[0].animationRunning)
        precondition(counter.value == 0 && overlays[0].activationCount == 0)
        precondition(profiles == [settings.style.rawValue, settings.lockStyle.rawValue, settings.lyricModeClockStyle.rawValue, settings.lyricModeWallpaper.rawValue])
        for scroll in views.compactMap({ $0 as? NSScrollView }) where scroll.convert(scroll.bounds, to: host).midX > host.bounds.maxX - BeatsAppLayout.railWidth {
            scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView)
        }
        settle(host)
        let image = try snapshot(host, to: output.appendingPathComponent("hinata-whip-only-root-2x.png"))
        let width = min(image.pixelsWide, Int(BeatsAppLayout.railWidth * 2))
        let whipRail = image.cgImage!.cropping(to: .init(x: image.pixelsWide-width, y: 0, width: width, height: image.pixelsHigh))!
        var whipOCR: [String: Any] = [:]
        let text = try recognizedText(in: whipRail, artifacts: output.appendingPathComponent("whip-ocr"), diagnostics: &whipOCR)
        precondition(text.joined(separator: " ").lowercased().contains("whip spike"), "Actual inspector must identify Whip spike: \(text)")
        allRows.append(["theme": "Haikyuu", "soleStyle": "Whip spike", "nativePickerCount": 0, "retiredStoredValuesIgnored": true,
            "inertSidebarAnchors": anchors.count, "inspectorText": text, "ocrExecution": whipOCR])
        controller.model.binding(\.appTheme).wrappedValue = .blueLock
        controller.model.navigate(to: .settings, settings: .appAppearance); settle(host)
        precondition(controller.model.showsLivePreview && controller.model.page == .settings
            && controller.model.settingsSection == .appAppearance && settings.appTheme == .blueLock,
            "The Ego drift check requires the actual Blue Lock app-theme inspector to be mounted")
        precondition(!descendants(host).contains { $0.identifier?.rawValue.hasPrefix("blue-lock-puzzles-") == true },
            "Blue Lock has one Ego drift presentation and no variant gallery")
        let labels = accessibleStrings(host)
        let egoImage = try snapshot(host, to: output.appendingPathComponent("blue-lock-ego-drift-only-root-2x.png"))
        let railWidth = min(egoImage.pixelsWide, Int(BeatsAppLayout.railWidth * 2))
        let rail = egoImage.cgImage!.cropping(to: .init(x: egoImage.pixelsWide - railWidth, y: 0, width: railWidth, height: egoImage.pixelsHigh))!
        // Offscreen NSHostingView exposes our native cards through AX, but it
        // need not expose SwiftUI's static Text facts. Check those rendered
        // pixels instead of mistaking an absent AX proxy for absent UI.
        var egoOCR: [String: Any] = [:]
        let renderedInspectorText = try recognizedText(in: rail, artifacts: output.appendingPathComponent("ego-ocr"), diagnostics: &egoOCR)
        precondition(renderedInspectorText.joined(separator: " ").lowercased().contains("ego drift"),
            "The rendered inspector must identify Ego drift. Recognized text: \(renderedInspectorText)")
        controller.model.binding(\.appTheme).wrappedValue = .spiderman; settle(host)
        precondition(!descendants(host).contains { $0.identifier?.rawValue.hasPrefix("spider-web-") == true })
        let report: [String: Any] = ["passed": true, "spiderman": "Snap only", "defaults": ["hinata": "Whip spike", "puzzles": "Ego drift"],
            "retiredHinataValuesIgnored": true, "removedPickerVerified": true, "themes": allRows,
            "egoDriftInspector": ["livePreviewEnabled": true, "renderedText": renderedInspectorText,
                "verification": "Vision OCR of actual 2x right-rail pixels", "ocrExecution": egoOCR, "staticLabelAvailableThroughOffscreenAX": labels.contains { $0.contains("Ego drift") }] as [String: Any],
            "sidebarNotificationsFromGallery": counter.value, "staticPickerMotionOrActivationLayers": 0, "lyricProfilesPreserved": true,
            "scope": "Actual full-root native Whip inspector label, absent picker/preview nodes, ignored legacy values, eight inert anchors and quiet appearance work. Blue Lock has no selectable puzzle variants and uses Ego drift only. Native live choreography and installed compositor remain separate checks."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("theme-motion-choices-verification.json"))
        return report
    }
    static func recognizedText(in image: CGImage, artifacts: URL, diagnostics: inout [String: Any]) throws -> [String] {
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        let input = artifacts.appendingPathComponent("input.png")
        guard let destination = CGImageDestinationCreateWithURL(input as CFURL, "public.png" as CFString, 1, nil) else {
            throw ocrFailure("Cannot encode OCR input")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination),
              let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil),
              decoded.width == image.width && decoded.height == image.height,
              try ocrPixelDigest(decoded) == ocrPixelDigest(image) else { throw ocrFailure("OCR PNG must preserve every rendered pixel") }
        guard let helperPath = ProcessInfo.processInfo.environment["MAC_BEATS_THEME_OCR_HELPER"],
              FileManager.default.isExecutableFile(atPath: helperPath) else { throw ocrFailure("Pure OCR helper is unavailable") }
        let helper = URL(fileURLWithPath: helperPath)
        let inputHash = SHA256.hash(data: try Data(contentsOf: input)).map { String(format: "%02x", $0) }.joined()
        let pixelHash = try ocrPixelDigest(image)
        let first = try ocrChild(helper: helper, image: input, revision: "default", artifacts: artifacts,
            expectedInputHash: inputHash, expectedPixelHash: pixelHash)
        diagnostics = ["isolation": "UI preferences isolated; fresh normal-home OCR child per revision",
            "parentCFHomeIsolated": ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil,
            "inputSHA256": inputHash, "inputPixelsSHA256": pixelHash, "attempts": [first], "usedRevision": first["usedRevision"]!]
        if first["status"] as? String == "success" { return first["text"] as? [String] ?? [] }
        guard first["status"] as? String == "executionError", first["usedRevision"] as? Int == 3,
              (first["supportedRevisions"] as? [Int])?.contains(2) == true else {
            throw ocrFailure("Default OCR failed without an advertised fallback: \(first)")
        }
        // A failed model can poison its process. Use a fresh child for the
        // advertised accurate English revision, on the identical lossless PNG.
        let second = try ocrChild(helper: helper, image: input, revision: "2", artifacts: artifacts,
            expectedInputHash: inputHash, expectedPixelHash: pixelHash)
        diagnostics["attempts"] = [first, second]
        diagnostics["usedRevision"] = second["usedRevision"]
        guard second["status"] as? String == "success" else { throw ocrFailure("Accurate revision 2 OCR failed: \(second)") }
        return second["text"] as? [String] ?? []
    }
    static func ocrChild(helper: URL, image: URL, revision: String, artifacts: URL,
                         expectedInputHash: String, expectedPixelHash: String) throws -> [String: Any] {
        let report = artifacts.appendingPathComponent("revision-" + revision + ".json")
        let log = artifacts.appendingPathComponent("revision-" + revision + ".log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = helper
        process.arguments = [image.path, revision, report.path]
        var environment = ProcessInfo.processInfo.environment
        environment.removeValue(forKey: "CFFIXED_USER_HOME")
        process.environment = environment
        process.standardOutput = handle; process.standardError = handle
        try process.run()
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while process.isRunning && ProcessInfo.processInfo.systemUptime < deadline { Thread.sleep(forTimeInterval: 0.01) }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL); process.waitUntilExit()
            throw ocrFailure("OCR child exceeded its 30-second deadline (revision \(revision)); diagnostics: \(report.path)")
        }
        process.waitUntilExit()
        guard process.terminationReason == .exit && process.terminationStatus == 0,
              let result = try JSONSerialization.jsonObject(with: Data(contentsOf: report)) as? [String: Any],
              result["inputSHA256"] as? String == expectedInputHash,
              result["inputPixelsSHA256"] as? String == expectedPixelHash,
              result["cfFixedUserHome"] as? String == "unset",
              result["recognitionLevel"] as? String == "accurate",
              result["recognitionLanguages"] as? [String] == ["en-US"],
              result["usesLanguageCorrection"] as? Bool == false else { throw ocrFailure("OCR child or exact-input validation failed (revision \(revision))") }
        return result
    }
    static func ocrPixelDigest(_ image: CGImage) throws -> String {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(data: nil,
            width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            let bytes = context.data else { throw ocrFailure("Cannot verify exact OCR pixels") }
        context.setBlendMode(.copy); context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return SHA256.hash(data: Data(bytes: bytes, count: context.bytesPerRow * context.height)).map { String(format: "%02x", $0) }.joined()
    }
    static func ocrFailure(_ text: String) -> NSError { NSError(domain: "MacBeatsThemeOCR", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
    @MainActor static func accessibleStrings(_ root: Any) -> [String] {
        var visited = Set<ObjectIdentifier>(), strings: [String] = []
        func visit(_ value: Any, depth: Int) {
            guard depth < 24, visited.insert(ObjectIdentifier(value as AnyObject)).inserted else { return }
            if let node = value as? any NSAccessibilityProtocol {
                strings += [node.accessibilityLabel(), node.accessibilityTitle(), node.accessibilityValue() as? String].compactMap { $0 }
                for child in node.accessibilityChildren() ?? [] { visit(child, depth: depth + 1) }
            }
            if let view = value as? NSView { for child in view.subviews { visit(child, depth: depth + 1) } }
        }
        visit(root, depth: 0)
        return strings
    }
    @MainActor static func blend(_ foreground:NSColor,alpha:CGFloat,over background:NSColor)->NSColor {
        let f=foreground.usingColorSpace(.sRGB)!,b=background.usingColorSpace(.sRGB)!
        return NSColor(srgbRed:f.redComponent*alpha+b.redComponent*(1-alpha),green:f.greenComponent*alpha+b.greenComponent*(1-alpha),blue:f.blueComponent*alpha+b.blueComponent*(1-alpha),alpha:1)
    }
    @MainActor static func hex(_ color:NSColor)->String {
        let c=color.usingColorSpace(.sRGB)!
        return String(format:"#%02X%02X%02X",Int((c.redComponent*255).rounded()),Int((c.greenComponent*255).rounded()),Int((c.blueComponent*255).rounded()))
    }
    @MainActor static func luminance(_ color:NSColor)->Double {
        let rgb=color.usingColorSpace(.sRGB)!
        func linear(_ x:CGFloat)->Double {let v=Double(x);return v<=0.04045 ? v/12.92 : pow((v+0.055)/1.055,2.4)}
        return 0.2126*linear(rgb.redComponent)+0.7152*linear(rgb.greenComponent)+0.0722*linear(rgb.blueComponent)
    }
    @MainActor static func paletteDistance(_ a:BeatsAppPalette,_ b:BeatsAppPalette)->Double {
        func lab(_ color:NSColor)->[Double] {
            let rgb=color.usingColorSpace(.sRGB)!
            func linear(_ x:CGFloat)->Double {let v=Double(x);return v<=0.04045 ? v/12.92 : pow((v+0.055)/1.055,2.4)}
            let r=linear(rgb.redComponent),g=linear(rgb.greenComponent),b=linear(rgb.blueComponent)
            func f(_ t:Double)->Double {t>216.0/24389 ? cbrt(t) : t*841/108+4.0/29}
            let x=f((r*0.4124564+g*0.3575761+b*0.1804375)/0.95047)
            let y=f(r*0.2126729+g*0.7151522+b*0.0721750)
            let z=f((r*0.0193339+g*0.1191920+b*0.9503041)/1.08883)
            return [116*y-16,500*(x-y),200*(y-z)]
        }
        let left=[a.top,a.bottom,a.sidebar,a.card,a.accent,a.secondary].map(lab)
        let right=[b.top,b.bottom,b.sidebar,b.card,b.accent,b.secondary].map(lab)
        let squared=zip(left,right).map {l,r in zip(l,r).reduce(0.0) {$0+pow($1.0-$1.1,2)}}.reduce(0,+)
        return sqrt(squared/6)
    }
    @MainActor static func contactSheet(_ images:[NSBitmapImageRep],to url:URL)throws {
        let cell=NSSize(width:560,height:395),size=NSSize(width:1680,height:1185)
        let image=NSImage(size:size);image.lockFocus();NSColor.black.setFill();NSRect(origin:.zero,size:size).fill()
        for (index,bitmap) in images.enumerated() {let tile=NSImage(size:bitmap.size);tile.addRepresentation(bitmap);tile.draw(in:NSRect(x:CGFloat(index%3)*cell.width,y:size.height-CGFloat(index/3+1)*cell.height,width:cell.width,height:cell.height))}
        image.unlockFocus();let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!;try bitmap.representation(using:.png,properties:[:])!.write(to:url)
    }
    @MainActor static func contrast(_ foreground:NSColor,_ background:NSColor)->Double {
        let resolved = blend(foreground,alpha:foreground.alphaComponent,over:background)
        let a=luminance(resolved),b=luminance(background)
        return (max(a,b)+0.05)/(min(a,b)+0.05)
    }
    @discardableResult @MainActor static func snapshot(_ view:NSView,to url:URL)throws->NSBitmapImageRep {
        let size=view.bounds.size
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*2),pixelsHigh:Int(size.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        image.size=size; view.cacheDisplay(in:view.bounds,to:image)
        try image.representation(using:.png,properties:[:])!.write(to:url)
        return image
    }
}

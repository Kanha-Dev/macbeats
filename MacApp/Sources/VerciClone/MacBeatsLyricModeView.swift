import AppKit
import CoreText
import ImageIO
import QuartzCore

struct LyricModePresentation: Equatable {
    var clockStyle: LyricModeClockStyle = .automatic
    /// Normalized center of the entire clock block, using bottom-left coordinates.
    var clockPosition = NSPoint(x: 0.18, y: 0.84)
    var wallpaper: LyricModeWallpaper = .blackPaint
    var wallpaperURL: URL? = nil
    var reservesAuthenticationArea = true
    var wallpaperDesignVariant: Int = 0
}

enum LockLyricLayout {
    /// Regions use normalized AppKit coordinates, with the origin at bottom left.
    static func region(in bounds: NSRect, normalized: NSRect?, lyricMode: Bool) -> NSRect {
        if lyricMode { return bounds }
        let value = normalized
        guard let value, [value.minX, value.minY, value.width, value.height].allSatisfy(\.isFinite), value.width > 0, value.height > 0 else { return bounds }
        let clamped = value.intersection(NSRect(x: 0, y: 0, width: 1, height: 1))
        guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else { return bounds }
        return NSRect(x: bounds.minX + clamped.minX * bounds.width, y: bounds.minY + clamped.minY * bounds.height,
                      width: clamped.width * bounds.width, height: clamped.height * bounds.height)
    }

    static func fittedCanvas(in bounds: NSRect) -> NSRect {
        let width = min(bounds.width, bounds.height * 1.6)
        let height = width / 1.6
        return NSRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }

    static func clockFrame(in bounds: NSRect, center: NSPoint, size: NSSize, avoidAuthentication:Bool = true) -> NSRect {
        guard [bounds.minX, bounds.minY, bounds.width, bounds.height, size.width, size.height].allSatisfy(\.isFinite),
              bounds.width > 0, bounds.height > 0, size.width > 0, size.height > 0 else { return .zero }
        let margin = min(CGFloat(24), min(bounds.width, bounds.height) / 4)
        let available = bounds.insetBy(dx: margin, dy: margin)
        let x = center.x.isFinite ? min(1, max(0, center.x)) : 0.18
        let y = center.y.isFinite ? min(1, max(0, center.y)) : 0.84
        let preferred = NSPoint(x: bounds.minX + x * bounds.width, y: bounds.minY + y * bounds.height)
        let auth = NSRect(x: bounds.midX - min(180, bounds.width * 0.175) - 12, y: bounds.minY,
                          width: min(360, bounds.width * 0.35) + 24, height: bounds.height * 0.24 + 16)
        let controls = LockControlsGeometry.frame(in: bounds, safeAreaTop: 0, collapsed: false, lyricMode: true).insetBy(dx: -16, dy: -16)
        let obstacles = avoidAuthentication ? [auth, controls] : [controls]
        func fitted(in region: NSRect) -> (frame: NSRect, scale: CGFloat) {
            let scale = min(1, min(region.width / size.width, region.height / size.height))
            let width = size.width * scale, height = size.height * scale
            return (NSRect(x: min(region.maxX - width, max(region.minX, preferred.x - width / 2)),
                           y: min(region.maxY - height, max(region.minY, preferred.y - height / 2)),
                           width: width, height: height), scale)
        }
        let desired = fitted(in: available)
        // Keep the user's position and full clock size whenever it is already
        // safe. The more involved free-region calculation is only a fallback.
        if !obstacles.contains(where: { desired.frame.intersects($0) }) { return desired.frame }
        // Sequentially moving below the player can move the clock back into
        // sign-in space on a short display. Instead, subtract both obstacles
        // first, then choose the largest undistorted face nearest its saved point.
        var regions = [available]
        for obstacle in obstacles {
            regions = regions.flatMap { region -> [NSRect] in
                let cut = region.intersection(obstacle)
                guard !cut.isNull, cut.width > 0, cut.height > 0 else { return [region] }
                return [NSRect(x: region.minX, y: region.minY, width: cut.minX - region.minX, height: region.height),
                        NSRect(x: cut.maxX, y: region.minY, width: region.maxX - cut.maxX, height: region.height),
                        NSRect(x: region.minX, y: region.minY, width: region.width, height: cut.minY - region.minY),
                        NSRect(x: region.minX, y: cut.maxY, width: region.width, height: region.maxY - cut.maxY)]
                    .filter { $0.width > 0 && $0.height > 0 }
            }
        }
        var best: (frame: NSRect, scale: CGFloat, distance: CGFloat)?
        for region in regions {
            let candidate = fitted(in: region)
            let dx = candidate.frame.midX - preferred.x, dy = candidate.frame.midY - preferred.y
            let distance = dx * dx + dy * dy
            if best == nil || candidate.scale > best!.scale + 0.000_001
                || (abs(candidate.scale - best!.scale) <= 0.000_001 && distance < best!.distance) {
                best = (candidate.frame, candidate.scale, distance)
            }
        }
        // Pathologically tiny virtual canvases may have no free rectangle.
        // Keep the clock bounded rather than returning an offscreen frame.
        return best?.frame ?? desired.frame
    }

    /// Lyric Mode covers the whole display. Native authentication belongs above
    /// this app-owned background in window ordering, never in a punched-out hole.
    static func backgroundOpacity(x: Double, y: Double, size: NSSize = NSSize(width: 1728, height: 1117)) -> Double {
        1
    }
}

/// A click-through app-owned backdrop. It does not touch the system wallpaper
/// or acquire keyboard focus. Authentication window ordering is owned by the
/// overlay controller; this background deliberately fills every display pixel.
@MainActor
final class MacBeatsLyricModeView: NSView {
    private let composition = CALayer()
    private let styleWallpaper = LyricSceneWallpaperView(frame:.zero)
    var wallpaperDesignIteration = 3 {didSet{lastSceneStyle=nil;needsLayout=true}}
    private var lastSceneStyle:LyricVisualStyle?
    private let artworkLayer = CALayer()
    private let wash = CAGradientLayer()
    private let clockBlock = LyricModeClockForegroundView()
    private let clockDecoration = LyricModeClockDecoration()
    private let clock = NSTextField(labelWithString: "")
    private let minute = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let caption = NSTextField(labelWithString: "MAC BEATS  ·  LYRIC MODE")
    private var clockTimer: Timer?
    private var lastArtwork: NSImage?
    private var lastTheme: LockControlsTheme?
    private var lastPresentation: LyricModePresentation?
    private var dormantPresentation: LyricModePresentation?
    private var contentPrepared = false
    private(set) var dormantUpdateSkipCount = 0
    private(set) var contentRetirementCount = 0
    var currentPresentation: LyricModePresentation? {contentPrepared ? lastPresentation : dormantPresentation ?? lastPresentation}
    private var clockKern: CGFloat = -1.5
    private var currentClockFont = NSFont.systemFont(ofSize: 72, weight: .light)
    private var baseDateFont = NSFont.systemFont(ofSize: 14, weight: .medium)
    private var clockPlacementKey: (bounds: NSRect, center: NSPoint, reservesAuthenticationArea:Bool)?
    private var cachedClockPlacement = NSRect.zero
    private(set) var clockLayoutPassCount = 0
    private var clockInk = NSColor.white.withAlphaComponent(0.96)
    private var clockIsDark = false
    private var transitionGeneration = 0
    private var externalProgress: Double?
    private var transitionClockOffset: CGFloat = 0
    /// Three cumulative native visual fixtures share this production renderer.
    /// The final design is the default; this is not a saved user preference.
    var clockDesignIteration = 3 { didSet { clockDecoration.refinement = min(3,max(1,clockDesignIteration)); needsLayout = true; updateClock() } }
    var clockDateOverride: Date? { didSet { updateClock() } }
    private(set) var active = false
    private(set) var isTransitioning = false
    private(set) var resolvedClockStyle: LyricModeClockStyle = .minimal
    private(set) var wallpaperLoadCount = 0
    private(set) var wallpaperImageRequestCount = 0
    private(set) var wallpaperImageCacheHitCount = 0
    private(set) var wallpaperImageLoading = false
    private(set) var wallpaperUsingStyleFallback = false
    private var wallpaperImageGeneration = 0
    private var clockContentKey: ClockContentKey?
    private(set) var clockContentUpdateCount = 0
    private struct ClockContentKey: Equatable {
        var minute: Int64
        var locale: String
        var calendar: String
        var timeZone: String
        var clockSize: NSSize
        var timeSize: NSSize
        var minuteSize: NSSize
        var dateSize: NSSize
        var style: LyricModeClockStyle
        var font: String
        var fontSize: CGFloat
        var dateFont: String
        var dateFontSize: CGFloat
        var kern: CGFloat
        var design: Int
        var darkInk: Bool
    }
    var clockFrame: NSRect { clockBlock.frame }
    /// The overlay keeps the clock in its own foreground sibling. A child
    /// zPosition cannot escape the background view's position below the lyrics.
    /// Standalone galleries retain the exact same clock inside this view.
    var clockForegroundView: NSView { clockBlock }
    func installClockForeground(in host: NSView, above artwork: NSView) {
        guard clockBlock.superview !== host else { return }
        host.addSubview(clockBlock, positioned: .above, relativeTo: artwork)
        clockBlock.isHidden = isHidden
    }
    /// Stable clock target for immersive layout; animation offsets stay local.
    var targetClockFrame:NSRect { placedClockFrame() }
    var clockFontName: String { currentClockFont.fontName }
    var presentationChanged: (() -> Void)?
    var animationRunning: Bool { artworkLayer.animation(forKey: "albumDrift") != nil || styleWallpaper.motionRunning }
    var clockTickRunning: Bool { clockTimer?.isValid == true }
    var contentDiagnostics: [String: Int] {
        ["prepared": contentPrepared ? 1 : 0,
         "dormantUpdatesSkipped": dormantUpdateSkipCount,
         "retirements": contentRetirementCount,
         "fallbackBuilds": Self.fallbackBuildCount,
         "retainedFallbackImages": Self.fallbackImages.count,
         "retainedFallbackPixelBytes": Self.fallbackImages.values.reduce(0) { $0 + $1.bytesPerRow * $1.height }]
    }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true; layer?.backgroundColor = NSColor.clear.cgColor
        composition.backgroundColor = NSColor(white: 0.025, alpha: 1).cgColor
        composition.masksToBounds = true
        artworkLayer.contentsGravity = .resizeAspectFill; artworkLayer.opacity = 0.12
        composition.addSublayer(artworkLayer); composition.addSublayer(wash)
        layer?.addSublayer(composition)
        clock.font = .monospacedDigitSystemFont(ofSize: 72, weight: .light)
        clock.textColor = NSColor.white.withAlphaComponent(0.96)
        date.font = .systemFont(ofSize: 15, weight: .medium); date.textColor = NSColor.white.withAlphaComponent(0.7)
        caption.font = .systemFont(ofSize: 9, weight: .semibold); caption.textColor = NSColor.white.withAlphaComponent(0.4)
        // Separate backing layers keep native text above the composition's
        // explicit sublayers, and preserve crisp text on Retina displays.
        styleWallpaper.autoresizingMask=[.width,.height];styleWallpaper.isHidden=true;addSubview(styleWallpaper)
        clockBlock.wantsLayer = true; addSubview(clockBlock)
        clockDecoration.wantsLayer = true; clockBlock.addSubview(clockDecoration)
        [clock, minute, date, caption].forEach { $0.isSelectable = false; $0.wantsLayer = true; clockBlock.addSubview($0) }
        setAccessibilityElement(false)
        isHidden = true; alphaValue = 0
    }
    required init?(coder: NSCoder) { nil }

    /// Gallery thumbnails use the real native face at Retina density. One
    /// reusable view renders on demand; it retains no hidden clock or drift.
    func clockGalleryImage(style:LyricModeClockStyle,theme:LockControlsTheme,date:Date=Date(),scale:CGFloat=2)->CGImage? {
        clockDateOverride=date
        update(active:true,theme:theme,artwork:nil,displayScale:scale,
            presentation:.init(clockStyle:style,clockPosition:.init(x:0.3,y:0.65),wallpaper:.charcoal),animated:false)
        renderTransition(progress:1,transitioning:false,reduceMotion:true)
        layoutSubtreeIfNeeded();clockBlock.layoutSubtreeIfNeeded()
        let size=clockBlock.bounds.size
        defer {suspendTransition()}
        guard size.width>0,size.height>0,
              let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*scale),pixelsHigh:Int(size.height*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else { return nil }
        bitmap.size=size
        clockBlock.cacheDisplay(in:clockBlock.bounds,to:bitmap)
        return bitmap.cgImage
    }

    func update(active: Bool, theme: LockControlsTheme?, artwork: NSImage?, displayScale: CGFloat,
                presentation: LyricModePresentation = .init(), animated: Bool = true, externallyDriven: Bool = false) {
        // Ordinary lyrics create this view too. Its images and clock face are
        // prepared on entry, rather than decoded for a never-visible scene.
        // Existing content stays intact until its exit/pause fade has retired.
        let retiring = self.active || isTransitioning || (externalProgress ?? 0) > 0 || (!isHidden && alphaValue > 0)
        guard active || retiring else {
            dormantPresentation = presentation
            let sceneStyle = presentation.wallpaper.resolvedSceneStyle(lyrics: theme?.style ?? .simple)
            resolvedClockStyle = Self.clockMood(presentation, lyricStyle: theme?.style, sceneStyle: sceneStyle)
            dormantUpdateSkipCount += 1
            return
        }
        dormantPresentation = nil
        layer?.contentsScale = displayScale; composition.contentsScale = displayScale
        for view in [clockBlock, clockDecoration, clock, minute, date, caption] { view.layer?.contentsScale = displayScale }
        let sceneStyle = presentation.wallpaper.resolvedSceneStyle(lyrics:theme?.style ?? .simple)
        let wallpaperChanged = !contentPrepared || lastPresentation?.wallpaper != presentation.wallpaper || lastPresentation?.wallpaperURL != presentation.wallpaperURL || lastPresentation?.wallpaperDesignVariant != presentation.wallpaperDesignVariant || lastSceneStyle != sceneStyle
        if wallpaperChanged { wallpaperUsingStyleFallback = false }
        let visibleSceneStyle = sceneStyle ?? (wallpaperUsingStyleFallback ? theme?.style ?? .simple : nil)
        styleWallpaper.isHidden = visibleSceneStyle == nil
        composition.isHidden = visibleSceneStyle != nil
        if let visibleSceneStyle {
            styleWallpaper.configure(style:visibleSceneStyle,refinement:wallpaperDesignIteration,active:active,scale:displayScale,designVariant:min(2,max(0,presentation.wallpaperDesignVariant)))
        } else {styleWallpaper.suspend()}
        lastSceneStyle = sceneStyle
        if wallpaperChanged || (presentation.wallpaper == .albumArt && lastArtwork !== artwork) {
            wallpaperLoadCount += 1
            // An outstanding image belongs to this particular presentation.
            // A late decode cannot repaint a different display style or exit.
            wallpaperImageGeneration += 1; wallpaperImageLoading = false
            switch presentation.wallpaper {
            case .matchLyrics, .sceneSimple, .sceneShip, .sceneFisheye, .sceneVisual, .sceneConstellation, .sceneSpotlight, .sceneRibbon, .sceneDivide, .sceneSharks, .sceneMichael, .sceneSunflower, .sceneSpider, .scenePunk, .sceneHaikyuu, .sceneBlueLock, .sceneNaruto, .sceneFullmetal:
                composition.backgroundColor = LyricSceneWallpaper.palette(for:sceneStyle ?? .simple).base.cgColor
                artworkLayer.contents=nil;artworkLayer.opacity=0
            case .chocolate, .blackPaint, .charcoalPaint, .whitePaint, .bluePaint, .redPaint, .supermanPaint, .spidermanPaint,
                 .obsidianPaint, .graphitePaint, .ashPaint, .spiderNoirPaint, .blueLockNoirPaint, .haikyuuNoirPaint:
                composition.backgroundColor = Self.paintBase(presentation.wallpaper).cgColor
                setLocalWallpaper(presentation.wallpaperURL, fallback: Self.fallbackPaint(presentation.wallpaper))
                artworkLayer.opacity = presentation.wallpaper == .whitePaint ? 0.96 : 0.86
            case .albumArt:
                composition.backgroundColor = NSColor(white: 0.025, alpha: 1).cgColor
                // Preserve the cover's real pixels. A composited dark wash
                // supplies contrast without blurring away the album artwork.
                let cover = artwork.flatMap(Self.albumArtwork)
                if active || (externalProgress ?? 0) > 0 {
                    let fade = CATransition(); fade.type = .fade
                    fade.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.28
                    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    artworkLayer.add(fade, forKey: kCATransition)
                }
                artworkLayer.contents = cover
                artworkLayer.opacity = 0.92
            case .charcoal:
                composition.backgroundColor = NSColor(white: 0.025, alpha: 1).cgColor
                artworkLayer.contents = nil; artworkLayer.opacity = 0
            case .custom:
                composition.backgroundColor = NSColor(white: 0.025, alpha: 1).cgColor
                setLocalWallpaper(presentation.wallpaperURL, fallback: Self.painterlyChocolate)
                artworkLayer.opacity = 0.48
            }
        }
        lastArtwork = artwork
        let themeChanged = theme.map { lastTheme?.matches($0) != true } ?? false
        if wallpaperChanged || themeChanged || lastPresentation == nil {
            let tint = Self.paintBase(presentation.wallpaper)
            wash.colors = presentation.wallpaper == .albumArt
                ? [NSColor.black.withAlphaComponent(0.52).cgColor, NSColor.black.withAlphaComponent(0.61).cgColor, NSColor.black.withAlphaComponent(0.69).cgColor]
                : presentation.wallpaper == .whitePaint
                ? [NSColor.white.withAlphaComponent(0.04).cgColor, NSColor.white.withAlphaComponent(0.015).cgColor, NSColor(srgbRed: 0.89, green: 0.86, blue: 0.80, alpha: 0.07).cgColor]
                : [tint.withAlphaComponent(0.025).cgColor, NSColor.black.withAlphaComponent(0.12).cgColor, NSColor.black.withAlphaComponent(0.40).cgColor]
            wash.locations = [0, 0.5, 1]; wash.startPoint = CGPoint(x: 0, y: 1); wash.endPoint = CGPoint(x: 1, y: 0)
        }
        // Match lyrics follows the actual text, even when a fixed wallpaper
        // intentionally uses another style. A missing lyric theme may fall back
        // to that scene; explicit clock choices keep their existing treatment.
        let automaticStyle = theme?.style ?? sceneStyle
        let mood = Self.clockMood(presentation, lyricStyle: theme?.style, sceneStyle: sceneStyle)
        let clockTheme:LockControlsTheme?
        if let sceneStyle {
            let style = presentation.clockStyle == .automatic ? automaticStyle ?? sceneStyle : sceneStyle
            let colors=LyricSceneWallpaper.palette(for:style)
            clockTheme = .init(style:style,primary:.white,accent:colors.accent,secondary:colors.counter)
        }else{clockTheme=theme}
        if lastPresentation?.clockStyle != presentation.clockStyle || resolvedClockStyle != mood || themeChanged || wallpaperChanged || lastPresentation == nil {
            if self.active && window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let transition = CATransition(); transition.type = .fade; transition.duration = 0.22
                clockBlock.layer?.add(transition, forKey: "clockAppearance")
            }
            clockIsDark = presentation.wallpaper == .whitePaint
            clockInk = clockIsDark ? NSColor(srgbRed: 0.075, green: 0.065, blue: 0.055, alpha: 1) : .white.withAlphaComponent(0.96)
            clockBlock.layer?.backgroundColor = presentation.wallpaper == .whitePaint ? NSColor.white.withAlphaComponent(0.12).cgColor : NSColor.clear.cgColor
            clockBlock.layer?.cornerRadius = 18
            resolvedClockStyle = mood; configureClock(mood, theme: clockTheme, automatic: presentation.clockStyle == .automatic)
        }
        if lastPresentation?.clockPosition != presentation.clockPosition || lastPresentation?.clockStyle != presentation.clockStyle { needsLayout = true }
        if let theme {
            lastTheme = theme
        }
        lastPresentation = presentation
        contentPrepared = true
        if externallyDriven { externalProgress = externalProgress ?? (self.active ? 1 : 0) }
        else { externalProgress = nil }
        guard self.active != active else { updateMotion(); return }
        self.active = active; transitionGeneration += 1
        let generation = transitionGeneration
        clockTimer?.invalidate(); clockTimer = nil
        if active {
            isHidden = false; clockBlock.isHidden = false; updateClock()
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                MainActor.assumeIsolated { self.updateClock() }
            }
            RunLoop.main.add(timer, forMode: .common); clockTimer = timer
        }
        updateMotion()
        if externallyDriven {
            isHidden = false; alphaValue = 1; clockBlock.alphaValue = 1
            return
        }
        let animate = animated && window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        isTransitioning = animate
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35; context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                animator().alphaValue = active ? 1 : 0
                if clockBlock.superview !== self { clockBlock.animator().alphaValue = active ? 1 : 0 }
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.transitionGeneration == generation else { return }
                    self.isTransitioning = false; self.isHidden = !self.active; self.clockBlock.isHidden = !self.active
                    if !self.active { self.retireContent() }
                    self.presentationChanged?()
                }
            }
        } else {
            alphaValue = active ? 1 : 0; isHidden = !active
            clockBlock.isHidden = !active; clockBlock.alphaValue = 1
            if !active { retireContent() }
        }
    }

    /// One phase from the overlay owns wallpaper, clock, lyric geometry, and
    /// controls. Keeping these out of independent animator transactions makes
    /// reversal deterministic and avoids a stale completion hiding a new scene.
    func renderTransition(progress: Double, transitioning: Bool, reduceMotion: Bool = false) {
        let value = min(1, max(0, progress))
        externalProgress = value; isTransitioning = transitioning
        isHidden = value <= 0 && !transitioning; alphaValue = 1
        // The foreground can be a sibling of this background in live overlays.
        // It shares this exact finite phase rather than a separate animator.
        clockBlock.isHidden = isHidden
        let clockPhase = reduceMotion ? value : LockModeTransitionMath.smoothstep(0.10, 0.78, value)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        composition.opacity = Float(value)
        styleWallpaper.layer?.opacity = composition.opacity
        clockBlock.layer?.opacity = Float(clockPhase)
        transitionClockOffset = reduceMotion ? 0 : 16 * (1 - clockPhase)
        clockBlock.layer?.setAffineTransform(.identity)
        let base = placedClockFrame()
        let frame = base.offsetBy(dx: 0, dy: transitionClockOffset)
        if clockBlock.frame != frame { clockBlock.frame = frame }
        CATransaction.commit()
        updateMotion()
        if value == 0 && !transitioning && !active { retireContent() }
    }

    private func retireContent() {
        guard contentPrepared else { return }
        contentPrepared = false; contentRetirementCount += 1
        wallpaperImageGeneration += 1; wallpaperImageLoading = false
        artworkLayer.removeAllAnimations(); artworkLayer.contents = nil
        clockBlock.layer?.removeAllAnimations()
        lastArtwork = nil
        styleWallpaper.suspend()
        // Keep the lightweight presentation/clock metadata for diagnostics and
        // placement. contentPrepared forces a fresh image on the next entry.
    }

    func suspendTransition() {
        clockTimer?.invalidate(); clockTimer = nil
        active = false; externalProgress = 0; isTransitioning = false
        artworkLayer.removeAllAnimations(); styleWallpaper.suspend(); clockBlock.layer?.removeAllAnimations()
        renderTransition(progress: 0, transitioning: false, reduceMotion: true)
    }

    var transitionBackgroundOpacity: Double { Double(lastSceneStyle != nil ? styleWallpaper.layer?.opacity ?? 0 : composition.opacity) }
    var transitionClockOpacity: Double { Double(clockBlock.layer?.opacity ?? 0) }

    private func updateClock() {
        let now = clockDateOverride ?? Date()
        let calendar = Calendar.current
        // The visible clock has minute precision. Reusing its fully shaped
        // native glyphs avoids font fitting/formatter/layout work on every
        // geometry sample, while locale, face, size and time changes invalidate.
        let key = ClockContentKey(minute: Int64(floor(now.timeIntervalSince1970 / 60)),
            locale: Locale.current.identifier, calendar: String(describing: calendar.identifier), timeZone: calendar.timeZone.identifier,
            clockSize: clockBlock.bounds.size, timeSize: clock.bounds.size, minuteSize: minute.bounds.size, dateSize: date.bounds.size,
            style: resolvedClockStyle, font: currentClockFont.fontName, fontSize: currentClockFont.pointSize,
            dateFont: baseDateFont.fontName, dateFontSize: baseDateFont.pointSize, kern: clockKern, design: clockDesignIteration, darkInk: clockIsDark)
        guard clockContentKey != key else { return }
        clockContentKey = key; clockContentUpdateCount += 1
        let parts = calendar.dateComponents([.hour,.minute],from:now)
        let hour = parts.hour ?? 0, minutes = parts.minute ?? 0
        let formatter = NumberFormatter(); formatter.locale = .current; formatter.minimumIntegerDigits = 2; formatter.maximumFractionDigits = 0
        let hourText = formatter.string(from:NSNumber(value:hour)) ?? String(format:"%02d",hour)
        let minuteText = formatter.string(from:NSNumber(value:minutes)) ?? String(format:"%02d",minutes)
        let grouped = clockDesignIteration >= 2 && [.rounded,.comic,.orbit,.varsity,.manga,.alchemy,.shinobi].contains(resolvedClockStyle)
        let drawnDigits = clockDesignIteration >= 3 && [.digital,.splitFlap].contains(resolvedClockStyle)
        clock.isHidden = drawnDigits; minute.isHidden = !grouped
        clockDecoration.hour = hour; clockDecoration.minute = minutes
        clockDecoration.ink = clockInk; clockDecoration.darkInk = clockIsDark
        clockDecoration.digitFont = currentClockFont
        clockDecoration.needsDisplay = true
        let scale = min(1, clockBlock.bounds.width > 0 ? clockBlock.bounds.width / 460 : 1)
        func set(_ field:NSTextField,_ value:String) {
            let baseSize = resolvedClockStyle == .alchemy && grouped ? 49 : currentClockFont.pointSize
            let base = NSFont(descriptor:currentClockFont.fontDescriptor,size:baseSize*scale) ?? currentClockFont
            let kern = clockKern * scale
            let font = Self.fittingFont(base,text:value,width:field.bounds.width,kern:kern)
            var attributes:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:clockInk,.kern:kern]
            if resolvedClockStyle == .stencil && clockDesignIteration >= 2 { attributes[.strokeWidth] = 1.8; attributes[.strokeColor] = clockInk }
            field.attributedStringValue = NSAttributedString(string:value,attributes:attributes)
        }
        set(clock, grouped ? hourText : now.formatted(date:.omitted,time:.shortened))
        if grouped { set(minute,minuteText) }
        let value = now.formatted(.dateTime.weekday(.wide).month(.wide).day())
        date.stringValue = [.editorial, .digital, .terminal, .varsity, .noir, .stencil].contains(resolvedClockStyle) ? value.uppercased() : value
        let scaledDate = NSFont(descriptor: baseDateFont.fontDescriptor, size: baseDateFont.pointSize * scale) ?? baseDateFont
        date.font = Self.fittingFont(scaledDate, text: date.stringValue, width: date.bounds.width, kern: 0)
        caption.font = .systemFont(ofSize: 9 * scale, weight: .semibold)
    }

    private func updateMotion() {
        let animate = lastSceneStyle == nil && !wallpaperUsingStyleFallback && (active || (externalProgress ?? 0) > 0) && lastPresentation?.wallpaper != .charcoal && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate && artworkLayer.animation(forKey: "albumDrift") == nil {
            let drift = CABasicAnimation(keyPath: "transform.translation.x")
            drift.fromValue = -24; drift.toValue = 24; drift.duration = 24
            drift.autoreverses = true; drift.repeatCount = .infinity
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            artworkLayer.add(drift, forKey: "albumDrift")
        } else if !animate { artworkLayer.removeAnimation(forKey: "albumDrift") }
    }

    override func layout() {
        super.layout()
        guard contentPrepared else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if styleWallpaper.frame != bounds {styleWallpaper.frame = bounds}
        composition.frame = bounds; wash.frame = composition.bounds
        artworkLayer.frame = composition.bounds.insetBy(dx: -bounds.width * 0.12, dy: -bounds.height * 0.12)
        CATransaction.commit()
        clockBlock.frame = placedClockFrame().offsetBy(dx: 0, dy: transitionClockOffset)
        // Reserve the actual movable clock and a conservative expanded player
        // envelope; only atmospheric paint is masked, never the base canvas.
        let player=NSRect(x:max(0,bounds.width-368),y:max(0,bounds.height-470),width:min(368,bounds.width),height:min(470,bounds.height))
        styleWallpaper.setProtectedRects([placedClockFrame().insetBy(dx:-18,dy:-52),player])
        clockDecoration.frame = clockBlock.bounds
        let s = clockBlock.bounds.width / 460
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: x * s, y: y * s, width: w * s, height: h * s)
        }
        let inset: CGFloat = [.digital, .splitFlap, .terminal, .manga, .noir].contains(resolvedClockStyle) ? 24 : 12
        clock.frame = rect(inset, 43, 460 - inset * 2, 100)
        date.frame = rect(inset + 3, 17, 460 - inset * 2, 23)
        caption.frame = rect(inset + 4, 148, 460 - inset * 2 - 30, 15)
        clock.alignment = .left; minute.alignment = .left; date.alignment = .left; caption.alignment = .left
        clock.frameCenterRotation = 0; minute.frameCenterRotation = 0
        if clockDesignIteration >= 2 {
            switch resolvedClockStyle {
            case .rounded:
                clock.frame=rect(30,44,171,99);minute.frame=rect(249,44,171,99);clock.alignment = .center;minute.alignment = .center
                date.frame=rect(30,16,390,22);caption.frame=rect(31,150,380,14)
            case .editorial:
                clock.frame=rect(16,33,427,105);date.frame=rect(18,143,420,21);caption.frame=rect(18,10,405,15);clock.alignment = .center;date.alignment = .center;caption.alignment = .center
            case .digital:
                date.frame=rect(30,11,393,20);caption.frame=rect(30,152,390,14)
            case .comic:
                clock.frame=rect(29,47,176,100);minute.frame=rect(247,35,178,104);clock.alignment = .center;minute.alignment = .center
                clock.frameCenterRotation = -3;minute.frameCenterRotation = 2;date.frame=rect(29,12,375,22)
            case .condensed:
                clock.frame=rect(31,32,395,114);date.frame=rect(34,11,330,21);caption.frame=rect(35,152,360,14)
            case .stencil:
                clock.frame=rect(19,42,420,100);date.frame=rect(23,13,390,22)
            case .splitFlap:
                date.frame=rect(24,10,410,22);caption.frame=rect(24,152,410,14)
            case .orbit:
                clock.frame=rect(30,46,170,96);minute.frame=rect(257,45,140,100);minute.alignment = .center
                date.frame=rect(31,15,380,22);caption.frame=rect(31,151,380,14)
            case .terminal:
                clock.frame=rect(39,44,388,96);date.frame=rect(39,15,382,22);caption.frame=rect(39,150,380,15)
            case .varsity:
                clock.frame=rect(26,47,169,99);minute.frame=rect(265,47,169,99);clock.alignment = .center;minute.alignment = .center
                date.frame=rect(29,13,400,22);caption.frame=rect(29,152,400,14)
            case .manga:
                clock.frame=rect(29,69,155,96);minute.frame=rect(173,25,152,96);clock.alignment = .center;minute.alignment = .center
                date.frame=rect(327,35,110,75);date.maximumNumberOfLines=3;caption.frame=rect(18,7,290,15)
            case .alchemy:
                clock.frame=rect(33,80,128,66);minute.frame=rect(33,25,128,66);clock.alignment = .center;minute.alignment = .center
                date.frame=rect(205,44,225,68);date.maximumNumberOfLines=3;caption.frame=rect(205,127,220,22)
            case .shinobi:
                clock.frame=rect(19,67,180,98);minute.frame=rect(180,36,181,98);date.frame=rect(32,11,378,22);caption.frame=rect(206,149,217,14)
            case .noir:
                clock.frame=rect(31,36,398,102);clock.alignment = .center;date.frame=rect(35,144,390,20);date.alignment = .center;caption.frame=rect(36,10,388,14);caption.alignment = .center
            default: break
            }
        }
        if ![.manga,.alchemy].contains(resolvedClockStyle) || clockDesignIteration < 2 { date.maximumNumberOfLines=1 }
        date.lineBreakMode = date.maximumNumberOfLines > 1 ? .byWordWrapping : .byClipping
        updateClock()
    }

    private func placedClockFrame() -> NSRect {
        let raw = currentPresentation?.clockPosition ?? NSPoint(x: 0.18, y: 0.84)
        let center = NSPoint(x: raw.x.isFinite ? min(1, max(0, raw.x)) : 0.18,
                             y: raw.y.isFinite ? min(1, max(0, raw.y)) : 0.84)
        let reservesAuth = currentPresentation?.reservesAuthenticationArea ?? true
        if let key = clockPlacementKey, key.bounds == bounds, key.center == center, key.reservesAuthenticationArea == reservesAuth { return cachedClockPlacement }
        cachedClockPlacement = LockLyricLayout.clockFrame(in: bounds, center: center, size: NSSize(width: 460, height: 174),avoidAuthentication:reservesAuth)
        clockPlacementKey = (bounds, center, reservesAuth); clockLayoutPassCount += 1
        return cachedClockPlacement
    }

    static func clockStyle(_ requested: LyricModeClockStyle, lyricStyle: String) -> LyricModeClockStyle {
        guard requested == .automatic else { return requested }
        switch lyricStyle.lowercased().filter({ $0.isLetter }) {
        case "punkrocker": return .stencil
        case "michaeljackson": return .noir
        case "bluelock": return .condensed
        case "fullmetalalchemist": return .alchemy
        case "naruto": return .shinobi
        case "haikyuu": return .varsity
        case "jjk": return .manga
        default: break
        }
        switch lyricStyle {
        case "Divide Ink", "Sunflower", "After Hours": return .brush
        case "Cutout", "Comic", "Comic Pop", "Spider-Verse": return .comic
        case "Neon Sign", "Waveform": return .digital
        case "Ship", "Cinema", "Stacked Type", "Spotlight", "Sharks": return .editorial
        case "Fisheye", "Fisheye Visual", "Visual", "Ripple": return .rounded
        default: return .minimal
        }
    }

    private static func clockMood(_ presentation: LyricModePresentation,
                                  lyricStyle: LyricVisualStyle?, sceneStyle: LyricVisualStyle?) -> LyricModeClockStyle {
        presentation.clockStyle == .automatic && sceneStyle != nil
            ? LyricSceneWallpaper.clock(for: lyricStyle ?? sceneStyle ?? .simple)
            : clockStyle(presentation.clockStyle, lyricStyle: lyricStyle?.rawValue ?? "Simple")
    }

    private func configureClock(_ mood: LyricModeClockStyle, theme: LockControlsTheme?, automatic: Bool) {
        func designed(_ size: CGFloat, _ weight: NSFont.Weight, _ design: NSFontDescriptor.SystemDesign) -> NSFont {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        switch mood {
        case .automatic, .minimal: currentClockFont = .systemFont(ofSize: 72, weight: .ultraLight); clockKern = -2
        case .rounded: currentClockFont = designed(72, .semibold, .rounded); clockKern = -2.8
        case .editorial: currentClockFont = designed(78, .regular, .serif); clockKern = -2.3
        case .digital: currentClockFont = .monospacedDigitSystemFont(ofSize: 64, weight: .medium); clockKern = 0.3
        case .brush: currentClockFont = Self.installedFont(name: "Chalkduster", size: 60) ?? Self.installedFont(name: "MarkerFelt-Wide", size: 66) ?? designed(70, .bold, .rounded); clockKern = -2
        case .comic: currentClockFont = Self.installedFont(name: "ChalkboardSE-Bold", size: 70) ?? designed(72, .heavy, .rounded); clockKern = -2
        case .condensed: currentClockFont = Self.installedFont(name: "AvenirNextCondensed-Heavy", size: 82) ?? .systemFont(ofSize: 74, weight: .black); clockKern = -1
        case .stencil: currentClockFont = Self.installedFont(name: "Copperplate-Bold", size: 66) ?? .systemFont(ofSize: 68, weight: .black); clockKern = 0.8
        case .splitFlap: currentClockFont = .monospacedDigitSystemFont(ofSize: 64, weight: .semibold); clockKern = 5
        case .orbit: currentClockFont = Self.installedFont(name: "Futura-Medium", size: 68) ?? designed(70, .medium, .rounded); clockKern = -1
        case .terminal: currentClockFont = Self.installedFont(name: "Menlo-Regular", size: 59) ?? .monospacedSystemFont(ofSize: 59, weight: .regular); clockKern = -1.2
        case .varsity: currentClockFont = Self.installedFont(name: "Rockwell-Bold", size: 72) ?? designed(74, .black, .serif); clockKern = -1
        case .manga: currentClockFont = Self.installedFont(name: "HiraginoSans-W8", size: 72) ?? designed(72, .heavy, .rounded); clockKern = -3
        case .alchemy: currentClockFont = Self.installedFont(name: "Baskerville", size: 80) ?? designed(78, .regular, .serif); clockKern = -1
        case .shinobi: currentClockFont = Self.installedFont(name: "Noteworthy-Bold", size: 70) ?? Self.installedFont(name: "MarkerFelt-Wide", size: 70) ?? designed(70, .bold, .rounded); clockKern = -1.6
        case .noir: currentClockFont = Self.installedFont(name: "DINAlternate-Bold", size: 74) ?? .systemFont(ofSize: 74, weight: .semibold); clockKern = 1.2
        }
        if automatic, theme?.style.rawValue == "After Hours" {
            currentClockFont = Self.installedFont(name: "Noteworthy-Light", size: 68) ?? currentClockFont; clockKern = -1
        } else if automatic, theme?.style.rawValue == "Sharks" {
            currentClockFont = Self.installedFont(name: "AvenirNextCondensed-UltraLight", size: 82) ?? .systemFont(ofSize: 76, weight: .ultraLight); clockKern = 0.8
        }
        clock.font = currentClockFont
        baseDateFont = [.editorial, .alchemy, .varsity].contains(mood) ? designed(14, .regular, .serif)
            : [.digital, .terminal, .splitFlap].contains(mood) ? .monospacedSystemFont(ofSize: 12, weight: .medium) : .systemFont(ofSize: 14, weight: .medium)
        date.font = baseDateFont; date.textColor = clockInk.withAlphaComponent(0.72)
        caption.textColor = clockInk.withAlphaComponent(0.53)
        let names:[LyricModeClockStyle:String] = [.minimal:"LOCAL TIME / MAC BEATS",.rounded:"SOFT HOURS / LOCAL 24H",.editorial:"THE DAILY LISTEN / LOCAL TIME",.digital:"SIGNAL / LOCAL 24H",.brush:"INK & HOURS / LOCAL TIME",.comic:"PANEL 01 / LOCAL 24H",.condensed:"MATCH TIME / LOCAL TIME",.stencil:"CUT 01 / LOCAL TIME",.splitFlap:"DEPARTURES / LOCAL 24H",.orbit:"ORBITAL HOURS / LOCAL 24H",.terminal:"> LOCAL_TIME / LIVE",.varsity:"SCOREBOARD / LOCAL 24H",.manga:"FRAME 01 / LOCAL 24H",.alchemy:"CHRONOMETER / LOCAL 24H",.shinobi:"WIND HOURS / LOCAL 24H",.noir:"A MOMENT IN TIME / LOCAL"]
        caption.stringValue = names[mood] ?? "MAC BEATS / LYRIC MODE"
        clockContentKey = nil
        clockDecoration.mood = mood; clockDecoration.lyricStyle = theme?.style.rawValue ?? "Simple"
        clockDecoration.accent = clockIsDark ? clockInk : theme?.accent.blended(withFraction: 0.45, of: .white) ?? .white
        clockDecoration.needsDisplay = true
        updateClock(); needsLayout = true
    }

    /// Explicit font names can invoke FontRegistry download UI even when
    /// NSFont's failable initializer is used. Restrict choices to local faces.
    private static let installedFontNames = Set(CTFontManagerCopyAvailablePostScriptNames() as! [String])
    private static func installedFont(name: String, size: CGFloat) -> NSFont? {
        guard installedFontNames.contains(name) else { return nil }
        return NSFont(name: name, size: size)
    }

    /// Cocoa shaping retains script fallback; fitting changes size rather than
    /// truncating localized time strings or stretching individual glyphs.
    static func fittingFont(_ base: NSFont, text: String, width: CGFloat, kern: CGFloat) -> NSFont {
        guard width > 0 else { return base }
        let measured = (text as NSString).size(withAttributes: [.font: base, .kern: kern]).width
        guard measured > width else { return base }
        return NSFont(descriptor: base.fontDescriptor, size: max(base.pointSize < 20 ? 8 : 18, base.pointSize * width / measured * 0.97)) ?? base
    }

    static func clockFeatures(_ mood:LyricModeClockStyle)->[String] {
        switch mood {
        case .automatic: ["Resolves from lyric style", "Keeps readable native glyphs", "Uses the chosen clock’s grouping", "Follows album accent", "Retains safe normalized placement", "Uses matching clock motifs"]
        case .minimal: ["Ultra-light native digits", "One calm time line", "Open transparent face", "Small local-time caption", "Quiet date baseline", "Optional constellation nodes"]
        case .rounded: ["Heavy rounded digits", "Separate hour/minute cushions", "Twin soft panels", "Two-dot separator", "Full-width date baseline", "Curved edge glints"]
        case .editorial: ["Large serif numerals", "Centered cover typography", "Date above time", "Thin publication rule", "Small edition caption below", "Open page-like spacing"]
        case .digital: ["Vector seven-segment digits", "Four individually drawn digits", "Dim inactive segments", "Two luminous separator dots", "Technical corner brackets", "Signal ruler and local24h label"]
        case .brush: ["Dry chalk native lettering", "Loose horizontal rhythm", "Layered pigment underline", "Uneven bristle strands", "Small ink countermark", "Quiet handwritten date"]
        case .comic: ["Bold comic digits", "Staggered hour/minute groups", "Opposing subtle page angles", "Outlined burst corner", "Panel caption", "Offset graphic slash"]
        case .condensed: ["Tall condensed digits", "Oversized dense time line", "Twin athletic rails", "Meter underline", "Compact uppercase date", "Small match-time caption"]
        case .stencil: ["Outlined engraved numerals", "Wide cut-paper spacing", "Segmented baseline", "Registration crop marks", "Four tally bars", "Small edition caption"]
        case .splitFlap: ["Four individually centered digits", "Dark or light tile faces", "Actual paired digit grouping", "Horizontal mechanical creases", "Separator gap and pin dots", "Departures header"]
        case .orbit: ["Geometric Futura digits", "Hours outside minute dial", "Large orbital minute ring", "Twelve radial ticks", "Intersecting elliptical orbit", "Low date rail"]
        case .terminal: ["Monospaced terminal digits", "Inset prompt layout", "Fine console frame", "Three status dots", "Static cursor mark", "Uppercase directory-like date"]
        case .varsity: ["Heavy slab-score numerals", "Twin score windows", "Clear HOUR/MIN labels", "Court double sidelines", "Pennant countermark", "Wide uppercase date"]
        case .manga: ["Heavy Japanese-capable digits", "Diagonal stepped time groups", "Asymmetric date column", "Angled speech-panel frame", "Three speed strokes", "Frame-number caption"]
        case .alchemy: ["Baskerville engraved numerals", "Stacked medallion digits", "Double large compass rings", "Twelve etched divisions", "Separate serif date column", "Chronometer signature"]
        case .shinobi: ["Noteworthy ink lettering", "Ascending then descending groups", "Swept brush baseline", "Three blade-like strokes", "Small wind spiral", "Offset local24h caption"]
        case .noir: ["DIN cinematic numerals", "Centered title composition", "Uppercase date above", "Film-perforation rails", "Double fine frame", "Letterpress signature below"]
        }
    }

    private static func albumArtwork(_ image: NSImage) -> CGImage? {
        var proposed = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
    }

    private func setLocalWallpaper(_ url: URL?, fallback: @autoclosure () -> CGImage?) {
        artworkLayer.removeAnimation(forKey: kCATransition)
        // Bundled and custom image URLs already decode on the worker. Their
        // existing base color bridges that short load, without first painting
        // an unused procedural canvas on the input/frame thread.
        guard let url, url.isFileURL else {
            artworkLayer.contents = fallback()
            return
        }
        artworkLayer.contents = nil
        wallpaperImageRequestCount += 1
        let generation = wallpaperImageGeneration
        wallpaperImageLoading = true
        LyricModeWallpaperImages.shared.request(url) { [weak self] image, cached in
            guard let self, self.wallpaperImageGeneration == generation else { return }
            self.wallpaperImageLoading = false
            if cached { self.wallpaperImageCacheHitCount += 1 }
            guard let image else {
                // A disconnected category folder should reveal the matching
                // native environment, retaining its saved path for reconnect.
                // Clock/text configuration and their safe layout stay intact.
                self.wallpaperUsingStyleFallback = true
                self.styleWallpaper.configure(style: self.lastTheme?.style ?? .simple,
                    refinement: self.wallpaperDesignIteration, active: self.active,
                    scale: self.layer?.contentsScale ?? 1,
                    designVariant: min(2, max(0, self.lastPresentation?.wallpaperDesignVariant ?? 0)))
                self.styleWallpaper.isHidden = false; self.composition.isHidden = true
                self.updateMotion()
                return
            }
            // Decode and transform happen off the input/frame path. The first
            // full-resolution result arrives with a short composited fade;
            // warm entries reuse the same CGImage across monitors immediately.
            if self.active || (self.externalProgress ?? 0) > 0 {
                let fade = CATransition(); fade.type = .fade
                fade.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
                self.artworkLayer.add(fade, forKey: kCATransition)
            }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            self.artworkLayer.contents = image
            CATransaction.commit()
        }
    }

    private static func paintBase(_ kind: LyricModeWallpaper) -> NSColor {
        switch kind {
        case .whitePaint: return NSColor(srgbRed: 0.94, green: 0.92, blue: 0.87, alpha: 1)
        case .bluePaint, .supermanPaint, .blueLockNoirPaint: return NSColor(srgbRed: 0.018, green: 0.045, blue: 0.13, alpha: 1)
        case .redPaint, .spidermanPaint, .spiderNoirPaint: return NSColor(srgbRed: 0.12, green: 0.018, blue: 0.025, alpha: 1)
        case .haikyuuNoirPaint: return NSColor(srgbRed: 0.08, green: 0.042, blue: 0.018, alpha: 1)
        case .obsidianPaint: return NSColor(white: 0.008, alpha: 1)
        case .graphitePaint: return NSColor(white: 0.028, alpha: 1)
        case .ashPaint: return NSColor(white: 0.07, alpha: 1)
        case .chocolate: return NSColor(srgbRed: 0.055, green: 0.026, blue: 0.018, alpha: 1)
        default: return NSColor(white: kind == .blackPaint ? 0.009 : 0.035, alpha: 1)
        }
    }

    private static func fallbackPaint(_ kind: LyricModeWallpaper) -> CGImage? {
        if kind == .chocolate { return painterlyChocolate }
        let kinds: [LyricModeWallpaper] = [.blackPaint, .charcoalPaint, .whitePaint, .bluePaint, .redPaint, .supermanPaint, .spidermanPaint]
        guard let index = kinds.firstIndex(of: kind) else { return nil }
        return cachedFallback(kind) { makePaintFallback(kind, index: index) }
    }

    private static var fallbackImages: [LyricModeWallpaper: CGImage] = [:]
    private static var fallbackRecency: [LyricModeWallpaper] = []
    private static var fallbackBuildCount = 0
    private static func cachedFallback(_ kind: LyricModeWallpaper, make: () -> CGImage?) -> CGImage? {
        if let image = fallbackImages[kind] {
            fallbackRecency.removeAll { $0 == kind }; fallbackRecency.append(kind)
            return image
        }
        guard let image = make() else { return nil }
        fallbackBuildCount += 1
        while fallbackRecency.count >= 2 {
            fallbackImages.removeValue(forKey: fallbackRecency.removeFirst())
        }
        fallbackImages[kind] = image; fallbackRecency.append(kind)
        return image
    }

    private static func makePaintFallback(_ kind: LyricModeWallpaper, index: Int) -> CGImage? {
        let width = 1024, height = 768
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(paintBase(kind).cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var seed = UInt64(index + 1) &* 0x4d414342
        func next() -> CGFloat { seed = seed &* 6_364_136_223_846_793_005 &+ 1; return CGFloat((seed >> 32) & 0xFFFF) / 65_535 }
        let palette: [NSColor]
        switch kind {
        case .whitePaint: palette = [NSColor(white: 1, alpha: 1), NSColor(srgbRed: 0.75, green: 0.71, blue: 0.64, alpha: 1)]
        case .bluePaint: palette = [.systemBlue, NSColor(srgbRed: 0.04, green: 0.18, blue: 0.28, alpha: 1)]
        case .redPaint: palette = [.systemRed, NSColor(srgbRed: 0.30, green: 0.04, blue: 0.08, alpha: 1)]
        case .supermanPaint: palette = [.systemBlue, .systemRed, .systemYellow]
        case .spidermanPaint: palette = [.systemRed, NSColor(srgbRed: 0.015, green: 0.045, blue: 0.14, alpha: 1), .black]
        default: palette = [NSColor(white: kind == .blackPaint ? 0.12 : 0.25, alpha: 1), .black]
        }
        context.setLineCap(.round)
        for stroke in 0..<280 {
            let x = next() * CGFloat(width), y = next() * CGFloat(height), span = 50 + next() * 340
            context.setStrokeColor(palette[stroke % palette.count].withAlphaComponent(kind == .whitePaint ? 0.08 : 0.07).cgColor)
            context.setLineWidth(8 + next() * 82); context.move(to: CGPoint(x: x, y: y))
            context.addCurve(to: CGPoint(x: x + span, y: y + span * 0.25), control1: CGPoint(x: x + span * 0.3, y: y + 40), control2: CGPoint(x: x + span * 0.7, y: y - 25)); context.strokePath()
        }
        if kind == .spidermanPaint {
            context.setStrokeColor(NSColor(white: 0.6, alpha: 0.045).cgColor); context.setLineWidth(1)
            let origin = CGPoint(x: 840, y: 680)
            for ray in 0..<12 {
                let angle = CGFloat(ray) * .pi / 6
                context.move(to: origin); context.addLine(to: CGPoint(x: origin.x + cos(angle) * 1100, y: origin.y + sin(angle) * 1100)); context.strokePath()
            }
            for radius in stride(from: CGFloat(80), to: 900, by: 90) { context.strokeEllipse(in: CGRect(x: origin.x-radius, y: origin.y-radius, width: radius*2, height: radius*2)) }
        }
        return context.makeImage()
    }

    /// Original deterministic paint texture used if the bundled image is absent.
    private static var painterlyChocolate: CGImage? {
        cachedFallback(.chocolate, make: makeChocolateFallback)
    }
    private static func makeChocolateFallback() -> CGImage? {
        let width = 1024, height = 768
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 0.08, green: 0.037, blue: 0.022, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var seed: UInt64 = 0x4d41434245415453
        func next() -> CGFloat { seed = seed &* 6_364_136_223_846_793_005 &+ 1; return CGFloat((seed >> 32) & 0xFFFF) / 65_535 }
        context.setLineCap(.round)
        for index in 0..<360 {
            let x = next() * CGFloat(width), y = next() * CGFloat(height), span = 40 + next() * 280
            let warm = index % 3 == 0
            context.setStrokeColor(CGColor(red: warm ? 0.30 : 0.12, green: warm ? 0.15 : 0.065,
                blue: warm ? 0.075 : 0.045, alpha: 0.018 + next() * 0.045))
            context.setLineWidth(14 + next() * 95)
            context.move(to: CGPoint(x: x, y: y))
            context.addCurve(to: CGPoint(x: x + span, y: y + span * 0.15),
                control1: CGPoint(x: x + span * 0.3, y: y + 35), control2: CGPoint(x: x + span * 0.65, y: y - 25))
            context.strokePath()
        }
        for _ in 0..<8_000 {
            context.setFillColor(CGColor(gray: next() > 0.5 ? 0.6 : 0, alpha: 0.022))
            context.fill(CGRect(x: next() * CGFloat(width), y: next() * CGFloat(height), width: 1, height: 1))
        }
        return context.makeImage()
    }

}

/// Shared decoded pixels prevent identical 4K files being decoded separately
/// for each display or every manual Lyric Mode entry. Keys include file identity
/// and modification metadata; retention is bounded, with no polling timer.
@MainActor
private final class LyricModeWallpaperImages {
    static let shared = LyricModeWallpaperImages()
    private struct Key: Hashable, Sendable {
        var url: URL
        var modified: Date?
        var size: Int?
    }
    private struct Entry {
        var key: Key
        var image: CGImage
        var bytes: Int
    }
    private var entries: [Entry] = []
    private var pending: [URL: [@MainActor (CGImage?, Bool) -> Void]] = [:]
    private let queue = DispatchQueue(label: "dev.kanha.macbeats.wallpaper-decode", qos: .userInitiated)
    private let byteLimit = 96 * 1_024 * 1_024

    func request(_ url: URL, completion: @escaping @MainActor (CGImage?, Bool) -> Void) {
        let url = url.standardizedFileURL
        if pending[url] != nil { pending[url]?.append(completion); return }
        pending[url] = [completion]
        queue.async { [self] in
            // File metadata can involve disk or an external volume as well;
            // none of it belongs in a click or display-frame callback.
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let key = Key(url: url, modified: values?.contentModificationDate, size: values?.fileSize)
            DispatchQueue.main.async { [weak self] in self?.resolve(key) }
        }
    }

    private func resolve(_ key: Key) {
        if let index = entries.firstIndex(where: { $0.key == key }) {
            let hit = entries.remove(at: index); entries.append(hit)
            let callbacks = pending.removeValue(forKey: key.url) ?? []
            callbacks.forEach { $0(hit.image, true) }
            return
        }
        queue.async { [self] in
            let image = Self.decode(key.url)
            DispatchQueue.main.async { [weak self] in self?.complete(key, image: image) }
        }
    }

    private func complete(_ key: Key, image: CGImage?) {
        if let image {
            // Replaced files should not keep their older decoded copy alive.
            entries.removeAll { $0.key.url == key.url }
            let bytes = image.bytesPerRow * image.height
            if bytes <= byteLimit {
                while entries.count >= 2 || entries.reduce(0, { $0 + $1.bytes }) + bytes > byteLimit { entries.removeFirst() }
                entries.append(.init(key: key, image: image, bytes: bytes))
            }
        }
        let callbacks = pending.removeValue(forKey: key.url) ?? []
        callbacks.forEach { $0(image, false) }
    }

    nonisolated private static func decode(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4_096, kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

@MainActor
private final class LyricModeClockDecoration: NSView {
    var mood: LyricModeClockStyle = .minimal
    var lyricStyle = "Simple"
    var accent = NSColor.white
    var ink = NSColor.white
    var darkInk = false
    var hour = 12, minute = 34
    var digitFont = NSFont.monospacedDigitSystemFont(ofSize:64,weight:.semibold)
    var refinement = 3
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let context=NSGraphicsContext.current?.cgContext
        context?.saveGState(); defer {context?.restoreGState()}
        let scale=bounds.width/460
        context?.scaleBy(x:scale,y:scale)
        let canvasBounds=NSRect(x:0,y:0,width:460,height:174)
        if refinement >= 3 && [.digital,.splitFlap].contains(mood) { drawDigits(); return }
        if refinement >= 3 { drawFinishMarks() }
        switch mood {
        case .condensed:
            accent.withAlphaComponent(0.55).setFill()
            for x in [CGFloat(4), CGFloat(10)] { NSBezierPath(rect: NSRect(x: x, y: 51, width: 2, height: 76)).fill() }
            accent.withAlphaComponent(0.20).setFill()
            NSBezierPath(rect: NSRect(x: 23, y: 8, width: canvasBounds.width - 47, height: 3)).fill()
        case .stencil:
            accent.withAlphaComponent(0.4).setStroke()
            let rails = NSBezierPath(); rails.lineWidth = 3
            for start in stride(from: CGFloat(12), to: canvasBounds.width - 24, by: 62) {
                rails.move(to: NSPoint(x: start, y: 9)); rails.line(to: NSPoint(x: min(start + 43, canvasBounds.width - 12), y: 9))
            }
            rails.stroke()
            accent.withAlphaComponent(0.15).setFill()
            for index in 0..<4 { NSBezierPath(rect: NSRect(x: canvasBounds.width - 54 + CGFloat(index) * 8, y: 145, width: 3, height: 13)).fill() }
        case .splitFlap:
            let available = canvasBounds.width - 40, cell = available / 6
            for index in 0..<6 {
                let tile = NSRect(x: 20 + CGFloat(index) * cell + 2, y: 47, width: cell - 4, height: 94)
                accent.withAlphaComponent(0.055).setFill(); NSBezierPath(roundedRect: tile, xRadius: 5, yRadius: 5).fill()
                accent.withAlphaComponent(0.14).setStroke()
                let crease = NSBezierPath(); crease.move(to: NSPoint(x: tile.minX + 2, y: tile.midY)); crease.line(to: NSPoint(x: tile.maxX - 2, y: tile.midY)); crease.lineWidth = 0.6; crease.stroke()
            }
        case .orbit:
            if refinement >= 2 {
                for radius in [CGFloat(69),75] { accent.withAlphaComponent(0.20).setStroke();let p=NSBezierPath(ovalIn:NSRect(x:327-radius,y:94-radius,width:radius*2,height:radius*2));p.lineWidth=0.7;p.stroke() }
                for i in 0..<12 {let a=CGFloat(i) * .pi / 6;let p=NSBezierPath();p.move(to:NSPoint(x:327+cos(a)*76,y:94+sin(a)*76));p.line(to:NSPoint(x:327+cos(a)*81,y:94+sin(a)*81));p.lineWidth=0.8;p.stroke()}
            }
            let center = NSPoint(x: canvasBounds.width - 33, y: canvasBounds.height - 27)
            accent.withAlphaComponent(0.32).setStroke()
            let orbit = NSBezierPath(ovalIn: NSRect(x: center.x - 21, y: center.y - 9, width: 42, height: 18)); orbit.lineWidth = 0.8; orbit.stroke()
            let orbit2 = NSBezierPath(ovalIn: NSRect(x: center.x - 9, y: center.y - 21, width: 18, height: 42)); orbit2.lineWidth = 0.8; orbit2.stroke()
            accent.withAlphaComponent(0.7).setFill(); NSBezierPath(ovalIn: NSRect(x: center.x-2, y: center.y-2, width: 4, height: 4)).fill()
        case .terminal:
            accent.withAlphaComponent(0.26).setStroke()
            let border = NSBezierPath(roundedRect: canvasBounds.insetBy(dx: 4, dy: 4), xRadius: 7, yRadius: 7); border.lineWidth = 0.7; border.stroke()
            accent.withAlphaComponent(0.65).setFill(); NSBezierPath(rect: NSRect(x: canvasBounds.width - 40, y: 22, width: 13, height: 3)).fill()
            for index in 0..<3 { accent.withAlphaComponent(0.15 + CGFloat(index) * 0.13).setFill(); NSBezierPath(ovalIn: NSRect(x: canvasBounds.width - 53 + CGFloat(index) * 10, y: 153, width: 4, height: 4)).fill() }
        case .varsity:
            if refinement >= 2 {
                for x in [CGFloat(18),257] {ink.withAlphaComponent(0.045).setFill();NSBezierPath(roundedRect:NSRect(x:x,y:43,width:185,height:103),xRadius:4,yRadius:4).fill()}
            }
            accent.withAlphaComponent(0.42).setStroke()
            let rules = NSBezierPath(); rules.lineWidth = 1.5
            for y in [CGFloat(6), CGFloat(11)] { rules.move(to: NSPoint(x: 13, y: y)); rules.line(to: NSPoint(x: canvasBounds.width-13, y: y)) }; rules.stroke()
            let flag = NSBezierPath(); flag.move(to: NSPoint(x: canvasBounds.width-40, y: 157)); flag.line(to: NSPoint(x: canvasBounds.width-18, y: 150)); flag.line(to: NSPoint(x: canvasBounds.width-40, y: 143)); flag.close(); flag.lineWidth = 1.4; flag.stroke()
        case .manga:
            accent.withAlphaComponent(0.32).setStroke()
            let box = NSBezierPath(); box.move(to: NSPoint(x: 7, y: 17)); box.line(to: NSPoint(x: 4, y: 139)); box.line(to: NSPoint(x: 16, y: 165)); box.line(to: NSPoint(x: canvasBounds.width-8, y: 160)); box.line(to: NSPoint(x: canvasBounds.width-3, y: 15)); box.line(to: NSPoint(x: canvasBounds.width-32, y: 12)); box.line(to: NSPoint(x: canvasBounds.width-47, y: 2)); box.line(to: NSPoint(x: canvasBounds.width-49, y: 12)); box.close(); box.lineWidth = 1.4; box.stroke()
            for offset in [CGFloat(0), CGFloat(7), CGFloat(14)] { let line = NSBezierPath(); line.move(to: NSPoint(x: canvasBounds.width-32+offset, y: 173)); line.line(to: NSPoint(x: canvasBounds.width-26+offset, y: 164)); line.lineWidth = 1; line.stroke() }
        case .alchemy:
            if refinement >= 2 {
                accent.withAlphaComponent(0.28).setStroke()
                for r in [CGFloat(73),80] {let p=NSBezierPath(ovalIn:NSRect(x:97-r,y:87-r,width:r*2,height:r*2));p.lineWidth=0.7;p.stroke()}
                for i in 0..<12 {let a=CGFloat(i) * .pi / 6;let p=NSBezierPath();p.move(to:NSPoint(x:97+cos(a)*75,y:87+sin(a)*75));p.line(to:NSPoint(x:97+cos(a)*79,y:87+sin(a)*79));p.lineWidth=0.6;p.stroke()}
                break
            }
            let ring = NSRect(x: canvasBounds.width-59, y: canvasBounds.height-56, width: 43, height: 43)
            accent.withAlphaComponent(0.38).setStroke()
            let circle = NSBezierPath(ovalIn: ring); circle.lineWidth = 0.8; circle.stroke()
            let triangle = NSBezierPath(); triangle.move(to: NSPoint(x: ring.midX, y: ring.maxY-4)); triangle.line(to: NSPoint(x: ring.minX+5, y: ring.minY+8)); triangle.line(to: NSPoint(x: ring.maxX-5, y: ring.minY+8)); triangle.close(); triangle.lineWidth = 0.8; triangle.stroke()
            let rail = NSBezierPath(); rail.move(to: NSPoint(x: 15, y: 7)); rail.line(to: NSPoint(x: canvasBounds.width-15, y: 7)); rail.lineWidth = 0.5; rail.stroke()
        case .shinobi:
            accent.withAlphaComponent(0.32).setStroke()
            for index in 0..<3 { let path = NSBezierPath(); let x = canvasBounds.width - 48 + CGFloat(index) * 11
                path.move(to: NSPoint(x: x, y: 151)); path.line(to: NSPoint(x: x+9, y: 163)); path.lineWidth = CGFloat(3-index)*0.6+0.5; path.lineCapStyle = .round; path.stroke() }
            let brush = NSBezierPath(); brush.move(to: NSPoint(x: 15, y: 7)); brush.curve(to: NSPoint(x: canvasBounds.width*0.58, y: 6), controlPoint1: NSPoint(x: 82, y: 15), controlPoint2: NSPoint(x: 163, y: 0)); brush.lineWidth = 3.5; brush.lineCapStyle = .round; brush.stroke()
        case .noir:
            accent.withAlphaComponent(0.22).setStroke()
            let frame = NSBezierPath(roundedRect: canvasBounds.insetBy(dx: 4, dy: 3), xRadius: 3, yRadius: 3); frame.lineWidth = 0.8; frame.stroke()
            accent.withAlphaComponent(0.32).setFill()
            for y in stride(from: CGFloat(17), to: canvasBounds.height-12, by: 19) {
                for x in [CGFloat(9), canvasBounds.width-14] { NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 5, height: 8), xRadius: 1, yRadius: 1).fill() }
            }
        case .digital:
            accent.withAlphaComponent(0.32).setStroke()
            for (x, y, sx, sy) in [(CGFloat(2), CGFloat(2), CGFloat(1), CGFloat(1)), (canvasBounds.maxX-2, 2, -1, 1),
                                    (2, canvasBounds.maxY-2, 1, -1), (canvasBounds.maxX-2, canvasBounds.maxY-2, -1, -1)] {
                let path = NSBezierPath(); path.move(to: NSPoint(x: x, y: y + sy * 14)); path.line(to: NSPoint(x: x, y: y))
                path.line(to: NSPoint(x: x + sx * 14, y: y)); path.lineWidth = 1; path.stroke()
            }
        case .editorial:
            accent.withAlphaComponent(0.35).setStroke()
            let line = NSBezierPath(); line.move(to: NSPoint(x: 12, y: 6)); line.line(to: NSPoint(x: canvasBounds.width - 12, y: 6)); line.lineWidth = 0.7; line.stroke()
        case .brush:
            accent.withAlphaComponent(0.32).setStroke()
            let stroke = NSBezierPath(); stroke.move(to: NSPoint(x: 12, y: 6))
            stroke.curve(to: NSPoint(x: canvasBounds.width * 0.75, y: 7), controlPoint1: NSPoint(x: canvasBounds.width * 0.28, y: 12), controlPoint2: NSPoint(x: canvasBounds.width * 0.5, y: -1))
            stroke.lineWidth = lyricStyle == "After Hours" ? 1.2 : 3; stroke.lineCapStyle = .round; stroke.stroke()
        case .comic:
            accent.withAlphaComponent(0.55).setStroke()
            let star = NSBezierPath(); let center = NSPoint(x: canvasBounds.width - 24, y: canvasBounds.height - 24)
            for i in 0..<16 { let radius: CGFloat = i % 2 == 0 ? 12 : 5
                let angle = CGFloat(i) * .pi / 8
                let p = NSPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                if i == 0 { star.move(to: p) } else { star.line(to: p) }
            }
            star.close(); star.lineWidth = 1.5; star.stroke()
        case .rounded:
            if refinement >= 2 {
                for x in [CGFloat(21),240] {
                    let face=NSRect(x:x,y:44,width:188,height:101)
                    ink.withAlphaComponent(darkInk ? 0.045 : 0.065).setFill();NSBezierPath(roundedRect:face,xRadius:27,yRadius:27).fill()
                    accent.withAlphaComponent(0.13).setStroke();let p=NSBezierPath(roundedRect:face.insetBy(dx:1,dy:1),xRadius:26,yRadius:26);p.lineWidth=0.7;p.stroke()
                }
                ink.withAlphaComponent(0.65).setFill();for y in [CGFloat(83),106] {NSBezierPath(ovalIn:NSRect(x:222,y:y,width:5,height:5)).fill()}
            }
            accent.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: NSRect(x: canvasBounds.width - 56, y: 18, width: 32, height: 5), xRadius: 2.5, yRadius: 2.5).fill()
        case .automatic, .minimal:
            if lyricStyle == "Constellation" || lyricStyle == "Orbit" {
                let points = [NSPoint(x: canvasBounds.width - 70, y: canvasBounds.height - 22), NSPoint(x: canvasBounds.width - 46, y: canvasBounds.height - 33), NSPoint(x: canvasBounds.width - 24, y: canvasBounds.height - 18)]
                accent.withAlphaComponent(0.22).setStroke()
                let line = NSBezierPath(); line.move(to: points[0]); line.line(to: points[1]); line.line(to: points[2]); line.lineWidth = 0.7; line.stroke()
                accent.withAlphaComponent(0.7).setFill()
                for (index, point) in points.enumerated() {
                    let side: CGFloat = index == 1 ? 3 : 2
                    NSBezierPath(ovalIn: NSRect(x: point.x-side/2, y: point.y-side/2, width: side, height: side)).fill()
                }
            }
        }
    }

    private func drawFinishMarks() {
        func line(_ x:CGFloat,_ y:CGFloat,_ x2:CGFloat,_ y2:CGFloat,_ width:CGFloat=1,_ alpha:CGFloat=0.3) {
            accent.withAlphaComponent(alpha).setStroke();let p=NSBezierPath();p.move(to:NSPoint(x:x,y:y));p.line(to:NSPoint(x:x2,y:y2));p.lineWidth=width;p.lineCapStyle = .round;p.stroke()
        }
        switch mood {
        case .rounded:
            for x in [CGFloat(27),246] {
                let glint=NSBezierPath();glint.move(to:NSPoint(x:x,y:119));glint.curve(to:NSPoint(x:x+28,y:139),controlPoint1:NSPoint(x:x,y:135),controlPoint2:NSPoint(x:x+10,y:139));glint.lineWidth=1.1;ink.withAlphaComponent(0.16).setStroke();glint.stroke()
                line(x+116,49,x+148,49,1,0.17)
            }
        case .editorial:
            for x in [CGFloat(6),450] {line(x,69,x,112,0.6,0.22)}
            line(212,3,248,3,1,0.45)
        case .brush:
            for i in 0..<9 {
                let p=NSBezierPath();p.move(to:NSPoint(x:17+CGFloat(i%3)*3,y:8+CGFloat(i)*0.7));p.curve(to:NSPoint(x:285+CGFloat(i%4)*13,y:9+CGFloat(i)*0.4),controlPoint1:NSPoint(x:80,y:20+CGFloat(i)),controlPoint2:NSPoint(x:188,y:2));p.lineWidth=CGFloat(i%3+1)*0.38;accent.withAlphaComponent(0.1).setStroke();p.stroke()
            }
            line(410,145,428,151,2,0.35);line(414,139,431,145,0.8,0.25)
        case .comic:
            line(211,76,225,107,2.4,0.6);line(223,78,236,109,1.1,0.35)
            for i in 0..<5 {ink.withAlphaComponent(0.1).setFill();NSBezierPath(ovalIn:NSRect(x:16+CGFloat(i)*5,y:22,width:1.4,height:1.4)).fill()}
        case .stencil:
            for x in [CGFloat(12),442] {line(x,36,x,48,1.2);line(x-4,42,x+4,42,0.8)}
        case .orbit:
            let p=NSBezierPath(ovalIn:NSRect(x:185,y:70,width:240,height:39));p.lineWidth=0.55;accent.withAlphaComponent(0.23).setStroke();p.stroke()
            ink.withAlphaComponent(0.8).setFill();NSBezierPath(ovalIn:NSRect(x:218,y:89,width:4,height:4)).fill()
        case .terminal:
            (">" as NSString).draw(at:NSPoint(x:13,y:76),withAttributes:[.font:NSFont.monospacedSystemFont(ofSize:21,weight:.medium),.foregroundColor:accent.withAlphaComponent(0.7)])
            line(22,31,431,31,0.5,0.13)
        case .varsity:
            for (text,x) in [("HOUR",CGFloat(32)),("MIN",CGFloat(269))] {(text as NSString).draw(at:NSPoint(x:x,y:131),withAttributes:[.font:NSFont.systemFont(ofSize:7,weight:.bold),.foregroundColor:ink.withAlphaComponent(0.5),.kern:1])}
            line(218,85,239,85,2,0.7);line(218,102,239,102,2,0.7)
        case .manga:
            line(284,144,310,163,1.8,0.3);line(291,138,318,157,0.9,0.3)
            line(325,26,437,26,0.6,0.2)
        case .alchemy:
            line(198,33,425,33,0.5,0.25);line(198,117,425,117,0.5,0.25)
            accent.withAlphaComponent(0.4).setFill();NSBezierPath(ovalIn:NSRect(x:94,y:83,width:6,height:2)).fill()
        case .shinobi:
            let p=NSBezierPath();for i in 0...42 {let t=CGFloat(i)/42,a=t * .pi * 4,r=t*13;let q=NSPoint(x:421+cos(a)*r,y:112+sin(a)*r);if i==0 {p.move(to:q)}else{p.line(to:q)}};p.lineWidth=0.8;accent.withAlphaComponent(0.26).setStroke();p.stroke()
        case .noir:
            line(25,29,435,29,0.5,0.2);line(25,139,435,139,0.5,0.2)
        default: break
        }
    }

    private func drawDigits() {
        let digits=[hour/10,hour%10,minute/10,minute%10]
        let xPositions:[CGFloat] = [27,119,254,346]
        if mood == .digital {
            let masks=[0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f]
            let segments:[(CGFloat,CGFloat,CGFloat,CGFloat)] = [(7,88,61,88),(66,82,66,50),(66,39,66,7),(7,1,61,1),(2,7,2,39),(2,50,2,82),(7,45,61,45)]
            for (index,digit) in digits.enumerated() {
                for (segment,endpoints) in segments.enumerated() {
                    let on=masks[digit] & (1<<segment) != 0
                    ink.withAlphaComponent(on ? 0.94 : 0.045).setStroke()
                    let p=NSBezierPath();p.move(to:NSPoint(x:xPositions[index]+endpoints.0,y:45+endpoints.1));p.line(to:NSPoint(x:xPositions[index]+endpoints.2,y:45+endpoints.3));p.lineWidth=5.2;p.lineCapStyle = .round;p.stroke()
                }
            }
            accent.withAlphaComponent(0.8).setFill();for y in [CGFloat(73),103] {NSBezierPath(roundedRect:NSRect(x:218,y:y,width:5,height:5),xRadius:1,yRadius:1).fill()}
            accent.withAlphaComponent(0.2).setStroke();let rail=NSBezierPath();rail.move(to:NSPoint(x:29,y:35));rail.line(to:NSPoint(x:422,y:35));rail.lineWidth=0.5;rail.stroke()
            for i in 0..<24 {let x=CGFloat(29+i*17);let p=NSBezierPath();p.move(to:NSPoint(x:x,y:34));p.line(to:NSPoint(x:x,y:i%4==0 ? 29 : 32));p.lineWidth=0.5;p.stroke()}
        } else {
            for (index,digit) in digits.enumerated() {
                let face=NSRect(x:xPositions[index]-7,y:44,width:82,height:101)
                (darkInk ? NSColor(white:0.86,alpha:1) : NSColor(white:0.09,alpha:1)).setFill();NSBezierPath(roundedRect:face,xRadius:7,yRadius:7).fill()
                accent.withAlphaComponent(0.17).setStroke();let edge=NSBezierPath(roundedRect:face.insetBy(dx:0.5,dy:0.5),xRadius:7,yRadius:7);edge.lineWidth=0.7;edge.stroke()
                let font=NSFont(descriptor:digitFont.fontDescriptor,size:66) ?? digitFont
                let attributes:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:ink]
                let text=String(digit) as NSString,size=text.size(withAttributes:attributes)
                text.draw(at:NSPoint(x:face.midX-size.width/2,y:face.midY-size.height/2+4),withAttributes:attributes)
                (darkInk ? NSColor.white : NSColor.black).withAlphaComponent(0.42).setStroke();let seam=NSBezierPath();seam.move(to:NSPoint(x:face.minX+2,y:face.midY));seam.line(to:NSPoint(x:face.maxX-2,y:face.midY));seam.lineWidth=0.75;seam.stroke()
                accent.withAlphaComponent(0.4).setFill();for x in [face.minX+2,face.maxX-4] {NSBezierPath(ovalIn:NSRect(x:x,y:face.midY-1,width:2,height:2)).fill()}
            }
            ink.withAlphaComponent(0.45).setFill();for y in [CGFloat(80),105] {NSBezierPath(ovalIn:NSRect(x:221,y:y,width:3,height:3)).fill()}
        }
    }
}

/// App-owned clock artwork stays above lyric layers without taking input.
@MainActor private final class LyricModeClockForegroundView: NSView {
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

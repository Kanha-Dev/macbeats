import AppKit

/// Screen lighting has its own palette policy; lyric text colors stay separate.
enum LightColorSource: String, CaseIterable, Codable, Sendable {
    case albumArtwork, macWallpaper, lyricModeWallpaper, custom
    var title: String {
        switch self {
        case .albumArtwork: return "Album artwork"
        case .macWallpaper: return "Mac wallpaper"
        case .lyricModeWallpaper: return "Lyric Mode wallpaper"
        case .custom: return "Custom"
        }
    }
    var detail: String {
        switch self {
        case .albumArtwork: return "Follow the current song’s cover."
        case .macWallpaper: return "Use each display’s desktop picture."
        case .lyricModeWallpaper: return "Follow the canvas selected for each screen."
        case .custom: return "Choose two colors just for the lights."
        }
    }
    var symbol: String {
        switch self {
        case .albumArtwork: return "square.stack"
        case .macWallpaper: return "desktopcomputer"
        case .lyricModeWallpaper: return "photo.on.rectangle.angled"
        case .custom: return "paintpalette"
        }
    }
}

enum ReelSetupPreset: String, CaseIterable {
    case amberConstellation = "Amber Constellation · Reels 2 & 3"
    case pinkFisheye = "Pink Fisheye · Reel 1"
}

/// The app chrome has its own preference; it never selects a lyric scene.
enum MacBeatsAppTheme: String, CaseIterable, Sendable {
    case original = "Original", constellation = "Constellation", visual = "Visual"
    case spiderman = "Spiderman", superman = "Superman", blueLock = "Blue Lock"
    case haikyuu = "Haikyuu", naruto = "Naruto", fullmetalAlchemist = "Fullmetal Alchemist", jjk = "JJK"

    /// Keep the stored enum value decodable while retiring its picker entry.
    static var allCases: [Self] {
        [.original, .constellation, .visual, .spiderman, .superman, .blueLock,
         .haikyuu, .naruto, .fullmetalAlchemist]
    }
}

/// Original can follow macOS or preview either native appearance. This affects
/// application chrome only; wallpapers and lyric palettes remain independent.
enum BeatsOriginalAppearance: String, CaseIterable, Sendable {
    case system = "System", light = "Light", dark = "Dark"
}

enum DisplayTargetMode: String, CaseIterable, Codable, Sendable {
    case all = "All displays", primary = "Primary display", selected = "Selected displays"
}

struct DisplaySelection: Codable, Equatable, Sendable {
    var mode: DisplayTargetMode = .all
    var selectedIDs: Set<String> = []
    /// Retains the previous all-displays exclusions during upgrade.
    var excludedIDs: Set<String> = []
    var fallbackToPrimary = true
}

struct DisplayRouting: Equatable, Sendable {
    var desktop = DisplaySelection()
    var lockScreen = DisplaySelection()
    var lights = DisplaySelection()
}

/// A bounded, portable palette value. AppKit colors remain on the main actor.
struct DisplayLyricColor: Codable, Equatable, Sendable {
    var red: Double; var green: Double; var blue: Double
    init(red: Double, green: Double, blue: Double) { self.red = Self.unit(red); self.green = Self.unit(green); self.blue = Self.unit(blue) }
    init(_ color: NSColor) {
        let value = color.usingColorSpace(.sRGB) ?? .white
        red = value.redComponent; green = value.greenComponent; blue = value.blueComponent
    }
    var nsColor: NSColor { NSColor(srgbRed: Self.unit(red), green: Self.unit(green), blue: Self.unit(blue), alpha: 1) }
    private static func unit(_ v: Double) -> Double { v.isFinite ? min(1,max(0,v)) : 1 }
}

/// One saved unlocked fullscreen scene per physical display UUID. Playback and
/// word timing are shared; appearance never writes the desktop/lock profiles.
struct DisplayLyricModeProfile: Codable, Equatable, Sendable {
    var displayName = "Display"
    var style: LyricVisualStyle = .simple
    var wallpaper: LyricModeWallpaper = .blackPaint
    var clockStyle: LyricModeClockStyle = .automatic
    var clockX = 0.18, clockY = 0.84
    var fontScale = 1.0
    var fontName = "System"
    var animationIntensity = 1.0
    var opacity = 1.0
    var autoSync = true
    var primary = DisplayLyricColor(.white)
    var highlight = DisplayLyricColor(.systemPink)
    var secondary = DisplayLyricColor(.systemBlue)
    var showLights = true
    var controlsCollapsed = false
    var controlsHidden = false
    var customImagePath = ""
    var customImageBookmark: Data?
    // Optional additions keep 1.38 display profiles decodable.
    var wallpaperFollowsStyle: Bool?
    var wallpaperDesignVariant: Int?
    var blueLockDesign: BlueLockDesign?
    var clockPosition: NSPoint {
        get { NSPoint(x:clockX,y:clockY) }
        set { clockX = newValue.x; clockY = newValue.y }
    }
    var sanitized: Self {
        var value = self
        func bounded(_ x:Double,_ low:Double,_ high:Double,_ fallback:Double)->Double {x.isFinite ? min(high,max(low,x)) : fallback}
        value.clockX = bounded(clockX,0,1,0.18);value.clockY = bounded(clockY,0,1,0.84)
        value.fontScale = bounded(fontScale,0.4,3,1);value.opacity = bounded(opacity,0.15,1,1)
        value.animationIntensity = bounded(animationIntensity,0,2,1)
        value.displayName = String(displayName.prefix(256));value.fontName = String(fontName.prefix(256))
        value.customImagePath = String(customImagePath.prefix(8192))
        if (customImageBookmark?.count ?? 0)>262_144 {value.customImageBookmark = nil}
        value.wallpaperDesignVariant = wallpaperDesignVariant.map { min(2,max(0,$0)) }
        value.primary = DisplayLyricColor(primary.nsColor);value.highlight = DisplayLyricColor(highlight.nsColor);value.secondary = DisplayLyricColor(secondary.nsColor)
        return value
    }
    var wallpaperURL: URL? {
        guard wallpaper == .custom else {return wallpaper.resourceName.flatMap{Bundle.main.url(forResource:$0,withExtension:"png")}}
        if let customImageBookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData:customImageBookmark,options:[.withoutUI,.withoutMounting],bookmarkDataIsStale:&stale) {return url}
        }
        return customImagePath.isEmpty ? nil : URL(fileURLWithPath:customImagePath)
    }
    mutating func setCustomImage(_ url:URL) {
        guard url.isFileURL else {return}
        customImagePath = url.path
        customImageBookmark = try? url.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil)
        wallpaper = .custom
    }
}

enum LyricModeClockStyle: String, CaseIterable, Codable, Sendable {
    case automatic = "Match style", minimal = "Minimal", rounded = "Rounded", editorial = "Editorial"
    case digital = "Digital", brush = "Brush", comic = "Comic"
    case condensed = "Condensed", stencil = "Stencil", splitFlap = "Split flap", orbit = "Orbit", terminal = "Terminal"
    case varsity = "Varsity", manga = "Manga", alchemy = "Alchemy", shinobi = "Shinobi", noir = "Noir"

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        if value == "Match lyrics" { self = .automatic; return }
        guard let style = Self(rawValue: value) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown clock style")
        }
        self = style
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum LyricModeWallpaper: String, CaseIterable, Codable, Sendable {
    case chocolate = "Chocolate paint", albumArt = "Album artwork", charcoal = "Charcoal", custom = "Custom image"
    case blackPaint = "Black paint", charcoalPaint = "Charcoal paint", whitePaint = "White paint", bluePaint = "Blue paint"
    case redPaint = "Red paint", supermanPaint = "Superman paint", spidermanPaint = "Spiderman paint"
    case obsidianPaint = "Obsidian paint", graphitePaint = "Graphite paint", ashPaint = "Ash paint"
    case spiderNoirPaint = "Spider noir paint", blueLockNoirPaint = "Blue Lock noir paint", haikyuuNoirPaint = "Haikyuu noir paint"

    case matchLyrics = "Match lyric style"
    case sceneSimple = "Simple · Quiet studio", sceneShip = "Ship · Night horizon"
    case sceneFisheye = "Fisheye Visual · Electric lens", sceneVisual = "Visual · Cobalt poster"
    case sceneConstellation = "Constellation · Golden sky", sceneSpotlight = "Spotlight · Velvet stage"
    case sceneRibbon = "Ribbon · Silk current", sceneDivide = "Divide Ink · Blue canvas"
    case sceneSharks = "Sharks · Deep water", sceneMichael = "Michael · Hollywood night"
    case sceneSunflower = "Sunflower · Neon skyline", sceneSpider = "Spiderman · Midnight silk"
    case scenePunk = "Punk Rock · Hope in color", sceneHaikyuu = "Haikyuu · Charcoal court"
    case sceneBlueLock = "Blue Lock · Ego chamber", sceneNaruto = "Naruto · Ember manga"
    case sceneFullmetal = "Full Metal · Crimson alchemy"

    var sceneStyle: LyricVisualStyle? {
        switch self {
        case .sceneSimple: return .simple
        case .sceneShip: return .ship
        case .sceneFisheye: return .fisheyeVisual
        case .sceneVisual: return .visual
        case .sceneConstellation: return .constellation
        case .sceneSpotlight: return .spotlight
        case .sceneRibbon: return .ribbon
        case .sceneDivide: return .divideInk
        case .sceneSharks: return .sharks
        case .sceneMichael: return .moonwalk
        case .sceneSunflower: return .sunflower
        case .sceneSpider: return .spiderVerse
        case .scenePunk: return .punkRocker
        case .sceneHaikyuu: return .haikyuu
        case .sceneBlueLock: return .blueLock
        case .sceneNaruto: return .shinobi
        case .sceneFullmetal: return .alchemy
        default: return nil
        }
    }
    static func scene(for style: LyricVisualStyle) -> Self { allCases.first { $0.sceneStyle == style } ?? .sceneSimple }
    var isStyleScene: Bool {self == .matchLyrics || sceneStyle != nil}
    func resolvedSceneStyle(lyrics:LyricVisualStyle)->LyricVisualStyle? {self == .matchLyrics ? lyrics : sceneStyle}

    var resourceName: String? {
        switch self {
        case .chocolate: return "ChocolatePaint"
        case .blackPaint: return "BlackPaint"
        case .charcoalPaint: return "CharcoalPaint"
        case .whitePaint: return "WhitePaint"
        case .bluePaint: return "BluePaint"
        case .redPaint: return "RedPaint"
        case .supermanPaint: return "SupermanPaint"
        case .spidermanPaint: return "SpidermanPaint"
        case .obsidianPaint: return "ObsidianPaint"
        case .graphitePaint: return "GraphitePaint"
        case .ashPaint: return "AshPaint"
        case .spiderNoirPaint: return "SpiderNoirPaint"
        case .blueLockNoirPaint: return "BlueLockNoirPaint"
        case .haikyuuNoirPaint: return "HaikyuuNoirPaint"
        default: return nil
        }
    }
}

/// Relocation bookmarks for explicitly chosen folders. This local app is not
/// sandboxed: ordinary bookmarks retain identity without an open security-scope
/// lease or requesting access when Settings opens. Originals are never copied.
struct LyricWallpaperFolder: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var path: String
    var bookmark: Data?
    var styleCategories: [String]? = nil
    var resolvedURL: URL? {
        if let bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData:bookmark,options:[.withoutUI,.withoutMounting],bookmarkDataIsStale:&stale) { return url }
        }
        return path.isEmpty ? nil : URL(fileURLWithPath:path,isDirectory:true)
    }
}


/// A chosen canvas for a lyric-style category. Images remain in user folders.
struct StyleWallpaperSelection: Codable, Equatable, Sendable {
    var wallpaper: LyricModeWallpaper
    var designVariant = 0
    var imagePath = ""
    var bookmark: Data?
    var sanitized: Self {
        var v=self;v.designVariant=min(2,max(0,designVariant));v.imagePath=String(imagePath.prefix(8192))
        if (v.bookmark?.count ?? 0)>262_144 {v.bookmark=nil};return v
    }
    var imageURL: URL? {
        guard wallpaper == .custom else {return nil}
        if let bookmark {var stale=false;if let url=try? URL(resolvingBookmarkData:bookmark,options:[.withoutUI,.withoutMounting],bookmarkDataIsStale:&stale){return url}}
        return imagePath.isEmpty ? nil:URL(fileURLWithPath:imagePath)
    }
}
struct CategorizedWallpaperImage: Codable, Equatable, Sendable, Identifiable {
    var category: String
    var path: String
    var bookmark: Data?
    var id: String { category+"|"+path }
    var url: URL? { StyleWallpaperSelection(wallpaper:.custom,imagePath:path,bookmark:bookmark).imageURL }
}
struct ResolvedStyleWallpaper {
    let wallpaper: LyricModeWallpaper
    let designVariant: Int
    let url: URL?
}


struct LockLyricsRegion: Equatable {
    var x: Double = 0.10
    var y: Double = 0.26
    var width: Double = 0.80
    var height: Double = 0.46
    var clamped: LockLyricsRegion {
        let w = width.isFinite ? min(1, max(0.12, width)) : 0.8
        let h = height.isFinite ? min(1, max(0.10, height)) : 0.46
        return .init(x: min(1 - w, max(0, x.isFinite ? x : 0.1)),
                     y: min(1 - h, max(0, y.isFinite ? y : 0.26)), width: w, height: h)
    }
    var rect: NSRect { let v = clamped; return NSRect(x: v.x, y: v.y, width: v.width, height: v.height) }
}

struct LyricPresentationSettings {
    let style: LyricVisualStyle
    let primary: NSColor
    let highlight: NSColor
    let secondary: NSColor
    let fontName: String
    let fontScale: Double
    let autoSync: Bool
    let darkBackdrop: Bool
    let opacity: Double
    let animationIntensity: Double
    var blueLockDesign: BlueLockDesign = .egoStrike
}

@MainActor
final class AppSettings {
    private let defaults: UserDefaults
    private var cachedSharedProfile: (data:Data,profile:DisplayLyricModeProfile)?
    private var cachedDisplayProfiles: (data:Data, profiles:[String:DisplayLyricModeProfile])?
    private var categoryChoiceCache: (data:Data,values:[String:StyleWallpaperSelection])?
    private var categoryURLCache: [String:(choice:StyleWallpaperSelection,url:URL?)] = [:]
    private var displayWallpaperCache: [String:(profile:DisplayLyricModeProfile,url:URL?)] = [:]
    private var cachedWallpaperURL: (path:String, bookmark:Data?, url:URL?, checked:TimeInterval)?
    var changed: (() -> Void)?
    private(set) var presentationRevision: UInt64 = 0
    private func notifyChange() { presentationRevision &+= 1; changed?() }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        retireArtworkStudyPreferences()
        retireLightVersions()
        // Capture the previous custom light colors once. Subsequent lyric
        // palette edits cannot silently change the independent light palette.
        for (key, legacy, fallback) in [("lightCustomPrimary", "highlight", NSColor(srgbRed: 0.71, green: 0.28, blue: 0.42, alpha: 1)),
                                        ("lightCustomSecondary", "primary", NSColor(srgbRed: 0.78, green: 0.50, blue: 0.59, alpha: 1))] {
            if defaults.object(forKey: key) == nil {
                let rgb = DisplayLyricColor(color(legacy, fallback: fallback))
                defaults.set([rgb.red, rgb.green, rgb.blue, 1], forKey: key)
            }
        }
    }

    private func retireLightVersions() {
        if defaults.object(forKey: "wavePerimeterDesign") != nil {
            defaults.removeObject(forKey: "wavePerimeterDesign")
        }
        if ["Aurora Ribbon", "Pulse Contour"].contains(defaults.string(forKey: "ambientMode") ?? "") {
            defaults.set(AmbientAnimationMode.perimeter.rawValue, forKey: "ambientMode")
        }
        if var versions = defaults.dictionary(forKey: "lightMotionVersions") {
            var changed = false
            for mode in [AmbientAnimationMode.wavePerimeter, .cometTrail, .plasmaStorm, .emberWake] {
                if versions.removeValue(forKey: mode.rawValue) != nil { changed = true }
            }
            if changed {
                if versions.isEmpty { defaults.removeObject(forKey: "lightMotionVersions") }
                else { defaults.set(versions, forKey: "lightMotionVersions") }
            }
        }
        if let old = defaults.string(forKey: "blueLockDesign"), old != BlueLockDesign.egoStrike.rawValue {
            defaults.set(BlueLockDesign.egoStrike.rawValue, forKey: "blueLockDesign")
        }
    }

    /// Final artwork is authored per style. Remove only its retired choice
    /// metadata; raw JSON preserves unknown fields and custom-image bookmarks.
    private func retireArtworkStudyPreferences() {
        for key in ["lyricBackdropVariants", "lyricArtworkSelectionsV139"] {
            if defaults.object(forKey: key) != nil { defaults.removeObject(forKey: key) }
        }
        for (key, limit, isCollection) in [("displayLyricModeProfiles", 2_097_152, true),
                                            ("sharedDisplayLyricModeProfile", 524_288, false)] {
            guard let data = defaults.data(forKey: key), data.count <= limit,
                  var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            var removed = false
            if isCollection {
                guard object.count <= 64,
                      object.allSatisfy({ !$0.key.isEmpty && $0.key.count <= 256 && $0.value is [String: Any] }) else { continue }
                for id in Array(object.keys) {
                    var profile = object[id] as! [String: Any]
                    var changed = false
                    for key in ["artworkVariants", "artworkChoices"] { if profile.removeValue(forKey: key) != nil { changed = true } }
                    if changed { object[id] = profile; removed = true }
                }
            } else {
                for key in ["artworkVariants", "artworkChoices"] { if object.removeValue(forKey: key) != nil { removed = true } }
            }
            guard removed, JSONSerialization.isValidJSONObject(object),
                  let cleaned = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]),
                  cleaned.count <= limit else { continue }
            defaults.set(cleaned, forKey: key)
        }
    }

    /// Presentation-only; toggling the Settings preview does not refresh playback.
    var settingsPreviewEnabled: Bool {
        get { defaults.object(forKey:"settingsPreviewEnabled") == nil ? true : defaults.bool(forKey:"settingsPreviewEnabled") }
        set { defaults.set(newValue,forKey:"settingsPreviewEnabled") }
    }

    static let appThemeWillChangeNotification = Notification.Name("MacBeatsAppThemeWillChange")

    var appTheme: MacBeatsAppTheme {
        get {
            let stored = MacBeatsAppTheme(rawValue: defaults.string(forKey: "macBeatsAppTheme") ?? "") ?? .original
            return stored == .jjk ? .visual : stored
        }
        set {
            let next = newValue == .jjk ? MacBeatsAppTheme.visual : newValue
            let previous = appTheme
            guard previous != next else {return}
            NotificationCenter.default.post(name:Self.appThemeWillChangeNotification,object:self,
                userInfo:["old":previous.rawValue,"new":next.rawValue])
            defaults.set(newValue.rawValue, forKey: "macBeatsAppTheme"); notifyChange()
        }
    }
    var originalAppearance: BeatsOriginalAppearance {
        get { BeatsOriginalAppearance(rawValue: defaults.string(forKey: "macBeatsOriginalAppearance") ?? "") ?? .system }
        set {
            guard originalAppearance != newValue else { return }
            if appTheme == .original {
                NotificationCenter.default.post(name:Self.appThemeWillChangeNotification,object:self,
                    userInfo:["old":"Original:"+originalAppearance.rawValue,"new":"Original:"+newValue.rawValue,"kind":"appearance"])
            }
            defaults.set(newValue.rawValue, forKey: "macBeatsOriginalAppearance"); notifyChange()
        }
    }
    var appThemeMotionEnabled: Bool {
        get { defaults.object(forKey: "macBeatsThemeMotion") == nil ? true : defaults.bool(forKey: "macBeatsThemeMotion") }
        set {
            guard appThemeMotionEnabled != newValue else { return }
            defaults.set(newValue, forKey: "macBeatsThemeMotion"); notifyChange()
        }
    }
    var displayLyricModeProfiles: [String:DisplayLyricModeProfile] {
        guard let data = defaults.data(forKey:"displayLyricModeProfiles"), data.count <= 2_097_152 else {return [:]}
        if let cachedDisplayProfiles, cachedDisplayProfiles.data == data {return cachedDisplayProfiles.profiles}
        guard let decoded = try? JSONDecoder().decode([String:DisplayLyricModeProfile].self,from:data),decoded.count <= 64,
              decoded.keys.allSatisfy({!$0.isEmpty && $0.count <= 256}) else {return [:]}
        let profiles = decoded.mapValues(\.sanitized)
        cachedDisplayProfiles = (data,profiles);return profiles
    }
    var displaySettingsLinked: Bool {defaults.bool(forKey:"displaySettingsLinked")}
    private var sharedDisplayProfile: DisplayLyricModeProfile? {
        guard let data = defaults.data(forKey:"sharedDisplayLyricModeProfile"),data.count <= 524_288 else {return nil}
        if let cachedSharedProfile,cachedSharedProfile.data == data {return cachedSharedProfile.profile}
        guard let profile = try? JSONDecoder().decode(DisplayLyricModeProfile.self,from:data) else {return nil}
        let value = profile.sanitized;cachedSharedProfile = (data,value);return value
    }
    func setDisplaySettingsLinked(_ enabled:Bool,from display:DisplayDescriptor? = nil) {
        guard displaySettingsLinked != enabled else {return}
        if enabled {
            guard let display else {return}
            var value = independentDisplayLyricModeProfile(for:display);value.displayName = "All displays"
            guard let data = try? JSONEncoder().encode(value),data.count <= 524_288 else {return}
            defaults.set(data,forKey:"sharedDisplayLyricModeProfile");cachedSharedProfile = (data,value)
        }
        defaults.set(enabled,forKey:"displaySettingsLinked");displayWallpaperCache.removeAll();notifyChange()
    }
    func displayLyricModeProfile(for display:DisplayDescriptor) -> DisplayLyricModeProfile {
        if displaySettingsLinked, var value = sharedDisplayProfile {value.displayName = display.name;return value}
        return independentDisplayLyricModeProfile(for:display)
    }
    func effectiveDisplayLyricModeProfile(forSavedID displayID:String)->DisplayLyricModeProfile? {
        guard let saved = displayLyricModeProfiles[displayID] else {return nil}
        if displaySettingsLinked, var value = sharedDisplayProfile {value.displayName = saved.displayName;return value}
        return saved
    }
    private func independentDisplayLyricModeProfile(for display:DisplayDescriptor) -> DisplayLyricModeProfile {
        if let saved = displayLyricModeProfiles[display.id] {return saved}
        let appearance = appearance(forLocked:true)
        var value = DisplayLyricModeProfile()
        value.displayName = display.name;value.style = appearance.style
        value.fontName = appearance.fontName;value.fontScale = appearance.fontScale
        value.animationIntensity = appearance.animationIntensity;value.opacity = appearance.opacity
        value.blueLockDesign = appearance.blueLockDesign
        value.autoSync = appearance.autoSync;value.primary = .init(appearance.primary)
        value.highlight = .init(appearance.highlight);value.secondary = .init(appearance.secondary)
        value.wallpaperFollowsStyle = lyricModeWallpaperFollowsStyle;value.wallpaperDesignVariant = lyricModeWallpaperDesignVariant
        value.wallpaper = lyricModeWallpaper;value.clockStyle = lyricModeClockStyle
        value.clockPosition = lyricModeClockPosition;value.customImagePath = lyricModeWallpaperPath
        value.customImageBookmark = defaults.data(forKey:"lyricModeWallpaperBookmark")
        return value.sanitized
    }
    func ensureDisplayLyricModeProfile(for display:DisplayDescriptor) {
        var profiles = displayLyricModeProfiles
        guard profiles[display.id] == nil,profiles.count < 64 else {return}
        profiles[display.id] = displayLyricModeProfile(for:display);writeDisplayProfiles(profiles)
    }
    func setDisplayLyricModeProfile(_ value:DisplayLyricModeProfile,for displayID:String) {
        guard !displayID.isEmpty,displayID.count <= 256 else {return}
        var profiles = displayLyricModeProfiles;var next = value.sanitized
        if displaySettingsLinked {
            next.displayName = "All displays"
            guard sharedDisplayProfile != next,let data = try? JSONEncoder().encode(next),data.count <= 524_288 else {return}
            defaults.set(data,forKey:"sharedDisplayLyricModeProfile");cachedSharedProfile = (data,next)
            displayWallpaperCache.removeAll();notifyChange();return
        }
        guard profiles[displayID] != next,profiles[displayID] != nil || profiles.count < 64 else {return}
        profiles[displayID] = next;writeDisplayProfiles(profiles)
    }
    func removeDisplayLyricModeProfile(for displayID:String) {
        var profiles = displayLyricModeProfiles;guard profiles.removeValue(forKey:displayID) != nil else {return}
        writeDisplayProfiles(profiles)
    }
    private func writeDisplayProfiles(_ profiles:[String:DisplayLyricModeProfile]) {
        guard let data = try? JSONEncoder().encode(profiles),data.count <= 2_097_152 else {return}
        defaults.set(data,forKey:"displayLyricModeProfiles");cachedDisplayProfiles = (data,profiles)
        displayWallpaperCache = displayWallpaperCache.filter{profiles[$0.key] == $0.value.profile};notifyChange()
    }
    func displayLyricModeWallpaperURL(for displayID:String,profile:DisplayLyricModeProfile)->URL? {
        if let value = displayWallpaperCache[displayID],value.profile == profile {return value.url}
        let url = profile.wallpaperURL;displayWallpaperCache[displayID] = (profile,url);return url
    }

    static let musicServicePreferenceValues = ["automatic", "appleMusic", "youtubeMusic", "spotify"]
    static let musicAppPreferenceValues = ["automatic", "youtubeMusic", "youtube-music-chrome", "youtube-music-safari", "spotify", "spotify-app", "spotify-safari", "spotify-chrome", "appleMusic", "apple-music-app", "apple-music-safari", "apple-music-chrome"]
    static func musicService(_ value: String) -> String {
        switch value {
        case "youtubeMusic", "youtube-music-chrome", "youtube-music-safari": return "youtubeMusic"
        case "spotify", "spotify-app", "spotify-safari", "spotify-chrome": return "spotify"
        case "appleMusic", "apple-music-app", "apple-music-safari", "apple-music-chrome": return "appleMusic"
        default: return "automatic"
        }
    }
    static func musicAppPreferenceLabel(_ value: String) -> String {
        let service = musicService(value)
        let name = service == "youtubeMusic" ? "YouTube Music" : service == "spotify" ? "Spotify" : service == "appleMusic" ? "Apple Music" : "Automatic"
        if value.hasSuffix("-safari") { return name + " · Safari" }
        if value.hasSuffix("-chrome") { return name + " · Chrome" }
        if value.hasSuffix("-app") { return name + " · App" }
        return name
    }
    /// Service and route cards edit the existing one-endpoint preference. Saved
    /// service-only values keep their Automatic-within-service behavior.
    var musicServicePreference: String {
        get { Self.musicService(musicAppPreference) }
        set {
            guard Self.musicServicePreferenceValues.contains(newValue), newValue != musicServicePreference else { return }
            if newValue == "automatic" { musicAppPreference = "automatic"; return }
            let saved = defaults.string(forKey: "musicRoute." + newValue)
            let fallback = newValue == "youtubeMusic" ? "youtube-music-chrome" : newValue == "spotify" ? "spotify-app" : "apple-music-app"
            musicAppPreference = saved.flatMap { Self.musicService($0) == newValue && Self.musicAppPreferenceValues.contains($0) ? $0 : nil } ?? fallback
        }
    }
    var musicAppPreference: String {
        get {
            let value = defaults.string(forKey: "musicAppPreference") ?? "automatic"
            return Self.musicAppPreferenceValues.contains(value) ? value : "automatic"
        }
        set {
            let value = Self.musicAppPreferenceValues.contains(newValue) ? newValue : "automatic"
            guard value != musicAppPreference else { return }
            let prior = musicAppPreference
            if prior.hasSuffix("-app") || prior.hasSuffix("-safari") || prior.hasSuffix("-chrome") {
                defaults.set(prior, forKey: "musicRoute." + Self.musicService(prior))
            }
            if value.hasSuffix("-app") || value.hasSuffix("-safari") || value.hasSuffix("-chrome") {
                defaults.set(value, forKey: "musicRoute." + Self.musicService(value))
            }
            defaults.set(value, forKey: "musicAppPreference"); notifyChange()
        }
    }
    var lyricSourcePolicy: LyricSourcePolicy {
        get { LyricSourcePolicy(rawValue: defaults.string(forKey: "lyricSourcePolicy") ?? "") ?? .bestAutomatic }
        set { defaults.set(newValue.rawValue, forKey: "lyricSourcePolicy"); notifyChange() }
    }
    var lyricTextMode: LyricTextMode {
        get { LyricTextMode(rawValue: defaults.string(forKey: "lyricTextMode") ?? "") ?? .original }
        set {
            guard newValue != lyricTextMode else { return }
            defaults.set(newValue.rawValue, forKey: "lyricTextMode"); notifyChange()
        }
    }

    var onboardingComplete: Bool {
        get { defaults.bool(forKey: "macBeatsOnboardingComplete") }
        set { defaults.set(newValue, forKey: "macBeatsOnboardingComplete"); notifyChange() }
    }
    var browserLyricsMode: String {
        get { defaults.string(forKey: "browserLyricsMode") ?? "macBeats" }
        set { defaults.set(newValue == "default" ? "default" : "macBeats", forKey: "browserLyricsMode"); notifyChange() }
    }
    var browserLyricsStyle: LyricVisualStyle {
        get { LyricVisualStyle(rawValue: defaults.string(forKey: "browserLyricsStyle") ?? "Simple") ?? .simple }
        set { defaults.set(newValue.rawValue, forKey: "browserLyricsStyle"); notifyChange() }
    }
    var lockCustomRegionEnabled: Bool {
        get { defaults.bool(forKey: "lockCustomRegionEnabled") }
        set { defaults.set(newValue, forKey: "lockCustomRegionEnabled"); notifyChange() }
    }
    var lyricModeClockStyle: LyricModeClockStyle {
        get { LyricModeClockStyle(rawValue: defaults.string(forKey: "lyricModeClockStyle") ?? "") ?? .automatic }
        set { defaults.set(newValue.rawValue, forKey: "lyricModeClockStyle"); notifyChange() }
    }
    var lyricModeWallpaperFollowsStyle: Bool {
        get { defaults.object(forKey:"lyricModeWallpaperFollowsStyle") == nil ? lyricModeWallpaper == .matchLyrics:defaults.bool(forKey:"lyricModeWallpaperFollowsStyle") }
        set {guard newValue != lyricModeWallpaperFollowsStyle else{return};defaults.set(newValue,forKey:"lyricModeWallpaperFollowsStyle");notifyChange()}
    }
    var lyricModeWallpaperDesignVariant: Int {
        get { min(2,max(0,defaults.integer(forKey:"lyricModeWallpaperDesignVariant"))) }
        set {let v=min(2,max(0,newValue));guard v != lyricModeWallpaperDesignVariant else{return};defaults.set(v,forKey:"lyricModeWallpaperDesignVariant");notifyChange()}
    }
    var styleWallpaperSelections: [String:StyleWallpaperSelection] {
        get {
            guard let data=defaults.data(forKey:"styleWallpaperSelections"),data.count<=4_194_304 else{return [:]}
            if categoryChoiceCache?.data == data{return categoryChoiceCache!.values}
            let values=(try? JSONDecoder().decode([String:StyleWallpaperSelection].self,from:data)) ?? [:]
            let valid=Dictionary(uniqueKeysWithValues:values.filter{key,_ in LyricVisualStyle.allCases.contains{$0.rawValue==key}}.map{($0.key,$0.value.sanitized)})
            categoryChoiceCache=(data,valid);return valid
        }
        set {
            let values=Dictionary(uniqueKeysWithValues:newValue.filter{key,_ in LyricVisualStyle.allCases.contains{$0.rawValue==key}}.map{($0.key,$0.value.sanitized)})
            guard values != styleWallpaperSelections,let data=try? JSONEncoder().encode(values),data.count<=4_194_304 else{return}
            defaults.set(data,forKey:"styleWallpaperSelections");categoryChoiceCache=(data,values);categoryURLCache.removeAll();notifyChange()
        }
    }
    func wallpaperSelection(for style:LyricVisualStyle)->StyleWallpaperSelection {
        styleWallpaperSelections[style.rawValue] ?? .init(wallpaper:.scene(for:style))
    }
    func setWallpaperSelection(_ selection:StyleWallpaperSelection,for style:LyricVisualStyle) {
        var values=styleWallpaperSelections;values[style.rawValue]=selection.sanitized;styleWallpaperSelections=values
    }
    var categorizedWallpaperImages: [CategorizedWallpaperImage] {
        get {guard let d=defaults.data(forKey:"categorizedWallpaperImages"),d.count<=4_194_304 else{return []};return Array(((try? JSONDecoder().decode([CategorizedWallpaperImage].self,from:d)) ?? []).prefix(204))}
        set {let v=Array(newValue.prefix(204));guard v != categorizedWallpaperImages,let d=try? JSONEncoder().encode(v),d.count<=4_194_304 else{return};defaults.set(d,forKey:"categorizedWallpaperImages");notifyChange()}
    }
    func selectCategoryImage(_ url:URL,for style:LyricVisualStyle) {
        guard url.isFileURL else{return}
        let bookmark=try? url.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil)
        var images=categorizedWallpaperImages
        let entry=CategorizedWallpaperImage(category:style.rawValue,path:url.path,bookmark:bookmark)
        images.removeAll{$0.id==entry.id};images.append(entry)
        // Keep the newest twelve standalone images in each category.
        let same=images.filter{$0.category==style.rawValue}
        if same.count>12 {let old=Set(same.prefix(same.count-12).map(\.id));images.removeAll{old.contains($0.id)}}
        categorizedWallpaperImages=images
        setWallpaperSelection(.init(wallpaper:.custom,imagePath:url.path,bookmark:bookmark),for:style)
    }
    func resolveWallpaper(style:LyricVisualStyle,manual:LyricModeWallpaper,manualURL:URL?,manualVariant:Int=0,follows:Bool)->ResolvedStyleWallpaper {
        guard follows else {return .init(wallpaper:manual == .matchLyrics ? .charcoalPaint:manual,designVariant:min(2,max(0,manualVariant)),url:manualURL)}
        let selection=wallpaperSelection(for:style)
        if selection.wallpaper == .custom {
            let key=style.rawValue
            let url:URL?
            if let cache=categoryURLCache[key],cache.choice==selection {url=cache.url}
            else {url=selection.imageURL;categoryURLCache[key]=(selection,url)}
            if let url {return .init(wallpaper:.custom,designVariant:0,url:url)}
        }
        let wallpaper=selection.wallpaper == .custom || selection.wallpaper == .matchLyrics ? LyricModeWallpaper.scene(for:style):selection.wallpaper
        return .init(wallpaper:wallpaper,designVariant:selection.designVariant,url:wallpaper.resourceName.flatMap{Bundle.main.url(forResource:$0,withExtension:"png")} )
    }

    var lyricModeWallpaper: LyricModeWallpaper {
        get { LyricModeWallpaper(rawValue: defaults.string(forKey: "lyricModeWallpaper") ?? "") ?? .blackPaint }
        set { defaults.set(newValue.rawValue, forKey: "lyricModeWallpaper"); notifyChange() }
    }
    var lyricModeWallpaperPath: String {
        get { defaults.string(forKey: "lyricModeWallpaperPath") ?? "" }
        set {
            if newValue != lyricModeWallpaperPath { defaults.removeObject(forKey:"lyricModeWallpaperBookmark") }
            defaults.set(newValue, forKey: "lyricModeWallpaperPath"); cachedWallpaperURL = nil; notifyChange()
        }
    }
    var lyricModeImageFolders: [LyricWallpaperFolder] {
        get {
            guard let data=defaults.data(forKey:"lyricModeImageFolders"),data.count<=262_144,
                  let folders=try? JSONDecoder().decode([LyricWallpaperFolder].self,from:data) else { return [] }
            return Array(folders.prefix(32))
        }
        set {
            guard let data=try? JSONEncoder().encode(Array(newValue.prefix(32))),data.count<=262_144 else { return }
            defaults.set(data,forKey:"lyricModeImageFolders");notifyChange()
        }
    }
    var lyricModeWallpaperURL: URL? {
        guard lyricModeWallpaper == .custom else { return lyricModeWallpaper.resourceName.flatMap { Bundle.main.url(forResource:$0,withExtension:"png") } }
        return lyricModeCustomImageURL
    }
    var lyricModeCustomImageURL: URL? {
        let path=lyricModeWallpaperPath,bookmark=defaults.data(forKey:"lyricModeWallpaperBookmark")
        let now=ProcessInfo.processInfo.systemUptime
        if let cached=cachedWallpaperURL,cached.path==path,cached.bookmark==bookmark,now-cached.checked<2 { return cached.url }
        var resolved:URL?
        if let bookmark,bookmark.count<=65_536 {
            var stale=false
            resolved=try? URL(resolvingBookmarkData:bookmark,options:[.withoutUI,.withoutMounting],bookmarkDataIsStale:&stale)
        }
        if resolved==nil,!path.isEmpty { resolved=URL(fileURLWithPath:path) }
        cachedWallpaperURL=(path,bookmark,resolved,now)
        return resolved
    }
    /// Commits one explicit gallery selection, preserving the legacy custom ID.
    func selectLyricModeImage(_ url:URL,bookmark:Data?=nil) {
        guard url.isFileURL else { return }
        defaults.set(url.path,forKey:"lyricModeWallpaperPath")
        if let bookmark { defaults.set(bookmark,forKey:"lyricModeWallpaperBookmark") }
        else { defaults.removeObject(forKey:"lyricModeWallpaperBookmark") }
        defaults.set(LyricModeWallpaper.custom.rawValue,forKey:"lyricModeWallpaper")
        cachedWallpaperURL=nil;notifyChange()
    }
    var lyricModeClockPosition: NSPoint {
        get {
            let x = defaults.object(forKey: "lyricModeClockX") == nil ? 0.18 : defaults.double(forKey: "lyricModeClockX")
            let y = defaults.object(forKey: "lyricModeClockY") == nil ? 0.84 : defaults.double(forKey: "lyricModeClockY")
            return NSPoint(x: x.isFinite ? min(1, max(0, x)) : 0.18, y: y.isFinite ? min(1, max(0, y)) : 0.84)
        }
        set {
            defaults.set(newValue.x.isFinite ? min(1, max(0, newValue.x)) : 0.18, forKey: "lyricModeClockX")
            defaults.set(newValue.y.isFinite ? min(1, max(0, newValue.y)) : 0.84, forKey: "lyricModeClockY"); notifyChange()
        }
    }
    var lockLyricsRegion: LockLyricsRegion {
        get {
            guard let values = defaults.dictionary(forKey: "lockLyricsRegion") as? [String: Double] else { return LockLyricsRegion() }
            return LockLyricsRegion(x: values["x"] ?? 0.10, y: values["y"] ?? 0.26,
                width: values["width"] ?? 0.80, height: values["height"] ?? 0.46).clamped
        }
        set {
            let value = newValue.clamped
            defaults.set(["x": value.x, "y": value.y, "width": value.width, "height": value.height], forKey: "lockLyricsRegion")
            notifyChange()
        }
    }
    var lockLyricsEnabled: Bool {
        get { defaults.object(forKey: "lockLyricsEnabled") == nil ? true : defaults.bool(forKey: "lockLyricsEnabled") }
        set { defaults.set(newValue, forKey: "lockLyricsEnabled"); notifyChange() }
    }
    var lockLightsEnabled: Bool {
        get { defaults.object(forKey: "lockLightsEnabled") == nil ? true : defaults.bool(forKey: "lockLightsEnabled") }
        set { defaults.set(newValue, forKey: "lockLightsEnabled"); notifyChange() }
    }
    var lockStyleButton: Bool {
        get { defaults.object(forKey: "lockStyleButton") == nil ? true : defaults.bool(forKey: "lockStyleButton") }
        set { defaults.set(newValue, forKey: "lockStyleButton"); notifyChange() }
    }
    /// New unified controls inherit the former player/style visibility until a
    /// user chooses a new compact/hidden state. Legacy keys stay untouched.
    var lockControlsCollapsed: Bool {
        get { defaults.object(forKey: "lockControlsCollapsed") == nil ? !lockPlayer : defaults.bool(forKey: "lockControlsCollapsed") }
        set { defaults.set(newValue, forKey: "lockControlsCollapsed"); notifyChange() }
    }
    var lockControlsHidden: Bool {
        get { defaults.object(forKey: "lockControlsHidden") == nil ? (!lockPlayer && !lockStyleButton) : defaults.bool(forKey: "lockControlsHidden") }
        set { defaults.set(newValue, forKey: "lockControlsHidden"); notifyChange() }
    }
    var keepLyricsVisible: Bool {
        get { defaults.object(forKey: "keepLyricsVisible") == nil ? true : defaults.bool(forKey: "keepLyricsVisible") }
        set { defaults.set(newValue, forKey: "keepLyricsVisible"); notifyChange() }
    }
    var lyricsOpacity: Double {
        get { defaults.object(forKey: "lyricsOpacity") == nil ? 1 : defaults.double(forKey: "lyricsOpacity") }
        set { defaults.set(min(1, max(0.2, newValue)), forKey: "lyricsOpacity"); notifyChange() }
    }
    var lockLyricsOpacity: Double {
        get { defaults.object(forKey: "lockLyricsOpacity") == nil ? 1 : defaults.double(forKey: "lockLyricsOpacity") }
        set { defaults.set(min(1, max(0.2, newValue)), forKey: "lockLyricsOpacity"); notifyChange() }
    }
    var animationIntensity: Double {
        get { defaults.object(forKey: "animationIntensity") == nil ? 1 : defaults.double(forKey: "animationIntensity") }
        set { defaults.set(min(1.6, max(0, newValue)), forKey: "animationIntensity"); notifyChange() }
    }
    var lockAnimationIntensity: Double {
        get { defaults.object(forKey: "lockAnimationIntensity") == nil ? 1 : defaults.double(forKey: "lockAnimationIntensity") }
        set { defaults.set(min(1.6, max(0, newValue)), forKey: "lockAnimationIntensity"); notifyChange() }
    }

    var style: LyricVisualStyle {
        get { LyricVisualStyle(rawValue: defaults.string(forKey: "style") ?? "Fisheye Visual") ?? .fisheyeVisual }
        set { defaults.set(newValue.rawValue, forKey: "style"); notifyChange() }
    }
    var fontName: String {
        get { defaults.string(forKey: "fontName") ?? "SF Pro" }
        set { defaults.set(newValue, forKey: "fontName"); notifyChange() }
    }
    var fontScale: Double {
        get { defaults.object(forKey: "fontScale") == nil ? 1 : defaults.double(forKey: "fontScale") }
        set { defaults.set(min(1.8, max(0.45, newValue)), forKey: "fontScale"); notifyChange() }
    }
    var alwaysVisible: Bool {
        get { defaults.bool(forKey: "alwaysVisible") }
        set { defaults.set(newValue, forKey: "alwaysVisible"); notifyChange() }
    }
    var autoSync: Bool {
        get { defaults.object(forKey: "autoSync") == nil ? true : defaults.bool(forKey: "autoSync") }
        set { defaults.set(newValue, forKey: "autoSync"); notifyChange() }
    }
    var keepAwake: Bool {
        get { defaults.object(forKey: "keepAwake") == nil ? true : defaults.bool(forKey: "keepAwake") }
        set { defaults.set(newValue, forKey: "keepAwake"); notifyChange() }
    }
    var timingOffset: Double {
        get { defaults.double(forKey: "timingOffset") }
        set { defaults.set(newValue, forKey: "timingOffset"); notifyChange() }
    }
    var currentTrackKey = ""
    var trackTimingOffset: Double {
        get { (defaults.dictionary(forKey: "trackOffsets") as? [String: Double])?[currentTrackKey] ?? 0 }
        set {
            guard !currentTrackKey.isEmpty else { return }
            var values = defaults.dictionary(forKey: "trackOffsets") as? [String: Double] ?? [:]
            values[currentTrackKey] = min(30, max(-30, newValue))
            defaults.set(values, forKey: "trackOffsets"); notifyChange()
        }
    }
    var totalTimingOffset: Double { timingOffset + trackTimingOffset }
    var darkListeningBackdrop: Bool {
        get { defaults.bool(forKey: "darkListeningBackdrop") }
        set { defaults.set(newValue, forKey: "darkListeningBackdrop"); notifyChange() }
    }
    var lockStyle: LyricVisualStyle {
        get { LyricVisualStyle(rawValue: defaults.string(forKey: "lockStyle") ?? "Fisheye Visual") ?? .fisheyeVisual }
        set { defaults.set(newValue.rawValue, forKey: "lockStyle"); notifyChange() }
    }
    var lockFontName: String {
        get { defaults.string(forKey: "lockFontName") ?? "SF Pro" }
        set { defaults.set(newValue, forKey: "lockFontName"); notifyChange() }
    }
    var lockFontScale: Double {
        get { defaults.object(forKey: "lockFontScale") == nil ? 1 : defaults.double(forKey: "lockFontScale") }
        set { defaults.set(min(1.8, max(0.45, newValue)), forKey: "lockFontScale"); notifyChange() }
    }
    var lockAutoSync: Bool {
        get { defaults.object(forKey: "lockAutoSync") == nil ? true : defaults.bool(forKey: "lockAutoSync") }
        set { defaults.set(newValue, forKey: "lockAutoSync"); notifyChange() }
    }
    var lockDarkListeningBackdrop: Bool {
        get { defaults.bool(forKey: "lockDarkListeningBackdrop") }
        set { defaults.set(newValue, forKey: "lockDarkListeningBackdrop"); notifyChange() }
    }
    func appearance(forLocked locked: Bool) -> LyricPresentationSettings {
        LyricPresentationSettings(
            style: locked ? lockStyle : style,
            primary: locked ? lockPrimary : primary,
            highlight: locked ? lockHighlight : highlight,
            secondary: locked ? lockSecondary : secondary,
            fontName: locked ? lockFontName : fontName,
            fontScale: locked ? lockFontScale : fontScale,
            autoSync: locked ? lockAutoSync : autoSync,
            darkBackdrop: locked ? lockDarkListeningBackdrop : darkListeningBackdrop,
            opacity: locked ? lockLyricsOpacity : lyricsOpacity,
            animationIntensity: locked ? lockAnimationIntensity : animationIntensity,
            blueLockDesign: blueLockDesign)
    }
    var blueLockDesign: BlueLockDesign {
        get { BlueLockDesign(rawValue: defaults.string(forKey: "blueLockDesign") ?? "") ?? .egoStrike }
        set { defaults.set(newValue.rawValue, forKey: "blueLockDesign"); notifyChange() }
    }
    func restoreLockScreenSetup() {
        // Never migrate a desktop preset into the wallpaper presentation.
        ["lockStyle", "lockFontName", "lockFontScale", "lockAutoSync",
         "lockDarkListeningBackdrop", "lockPrimary", "lockHighlight", "lockSecondary", "lockLyricsOpacity", "lockAnimationIntensity", "lockControlsCollapsed", "lockControlsHidden", "lockCustomRegionEnabled", "lockLyricsRegion"]
            .forEach { defaults.removeObject(forKey: $0) }
        defaults.set(true, forKey: "lockPlayer")
        notifyChange()
    }
    func apply(_ preset: ReelSetupPreset) {
        let notification = changed
        changed = nil
        style = preset == .amberConstellation ? .constellation : .fisheyeVisual
        fontName = "SF Pro"
        fontScale = preset == .amberConstellation ? 1 : 0.92
        if preset == .amberConstellation {
            primary = NSColor(srgbRed: 0.89, green: 0.62, blue: 0.37, alpha: 1)
            highlight = NSColor(srgbRed: 1, green: 0.30, blue: 0.14, alpha: 1)
            secondary = NSColor(srgbRed: 0.59, green: 0.36, blue: 0.23, alpha: 1)
        } else {
            primary = NSColor(srgbRed: 0.84, green: 0.48, blue: 0.61, alpha: 1)
            highlight = NSColor(srgbRed: 0.91, green: 0.19, blue: 0.41, alpha: 1)
            secondary = NSColor(srgbRed: 0.48, green: 0.25, blue: 0.36, alpha: 1)
        }
        ambientEnabled = true
        ambientMode = .musicSync
        ambientTwoColors = true
        ambientThickness = 0.4
        ambientGlow = 0.78
        darkListeningBackdrop = true
        // Desktop presets leave lock-screen preferences, audio consent, and timing intact.
        changed = notification
        notifyChange()
    }
    var ambientEnabled: Bool {
        get { defaults.object(forKey: "ambientEnabled") == nil ? true : defaults.bool(forKey: "ambientEnabled") }
        set { defaults.set(newValue, forKey: "ambientEnabled"); notifyChange() }
    }
    var ambientAlwaysVisible: Bool {
        get { defaults.object(forKey: "ambientAlwaysVisible") == nil ? true : defaults.bool(forKey: "ambientAlwaysVisible") }
        set { defaults.set(newValue, forKey: "ambientAlwaysVisible"); notifyChange() }
    }
    /// Earlier versions asked to capture Chrome only. Never expand that saved
    /// choice to native music apps without the explicit selected-app audio step.
    var allMusicAppsAudioConsent: Bool {
        get { defaults.bool(forKey: "allMusicAppsAudioConsent") }
        set {
            guard newValue != allMusicAppsAudioConsent else { return }
            defaults.set(newValue, forKey: "allMusicAppsAudioConsent"); notifyChange()
        }
    }
    var audioReactive: Bool {
        get { defaults.bool(forKey: "audioReactive") }
        set { defaults.set(newValue, forKey: "audioReactive"); notifyChange() }
    }
    var ambientMode: AmbientAnimationMode {
        get { (AmbientAnimationMode(rawValue: defaults.string(forKey: "ambientMode") ?? AmbientAnimationMode.perimeter.rawValue) ?? .perimeter).selectable }
        set { defaults.set(newValue.rawValue, forKey: "ambientMode"); notifyChange() }
    }
    func motionVersion(for mode: AmbientAnimationMode) -> LightMotionVersion {
        mode.fixedVersion ?? .four
    }
    var ambientTwoColors: Bool {
        get { defaults.object(forKey: "ambientTwoColors") == nil ? true : defaults.bool(forKey: "ambientTwoColors") }
        set { defaults.set(newValue, forKey: "ambientTwoColors"); notifyChange() }
    }
    var lightColorSource: LightColorSource {
        get { LightColorSource(rawValue: defaults.string(forKey: "lightColorSource") ?? "") ?? .albumArtwork }
        set { guard newValue != lightColorSource else { return }; defaults.set(newValue.rawValue, forKey: "lightColorSource"); notifyChange() }
    }
    var lightCustomPrimary: NSColor {
        get { DisplayLyricColor(color("lightCustomPrimary", fallback: .systemPink)).nsColor }
        set { setColor(DisplayLyricColor(newValue).nsColor, key: "lightCustomPrimary") }
    }
    var lightCustomSecondary: NSColor {
        get { DisplayLyricColor(color("lightCustomSecondary", fallback: .systemBlue)).nsColor }
        set { setColor(DisplayLyricColor(newValue).nsColor, key: "lightCustomSecondary") }
    }
    var ambientThickness: Double {
        get { defaults.object(forKey: "ambientThickness") == nil ? 0.35 : defaults.double(forKey: "ambientThickness") }
        set { defaults.set(min(1, max(0, newValue)), forKey: "ambientThickness"); notifyChange() }
    }
    var ambientGlow: Double {
        get { defaults.object(forKey: "ambientGlow") == nil ? 0.55 : defaults.double(forKey: "ambientGlow") }
        set { defaults.set(min(1, max(0, newValue)), forKey: "ambientGlow"); notifyChange() }
    }
    var ambientNotch: Bool {
        get { defaults.object(forKey: "ambientNotch") == nil ? true : defaults.bool(forKey: "ambientNotch") }
        set { defaults.set(newValue, forKey: "ambientNotch"); notifyChange() }
    }
    var lockPlayer: Bool {
        get { defaults.object(forKey: "lockPlayer") == nil ? true : defaults.bool(forKey: "lockPlayer") }
        set { defaults.set(newValue, forKey: "lockPlayer"); notifyChange() }
    }
    var disabledDisplays: Set<String> {
        get { Set(defaults.stringArray(forKey: "disabledDisplays") ?? []) }
        set { defaults.set(Array(newValue), forKey: "disabledDisplays"); notifyChange() }
    }
    var desktopDisplaySelection: DisplaySelection {
        get { displaySelection("desktopDisplaySelection") }
        set { saveDisplaySelection(newValue, key: "desktopDisplaySelection"); notifyChange() }
    }
    var lockDisplaySelection: DisplaySelection {
        get { displaySelection("lockDisplaySelection") }
        set { saveDisplaySelection(newValue, key: "lockDisplaySelection"); notifyChange() }
    }
    var lightsDisplaySelection: DisplaySelection {
        get { displaySelection("lightsDisplaySelection") }
        set { saveDisplaySelection(newValue, key: "lightsDisplaySelection"); notifyChange() }
    }
    var displayRouting: DisplayRouting {
        .init(desktop: desktopDisplaySelection, lockScreen: lockDisplaySelection, lights: lightsDisplaySelection)
    }
    /// Called on topology changes only. Known legacy numeric IDs are upgraded
    /// to display UUIDs; disconnected selections are retained without guessing.
    func migrateLegacyDisplayIDs(_ aliases: [String: String]) {
        var updated = false
        for key in ["desktopDisplaySelection", "lockDisplaySelection", "lightsDisplaySelection"] {
            var value = displaySelection(key)
            let selected = Set(value.selectedIDs.map { aliases[$0] ?? $0 })
            let excluded = Set(value.excludedIDs.map { aliases[$0] ?? $0 })
            if selected != value.selectedIDs || excluded != value.excludedIDs {
                value.selectedIDs = selected; value.excludedIDs = excluded
                saveDisplaySelection(value, key: key); updated = true
            }
        }
        if updated { notifyChange() }
    }
    private func displaySelection(_ key: String) -> DisplaySelection {
        guard let data = defaults.data(forKey: key), data.count <= 32_768,
              let value = try? JSONDecoder().decode(DisplaySelection.self, from: data),
              value.selectedIDs.count <= 256, value.excludedIDs.count <= 256,
              (value.selectedIDs.union(value.excludedIDs)).allSatisfy({ !$0.isEmpty && $0.count <= 256 }) else {
            return DisplaySelection(excludedIDs: disabledDisplays)
        }
        return value
    }
    private func saveDisplaySelection(_ value: DisplaySelection, key: String) {
        guard value.selectedIDs.count <= 256, value.excludedIDs.count <= 256,
              (value.selectedIDs.union(value.excludedIDs)).allSatisfy({ !$0.isEmpty && $0.count <= 256 }),
              let data = try? JSONEncoder().encode(value), data.count <= 32_768 else { return }
        defaults.set(data, forKey: key)
    }
    private func color(_ key: String, fallback: NSColor) -> NSColor {
        guard let values = defaults.array(forKey: key) as? [Double], values.count == 4 else { return fallback }
        return NSColor(srgbRed: values[0], green: values[1], blue: values[2], alpha: values[3])
    }
    private func setColor(_ color: NSColor, key: String) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        defaults.set([rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent], forKey: key)
        notifyChange()
    }
    var primary: NSColor {
        get { color("primary", fallback: NSColor(srgbRed: 0.78, green: 0.50, blue: 0.59, alpha: 1)) }
        set { setColor(newValue, key: "primary") }
    }
    var highlight: NSColor {
        get { color("highlight", fallback: NSColor(srgbRed: 0.71, green: 0.28, blue: 0.42, alpha: 1)) }
        set { setColor(newValue, key: "highlight") }
    }
    var secondary: NSColor {
        get { color("secondary", fallback: NSColor(srgbRed: 0.51, green: 0.29, blue: 0.40, alpha: 1)) }
        set { setColor(newValue, key: "secondary") }
    }
    var lockPrimary: NSColor {
        get { color("lockPrimary", fallback: NSColor(srgbRed: 0.78, green: 0.50, blue: 0.59, alpha: 1)) }
        set { setColor(newValue, key: "lockPrimary") }
    }
    var lockHighlight: NSColor {
        get { color("lockHighlight", fallback: NSColor(srgbRed: 0.71, green: 0.28, blue: 0.42, alpha: 1)) }
        set { setColor(newValue, key: "lockHighlight") }
    }
    var lockSecondary: NSColor {
        get { color("lockSecondary", fallback: NSColor(srgbRed: 0.51, green: 0.29, blue: 0.40, alpha: 1)) }
        set { setColor(newValue, key: "lockSecondary") }
    }
    func resetLockColors() {
        ["lockPrimary", "lockHighlight", "lockSecondary"].forEach { defaults.removeObject(forKey: $0) }
        notifyChange()
    }
    func resetColors() {
        ["primary", "highlight", "secondary"].forEach { defaults.removeObject(forKey: $0) }
        notifyChange()
    }
}

import AppKit
import IOKit.pwr_mgt
import ImageIO

/// Only tiny sRGB samples cross back to the main actor. Neither decoded
/// wallpaper pixels nor file metadata are read by the display/frame clocks.
struct LightColorPalette: Equatable, Sendable {
    var primary: DisplayLyricColor
    var secondary: DisplayLyricColor
}

enum LightPaletteSampling {
    static func supportsDimensions(width: Double, height: Double) -> Bool {
        width.isFinite && height.isFinite && width >= 1 && height >= 1 &&
            width <= 64_000_000 && height <= 64_000_000 && width * height <= 64_000_000
    }
    static func sample(data: Data) -> LightColorPalette? {
        guard data.count <= 10_485_760,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return sample(source: source)
    }
    static func sample(url: URL) -> LightColorPalette? {
        guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL,
            [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return sample(source: source)
    }
    private static func sample(source: CGImageSource) -> LightColorPalette? {
        // Validate source dimensions before asking a codec to decode pixels.
        // Thumbnail size alone does not bound a PNG decoder's transient work.
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber,
              supportsDimensions(width: width.doubleValue, height: height.doubleValue),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8,
                bytesPerRow: 160, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 40))
        struct Bucket { var r = 0.0, g = 0.0, b = 0.0, weight = 0.0 }
        var bins: [Int: Bucket] = [:]
        for index in 0..<1600 {
            let offset = index * 4, alpha = Double(bytes[offset + 3]) / 255
            guard alpha > 0.5 else { continue }
            let r = min(1, Double(bytes[offset]) / 255 / alpha)
            let g = min(1, Double(bytes[offset + 1]) / 255 / alpha)
            let b = min(1, Double(bytes[offset + 2]) / 255 / alpha)
            let hi = max(r, g, b), lo = min(r, g, b)
            guard hi > 0.035, lo < 0.98 else { continue }
            let saturation = hi > 0 ? (hi - lo) / hi : 0
            let weight = 0.12 + pow(saturation, 1.4) * (0.4 + hi * 0.6)
            let key = (min(7, Int(r * 8)) << 6) | (min(7, Int(g * 8)) << 3) | min(7, Int(b * 8))
            var bin = bins[key] ?? Bucket()
            bin.r += r * weight; bin.g += g * weight; bin.b += b * weight; bin.weight += weight; bins[key] = bin
        }
        // Black and white paintings remain neutral, rather than borrowing the
        // text accent. A lighter light pigment is needed to be visible at all.
        guard let dominant = bins.sorted(by: { $0.key < $1.key }).max(by: { $0.value.weight < $1.value.weight })?.value else {
            return .init(primary: .init(red: 0.8, green: 0.8, blue: 0.8), secondary: .init(red: 0.55, green: 0.55, blue: 0.55))
        }
        let r = dominant.r / dominant.weight, g = dominant.g / dominant.weight, b = dominant.b / dominant.weight
        let hi = max(r, g, b), lo = min(r, g, b)
        let saturation = hi > 0 ? (hi - lo) / hi : 0
        let value = max(0.72, hi)
        func pigment(_ brightness: Double, saturationScale: Double) -> DisplayLyricColor {
            let scale = hi > 0 ? brightness / hi : 1
            let blend = saturation < 0.12 ? 1.0 : saturationScale
            return .init(red: min(1, brightness + (r * scale - brightness) * blend),
                         green: min(1, brightness + (g * scale - brightness) * blend),
                         blue: min(1, brightness + (b * scale - brightness) * blend))
        }
        return .init(primary: pigment(value, saturationScale: 1), secondary: pigment(max(0.62, value * 0.82), saturationScale: 0.68))
    }
}

@MainActor final class LightWallpaperPaletteCache {
    private struct Entry: Sendable { var palette: LightColorPalette?; var signature: String; var checked: TimeInterval; var used: TimeInterval }
    private var entries: [URL: Entry] = [:]
    private var tasks: [URL: Task<Void, Never>] = [:]
    private var generation = UUID()
    private(set) var sampleCount = 0
    var changed: (() -> Void)?
    var cachedCount: Int { entries.count }
    var pendingCount: Int { tasks.count }
    func palette(for url: URL, now: TimeInterval) -> LightColorPalette? {
        guard url.isFileURL else { return nil }
        let url = url.standardizedFileURL
        if var entry = entries[url] { entry.used = now; entries[url] = entry }
        if tasks[url] == nil, entries[url].map({ now - $0.checked >= 3 }) ?? true, tasks.count < 2 {
            let previous = entries[url], generation = generation
            tasks[url] = Task { [weak self] in
                let result = await Task.detached(priority: .utility) { () -> (String, LightColorPalette?) in
                    // File replacement and in-place edits invalidate even when
                    // the user's selected URL stays the same.
                    let fileURL = URL(fileURLWithPath: url.path)
                    guard let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey]),
                          let size = values.fileSize, size > 0, size <= 134_217_728 else { return ("unavailable", nil) }
                    let signature = "\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(size)|\(String(describing: values.fileResourceIdentifier))"
                    if previous?.signature == signature { return (signature, previous?.palette) }
                    return (signature, LightPaletteSampling.sample(url: fileURL))
                }.value
                guard !Task.isCancelled, let self, self.generation == generation else { return }
                self.tasks.removeValue(forKey: url)
                let prior = self.entries[url]?.palette
                self.entries[url] = Entry(palette: result.1, signature: result.0, checked: now, used: now)
                if previous?.signature != result.0 { self.sampleCount += 1 }
                while self.entries.count > 32, let oldest = self.entries.min(by: { $0.value.used < $1.value.used })?.key { self.entries.removeValue(forKey: oldest) }
                if prior != result.1 { self.changed?() }
            }
        }
        return entries[url]?.palette
    }
    func isLoading(_ url: URL) -> Bool { tasks[url.standardizedFileURL] != nil && entries[url.standardizedFileURL] == nil }
    func cancel() { generation = UUID(); tasks.values.forEach { $0.cancel() }; tasks.removeAll(); entries.removeAll() }
}

@MainActor
final class PlaybackCoordinator {
    let settings: AppSettings
    let overlays: OverlayController
    let livePresentation = LiveLyricsPresentation()
    private let provider: LyricsProvider
    private let supportDirectory: URL
    private let nativePlayers: NativeMusicPlayers?
    private let safariPlayers: SafariMusicPlayers?
    private var musicRouter = MusicPlaybackRouter()
    private var publishedMusicPreference: String?
    private var playbackURL: URL { supportDirectory.appendingPathComponent("playback.json") }
    private var nativeLyricsURL: URL { supportDirectory.appendingPathComponent(snapshot?.source == "youtube-music-safari" ? "native-youtube-lyrics-safari.json" : "native-youtube-lyrics.json") }
    private var timer: Timer?
    private var started = false
    private var hasStopped = false
    private var pollingCadence = PlaybackPollingCadence()
    private var pollingInterval: TimeInterval?
    private var pollUptime = -Double.infinity
    private var snapshotKey = ""
    private var snapshotAdoptionDelay = 0.0
    private var snapshot: ChromePlaybackSnapshot?
    private var webSnapshot: ChromePlaybackSnapshot?
    private var trackID = ""
    private var trackSourceContext = ""
    private var lyricRequestDuration: Double?
    private var lyrics: TimedLyrics?
    /// Recording selection/proofs retain `lyrics`; every renderer consumes only
    /// this reversible display view of the selected timeline.
    private var displayLyrics: TimedLyrics? {
        didSet { displaySourceReport = sourceReport.selecting(displayLyrics) }
    }
    private var activeTextMode: LyricTextMode = .original
    private var displayTask: Task<Void, Never>?
    private var displayGeneration = UUID()
    private var lyricDisplayStatus = ""
    private var lyricReadingLanguage: String?
    private var lyricReadingOrigin = "original"
    private var displayUsesLineTiming = false
    private struct DisplayReading {
        let lyrics: TimedLyrics
        let status: String
        let language: String?
        let lineTiming: Bool
        let origin: String
    }
    private var lastDisplayConversion: (original: TimedLyrics, result: DisplayReading, request: LyricsTrackRequest?, trackID: String, nativeRevision: String)?
    private var readingForceRefresh = false
    private(set) var displayConversionCount = 0
    private(set) var suppliedReadingLookupCount = 0
    private var renderedWords: [RenderedWord] = []
    private var visualCueStarts: [Double] = []
    private var visualCueEnds: [Double] = []
    private var flattened: [LyricWord] = [] {
        didSet { visualCueStarts = flattened.map(\.start); visualCueEnds = flattened.map(\.end) }
    }
    private var nativeLyrics: TimedLyrics?
    private var nativeLyricsObserved = false
    private var nativeRevision = ""
    private var sourceGeneration = UUID()
    private(set) var sourceLookupCount = 0
    private var sourceReport = LyricSourceReport.empty {
        didSet { displaySourceReport = sourceReport.selecting(displayLyrics) }
    }
    private var displaySourceReport = LyricSourceReport.empty
    private var nativePollUptime = -Double.infinity
    private var activeSourcePolicy: LyricSourcePolicy = .bestAutomatic
    private(set) var lockLyricMode = false
    private(set) var activeLyricModeDisplayIDs: Set<String> = []
    private var fetchTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var artworkColors: (NSColor, NSColor, NSColor)?
    private var artworkURL: String?
    private var artworkImage: NSImage?
    private var lightArtworkPalette: LightColorPalette?
    private let lightWallpaperPalettes = LightWallpaperPaletteCache()
    private var desktopWallpaperURLs: [String: URL] = [:]
    private var desktopWallpaperChecked = -Double.infinity
    private let desktopWallpaperURLProvider: @MainActor (String) -> URL?
    private var workspaceObserver: NSObjectProtocol?
    private(set) var lightColorStatus = "Album artwork · custom fallback until a cover is available"
    private(set) var lightColorStatusByDisplay: [String: String] = [:]
    private let audio = ChromeAudioTap()
    private var dashboardUpdate = 0.0
    private var diagnosticsUpdate = 0.0
    private lazy var browserCommands = BrowserPlaybackCommandQueue(directory: supportDirectory,
        currentTarget: { [weak self] in self?.browserCommandTarget })
    private let browserLyrics: BrowserLyricsPublisher
    private var browserPreferenceID: String?
    private var safariBrowserPreferenceID: String?
    private var browserPreferencePoll = 0.0
    private var activeCueIndex: Int?
    private var ticking = false
    private lazy var settingsRefresh = CoalescedMainRefresh { [weak self] in self?.tick() }
    var audioSetupStatus: MacBeatsAudioSetupStatus {
        if snapshot.flatMap({ MusicPlaybackSource(rawValue: $0.source)?.isNative }) == true && !settings.allMusicAppsAudioConsent {
            return .unavailable("Allow selected-app audio in Setup")
        }
        if audio.running { return .ready }
        let message = audio.status
        if message == "Audio setup pending" || message == "Audio restart pending" { return .starting }
        if settings.audioReactive && message != "Music Sync is off" && message != "Music Sync needs audio access" && message != "Audio stop pending" {
            return .unavailable(message)
        }
        return .unknown
    }
    var presentationChanged: ((LumnDashboardModel) -> Void)?
    private var powerAssertion: IOPMAssertionID = 0
    private var demoStart = Date()
    private(set) var previewing = false
    private(set) var status = "Waiting for music"
    private(set) var trackTitle = ""
    private(set) var timingDescription = ""
    var statusChanged: (() -> Void)?
    var menuPlaybackAvailable: Bool {
        guard let snapshot else { return false }
        return !snapshot.isAdvertisement && snapshot.connected && snapshot.isAvailableForPresentation(maxAge: 4)
    }
    var menuIsPaused: Bool { snapshot?.paused ?? true }

    var musicPlayerStatuses: [MusicPlayerStatus] {
        MusicPlaybackSource.allCases.map { source in
            if source.isNative {
                let status = nativePlayers?.status(for: source)
                return MusicPlayerStatus(id: source.rawValue, name: source.displayName,
                                         status: status?.message ?? "Open the app to connect",
                                         canRequestAccess: status?.needsAccess ?? false, canOpen: status?.isInstalled ?? false)
            }
            let web = source.isSafari ? safariPlayers?.snapshots.first(where: { $0.source == source.rawValue }) : webSnapshot
            let available = web?.source == source.rawValue && web?.isAvailableForPresentation() == true
            let unavailable = source.isSafari ? (safariPlayers?.status.isConnected == true ? "Open " + source.serviceName + " in Safari" : safariPlayers?.status.message ?? "Set up Safari to connect") : "Not reported by Chrome"
            return MusicPlayerStatus(id: source.rawValue, name: source.displayName,
                                     status: available ? (web?.isAdvertisement == true ? "Connected · advertisement" : web?.buffering == true ? "Connected · buffering" : web?.paused == true ? "Connected · paused" : "Connected · playing") : unavailable,
                                     canRequestAccess: source.isSafari, canOpen: source.isSafari)

        }
    }

    func requestMusicAccess(_ sourceID: String) {
        if sourceID == "safari" || MusicPlaybackSource(rawValue: sourceID)?.isSafari == true {
            safariPlayers?.requestAccess(); return
        }
        guard let source = MusicPlaybackSource(rawValue: sourceID), source.isNative else { return }
        nativePlayers?.requestAccess(for: source)
    }

    private func publishMusicPreference() {
        guard publishedMusicPreference != settings.musicAppPreference else { return }
        let url = supportDirectory.appendingPathComponent("music-source-preference.json")
        guard let data = try? JSONSerialization.data(withJSONObject: ["preferredService": settings.musicAppPreference]) else { return }
        do {
            try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            publishedMusicPreference = settings.musicAppPreference
        } catch { /* A later tick retries; playback remains usable. */ }
    }

    private func openMusicApp(_ requested: MusicPlaybackSource?) {
        let source: MusicPlaybackSource
        if let requested { source = requested }
        else if let endpoint = MusicPlaybackSource(rawValue: settings.musicAppPreference) { source = endpoint }
        else {
            switch settings.musicAppPreference {
            case "spotify": source = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil ? .spotifyApp : .spotifyChrome
            case "appleMusic": source = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") != nil ? .appleMusicApp : .appleMusicChrome
            default: source = .youtubeMusicChrome
            }
        }
        if source.isNative {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleIdentifier) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
            return
        }
        let home: String
        switch source {
        case .spotifyChrome, .spotifySafari: home = "https://open.spotify.com/"
        case .appleMusicChrome, .appleMusicSafari: home = "https://music.apple.com/"
        default: home = "https://music.youtube.com/"
        }
        let address = snapshot?.source == source.rawValue ? snapshot?.pageURL ?? home : home
        guard let url = URL(string: address), let browser = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleIdentifier) else { return }
        NSWorkspace.shared.open([url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
    }

    init(settings: AppSettings, overlays: OverlayController? = nil,
         supportDirectory: URL = ChromePlaybackReader.fileURL.deletingLastPathComponent(), lyricsProvider: LyricsProvider? = nil,
         nativeMusicPlayers: NativeMusicPlayers? = nil, enablesNativePlayers: Bool? = nil,
         safariMusicPlayers: SafariMusicPlayers? = nil,
         desktopWallpaperURLProvider: @escaping @MainActor (String) -> URL? = { id in
             DisplayTopology.screen(for: id).flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
         }) {
        self.settings = settings
        self.overlays = overlays ?? OverlayController()
        self.supportDirectory = supportDirectory
        self.desktopWallpaperURLProvider = desktopWallpaperURLProvider
        // Isolated fixture directories never poll a user's real music apps.
        let enabled = enablesNativePlayers ?? (supportDirectory.standardizedFileURL == ChromePlaybackReader.fileURL.deletingLastPathComponent().standardizedFileURL)
        nativePlayers = nativeMusicPlayers ?? (enabled ? NativeMusicPlayers() : nil)
        safariPlayers = safariMusicPlayers ?? (enabled ? SafariMusicPlayers(supportDirectory: supportDirectory) : nil)
        provider = lyricsProvider ?? LyricsProvider(cacheDirectory: supportDirectory.appendingPathComponent("Lyrics"))
        browserLyrics = BrowserLyricsPublisher(directory: supportDirectory)
        activeSourcePolicy = settings.lyricSourcePolicy
        activeTextMode = settings.lyricTextMode
        settings.migrateLegacyDisplayIDs(DisplayTopology.current().legacyToStableIDs)
        settings.changed = { [weak self] in self?.settingsRefresh.request() }
        self.overlays.topologyChanged = { [weak self] topology in
            guard let self else { return }
            self.settings.migrateLegacyDisplayIDs(topology.legacyToStableIDs)
            self.desktopWallpaperChecked = -.infinity
            self.settingsRefresh.request()
        }
        self.overlays.lockChanged = { [weak self] in
            guard let self else { return }
            if !self.overlays.isLocked { self.lockLyricMode = false }
            self.tick()
        }
        self.overlays.control = { [weak self] in self?.sendControl($0) }
        self.overlays.displayControl = { [weak self] displayID,action in self?.sendDisplayControl(action,on:displayID) }
        lightWallpaperPalettes.changed = { [weak self] in self?.settingsRefresh.request() }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.desktopWallpaperChecked = -.infinity; self?.settingsRefresh.request() }
        }
    }

    deinit { if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) } }

    func start() {
        guard !started else { return }
        started = true
        hasStopped = false
        nativePlayers?.start()
        safariPlayers?.start()
        tick()
    }

    private func refreshPollingCadence() {
        guard started else { return }
        let playing = snapshot.map { !$0.paused && !$0.buffering && !$0.isAdvertisement } ?? false
        let interval = pollingCadence.interval(isAnimating: playing || previewing,
                                              uptime: ProcessInfo.processInfo.systemUptime)
        guard pollingInterval != interval else { return }
        timer?.invalidate()
        pollingInterval = interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            // This timer belongs to the main run loop. Run the update there
            // directly so delayed frames cannot accumulate queued tasks.
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval == PlaybackPollingCadence.idleInterval ? 0.1 : 0.002
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func togglePreview() {
        previewing.toggle()
        if previewing { demoStart = Date() }
        tick()
    }

    func retryLyrics() {
        guard let snapshot else { return }
        if lyrics?.provenance?.provider != .imported && lyrics?.source.hasPrefix("Imported") != true {
            lastDisplayConversion = nil
            readingForceRefresh = true
        }
        loadLyrics(snapshot, forceRefresh: true, retainingCurrent: true)
    }
    func retryAudio() { tick(); audio.retry() }

    private func tick() {
        guard !hasStopped else { return }
        guard !ticking else { settingsRefresh.request(); return }
        ticking = true
        defer { ticking = false; refreshPollingCadence() }
        activeCueIndex = nil
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        publishMusicPreference()
        if activeSourcePolicy != settings.lyricSourcePolicy {
            activeSourcePolicy = settings.lyricSourcePolicy
            fetchTask?.cancel()
            adoptLyrics(nil)
            if let snapshot, !snapshot.isAdvertisement { loadLyrics(snapshot) }
        }
        if activeTextMode != settings.lyricTextMode {
            activeTextMode = settings.lyricTextMode
            rebuildDisplayedLyrics()
        }
        if uptime - pollUptime >= 0.05 {
            pollUptime = uptime
            let web = try? ChromePlaybackReader.readLatest(at: playbackURL)
            webSnapshot = web.flatMap { $0.isAvailableForPresentation(at: now, uptime: uptime) ? $0 : nil }
            let read = musicRouter.select((nativePlayers?.snapshots ?? []) + (safariPlayers?.snapshots ?? []) + [web].compactMap { $0 },
                                          preferredService: settings.musicAppPreference, at: now, uptime: uptime)
            if let read {
                let key = "\(Self.sourceContext(for: read))|\(read.sequence)|\(read.observedAt)"
                if key != snapshotKey {
                    snapshotKey = key
                    snapshotAdoptionDelay = read.receivedUptime.map { max(0, uptime - $0) } ?? 0
                }
            }
            snapshot = read.flatMap { $0.isAvailableForPresentation(maxAge: 4) && $0.connected ? $0 : nil }
            safariPlayers?.select(snapshot)
            browserCommands.targetChanged()
            if let snapshot, !snapshot.isAdvertisement, !snapshot.title.isEmpty {
                let identity = Self.request(for: snapshot).playbackIdentity
                let sourceContext = Self.sourceContext(for: snapshot)
                trackTitle = snapshot.title + (snapshot.artist.isEmpty ? "" : " — " + snapshot.artist)
                if identity != trackID || sourceContext != trackSourceContext {
                    trackID = identity
                    trackSourceContext = sourceContext
                    lyricRequestDuration = Self.usableDuration(snapshot.duration)
                    settings.currentTrackKey = snapshot.trackIdentifier
                    lyrics = nil
                    let initialNative = NativeYouTubeLyricsReader.readLatest(for: snapshot, fileURL: nativeLyricsURL)
                    nativeRevision = snapshot.trackIdentifier + "|" + (initialNative?.revision ?? "none")
                    nativeLyrics = initialNative?.lyrics
                    nativeLyricsObserved = initialNative != nil
                    timingDescription = ""
                    flattened = []
                    renderedWords = []
                    loadLyrics(snapshot)
                } else if sourceReport.trackIdentity != identity || sourceReport.policy != settings.lyricSourcePolicy {
                    // Reconnect, ad return, or a preference changed while the
                    // source was disconnected starts a fresh report generation.
                    let resumedNative = NativeYouTubeLyricsReader.readLatest(for: snapshot, fileURL: nativeLyricsURL)
                    nativeRevision = snapshot.trackIdentifier + "|" + (resumedNative?.revision ?? "none")
                    nativeLyrics = resumedNative?.lyrics
                    nativeLyricsObserved = resumedNative != nil
                    loadLyrics(snapshot)
                } else if let duration = Self.usableDuration(snapshot.duration),
                          lyricRequestDuration == nil || abs(duration - (lyricRequestDuration ?? duration)) >= 1 {
                    // YouTube can publish its video ID before its duration.
                    // Retry recording validation/timing assistance once that
                    // metadata arrives; ignore harmless fractional jitter.
                    lyricRequestDuration = duration
                    lyrics = nil; flattened = []; renderedWords = []; timingDescription = ""
                    loadLyrics(snapshot)
                }
                if artworkURL != snapshot.artworkURL {
                    artworkURL = snapshot.artworkURL
                    loadArtwork(snapshot.artworkURL)
                }
            }
        }
        if snapshot?.isAvailableForPresentation(maxAge: 4, at: now, uptime: uptime) == false { snapshot = nil }
        if snapshot == nil || snapshot?.isAdvertisement == true {
            if sourceReport.trackIdentity != nil {
                fetchTask?.cancel(); sourceGeneration = UUID(); sourceReport = .empty
                displayTask?.cancel(); displayTask = nil; displayGeneration = UUID()
            }
            nativeLyrics = nil; nativeLyricsObserved = false; nativeRevision = ""
        }
        if uptime - nativePollUptime >= 0.5 {
            nativePollUptime = uptime
            if let snapshot, !snapshot.isAdvertisement {
                let native = NativeYouTubeLyricsReader.readLatest(for: snapshot, fileURL: nativeLyricsURL)
                let revision = snapshot.trackIdentifier + "|" + (native?.revision ?? "none")
                if revision != nativeRevision {
                    nativeRevision = revision
                    nativeLyrics = native?.lyrics
                    nativeLyricsObserved = native != nil
                    // Catalog word cues may also use native text/line anchors
                    // as recording evidence. Every revision invalidates that
                    // evidence, including disappearance during an in-flight
                    // lookup, so always start the replacement generation.
                    loadLyrics(snapshot)
                }
            } else { nativeLyrics = nil; nativeLyricsObserved = false; nativeRevision = "" }
        }
        let isPlaying = snapshot.map { !$0.paused && !$0.buffering && !$0.isAdvertisement } ?? false
        updateAwake(settings.keepAwake && isPlaying)
        if previewing {
            let words = Self.demoWords
            let position = now.timeIntervalSince(demoStart).truncatingRemainder(dividingBy: words.last!.end + 1)
            let active = words.lastIndex { $0.start <= position } ?? 0
            let word = words[active]
            let state = makeState(words: Self.demoRendered, active: active, progress: (position - word.start) / max(0.01, word.end - word.start))
            present(state, visible: true, preview: true)
            return
        }
        guard let snapshot else {
            setStatus("Waiting for music")
            present(nil, visible: false)
            return
        }
        if snapshot.isAdvertisement {
            setStatus("\(MusicPlaybackSource(rawValue: snapshot.source)?.serviceName ?? "Music") · advertisement")
        } else if snapshot.buffering {
            setStatus("\(MusicPlaybackSource(rawValue: snapshot.source)?.serviceName ?? "Music") · buffering")
        } else if snapshot.paused {
            setStatus("Paused")
        } else if lyrics != nil {
            setStatus("Playing")
        }
        let position = snapshot.estimatedPosition(at: now) + settings.totalTimingOffset
        if !snapshot.isAdvertisement, displayLyrics?.isUntimed == true, !renderedWords.isEmpty {
            var state = makeState(words: renderedWords, active: 0, progress: 0)
            state.isUntimed = true; state.playing = false
            let enabled = overlays.isLocked ? settings.lockLyricsEnabled : settings.alwaysVisible
            present(state, visible: (isPlaying || settings.keepLyricsVisible) && (enabled || CommandLine.arguments.contains("--live-preview-window")))
            return
        }
        guard !snapshot.isAdvertisement, isPlaying || settings.keepLyricsVisible else {
            activeCueIndex = nil
            present(nil, visible: false)
            return
        }
        let enabled = (overlays.isLocked ? settings.lockLyricsEnabled : settings.alwaysVisible) || CommandLine.arguments.contains("--live-preview-window")
        guard !flattened.isEmpty, !renderedWords.isEmpty else {
            activeCueIndex = nil
            var state = makeState(words:LyricRenderState.musicRestWords,active:0,progress:0)
            state.isLyricRest = true
            present(state,visible:enabled)
            return
        }
        let anchor = flattened.lastIndex(where: { $0.start <= position })
        let active = anchor ?? 0
        guard active < renderedWords.count else { present(nil,visible:false); return }
        let word = flattened[active]
        let cueIsActive = isPlaying && anchor != nil && position < word.end
        activeCueIndex = cueIsActive ? active : nil
        var state = makeState(words: renderedWords, active: active, progress: (position - word.start) / max(0.01, word.end - word.start))
        state.isLyricRest = anchor == nil || position >= word.end
        if state.isLyricRest { state.progress = 0 }
        present(state, visible:enabled)
    }

    private func present(_ state: LyricRenderState?, visible: Bool, preview: Bool = false) {
        let playing = snapshot.map { !$0.paused && !$0.buffering && !$0.isAdvertisement } ?? false
        let needsNativeAudioConsent = snapshot.flatMap { MusicPlaybackSource(rawValue: $0.source).map { $0.isNative || $0.isSafari } } == true && !settings.allMusicAppsAudioConsent
        let needsAudio = settings.audioReactive && !needsNativeAudioConsent && settings.ambientEnabled && settings.ambientMode.reactsToAudio && playing
        if needsNativeAudioConsent {
            audio.requestRunning(false)
            audio.selectProcess(bundleIdentifier: "com.google.Chrome")
        } else {
            audio.selectProcess(bundleIdentifier: snapshot.flatMap { MusicPlaybackSource(rawValue: $0.source)?.bundleIdentifier } ?? "com.google.Chrome")
            audio.requestRunning(needsAudio)
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        if uptime - browserPreferencePoll > 0.25 {
            browserPreferencePoll = uptime
            let requests = [browserLyrics.readPreference(after: browserPreferenceID),
                            browserLyrics.readPreference(after: safariBrowserPreferenceID, fileURL: supportDirectory.appendingPathComponent("browser-lyrics-preference-safari.json"))]
            for (index, request) in requests.enumerated() {
                guard let preference = request else { continue }
                if index == 0 { browserPreferenceID = preference.id } else { safariBrowserPreferenceID = preference.id }
                if settings.browserLyricsMode != preference.mode.rawValue { settings.browserLyricsMode = preference.mode.rawValue }
                if let name = preference.style, let style = LyricVisualStyle(rawValue: name), settings.browserLyricsStyle != style { settings.browserLyricsStyle = style }
                if let rawMode = preference.textMode, let mode = LyricTextMode(rawValue: rawMode), settings.lyricTextMode != mode { settings.lyricTextMode = mode }
            }
        }
        browserLyrics.publish(mode: BrowserLyricsMode(rawValue: settings.browserLyricsMode) ?? .macBeats,
                              snapshot: ["youtube-music-chrome", "youtube-music-safari"].contains(snapshot?.source ?? "") ? snapshot : nil,
                              lyrics: ["youtube-music-chrome", "youtube-music-safari"].contains(snapshot?.source ?? "") && snapshot?.isAdvertisement == false ? displayLyrics : nil,
                              status: status, timingOffset: settings.totalTimingOffset, style: settings.browserLyricsStyle.rawValue,
                              palette: browserPalette(), textMode: activeTextMode.rawValue,
                              readingOrigin: lyricReadingOrigin, readingStatus: lyricDisplayStatus)
        var energy = audio.latest
        let audioSampleAge = energy.timestamp > 0 ? uptime - energy.timestamp : -1
        let rawAudioLevel = energy.level
        if !playing || uptime - energy.timestamp > 0.5 { energy = AudioEnergy() }
        let appearance = settings.appearance(forLocked: overlays.isLocked)
        let colors = appearance.autoSync ? artworkColors : nil
        let mode = settings.ambientMode == .musicSync && !audio.running ? AmbientAnimationMode.idle : settings.ambientMode
        let lockWallpaper = settings.resolveWallpaper(style:appearance.style,manual:settings.lyricModeWallpaper,manualURL:settings.lyricModeWallpaperURL,manualVariant:settings.lyricModeWallpaperDesignVariant,follows:settings.lyricModeWallpaperFollowsStyle)
        let lightWallpaper = overlays.isLocked ? lockWallpaper : settings.resolveWallpaper(style:settings.lockStyle,manual:settings.lyricModeWallpaper,manualURL:settings.lyricModeWallpaperURL,manualVariant:settings.lyricModeWallpaperDesignVariant,follows:settings.lyricModeWallpaperFollowsStyle)
        let lightResolutions = resolveDisplayLightColors(wallpaper: lightWallpaper, style: settings.lockStyle, uptime: uptime)
        let preferredDisplay = overlays.displayTopology.primary?.id
        let lightColors = preferredDisplay.flatMap { lightResolutions[$0] } ?? fallbackLightColors(reason: "No display")
        lightColorStatusByDisplay = lightResolutions.mapValues(\.status)
        lightColorStatus = lightColors.status
        let ambient = AmbientRenderState(primary: lightColors.palette.primary.nsColor,
                                         secondary: lightColors.palette.secondary.nsColor,
                                         intensity: energy.level, bass: energy.bass, treble: energy.treble,
                                         beat: energy.beat, time: uptime,
                                         thickness: settings.ambientThickness, glow: settings.ambientGlow,
                                         mode: mode, notchWidth: 0, notchDepth: settings.ambientNotch ? 1 : 0,
                                         playing: playing, twoColors: settings.ambientTwoColors,
                                         animationIntensity: appearance.animationIntensity,
                                         version: settings.motionVersion(for: mode))
        let ambientByDisplay = lightResolutions.mapValues { resolution in
            var value = ambient; value.primary = resolution.palette.primary.nsColor; value.secondary = resolution.palette.secondary.nsColor
            return value
        }
        let position = snapshot?.estimatedPosition() ?? 0
        let line = displayLyrics?.isUntimed == true ? nil : displayLyrics?.lines.last { $0.start <= position + settings.totalTimingOffset }
        let sourceName = snapshot.flatMap { MusicPlaybackSource(rawValue: $0.source)?.displayName } ?? "Music apps"
        var model = LumnDashboardModel(title: snapshot?.title ?? "Your music, in a new light", artist: snapshot?.artist ?? "Play YouTube Music, Spotify or Apple Music", album: snapshot?.album ?? "",
                                        artwork: snapshot == nil ? nil : artworkImage, position: position, duration: snapshot?.duration ?? 0,
                                        paused: !playing, lyricLine: snapshot == nil ? nil : line.map { $0.text }, isConnected: snapshot != nil,
                                        lightsEnabled: settings.ambientEnabled && playing, sourceLabel: snapshot == nil ? "Choose a player in Settings → Music apps" : (timingDescription.isEmpty ? status : timingDescription),
                                        audioStatus: settings.ambientMode.reactsToAudio ? (needsNativeAudioConsent ? "Allow selected-app audio in Setup" : settings.audioReactive ? (playing ? audio.status : "Audio sync paused · play music") : "Audio sync is off") : "\(settings.ambientMode.rawValue) · \(lightColorStatus)",
                                        sampledUptime: uptime, playbackRate: snapshot?.playbackRate ?? 1, trackIdentifier: snapshot?.trackIdentifier,
                                        hasImportedLyrics: lyrics?.provenance?.provider == .imported || lyrics?.source.hasPrefix("Imported") == true,
                                        lyricSources: snapshot == nil || snapshot?.isAdvertisement == true ? .empty : sourceReport,
                                        musicSourceID: snapshot?.source, musicSourceName: sourceName, musicPlayers: musicPlayerStatuses,
                                        lyricDisplayStatus: snapshot == nil ? "" : lyricDisplayStatus,
                                        lyricDisplayTiming: snapshot == nil ? nil : displayedTimingLabel,
                                        lyricReadingLanguage: snapshot == nil ? nil : lyricReadingLanguage,
                                        lyricReadingOrigin: snapshot == nil ? "original" : lyricReadingOrigin)
        model.activeLyricModeDisplayIDs = activeLyricModeDisplayIDs
        model.lightColorStatus = lightColorStatus
        model.lyricDisplaySources = snapshot == nil || snapshot?.isAdvertisement == true ? .empty : displaySourceReport
        let frame = snapshot.flatMap { snapshot -> LiveLyricsPresentation.Frame? in
            guard !snapshot.isAdvertisement else { return nil }
            let musicOnly = renderedWords.isEmpty
            return .init(trackID: snapshot.trackIdentifier, words: musicOnly ? LyricRenderState.musicRestWords:renderedWords, timing: flattened,
                         position: position + settings.totalTimingOffset, sampledAt: uptime,
                         playing: playing, playbackRate: snapshot.playbackRate, energy: energy.level, bass: energy.bass, beat: energy.beat,
                         isUntimed: displayLyrics?.isUntimed == true,isMusicOnly:musicOnly)
        }
        livePresentation.update(frame, ambient: ambient, ambientByDisplay: ambientByDisplay)
        let editingInApp = !overlays.isLocked && NSApp.isActive && NSApp.keyWindow != nil &&
            !CommandLine.arguments.contains("--live-preview-window") && !CommandLine.arguments.contains("--preview-window")
        // Retaining paused desktop/studio context never authorizes showing a
        // frozen lyric on the lock screen. The player remains available to resume.
        let lockLyricsSuppressed = overlays.isLocked && !playing
        overlays.update(lockLyricsSuppressed ? nil : state, visible: visible && !editingInApp && !lockLyricsSuppressed, preview: preview, disabled: settings.disabledDisplays,
                        ambient: ambient, ambientVisible: settings.ambientEnabled && playing && (overlays.isLocked ? settings.lockLightsEnabled : settings.ambientAlwaysVisible || preview),
                        player: settings.lockPlayer && overlays.isLocked && snapshot != nil ? model : nil,
                        styleSwitcher: settings.lockStyleButton && overlays.isLocked ? settings.lockStyle.rawValue : nil,
                        lockControls: overlays.isLocked ? LockControlsPresentation(
                            model: (settings.lockPlayer || lockLyricMode) ? model : nil,
                            theme: LockControlsTheme(style: appearance.style, primary: colors?.0 ?? appearance.primary,
                                accent: colors?.1 ?? appearance.highlight, secondary: colors?.2 ?? appearance.secondary),
                            collapsed: settings.lockControlsCollapsed || !settings.lockPlayer, hidden: settings.lockControlsHidden,
                            showsStylePicker: settings.lockStyleButton,
                            positionSampledUptime: uptime, playbackRate: snapshot?.playbackRate ?? 1,
                            lyricMode: lockLyricMode, trackIdentifier: snapshot?.trackIdentifier,
                            lyricModePresentation: LyricModePresentation(clockStyle: settings.lyricModeClockStyle,
                                clockPosition: settings.lyricModeClockPosition, wallpaper: lockWallpaper.wallpaper,
                                wallpaperURL: lockWallpaper.url,wallpaperDesignVariant:lockWallpaper.designVariant),
                            textMode: activeTextMode, readingOrigin: lyricReadingOrigin,
                            readingStatus: lyricDisplayStatus) : nil,
                        darkBackdrop: !editingInApp && !lockLyricsSuppressed && appearance.darkBackdrop && (playing || preview) &&
                            (settings.alwaysVisible || overlays.isLocked || preview || CommandLine.arguments.contains("--live-preview-window")),
                        lyricMode: overlays.isLocked && lockLyricMode,
                        lyricRegion: overlays.isLocked && settings.lockCustomRegionEnabled ? settings.lockLyricsRegion.rect : nil,
                        displayRouting: settings.displayRouting, playbackActive: playing,
                        displayLyricModes: makeDisplayLyricModes(state:state,model:model,ambient:ambient,ambientByDisplay:ambientByDisplay,playing:playing,uptime:uptime),
                        ambientByDisplay: ambientByDisplay)
        livePresentation.setPreviewCoverage(locked: overlays.isLocked, opaqueScreenFrames: overlays.opaquePreviewCoverage)
        if uptime - dashboardUpdate > 0.1 { dashboardUpdate = uptime; presentationChanged?(model) }
        if CommandLine.arguments.contains("--diagnostics"), uptime - diagnosticsUpdate > 1 {
            diagnosticsUpdate = uptime
            let sourceAge = snapshot?.sampleAge() ?? -1
            var report: [String: Any] = ["trackID": snapshot?.trackIdentifier ?? "", "position": position,
                                          "sampleAge": sourceAge.isFinite ? sourceAge : -1, "paused": !playing,
                                          "lyricWords": flattened.count, "timing": timingDescription,
                                          "audioRunning": audio.running, "audioLevel": energy.level,
                                          "bass": energy.bass, "treble": energy.treble,
                                          "audioStatus": audio.status, "locked": overlays.isLocked]
            report["snapshotAdoptionDelay"] = snapshotAdoptionDelay
            report["musicSource"] = snapshot?.source ?? ""
            report["musicSourceName"] = sourceName
            report["musicAppPreference"] = settings.musicAppPreference
            report["musicPlayers"] = musicPlayerStatuses.map { ["source": $0.id, "name": $0.name, "status": $0.status, "canRequestAccess": $0.canRequestAccess] as [String: Any] }
            report["clockRevision"] = snapshot?.clockRevision ?? 0
            report["sourceSequence"] = snapshot?.sequence ?? -1
            report["activeWordIndex"] = activeCueIndex ?? -1
            report["preview"] = preview
            report["lightColorSource"] = settings.lightColorSource.rawValue
            report["lightColorStatus"] = lightColorStatus
            report["lightColorStatusByDisplay"] = lightColorStatusByDisplay
            report["lightPaletteCacheEntries"] = lightWallpaperPalettes.cachedCount
            report["lightPalettePending"] = lightWallpaperPalettes.pendingCount
            report["lightPaletteSamples"] = lightWallpaperPalettes.sampleCount
            report["style"] = appearance.style.rawValue
            report["desktopStyle"] = settings.style.rawValue
            report["lockScreenStyle"] = settings.appearance(forLocked: true).style.rawValue
            report["darkBackdrop"] = appearance.darkBackdrop
            report["audioSampleAge"] = audioSampleAge
            report["rawAudioLevel"] = rawAudioLevel
            report["sourceLookups"] = sourceLookupCount
            report["settingsRefreshRequests"] = settingsRefresh.requests
            report["settingsRefreshExecutions"] = settingsRefresh.executions
            report["renderQuality"] = overlays.qualityDiagnostics
            report["lockLyricMode"] = lockLyricMode
            report["lockLyricsPlaybackSuppressed"] = lockLyricsSuppressed
            report["browserStyle"] = settings.browserLyricsStyle.rawValue
            report["nativeLyricsRevision"] = nativeRevision
            report["lyricSource"] = lyrics?.source ?? ""
            report["lyricSourcePolicy"] = activeSourcePolicy.rawValue
            report["lyricTextMode"] = activeTextMode.rawValue
            report["lyricReadingOrigin"] = lyricReadingOrigin
            report["lyricDisplayStatus"] = lyricDisplayStatus
            report["lyricReadingLanguage"] = lyricReadingLanguage ?? ""
            report["displayTiming"] = displayedTimingLabel ?? ""
            report["displayUsesLineTiming"] = displayUsesLineTiming
            report["displayConversions"] = displayConversionCount
            report["lyricSourceReport"] = model.lyricSources.diagnostics
            report["sourceWordTiming"] = lyrics?.isWordSynced ?? false
            report["sourceWordCount"] = lyrics?.sourceWordCount ?? 0
            report["estimatedWordCount"] = lyrics?.estimatedWordCount ?? 0
            if let provenance = lyrics?.provenance, let data = try? JSONEncoder().encode(provenance) {
                report["lyricProvenance"] = try? JSONSerialization.jsonObject(with: data)
            }
            report["lyricsUntimed"] = lyrics?.isUntimed ?? false
            report["nativePlainLineCount"] = nativeLyrics?.isUntimed == true ? nativeLyrics?.lines.count ?? 0 : 0
            func studioRenderers(in view: NSView) -> [[String: Any]] {
                var rows: [[String: Any]] = []
                if let renderer = view as? LyricRendererView {
                    var row = renderer.qualityDiagnostics
                    row["frame"] = NSStringFromRect(renderer.frame)
                    row["visibleRect"] = NSStringFromRect(renderer.visibleRect)
                    row["hidden"] = renderer.isHiddenOrHasHiddenAncestor
                    row["previewClockRunning"] = (renderer.superview as? BeatsVisiblePreview)?.rendering ?? false
                    row["appActive"] = NSApp.isActive
                    row["windowKey"] = renderer.window?.isKeyWindow ?? false
                    row["windowVisible"] = renderer.window?.isVisible ?? false
                    row["windowOccluded"] = renderer.window?.occlusionState.contains(.visible) != true
                    rows.append(row)
                }
                for child in view.subviews { rows.append(contentsOf: studioRenderers(in: child)) }
                return rows
            }
            report["studioRenderers"] = NSApp.windows.filter { $0.title == "Mac Beats" }.flatMap { $0.contentView.map(studioRenderers(in:)) ?? [] }
            if !preview, let index = activeCueIndex, flattened.indices.contains(index) {
                report["wordStart"] = flattened[index].start
                report["wordEnd"] = flattened[index].end
                report["lyricPosition"] = position + settings.totalTimingOffset
            }
            if let data = try? JSONSerialization.data(withJSONObject: report) {
                try? data.write(to: supportDirectory.appendingPathComponent("runtime-diagnostics.json"), options: .atomic)
            }
        }
    }

    func importLyrics(_ url: URL) {
        guard let snapshot else { setStatus("Play a song before importing lyrics"); return }
        let request = LyricsTrackRequest(title: snapshot.title, artist: snapshot.artist, album: snapshot.album, duration: snapshot.duration, mediaID: snapshot.mediaId)
        let expected = trackID
        let expectedSource = Self.sourceContext(for: snapshot)
        Task { [weak self] in
            do {
                guard let self else { return }
                let data = try Data(contentsOf: url)
                _ = try await provider.importLyrics(data: data, format: url.pathExtension, for: request)
                if trackID == expected, let current = self.snapshot,
                   Self.sourceContext(for: current) == expectedSource { loadLyrics(current) }
            } catch {
                let alert = NSAlert(); alert.messageText = "Couldn’t import lyrics"
                alert.informativeText = error.localizedDescription; alert.runModal()
            }
        }
    }

    func removeImportedLyrics() {
        guard let snapshot else { return }
        let request = LyricsTrackRequest(title: snapshot.title, artist: snapshot.artist, album: snapshot.album, duration: snapshot.duration, mediaID: snapshot.mediaId)
        let expected = trackID
        let expectedSource = Self.sourceContext(for: snapshot)
        Task { [weak self] in
            guard let self else { return }
            try? await provider.removeOverride(for: request)
            if trackID == expected, let current = self.snapshot,
               Self.sourceContext(for: current) == expectedSource { loadLyrics(current, forceRefresh: true) }
        }
    }

    /// Sessions are explicit and process-local: restarting the app never covers
    /// a user's screen. Saved profiles survive unplug/replug without reassignment.
    func startDisplayLyricMode(on requestedID:String? = nil) {
        let topology = overlays.displayTopology
        let requested = requestedID ?? NSApp.keyWindow?.screen.map(DisplayTopology.stableID(for:)) ?? topology.primary?.id
        guard let requested,let id = topology.canonicalID(requested),
              let display = topology.renderDisplays.first(where:{$0.id == id}) else {return}
        settings.ensureDisplayLyricModeProfile(for:display)
        guard activeLyricModeDisplayIDs.insert(id).inserted else {return}
        dashboardUpdate = 0;tick();statusChanged?()
    }
    func stopDisplayLyricMode(on displayID:String) {
        let id = overlays.displayTopology.canonicalID(displayID) ?? displayID
        guard activeLyricModeDisplayIDs.remove(id) != nil else {return}
        dashboardUpdate = 0;tick();statusChanged?()
    }
    func sendDisplayControl(_ action:String,on displayID:String) {
        guard activeLyricModeDisplayIDs.contains(displayID) else {return}
        if action == "toggleLockLyricMode" {stopDisplayLyricMode(on:displayID);return}
        guard let descriptor = overlays.displayTopology.renderDisplays.first(where:{$0.id == displayID}) else {return}
        var profile = settings.displayLyricModeProfile(for:descriptor)
        switch action {
        case "nextLockClockStyle":
            let values = LyricModeClockStyle.allCases,index = values.firstIndex(of:profile.clockStyle) ?? 0
            profile.clockStyle = values[(index+1)%values.count]
        case "cycleLockStyle", "previousLockStyle":
            let values = LyricVisualStyle.allCases,index = values.firstIndex(of:profile.style) ?? 0
            profile.style = values[(index + (action == "previousLockStyle" ? values.count-1 : 1))%values.count]
        case "toggleLockControlsCollapsed": profile.controlsCollapsed.toggle()
        case "hideLockControls": profile.controlsHidden = true
        case "showLockControls": profile.controlsHidden = false
        default:sendControl(action);return
        }
        settings.setDisplayLyricModeProfile(profile,for:displayID)
    }
    private func makeDisplayLyricModes(state:LyricRenderState?,model:LumnDashboardModel,ambient:AmbientRenderState,ambientByDisplay:[String:AmbientRenderState],playing:Bool,uptime:TimeInterval)->[String:DisplayLyricModeSurface] {
        guard !overlays.isLocked,!activeLyricModeDisplayIDs.isEmpty else {return [:]}
        var result:[String:DisplayLyricModeSurface] = [:]
        for display in overlays.displayTopology.renderDisplays where activeLyricModeDisplayIDs.contains(display.id) {
            let profile = settings.displayLyricModeProfile(for:display),colors = profile.autoSync ? artworkColors : nil
            let primary = colors?.0 ?? profile.primary.nsColor,highlight = colors?.1 ?? profile.highlight.nsColor,secondary = colors?.2 ?? profile.secondary.nsColor
            var displayState = state
            if var value = displayState {
                value.style = profile.style;value.primary = primary;value.highlight = highlight;value.secondary = secondary
                value.blueLockDesign = profile.blueLockDesign ?? settings.blueLockDesign
                value.fontScale = profile.fontScale;value.fontName = profile.fontName
                value.opacity = profile.opacity;value.animationIntensity = profile.animationIntensity
                displayState = value
            }
            var displayAmbient = ambientByDisplay[display.id] ?? ambient
            displayAmbient.animationIntensity = profile.animationIntensity
            let chosenWallpaper = settings.resolveWallpaper(style:profile.style,manual:profile.wallpaper,manualURL:settings.displayLyricModeWallpaperURL(for:display.id,profile:profile),manualVariant:profile.wallpaperDesignVariant ?? 0,follows:profile.wallpaperFollowsStyle ?? (profile.wallpaper == .matchLyrics))
            var controls = LockControlsPresentation(model:model,
                theme:.init(style:profile.style,primary:primary,accent:highlight,secondary:secondary),
                collapsed:profile.controlsCollapsed,hidden:profile.controlsHidden,positionSampledUptime:uptime,
                playbackRate:model.playbackRate,lyricMode:true,trackIdentifier:model.trackIdentifier,
                lyricModePresentation:.init(clockStyle:profile.clockStyle,clockPosition:profile.clockPosition,
                    wallpaper:chosenWallpaper.wallpaper,wallpaperURL:chosenWallpaper.url,reservesAuthenticationArea:false,wallpaperDesignVariant:chosenWallpaper.designVariant),
                textMode:activeTextMode,readingOrigin:lyricReadingOrigin,readingStatus:lyricDisplayStatus)
            controls.unlockedDisplayMode = true
            result[display.id] = .init(state:displayState,controls:controls,ambient:displayAmbient,
                lyricsVisible:playing && displayState != nil,lightsVisible:playing && settings.ambientEnabled && profile.showLights,
                preferredLyricRegion:settings.lockCustomRegionEnabled ? settings.lockLyricsRegion.rect : nil)
        }
        return result
    }

    struct LightColorResolution {
        let palette: LightColorPalette
        let status: String
    }
    private func fallbackLightColors(reason: String) -> LightColorResolution {
        .init(palette: .init(primary: .init(settings.lightCustomPrimary), secondary: .init(settings.lightCustomSecondary)),
              status: settings.lightColorSource.title + " · custom fallback · " + reason)
    }
    private func resolveDisplayLightColors(wallpaper: ResolvedStyleWallpaper, style: LyricVisualStyle, uptime: TimeInterval) -> [String: LightColorResolution] {
        let displays = overlays.displayTopology.renderDisplays
        if settings.lightColorSource == .macWallpaper && uptime - desktopWallpaperChecked >= 2 {
            desktopWallpaperChecked = uptime
            desktopWallpaperURLs = Dictionary(uniqueKeysWithValues: displays.compactMap { display in
                guard let url = desktopWallpaperURLProvider(display.id), url.isFileURL else { return nil }
                return (display.id, url)
            })
        }
        return Dictionary(uniqueKeysWithValues: displays.map { display in
            var chosen = wallpaper, chosenStyle = style
            if !overlays.isLocked && activeLyricModeDisplayIDs.contains(display.id) {
                let profile = settings.displayLyricModeProfile(for: display)
                chosenStyle = profile.style
                chosen = settings.resolveWallpaper(style: profile.style, manual: profile.wallpaper,
                    manualURL: settings.displayLyricModeWallpaperURL(for: display.id, profile: profile),
                    manualVariant: profile.wallpaperDesignVariant ?? 0,
                    follows: profile.wallpaperFollowsStyle ?? (profile.wallpaper == .matchLyrics))
            }
            return (display.id, resolveLightColors(displayID: display.id, wallpaper: chosen, style: chosenStyle, uptime: uptime))
        })
    }
    /// Kept independent of text auto-sync and text pigment selection. The
    /// wallpaper argument is the exact resolved lock/manual display canvas.
    private func resolveLightColors(displayID: String, wallpaper: ResolvedStyleWallpaper, style: LyricVisualStyle, uptime: TimeInterval) -> LightColorResolution {
        switch settings.lightColorSource {
        case .custom:
            return .init(palette: .init(primary: .init(settings.lightCustomPrimary), secondary: .init(settings.lightCustomSecondary)), status: "Custom light colors")
        case .albumArtwork:
            guard let palette = lightArtworkPalette else { return fallbackLightColors(reason: "no album artwork") }
            return .init(palette: palette, status: "Album artwork")
        case .macWallpaper:
            guard let url = desktopWallpaperURLs[displayID] else { return fallbackLightColors(reason: "desktop picture unavailable") }
            guard let palette = lightWallpaperPalettes.palette(for: url, now: uptime) else {
                return fallbackLightColors(reason: lightWallpaperPalettes.isLoading(url) ? "reading desktop picture" : "desktop picture unreadable")
            }
            return .init(palette: palette, status: "Mac wallpaper · this display")
        case .lyricModeWallpaper:
            if wallpaper.wallpaper == .albumArt {
                guard let palette = lightArtworkPalette else { return fallbackLightColors(reason: "album wallpaper has no cover") }
                return .init(palette: palette, status: "Lyric Mode wallpaper · album artwork")
            }
            if let scene = wallpaper.wallpaper.resolvedSceneStyle(lyrics: style) {
                let pigment = LyricSceneWallpaper.palette(for: scene)
                return .init(palette: .init(primary: .init(pigment.accent), secondary: .init(pigment.counter)),
                             status: "Lyric Mode wallpaper · \(scene.rawValue) scene palette")
            }
            if wallpaper.wallpaper == .charcoal {
                return .init(palette: .init(primary: .init(red: 0.72, green: 0.72, blue: 0.72), secondary: .init(red: 0.55, green: 0.55, blue: 0.55)), status: "Lyric Mode wallpaper · Charcoal")
            }
            guard let url = wallpaper.url else { return fallbackLightColors(reason: "wallpaper image unavailable") }
            guard let palette = lightWallpaperPalettes.palette(for: url, now: uptime) else {
                return fallbackLightColors(reason: lightWallpaperPalettes.isLoading(url) ? "reading wallpaper" : "wallpaper image unreadable")
            }
            return .init(palette: palette, status: "Lyric Mode wallpaper · \(wallpaper.wallpaper.rawValue)")
        }
    }

    func sendControl(_ action: String) {
        if action == "startDisplayLyricMode" {startDisplayLyricMode();return}
        if action.hasPrefix("startDisplayLyricMode:") {startDisplayLyricMode(on:String(action.dropFirst("startDisplayLyricMode:".count)));return}
        if action.hasPrefix("stopDisplayLyricMode:") {stopDisplayLyricMode(on:String(action.dropFirst("stopDisplayLyricMode:".count)));return}
        if action == "stopAllDisplayLyricModes" {activeLyricModeDisplayIDs.removeAll();dashboardUpdate = 0;tick();statusChanged?();return}
        switch action {
        case "toggleLyricTextMode": settings.lyricTextMode = settings.lyricTextMode == .original ? .romanized : .original; return
        case "setLyricTextMode:original": settings.lyricTextMode = .original; return
        case "setLyricTextMode:romanized": settings.lyricTextMode = .romanized; return
        case "removeImportedLyrics": removeImportedLyrics(); return
        case "toggleLockLyricMode":
            guard overlays.isLocked else { return }
            lockLyricMode.toggle(); tick(); return
        case "nextLockClockStyle":
            guard overlays.isLocked && lockLyricMode else { return }
            let styles = LyricModeClockStyle.allCases
            let index = styles.firstIndex(of: settings.lyricModeClockStyle) ?? 0
            settings.lyricModeClockStyle = styles[(index + 1) % styles.count]
            return
        case "toggleLights": settings.ambientEnabled.toggle(); return
        case "toggleDesktop": settings.ambientAlwaysVisible.toggle(); return
        case "toggleLockPlayer": settings.lockPlayer.toggle(); return
        case "toggleLockControlsCollapsed":
            settings.lockControlsCollapsed.toggle()
            if !settings.lockControlsCollapsed { settings.lockPlayer = true }
            return
        case "hideLockControls": settings.lockControlsHidden = true; return
        case "showLockControls": settings.lockControlsHidden = false; return
        case "cycleAnimation":
            let modes = AmbientAnimationMode.allCases
            let index = modes.firstIndex(of: settings.ambientMode) ?? 0
            settings.ambientMode = modes[(index + 1) % modes.count]; return
        case "cyclePalette": settings.ambientTwoColors.toggle(); return
        case "cycleLockStyle":
            let styles = LyricVisualStyle.allCases
            let index = styles.firstIndex(of: settings.lockStyle) ?? 0
            settings.lockStyle = styles[(index + 1) % styles.count]; return
        case "previousLockStyle":
            let styles = LyricVisualStyle.allCases
            let index = styles.firstIndex(of: settings.lockStyle) ?? 0
            settings.lockStyle = styles[(index + styles.count - 1) % styles.count]; return
        case "openYouTubeMusic": openMusicApp(.youtubeMusicChrome); return
        case "openMusicApp": openMusicApp(snapshot.flatMap { MusicPlaybackSource(rawValue: $0.source) }); return
        default: break
        }
        if action.hasPrefix("openMusicApp:"), let source = MusicPlaybackSource(rawValue: String(action.dropFirst(13))) { openMusicApp(source); return }
        guard let snapshot else { return }
        var command: [String: Any] = ["id": UUID().uuidString, "createdAt": Date().timeIntervalSince1970,
                                      "trackIdentifier": snapshot.trackIdentifier, "action": action, "source": snapshot.source, "tabId": snapshot.tabId]
        if let documentID = snapshot.documentID { command["documentID"] = documentID }
        if let mediaID = snapshot.mediaId { command["mediaId"] = mediaID }
        if action.hasPrefix("seek:"), let seconds = Double(action.dropFirst(5)), seconds.isFinite,
           let duration = snapshot.duration, duration > 0 {
            command["action"] = "seekTo"; command["value"] = min(duration, max(0, seconds))
        } else if action == "seekBackward" || action == "seekForward" {
            command["action"] = "seekOffset"; command["value"] = action == "seekBackward" ? -15.0 : 15.0
        }
        if MusicPlaybackSource(rawValue: snapshot.source)?.isNative == true {
            nativePlayers?.send(action: command["action"] as? String ?? action, value: command["value"] as? Double, expected: snapshot) { [weak self] result in
                if case .failure(let error) = result { self?.setStatus(error.localizedDescription) }
            }
            return
        }
        if MusicPlaybackSource(rawValue: snapshot.source)?.isSafari == true {
            safariPlayers?.send(action: command["action"] as? String ?? action, snapshot: snapshot, position: command["value"] as? Double) { [weak self] result in
                if case .failure(let error) = result { self?.setStatus(error.localizedDescription) }
            }
            return
        }
        guard let target = browserCommandTarget else { return }
        if !browserCommands.enqueue(action: command["action"] as? String ?? action,
                                    value: command["value"] as? Double, target: target) {
            setStatus("Playback controls are busy. Try again.")
        }
    }

    private var browserCommandTarget: BrowserPlaybackCommandQueue.Target? {
        guard !hasStopped, let snapshot, snapshot.connected, !snapshot.isAdvertisement,
              snapshot.isAvailableForPresentation(maxAge: 4),
              MusicPlaybackSource(rawValue: snapshot.source).map({ !$0.isNative && !$0.isSafari }) == true else { return nil }
        return .init(source: snapshot.source, tabID: snapshot.tabId, documentID: snapshot.documentID,
                     mediaID: snapshot.mediaId, trackIdentifier: snapshot.trackIdentifier,
                     nativeSessionID: snapshot.nativeSessionID)
    }

    private func browserPalette() -> [String] {
        let appearance = settings.appearance(forLocked: false)
        let colors = appearance.autoSync ? artworkColors : nil
        return [colors?.0 ?? appearance.primary, colors?.1 ?? appearance.highlight, colors?.2 ?? appearance.secondary].map { color in
            let rgb = color.usingColorSpace(.sRGB) ?? .white
            return String(format: "#%02x%02x%02x", Int(min(1,max(0,rgb.redComponent))*255), Int(min(1,max(0,rgb.greenComponent))*255), Int(min(1,max(0,rgb.blueComponent))*255))
        }
    }
    private func makeState(words: [RenderedWord], active: Int, progress: Double) -> LyricRenderState {
        let appearance = settings.appearance(forLocked: overlays.isLocked)
        let colors = appearance.autoSync ? artworkColors : nil
        let playing = previewing || (snapshot.map { !$0.paused && !$0.buffering && !$0.isAdvertisement } ?? false)
        let energy = audio.latest
        let freshEnergy = playing && ProcessInfo.processInfo.systemUptime - energy.timestamp < 0.5
        var result = LyricRenderState(words: words, activeIndex: active, progress: min(1, max(0, progress)), style: appearance.style,
                                primary: colors?.0 ?? appearance.primary, highlight: colors?.1 ?? appearance.highlight,
                                secondary: colors?.2 ?? appearance.secondary, opacity: appearance.opacity, fontScale: appearance.fontScale,
                                fontName: appearance.fontName, energy: freshEnergy ? energy.level : 0,
                                bass: freshEnergy ? energy.bass : 0, beat: freshEnergy ? energy.beat : 0,
                                playbackTime: snapshot?.estimatedPosition() ?? 0, animationIntensity: appearance.animationIntensity, playing: playing)
        result.blueLockDesign = appearance.blueLockDesign
        let sampledUptime = ProcessInfo.processInfo.systemUptime
        let starts = previewing ? Self.demoWords.map(\.start) : visualCueStarts
        let ends = previewing ? Self.demoWords.map(\.end) : visualCueEnds
        if starts.count == words.count && ends.count == words.count {
            result.visualStarts = starts
            result.visualEnds = ends
            result.visualPosition = previewing
                ? Date().timeIntervalSince(demoStart).truncatingRemainder(dividingBy: Self.demoWords.last!.end + 1)
                : (snapshot?.estimatedPosition() ?? 0) + settings.totalTimingOffset
            result.visualSampledUptime = sampledUptime
            result.visualPlaybackRate = previewing ? 1 : (snapshot?.playbackRate ?? 1)
        }
        return result
    }

    private func setStatus(_ value: String) {
        if status != value { status = value; statusChanged?() }
    }

    private func loadLyrics(_ snapshot: ChromePlaybackSnapshot, forceRefresh: Bool = false, retainingCurrent: Bool = false) {
        sourceLookupCount += 1
        fetchTask?.cancel()
        sourceGeneration = UUID()
        let expectedGeneration = sourceGeneration
        let expected = trackID
        let expectedSource = Self.sourceContext(for: snapshot)
        let expectedPolicy = settings.lyricSourcePolicy
        let expectedNativeRevision = nativeRevision
        let native = nativeLyrics
        let nativeObserved = nativeLyricsObserved
        let request = Self.request(for: snapshot)
        // Retry can keep a currently valid timeline visible during lookup.
        // Every other generation retires prior native/recording evidence so
        // the report and the actually rendered timeline cannot disagree.
        let retainsCurrent = retainingCurrent && forceRefresh && sourceReport.trackIdentity == request.playbackIdentity && sourceReport.policy == expectedPolicy
        let retainedTimeline = retainsCurrent ? lyrics : nil
        if !retainsCurrent { adoptLyrics(nil) }
        else { rebuildDisplayedLyrics() }
        sourceReport = .make(for: request, policy: expectedPolicy, native: native, nativeObserved: nativeObserved,
                             candidates: [], checkedProviders: [], phase: .checking, selected: retainsCurrent ? lyrics : nil)
        setStatus("Finding lyrics…")
        fetchTask = Task { [weak self] in
            do {
                guard let self, currentLyricsSourceMatches(identity: expected, sourceContext: expectedSource, policy: expectedPolicy, revision: expectedNativeRevision, generation: expectedGeneration) else { return }
                let imported = try await provider.importedLyrics(for: request)
                try Task.checkCancellation()
                guard currentLyricsSourceMatches(identity: expected, sourceContext: expectedSource, policy: expectedPolicy, revision: expectedNativeRevision, generation: expectedGeneration) else { return }
                let result: TimedLyrics?
                if let imported { result = imported }
                else {
                    if native == nil { try await Task.sleep(for: .milliseconds(650)) }
                    try Task.checkCancellation()
                    guard currentLyricsSourceMatches(identity: expected, sourceContext: expectedSource, policy: expectedPolicy, revision: expectedNativeRevision, generation: expectedGeneration) else { return }
                    result = try await provider.lyrics(for: request, forceRefresh: forceRefresh, nativeLyrics: native, policy: expectedPolicy)
                }
                try Task.checkCancellation()
                guard currentLyricsSourceMatches(identity: expected, sourceContext: expectedSource, policy: expectedPolicy, revision: expectedNativeRevision, generation: expectedGeneration) else { return }
                let keepRetained = retainedTimeline != nil && result?.timingProvider != .imported
                    && (result?.timingQualityRank ?? -1) < retainedTimeline!.timingQualityRank
                var selected = keepRetained ? retainedTimeline : result
                var lookupIncomplete = false
                if !keepRetained { adoptLyrics(result) }
                setStatus(selected == nil ? "No matching synced lyrics" : "Playing")
                if expectedPolicy != .bestAutomatic, expectedPolicy.allowsNative, !expectedPolicy.requiresWordTiming,
                   let presentedNative = result, !presentedNative.isWordSynced, presentedNative.source.hasPrefix("YouTube Music") {
                    // Both native line cues and plain text can be improved by
                    // verified source word timing. Native content remains visible
                    // while the selected policy's search runs.
                    do {
                        let assisted = try await provider.preferredTimedLyrics(for: request, nativeLyrics: native ?? presentedNative, policy: expectedPolicy)
                        try Task.checkCancellation()
                        guard currentLyricsSourceMatches(identity: expected, sourceContext: expectedSource, policy: expectedPolicy, revision: expectedNativeRevision, generation: expectedGeneration) else { return }
                        if let assisted, retainedTimeline == nil || assisted.timingProvider == .imported
                            || assisted.timingQualityRank >= retainedTimeline!.timingQualityRank {
                            selected = assisted; adoptLyrics(assisted)
                        }
                    } catch is CancellationError { throw CancellationError() }
                    catch { lookupIncomplete = true /* Keep the available native text. */ }
                }
                let report = await provider.sourceReport(for: request, nativeLyrics: native, nativeObserved: nativeObserved,
                                                        policy: expectedPolicy, selected: selected)
                try Task.checkCancellation()
                guard currentLyricsSourceMatches(identity: expected, sourceContext: expectedSource, policy: expectedPolicy, revision: expectedNativeRevision, generation: expectedGeneration) else { return }
                sourceReport = lookupIncomplete ? report.markingIncomplete(expectedPolicy.checkedCatalogProviders) : report
            } catch is CancellationError {
            } catch {
                guard let self, currentLyricsSourceMatches(identity: expected, sourceContext: expectedSource, policy: expectedPolicy, revision: expectedNativeRevision, generation: expectedGeneration) else { return }
                sourceReport = sourceReport.markingIncomplete(expectedPolicy.checkedCatalogProviders)
                setStatus("Lyrics unavailable — retry from the menu")
            }
        }
    }

    private func currentLyricsSourceMatches(identity: String, sourceContext: String, policy: LyricSourcePolicy, revision: String, generation: UUID) -> Bool {
        guard sourceGeneration == generation, trackID == identity, settings.lyricSourcePolicy == policy, nativeRevision == revision,
              let snapshot, !snapshot.isAdvertisement,
              snapshot.isAvailableForPresentation(maxAge: 4),
              Self.request(for: snapshot).playbackIdentity == identity,
              Self.sourceContext(for: snapshot) == sourceContext else { return false }
        return true
    }

    private static func sourceContext(for snapshot: ChromePlaybackSnapshot) -> String {
        MusicPlaybackRouter.endpoint(snapshot)
    }

    private func adoptLyrics(_ result: TimedLyrics?) {
        lyrics = result
        sourceReport = sourceReport.selecting(result)
        rebuildDisplayedLyrics()
    }

    private var displayedTimingLabel: String? {
        guard let displayLyrics else { return nil }
        if displayUsesLineTiming && !displayLyrics.isUntimed { return LyricObservedTiming.estimated.label }
        return displayLyrics.syncDisplayLabel
    }

    private func rebuildDisplayedLyrics() {
        displayTask?.cancel(); displayTask = nil
        displayGeneration = UUID()
        let generation = displayGeneration
        let request = snapshot.map(Self.request(for:))
        guard let original = lyrics else {
            applyDisplayedLyrics(nil, status: "", language: nil, lineTiming: false, origin: "original")
            return
        }
        guard activeTextMode == .romanized else {
            applyDisplayedLyrics(original, status: "Default · using the selected provider’s text.", language: nil, lineTiming: false, origin: "original")
            return
        }
        if !readingForceRefresh, let cached = lastDisplayConversion, cached.trackID == trackID,
           cached.nativeRevision == nativeRevision, cached.request == request,
           Self.sameDisplaySource(cached.original, original) {
            applyDisplayedLyrics(cached.result.lyrics, status: cached.result.status,
                                 language: cached.result.language, lineTiming: cached.result.lineTiming, origin: cached.result.origin)
            return
        }
        // The canonical source remains unchanged. Only the reversible display
        // timeline can adopt a declared reading from a separately verified source.
        applyDisplayedLyrics(original, status: "Searching for Latin-letter lyrics…", language: nil, lineTiming: false, origin: "original")
        let mode = activeTextMode, identity = trackID, context = trackSourceContext
        let policy = activeSourcePolicy, revision = nativeRevision, source = sourceGeneration
        let native = nativeLyrics, provider = provider
        let forceReadingRefresh = readingForceRefresh
        readingForceRefresh = false
        let inspection = Task.detached(priority: .userInitiated) { LyricRomanizer.requiresRomanization(original) }
        displayTask = Task { [weak self] in
            let needsReading = await withTaskCancellationHandler(operation: { await inspection.value }, onCancel: { inspection.cancel() })
            guard !Task.isCancelled else { return }
            let reading: DisplayReading
            if !needsReading {
                reading = DisplayReading(lyrics: original, status: "Source lyrics already use Latin letters.", language: nil,
                                         lineTiming: false, origin: "source")
            } else {
                var supplied: SuppliedLyricReading?
                var incomplete = false
                let imported = original.provenance?.provider == .imported || original.source.hasPrefix("Imported")
                if let request, !imported {
                    self?.suppliedReadingLookupCount += 1
                    do { supplied = try await provider.suppliedRomanizedLyrics(for: request, original: original, nativeLyrics: native, forceRefresh: forceReadingRefresh) }
                    catch { incomplete = true }
                }
                guard !Task.isCancelled else { return }
                if let supplied {
                    reading = DisplayReading(lyrics: supplied.lyrics, status: "Source provided · " + supplied.status,
                                             language: nil, lineTiming: false, origin: "source")
                } else {
                    self?.displayConversionCount += 1
                    let work = Task.detached(priority: .userInitiated) { LyricRomanizer.convert(original, mode: mode) }
                    let converted = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
                    guard !Task.isCancelled else { return }
                    let prefix = converted.changed ? "Locally converted · " : "Local reading · "
                    let lookupNote = incomplete ? " Source lookup incomplete; local fallback used." : ""
                    reading = DisplayReading(lyrics: converted.lyrics, status: prefix + converted.status + lookupNote,
                                             language: converted.detectedLanguage, lineTiming: converted.usedLineTimingFallback,
                                             origin: converted.changed ? "local" : "original")
                }
            }
            guard !Task.isCancelled, let self, self.displayGeneration == generation,
                  self.activeTextMode == mode, self.settings.lyricTextMode == mode,
                  self.currentLyricsSourceMatches(identity: identity, sourceContext: context, policy: policy,
                                                  revision: revision, generation: source) else { return }
            self.displayTask = nil
            self.lastDisplayConversion = (original, reading, request, identity, revision)
            self.applyDisplayedLyrics(reading.lyrics, status: reading.status,
                                      language: reading.language, lineTiming: reading.lineTiming, origin: reading.origin)
            self.tick()
        }
    }

    /// One in-memory result only. Content, cue bounds and recording proof must
    /// all match; a retry can reuse display work without caching rewritten lyrics.
    private static func sameDisplaySource(_ lhs: TimedLyrics, _ rhs: TimedLyrics) -> Bool {
        lhs.lines == rhs.lines && lhs.source == rhs.source && lhs.isWordSynced == rhs.isWordSynced
            && lhs.isUntimed == rhs.isUntimed && lhs.provenance?.provider == rhs.provenance?.provider
            && lhs.provenance?.format == rhs.provenance?.format && lhs.provenance?.recordID == rhs.provenance?.recordID
            && lhs.provenance?.sourceURL == rhs.provenance?.sourceURL && lhs.provenance?.verification == rhs.provenance?.verification
            && lhs.provenance?.calibrationReference == rhs.provenance?.calibrationReference
            && lhs.provenance?.offsetSeconds == rhs.provenance?.offsetSeconds
    }

    private func applyDisplayedLyrics(_ result: TimedLyrics?, status: String, language: String?, lineTiming: Bool, origin: String) {
        displayLyrics = result
        lyricDisplayStatus = status; lyricReadingLanguage = language; displayUsesLineTiming = lineTiming; lyricReadingOrigin = origin
        flattened = result?.isUntimed == true ? [] : (result?.words ?? [])
        renderedWords = result?.lines.enumerated().flatMap { line -> [RenderedWord] in
            if result?.isUntimed == true { return [RenderedWord(text: line.element.text, lineID: line.offset)] }
            return line.element.words.map { RenderedWord(text: $0.text, lineID: line.offset) }
        } ?? []
        timingDescription = result?.syncDisplayDescription ?? ""
        if activeTextMode == .romanized, result != nil {
            timingDescription = (displayedTimingLabel ?? "") + " · " + result!.timingProvider.displayName + " · Romanized display"
        }
    }

    private static func request(for snapshot: ChromePlaybackSnapshot) -> LyricsTrackRequest {
        LyricsTrackRequest(title: snapshot.title, artist: snapshot.artist, album: snapshot.album, duration: snapshot.duration, mediaID: snapshot.mediaId)
    }
    private static func usableDuration(_ value: Double?) -> Double? {
        value.flatMap { $0.isFinite && $0 > 0 && $0 < 86_400 ? $0 : nil }
    }

    private func loadArtwork(_ address: String?) {
        artworkTask?.cancel()
        artworkColors = nil
        artworkImage = nil
        lightArtworkPalette = nil
        guard let address, let url = URL(string: address) else { return }
        let artworkRoot = supportDirectory.appendingPathComponent("NativeArtwork", isDirectory: true).resolvingSymlinksInPath().path + "/"
        let ownFile = url.isFileURL && url.resolvingSymlinksInPath().path.hasPrefix(artworkRoot)
        guard url.scheme == "https" || ownFile else { return }
        artworkTask = Task { [weak self] in
            let bytes: Data?
            if ownFile { bytes = await Task.detached(priority: .utility) { try? Data(contentsOf: url, options: .mappedIfSafe) }.value }
            else { bytes = try? await URLSession.shared.data(from: url).0 }
            guard let data = bytes, data.count <= 10_000_000, !Task.isCancelled else { return }
            let lightPalette = await Task.detached(priority: .utility) { LightPaletteSampling.sample(data: data) }.value
            guard !Task.isCancelled, let self, let image = NSImage(data: data) else { return }
            artworkImage = image
            artworkColors = ArtworkPalette.extract(image)
            lightArtworkPalette = lightPalette
            settingsRefresh.request()
        }
    }

    private func updateAwake(_ enabled: Bool) {
        if enabled && powerAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypeNoDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Verci lyrics playback" as CFString, &powerAssertion)
        } else if !enabled && powerAssertion != 0 {
            IOPMAssertionRelease(powerAssertion)
            powerAssertion = 0
        }
    }
    func stop() {
        started = false
        hasStopped = true
        browserCommands.cancel()
        activeLyricModeDisplayIDs.removeAll()
        timer?.invalidate(); timer = nil; pollingInterval = nil
        pollingCadence = PlaybackPollingCadence()
        displayTask?.cancel(); displayTask = nil; displayGeneration = UUID()
        displayLyrics = nil; lyricDisplayStatus = ""; lyricReadingLanguage = nil; displayUsesLineTiming = false
        lyricReadingOrigin = "original"
        lastDisplayConversion = nil
        readingForceRefresh = false
        nativePlayers?.stop(); safariPlayers?.stop(); musicRouter.reset()
        snapshot = nil; webSnapshot = nil; snapshotKey = ""
        pollUptime = -.infinity; nativePollUptime = -.infinity
        trackID = ""; trackSourceContext = ""; lyricRequestDuration = nil
        lyrics = nil; nativeLyrics = nil; nativeLyricsObserved = false; nativeRevision = ""
        flattened = []; renderedWords = []; sourceReport = .empty; sourceGeneration = UUID()
        artworkURL = nil; artworkImage = nil; artworkColors = nil; lightArtworkPalette = nil
        lightWallpaperPalettes.cancel(); desktopWallpaperURLs.removeAll(); desktopWallpaperChecked = -.infinity
        lightColorStatusByDisplay.removeAll()
        previewing = false; lockLyricMode = false; activeCueIndex = nil
        livePresentation.update(nil, ambient: nil)
        settingsRefresh.cancel()
        audio.requestRunning(false)
        fetchTask?.cancel(); artworkTask?.cancel()
        updateAwake(false)
        overlays.hide()
    }

    private static let demoLines = ["Let the music carry you", "Stay a little longer", "Every word comes alive", "Under the city lights"]
    private static let demoWords: [LyricWord] = {
        var cursor = 0.0
        return demoLines.flatMap { line in
            let words = line.split(separator: " ")
            let result = words.map { text -> LyricWord in
                let span = text.count > 5 ? 0.65 : 0.45
                defer { cursor += span }
                return LyricWord(text: String(text), start: cursor, end: cursor + span)
            }
            cursor += 0.5
            return result
        }
    }()
    private static let demoRendered: [RenderedWord] = demoLines.enumerated().flatMap { line in
        line.element.split(separator: " ").map { RenderedWord(text: String($0), symbol: nil, lineID: line.offset) }
    }
}

// MARK: - Serial browser control delivery

/// The native host has one pending-command file. Keep later gestures here until
/// the page acknowledges the current UUID, rather than replacing an unseen seek
/// with a subsequent play/pause. No timer remains while the queue is empty.
@MainActor final class BrowserPlaybackCommandQueue {
    struct Target: Equatable {
        let source: String
        let tabID: Int
        let documentID: String?
        let mediaID: String?
        let trackIdentifier: String
        let nativeSessionID: String?
    }
    struct IO {
        var readCommand: () throws -> Data?
        var writeCommand: (Data) throws -> Void
        var removeCommand: () throws -> Void
        var readAcknowledgment: () throws -> Data?

        static func files(in directory: URL) -> Self {
            let command = directory.appendingPathComponent("playback-command.json")
            let acknowledgment = directory.appendingPathComponent("playback-command-result.json")
            func read(_ url: URL) throws -> Data? {
                do {
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    return try handle.read(upToCount: 4_097) ?? Data()
                } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile { return nil }
            }
            return .init(readCommand: { try read(command) }, writeCommand: {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try $0.write(to: command, options: .atomic)
            }, removeCommand: { try FileManager.default.removeItem(at: command) },
               readAcknowledgment: { try read(acknowledgment) })
        }
    }
    typealias Scheduler = (TimeInterval, @escaping @MainActor () -> Void) -> (() -> Void)
    static let capacity = 8
    static let lifetime: TimeInterval = 3
    static let checkInterval: TimeInterval = 0.05

    private struct Request {
        let action: String
        let value: Double?
        let target: Target
        let enqueuedAt: TimeInterval
        let enqueuedWallTime: TimeInterval
    }
    private struct Active {
        let id: String
        let target: Target
        let createdAt: TimeInterval
        let publishedAt: TimeInterval
    }
    private struct FileIdentity: Decodable { let id: String; let createdAt: TimeInterval }
    private struct Acknowledgment: Decodable {
        let id: String
        let ok: Bool
        let delivered: Bool
        let receivedAt: TimeInterval
    }
    private struct Command: Encodable {
        let id: String
        let createdAt: TimeInterval
        let source: String
        let tabId: Int
        let documentID: String?
        let mediaId: String?
        let trackIdentifier: String
        let nativeSessionID: String?
        let action: String
        let value: Double?
    }
    private let io: IO
    private let uptime: () -> TimeInterval
    private let wallTime: () -> TimeInterval
    private let currentTarget: () -> Target?
    private let schedule: Scheduler
    private var waiting: [Request] = []
    private var active: Active?
    private var cancelCheck: (() -> Void)?
    private var generation = 0

    init(directory: URL, currentTarget: @escaping () -> Target?) {
        self.io = .files(in: directory)
        self.uptime = { ProcessInfo.processInfo.systemUptime }
        self.wallTime = { Date().timeIntervalSince1970 }
        self.currentTarget = currentTarget
        self.schedule = Self.scheduleCheck
    }

    init(io: IO, uptime: @escaping () -> TimeInterval, wallTime: @escaping () -> TimeInterval,
         currentTarget: @escaping () -> Target?, schedule: @escaping Scheduler) {
        self.io = io; self.uptime = uptime; self.wallTime = wallTime
        self.currentTarget = currentTarget; self.schedule = schedule
    }

    @discardableResult func enqueue(action: String, value: Double?, target: Target) -> Bool {
        service()
        guard currentTarget() == target, waiting.count + (active == nil ? 0 : 1) < Self.capacity else { return false }
        switch action {
        case "playPause", "next", "previous": guard value == nil else { return false }
        case "seekTo": guard let value, value.isFinite, (0...86_400).contains(value) else { return false }
        case "seekOffset": guard let value, value.isFinite, abs(value) <= 3_600 else { return false }
        default: return false
        }
        waiting.append(.init(action: action, value: value, target: target,
                             enqueuedAt: uptime(), enqueuedWallTime: wallTime()))
        service()
        return true
    }

    func targetChanged() {
        // Source polling must not become an acknowledgment poller while idle.
        guard active != nil || !waiting.isEmpty else { return }
        service()
    }

    func cancel() {
        generation &+= 1
        cancelCheck?(); cancelCheck = nil
        if let active { removeOwnedCommand(active.id) }
        active = nil; waiting.removeAll(keepingCapacity: false)
    }

    private func service() {
        let now = uptime(), wall = wallTime(), target = currentTarget()
        guard now.isFinite, wall.isFinite else { cancel(); return }
        if let active {
            guard active.target == target else { cancel(); return }
            let age = now - active.publishedAt, wallAge = wall - active.createdAt
            if age < 0 || age >= Self.lifetime || wallAge < -1 || wallAge > Self.lifetime || acknowledged(active, wall: wall) {
                removeOwnedCommand(active.id)
                self.active = nil
            }
        }
        waiting.removeAll {
            $0.target != target || now < $0.enqueuedAt || now - $0.enqueuedAt >= Self.lifetime ||
            !$0.enqueuedWallTime.isFinite || wall < $0.enqueuedWallTime || wall - $0.enqueuedWallTime >= Self.lifetime
        }
        if active == nil, let request = waiting.first, slotAvailable(at: wall) {
            waiting.removeFirst()
            let id = UUID().uuidString
            let command = Command(id: id, createdAt: wall, source: request.target.source, tabId: request.target.tabID,
                                  documentID: request.target.documentID, mediaId: request.target.mediaID,
                                  trackIdentifier: request.target.trackIdentifier, nativeSessionID: request.target.nativeSessionID,
                                  action: request.action, value: request.value)
            if let bytes = try? JSONEncoder().encode(command) {
                // A write error may occur after publication. Retain the UUID and
                // its deadline; never retry a toggle/skip using a fresh identity.
                active = .init(id: id, target: request.target, createdAt: wall, publishedAt: now)
                try? io.writeCommand(bytes)
            }
        }
        if active == nil && waiting.isEmpty {
            generation &+= 1
            cancelCheck?(); cancelCheck = nil
        } else if cancelCheck == nil {
            let expected = generation
            cancelCheck = schedule(Self.checkInterval) { [weak self] in
                guard let self, self.generation == expected else { return }
                self.cancelCheck = nil
                self.service()
            }
        }
    }

    private func acknowledged(_ active: Active, wall: TimeInterval) -> Bool {
        guard let bytes = try? io.readAcknowledgment(), bytes.count <= 4_096,
              let result = try? JSONDecoder().decode(Acknowledgment.self, from: bytes),
              result.id == active.id, result.delivered, result.receivedAt.isFinite,
              result.receivedAt >= active.createdAt - 1, result.receivedAt <= wall + 1,
              wall - result.receivedAt <= Self.lifetime else { return false }
        return true
    }

    private func slotAvailable(at wall: TimeInterval) -> Bool {
        do {
            guard let bytes = try io.readCommand() else { return true }
            guard bytes.count <= 4_096, let file = try? JSONDecoder().decode(FileIdentity.self, from: bytes),
                  !file.id.isEmpty, file.createdAt.isFinite else { return false }
            // Preserve another producer's valid or future-dated command. An
            // expired file cannot execute under the existing host/page contract.
            return wall - file.createdAt > Self.lifetime
        } catch { return false }
    }

    private func removeOwnedCommand(_ id: String) {
        guard let bytes = try? io.readCommand(), bytes.count <= 4_096,
              let file = try? JSONDecoder().decode(FileIdentity.self, from: bytes), file.id == id else { return }
        try? io.removeCommand()
    }

    private static func scheduleCheck(after delay: TimeInterval, action: @escaping @MainActor () -> Void) -> (() -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }
}

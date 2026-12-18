import AppKit
import ImageIO
import zlib

@main enum LightColorTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        var checks: [String] = []
        func check(_ value: Bool, _ message: String) { precondition(value, message); checks.append(message) }
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!)
        let support = root.appendingPathComponent("Support")
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        func writeImage(_ url: URL, _ rgb: (Double, Double, Double), alpha: Double = 1) throws -> Data {
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            let context = CGContext(data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 320,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(colorSpace: space, components: [rgb.0, rgb.1, rgb.2, alpha])!)
            context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
            let bytes = NSMutableData()
            let destination = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            precondition(CGImageDestinationFinalize(destination))
            try (bytes as Data).write(to: url, options: .atomic)
            return bytes as Data
        }
        let redURL = root.appendingPathComponent("red.png"), blueURL = root.appendingPathComponent("blue.png")
        let redBytes = try writeImage(redURL, (0.85, 0.04, 0.02)), blueBytes = try writeImage(blueURL, (0.03, 0.12, 0.94))
        let red = await Task.detached { LightPaletteSampling.sample(data: redBytes) }.value!
        let blue = await Task.detached { LightPaletteSampling.sample(data: blueBytes) }.value!
        check(red.primary.red > 0.7 && red.primary.green < 0.2 && red.primary.blue < 0.2, "A red image produces red light pigment")
        check(blue.primary.blue > 0.8 && blue.primary.red < 0.2, "A blue image produces blue light pigment")
        let neutralURL = root.appendingPathComponent("neutral.png")
        let neutralBytes = try writeImage(neutralURL, (0.025, 0.025, 0.025))
        let neutral = await Task.detached { LightPaletteSampling.sample(data: neutralBytes) }.value!
        check(abs(neutral.primary.red - neutral.primary.blue) < 0.01, "A black painting remains neutral")
        check(LightPaletteSampling.sample(data: Data("broken image".utf8)) == nil, "Unreadable images do not claim a palette")
        check(LightPaletteSampling.sample(data: Data(count: 10_485_761)) == nil, "Album sampling rejects oversized payloads")
        check(LightPaletteSampling.supportsDimensions(width: 7680, height: 4320), "8K landscape wallpapers stay supported")
        check(LightPaletteSampling.supportsDimensions(width: 8000, height: 8000) && !LightPaletteSampling.supportsDimensions(width: 8001, height: 8000), "Source image work is bounded at64million pixels")
        check(!LightPaletteSampling.supportsDimensions(width: .infinity, height: 20) && !LightPaletteSampling.supportsDimensions(width: .nan, height: 20) && !LightPaletteSampling.supportsDimensions(width: 0, height: 20), "Invalid source dimensions are rejected before decode")
        // A valid81MP,1-bit PNG needs only~10MB of scanline work to create,
        // instead of allocating its324MB decoded RGBA raster in the fixture.
        let raw = Data(repeating: 0, count: (1 + (9000 + 7) / 8) * 9000)
        var compressed = [UInt8](repeating: 0, count: Int(compressBound(uLong(raw.count))))
        var compressedCount = uLongf(compressed.count)
        let compression = raw.withUnsafeBytes { compress2(&compressed, &compressedCount, $0.bindMemory(to: UInt8.self).baseAddress!, uLong(raw.count), Z_BEST_SPEED) }
        precondition(compression == Z_OK)
        var oversizedPNG = Data([137,80,78,71,13,10,26,10])
        func bigEndian(_ value: UInt32) -> Data { Data((0..<4).map { UInt8((value >> (24 - $0 * 8)) & 255) }) }
        func chunk(_ type: String, _ payload: Data) {
            let bytes = Data(type.utf8) + payload
            let checksum = bytes.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress!, uInt(bytes.count)) }
            oversizedPNG.append(bigEndian(UInt32(payload.count))); oversizedPNG.append(bytes); oversizedPNG.append(bigEndian(UInt32(checksum)))
        }
        chunk("IHDR", bigEndian(9000) + bigEndian(9000) + Data([1,0,0,0,0]))
        chunk("IDAT", Data(compressed.prefix(Int(compressedCount)))); chunk("IEND", Data())
        let oversizedSource = CGImageSourceCreateWithData(oversizedPNG as CFData, nil)!
        let oversizedProperties = CGImageSourceCopyPropertiesAtIndex(oversizedSource, 0, nil) as! [String: Any]
        check((oversizedProperties[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue == 9000 && LightPaletteSampling.sample(data: oversizedPNG) == nil, "An actual81MP image is rejected before thumbnail generation")

        let suite = "MacBeatsLightColors.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([0.84, 0.12, 0.24, 1], forKey: "highlight")
        defaults.set([0.2, 0.3, 0.8, 1], forKey: "primary")
        let settings = AppSettings(defaults: defaults)
        check(settings.lightColorSource == .albumArtwork, "Fresh light color source is Album artwork")
        check(abs(settings.lightCustomPrimary.redComponent - 0.84) < 0.01, "Previous custom light pigment seeds independent storage once")
        let seeded = DisplayLyricColor(settings.lightCustomPrimary)
        settings.highlight = .green; settings.primary = .yellow
        check(DisplayLyricColor(settings.lightCustomPrimary) == seeded, "Changing lyric text colors does not edit custom light colors")
        settings.lightColorSource = .custom; settings.lightCustomPrimary = .magenta; settings.lightCustomSecondary = .cyan
        let reloaded = AppSettings(defaults: defaults)
        check(reloaded.lightColorSource == .custom && DisplayLyricColor(reloaded.lightCustomPrimary) == DisplayLyricColor(.magenta), "Light source and custom pigments survive relaunch")
        check(settings.highlight == .green && settings.primary == .yellow, "Light changes preserve saved lyric pigments")
        check(Set(LightColorSource.allCases.map(\.title)).count == 4 && LightColorSource.allCases.allSatisfy { !$0.detail.isEmpty && !$0.symbol.isEmpty }, "Four readable source cards have distinct titles and help")
        defaults.set("future-source", forKey: "lightColorSource")
        check(settings.lightColorSource == .albumArtwork, "Unknown source values safely use Album artwork")
        check(LightColorSource.allCases.allSatisfy { current in
            LightColorSource.allCases.filter { $0 != current }.allSatisfy {
                BeatsLightColorControls.caption(status: $0.title, source: current) == "Updating light colors…"
            }
        }, "Source cards mask every stale caption from a different selected source")
        check(BeatsLightColorControls.caption(status: "", source: .albumArtwork) == "Updating light colors…", "An unreported initial source shows updating rather than a misleading caption")

        let cache = LightWallpaperPaletteCache()
        func settleCache() async throws {
            for _ in 0..<100 {
                if cache.pendingCount == 0 { return }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            preconditionFailure("Palette worker did not finish")
        }
        check(cache.palette(for: redURL, now: 1) == nil && cache.pendingCount == 1, "A cold wallpaper lookup returns immediately and starts one worker")
        for _ in 0..<100 { _ = cache.palette(for: redURL, now: 1) }
        check(cache.pendingCount == 1, "Repeated frame-side reads share one in-flight job")
        try await settleCache()
        check(cache.palette(for: redURL, now: 1.1) == red, "Worker publishes the selected image palette")
        let sampleCount = cache.sampleCount
        for _ in 0..<100 { _ = cache.palette(for: redURL, now: 2) }
        check(cache.pendingCount == 0 && cache.sampleCount == sampleCount, "Warm per-frame reads neither reread nor decode files")
        _ = cache.palette(for: redURL, now: 5); try await settleCache()
        check(cache.sampleCount == sampleCount, "Unchanged metadata avoids another thumbnail decode")
        _ = try writeImage(redURL, (0.03, 0.12, 0.94))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2_000_000_000)], ofItemAtPath: redURL.path)
        _ = cache.palette(for: redURL, now: 9); try await settleCache()
        check(cache.palette(for: redURL, now: 9.1) == blue, "Replacing an image at the same path invalidates its palette")
        for index in 0..<36 {
            let url = root.appendingPathComponent("cache-\(index).png")
            try redBytes.write(to: url); _ = cache.palette(for: url, now: Double(index + 20)); try await settleCache()
        }
        check(cache.cachedCount == 32 && cache.pendingCount == 0, "Wallpaper palette cache has a fixed 32-entry bound")
        for index in 0..<8 {
            let url = root.appendingPathComponent("burst-\(index).png")
            try blueBytes.write(to: url); _ = cache.palette(for: url, now: 90)
        }
        check(cache.pendingCount == 2, "A multi-display burst starts at most two wallpaper workers")
        try await settleCache()
        let deferredURL = root.appendingPathComponent("burst-7.png")
        _ = cache.palette(for: deferredURL, now: 91); try await settleCache()
        check(cache.palette(for: deferredURL, now: 91.1) == blue, "A deferred display palette can load after a worker slot becomes available")
        let missing = root.appendingPathComponent("missing.png")
        _ = cache.palette(for: missing, now: 100); try await settleCache()
        check(cache.palette(for: missing, now: 101) == nil && cache.pendingCount == 0, "Unreadable wallpapers use a cached failure instead of retrying every frame")
        _ = cache.palette(for: blueURL, now: 200); cache.cancel(); try await Task.sleep(nanoseconds: 50_000_000)
        check(cache.cachedCount == 0 && cache.pendingCount == 0, "Cancellation prevents late workers from reviving a stopped cache")
        _ = try writeImage(redURL, (0.85, 0.04, 0.02))

        settings.audioReactive = false; settings.ambientEnabled = false; settings.keepAwake = false
        settings.alwaysVisible = false; settings.lockLyricsEnabled = false
        let screen = NSScreen.screens.first!
        let first = DisplayDescriptor(id: "uuid:light-first", legacyID: "1", name: "First", frame: NSRect(x: 0, y: 0, width: 800, height: 500), scale: 2, isPrimary: true)
        let second = DisplayDescriptor(id: "uuid:light-second", legacyID: "2", name: "Second", frame: NSRect(x: -800, y: 0, width: 800, height: 500), scale: 1)
        let overlays = OverlayController(topologyProvider: { .init(displays: [first, second]) }, screenProvider: { _ in screen }, observeDisplays: false, presentsWindows: false, usesLockIntegration: false)
        let provider = LyricsProvider(cacheDirectory: support.appendingPathComponent("Lyrics"))
        var desktopReads = 0, desktopSwapped = false
        let coordinator = PlaybackCoordinator(settings: settings, overlays: overlays, supportDirectory: support,
            lyricsProvider: provider, enablesNativePlayers: false, desktopWallpaperURLProvider: { id in desktopReads += 1; return (id == first.id) != desktopSwapped ? redURL : blueURL })
        var model: LumnDashboardModel?
        coordinator.presentationChanged = { model = $0 }
        settings.lightColorSource = .macWallpaper
        coordinator.start(); defer { coordinator.stop() }
        func waitFor(_ condition: () -> Bool) async throws {
            for _ in 0..<150 {
                if condition() { return }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            preconditionFailure("Coordinator palette did not settle: \(coordinator.lightColorStatus)")
        }
        try await waitFor { coordinator.lightColorStatusByDisplay.values.allSatisfy { $0 == "Mac wallpaper · this display" } && coordinator.lightColorStatusByDisplay.count == 2 }
        let firstAmbient = coordinator.livePresentation.ambientByDisplay[first.id]!, secondAmbient = coordinator.livePresentation.ambientByDisplay[second.id]!
        check(firstAmbient.primary.redComponent > 0.7 && firstAmbient.primary.blueComponent < 0.2 && secondAmbient.primary.blueComponent > 0.8 && secondAmbient.primary.redComponent < 0.2, "Each display uses its own desktop wallpaper colors")
        let priorReads = desktopReads
        settings.lockHighlight = .orange; settings.highlight = .purple
        try await Task.sleep(nanoseconds: 100_000_000)
        check(desktopReads == priorReads, "A lyric preference refresh does not reread desktop wallpaper URLs")
        let refreshedPigment = DisplayLyricColor(coordinator.livePresentation.ambientByDisplay[first.id]!.primary)
        let originalPigment = DisplayLyricColor(firstAmbient.primary)
        check(abs(refreshedPigment.red - originalPigment.red) < 0.001 && abs(refreshedPigment.green - originalPigment.green) < 0.001 && abs(refreshedPigment.blue - originalPigment.blue) < 0.001,
              "Text palette changes leave resolved wallpaper lights alone: \(originalPigment) → \(refreshedPigment)")
        desktopSwapped = true
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await waitFor { coordinator.livePresentation.ambientByDisplay[first.id]?.primary.blueComponent ?? 0 > 0.8 }
        check(coordinator.livePresentation.ambientByDisplay[first.id]!.primary.redComponent < 0.2 && desktopReads == priorReads + 2, "A Space change refreshes each display’s current desktop picture")
        settings.lightColorSource = .custom
        check(BeatsLightColorControls.caption(status: coordinator.lightColorStatus, source: settings.lightColorSource) == "Updating light colors…", "An immediate source-card switch hides the preceding coordinator status before its refresh")
        try await waitFor { coordinator.lightColorStatus == "Custom light colors" }
        check(coordinator.livePresentation.ambientByDisplay.values.allSatisfy { DisplayLyricColor($0.primary) == DisplayLyricColor(.magenta) }, "Custom light colors apply consistently to all displays")
        settings.lightColorSource = .albumArtwork
        try await waitFor { coordinator.lightColorStatus.contains("no album artwork") }
        check(coordinator.lightColorStatus.contains("custom fallback"), "Missing artwork is labelled as a custom fallback")
        check(BeatsLightColorControls.caption(status: coordinator.lightColorStatus, source: settings.lightColorSource) == coordinator.lightColorStatus, "Legitimate current-source fallback feedback remains visible")
        check(coordinator.livePresentation.ambient?.primary == settings.lightCustomPrimary, "Missing source uses independent custom pigment")

        var firstProfile = settings.displayLyricModeProfile(for: first)
        firstProfile.style = .visual; firstProfile.setCustomImage(redURL); firstProfile.wallpaperFollowsStyle = false
        var secondProfile = settings.displayLyricModeProfile(for: second)
        secondProfile.style = .blueLock; secondProfile.setCustomImage(blueURL); secondProfile.wallpaperFollowsStyle = false
        settings.setDisplayLyricModeProfile(firstProfile, for: first.id); settings.setDisplayLyricModeProfile(secondProfile, for: second.id)
        settings.lightColorSource = .lyricModeWallpaper
        coordinator.startDisplayLyricMode(on: first.id); coordinator.startDisplayLyricMode(on: second.id)
        try await waitFor { coordinator.lightColorStatusByDisplay.values.allSatisfy { $0 == "Lyric Mode wallpaper · Custom image" } }
        check(coordinator.livePresentation.ambientByDisplay[first.id]!.primary.redComponent > 0.7 && coordinator.livePresentation.ambientByDisplay[second.id]!.primary.blueComponent > 0.8, "Independent manual Lyric Mode canvases resolve independent light colors")
        secondProfile.wallpaper = .sceneBlueLock; settings.setDisplayLyricModeProfile(secondProfile, for: second.id)
        try await waitFor { coordinator.lightColorStatusByDisplay[second.id]?.contains("scene palette") == true }
        check(DisplayLyricColor(coordinator.livePresentation.ambientByDisplay[second.id]!.primary) == DisplayLyricColor(LyricSceneWallpaper.palette(for: .blueLock).accent), "Procedural wallpaper uses its authored scene pigment with an honest label")
        settings.setDisplaySettingsLinked(true, from: first)
        try await waitFor { coordinator.lightColorStatusByDisplay[second.id] == coordinator.lightColorStatusByDisplay[first.id] }
        check(coordinator.livePresentation.ambientByDisplay[first.id]!.primary == coordinator.livePresentation.ambientByDisplay[second.id]!.primary, "Linked display appearance shares its selected canvas palette")
        settings.lockStyle = .alchemy; settings.style = .visual; settings.lyricModeWallpaperFollowsStyle = true
        overlays.transition(toLocked: true)
        try await waitFor { coordinator.lightColorStatusByDisplay.values.allSatisfy { $0.contains(LyricVisualStyle.alchemy.rawValue) } }
        check(coordinator.livePresentation.ambientByDisplay.values.allSatisfy { DisplayLyricColor($0.primary) == DisplayLyricColor(LyricSceneWallpaper.palette(for: .alchemy).accent) }, "Locked surfaces use the global lock canvas rather than retained manual display profiles")
        overlays.transition(toLocked: false)
        try await waitFor { coordinator.lightColorStatusByDisplay.values.allSatisfy { $0 == "Lyric Mode wallpaper · Custom image" } }
        check(coordinator.activeLyricModeDisplayIDs.count == 2, "Unlock restores the independent manual display canvases without starting a new session")
        coordinator.stopDisplayLyricMode(on: first.id); coordinator.stopDisplayLyricMode(on: second.id)
        try await waitFor { coordinator.lightColorStatus.contains(LyricVisualStyle.alchemy.rawValue) }
        check(coordinator.lightColorStatus.contains("scene palette"), "Outside manual mode, configured global Lyric Mode wallpaper follows lock style")
        check(model?.lightColorStatus.isEmpty == false, "Dashboard publishes actual source/fallback status")

        let artworkDirectory = support.appendingPathComponent("NativeArtwork")
        try FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        let coverURL = artworkDirectory.appendingPathComponent("cover.png")
        try redBytes.write(to: coverURL)
        let request = LyricsTrackRequest(title: "Color fixture", artist: "Fixture artist", album: nil, duration: 60, mediaID: "AbCdEfGhI01")
        _ = try await provider.importLyrics(data: Data("[00:05.00]<00:05.00>Color <00:06.00>fixture<00:08.00>".utf8), format: "lrc", for: request)
        let stamp = Date().timeIntervalSince1970
        let playback: [String: Any] = ["protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 7, "mediaId": "AbCdEfGhI01",
            "title": "Color fixture", "artist": "Fixture artist", "pageURL": "https://music.youtube.com/watch?v=AbCdEfGhI01", "duration": 60, "position": 5.2,
            "artworkURL": coverURL.absoluteString, "playbackRate": 1, "paused": true, "buffering": false, "isAdvertisement": false,
            "observedAt": stamp, "receivedAt": stamp, "sampledAt": stamp, "receivedUptime": ProcessInfo.processInfo.systemUptime,
            "sampleAgeAtReceipt": 0, "sequence": 1, "event": "fixture", "connected": true, "documentID": "color-fixture"]
        try JSONSerialization.data(withJSONObject: playback).write(to: support.appendingPathComponent("playback.json"), options: .atomic)
        settings.lightColorSource = .albumArtwork
        try await waitFor { coordinator.lightColorStatus == "Album artwork" }
        check(coordinator.livePresentation.ambient?.primary.redComponent ?? 0 > 0.7, "Current-track artwork is sampled asynchronously for light colors")
        settings.lyricModeWallpaperFollowsStyle = false; settings.lyricModeWallpaper = .albumArt; settings.lightColorSource = .lyricModeWallpaper
        try await waitFor { coordinator.lightColorStatus == "Lyric Mode wallpaper · album artwork" }
        check(coordinator.livePresentation.ambient?.primary.redComponent ?? 0 > 0.7, "Album wallpaper follows the same current-track artwork")

        settings.lightColorSource = .custom
        try await waitFor { coordinator.lightColorStatus == "Custom light colors" }
        let preview = BeatsLightPreviewView(source: coordinator.livePresentation, settings: settings)
        preview.frame = NSRect(x: 0, y: 0, width: 220, height: 200)
        preview.configure(primary: .green, secondary: .yellow, live: false)
        preview.tick(); preview.stop()
        check(settings.highlight == .purple && settings.lockHighlight == .orange, "Live/Demo light preview does not write lyric colors")
        coordinator.stop()
        check(coordinator.livePresentation.ambientByDisplay.isEmpty && coordinator.livePresentation.ambient == nil, "Stopping clears all display light palettes from presentation")
        let report: [String: Any] = ["checks": checks.count, "passed": true, "names": checks,
            "scope": "Color-source preferences, asynchronous thumbnail cache, real coordinator display routing and preview lifecycle; no physical display FPS claim"]
        if let output = CommandLine.arguments.dropFirst().first {
            let url = URL(fileURLWithPath: output); try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: url)
        }
        print("PASS: \(checks.count) light color source checks")
    }
}

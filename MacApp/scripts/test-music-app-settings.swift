import AppKit
import SwiftUI

@main @MainActor enum MusicAppSettingsTests {
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/music-apps-1.14/ui")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let suite = "MacBeats.MusicApps.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        var checks = 0, accessRequests: [String] = [], openedApps: [String] = [], chromeRequests = 0, audioRequests = 0
        func expect(_ condition: @autoclosure () -> Bool, _ note: String) { precondition(condition(), note); checks += 1 }
        expect(settings.ambientMode == .perimeter && settings.lyricModeWallpaper == .blackPaint && !settings.lyricModeWallpaperFollowsStyle, "Fresh installs use Perimeter Orbit and fixed Black paint")
        expect(defaults.object(forKey: "ambientMode") == nil && defaults.object(forKey: "lyricModeWallpaper") == nil, "Default reads do not overwrite stored preferences")
        defaults.set(AmbientAnimationMode.musicSync.rawValue, forKey: "ambientMode"); defaults.set(LyricModeWallpaper.bluePaint.rawValue, forKey: "lyricModeWallpaper"); defaults.set(true, forKey: "lyricModeWallpaperFollowsStyle")
        let existing = AppSettings(defaults: defaults)
        expect(existing.ambientMode == .musicSync && existing.lyricModeWallpaper == .bluePaint && existing.lyricModeWallpaperFollowsStyle, "Existing light, wallpaper and matching preferences survive an update")
        defaults.removeObject(forKey: "ambientMode"); defaults.removeObject(forKey: "lyricModeWallpaper"); defaults.removeObject(forKey: "lyricModeWallpaperFollowsStyle")
        expect(settings.musicAppPreference == "automatic", "Fresh installs automatically follow playback")
        expect(!settings.allMusicAppsAudioConsent, "Fresh installs require explicit selected-app audio consent")
        defaults.set(true, forKey: "audioReactive")
        defaults.set(true, forKey: "macBeatsOnboardingComplete")
        expect(settings.audioReactive && !AppSettings(defaults: defaults).allMusicAppsAudioConsent,
            "Existing Chrome-only audio and completed setup never grant native-app capture")
        settings.allMusicAppsAudioConsent = true
        expect(AppSettings(defaults: defaults).allMusicAppsAudioConsent, "An explicit selected-app audio choice persists")
        settings.allMusicAppsAudioConsent = false
        expect(!AppSettings(defaults: defaults).allMusicAppsAudioConsent, "Native-app capture consent can be cleared")

        let serviceValues = ["automatic", "appleMusic", "youtubeMusic", "spotify"]
        let endpoints = ["youtube-music-chrome", "youtube-music-safari", "spotify-app", "spotify-safari", "spotify-chrome", "apple-music-app", "apple-music-safari", "apple-music-chrome"]
        expect(AppSettings.musicServicePreferenceValues == serviceValues, "Service picker has exactly Automatic, Apple Music, YouTube Music and Spotify")
        expect(Set(AppSettings.musicAppPreferenceValues) == Set(serviceValues + endpoints), "Stored choices contain four services and exactly eight supported endpoints")
        expect(settings.musicServicePreference == "automatic", "Fresh service preference is Automatic")
        expect(defaults.object(forKey: "musicAppPreference") == nil, "Reading the nested service does not eagerly overwrite defaults")
        let defaultRoutes = [("appleMusic", "apple-music-app"), ("youtubeMusic", "youtube-music-chrome"), ("spotify", "spotify-app")]
        for (service, route) in defaultRoutes {
            settings.musicServicePreference = service
            expect(settings.musicAppPreference == route, "Fresh \(service) selects its supported default route")
            let revision = settings.presentationRevision
            settings.musicServicePreference = service
            expect(settings.presentationRevision == revision && settings.musicAppPreference == route, "Selecting current service is a no-op")
        }
        for (service, route) in [("spotify", "spotify-safari"), ("youtubeMusic", "youtube-music-safari"), ("appleMusic", "apple-music-chrome")] {
            settings.musicAppPreference = route
            settings.musicServicePreference = "automatic"
            expect(settings.musicAppPreference == "automatic", "Automatic does not keep a forced route")
            settings.musicServicePreference = service
            expect(settings.musicAppPreference == route, "\(service) restores its independently remembered route")
        }
        let beforeInvalid = settings.musicAppPreference, invalidRevision = settings.presentationRevision
        settings.musicServicePreference = "future-service"
        expect(settings.musicAppPreference == beforeInvalid && settings.presentationRevision == invalidRevision, "Unsupported service setter cannot change a valid route or publish")
        // Old direct endpoint preferences had no per-service memory key. Moving
        // through another service must preserve that existing route on return.
        for raw in AppSettings.musicAppPreferenceValues {
            let legacySuite = "MacBeats.MusicLegacy.\(UUID())"
            let legacyDefaults = UserDefaults(suiteName: legacySuite)!
            legacyDefaults.set(raw, forKey: "musicAppPreference")
            let oldSettings = AppSettings(defaults: legacyDefaults)
            expect(oldSettings.musicAppPreference == raw, "Legacy raw \(raw) reads without being rewritten")
            expect(legacyDefaults.string(forKey: "musicAppPreference") == raw, "Legacy getter preserves raw \(raw) storage")
            if endpoints.contains(raw) {
                let service = AppSettings.musicService(raw)
                oldSettings.musicServicePreference = service == "spotify" ? "appleMusic" : "spotify"
                oldSettings.musicServicePreference = service
                expect(oldSettings.musicAppPreference == raw, "Legacy exact \(raw) survives switching away and back before any route click")
            }
            legacyDefaults.removePersistentDomain(forName: legacySuite)
        }
        settings.musicServicePreference = "automatic"
        for preference in AppSettings.musicAppPreferenceValues {
            settings.musicAppPreference = preference
            expect(AppSettings(defaults: defaults).musicAppPreference == preference, "Every service and endpoint preference persists")
        }
        expect(Set(AppSettings.musicAppPreferenceValues.map(AppSettings.musicAppPreferenceLabel)).count == 12, "Each service and exact route has a distinct readable label")
        expect(AppSettings.musicAppPreferenceLabel("spotify-chrome") == "Spotify · Chrome" && AppSettings.musicAppPreferenceLabel("spotify-app") == "Spotify · App", "Spotify app and web choices are explicit")
        expect(AppSettings.musicAppPreferenceLabel("apple-music-chrome") == "Apple Music · Chrome" && AppSettings.musicAppPreferenceLabel("apple-music-app") == "Apple Music · App", "Apple Music app and web choices are explicit")
        for (raw, name) in [("youtube-music-safari", "YouTube Music"), ("spotify-safari", "Spotify"), ("apple-music-safari", "Apple Music")] {
            expect(AppSettings.musicAppPreferenceLabel(raw) == name + " · Safari", "Safari route is labeled explicitly for \(name)")
        }
        defaults.set("future-service", forKey: "musicAppPreference")
        expect(settings.musicAppPreference == "automatic", "Unknown future preferences safely auto-detect")
        settings.musicAppPreference = "spotify"; settings.musicAppPreference = "invalid-input"
        expect(settings.musicAppPreference == "automatic", "Invalid setter input cannot force an unsupported service")
        let revision = settings.presentationRevision; settings.musicAppPreference = "automatic"
        expect(settings.presentationRevision == revision, "Unchanged preference does not refresh playback")
        let old = LumnDashboardModel(title: "Old caller", artist: "Fixture")
        expect(old.musicSourceID == nil && old.musicSourceName == "YouTube Music" && old.musicPlayers.isEmpty, "Existing callers retain defaults")
        var statuses = [
            MusicPlayerStatus(id: "spotify-app", name: "Spotify app", status: "Allow access to follow playback", canRequestAccess: true),
            MusicPlayerStatus(id: "apple-music-app", name: "Apple Music app", status: "Not installed"),
            MusicPlayerStatus(id: "youtube-music-chrome", name: "YouTube Music · Chrome", status: "Paused"),
            MusicPlayerStatus(id: "spotify-chrome", name: "Spotify · Chrome", status: "Playing"),
            MusicPlayerStatus(id: "apple-music-chrome", name: "Apple Music web · Chrome", status: "Open a music tab"),
            MusicPlayerStatus(id: "youtube-music-safari", name: "YouTube Music · Safari", status: "Open Safari", canRequestAccess: true, canOpen: true),
            MusicPlayerStatus(id: "spotify-safari", name: "Spotify web · Safari", status: "Connected · playing"),
            MusicPlayerStatus(id: "apple-music-safari", name: "Apple Music web · Safari", status: "Connected · paused")]
        settings.settingsPreviewEnabled = false
        let controller = MacBeatsWindowController(settings: settings, livePresentation: LiveLyricsPresentation(), control: { _ in },
            audioAccess: { audioRequests += 1 }, setup: {}, connect: { chromeRequests += 1 }, retry: {}, importLyrics: {},
            setupMusicApp: { accessRequests.append($0) })
        for (id, name) in statuses.map({ ($0.id, $0.name) }) {
            controller.update(.init(title: "Header fixture", artist: "Artist", paused: false,
                musicSourceID: id, musicSourceName: name))
            expect(controller.model.lyricsPreviewHeader(live: true) == "LIVE LYRICS · " + name.uppercased(),
                "Playing preview names its actual service: " + id)
            controller.update(.init(title: "Header fixture", artist: "Artist", paused: true,
                musicSourceID: id, musicSourceName: name))
            expect(controller.model.lyricsPreviewHeader(live: true) == "LIVE SONG · " + name.uppercased() + " · PAUSED",
                "Paused preview retains its actual service: " + id)
        }
        controller.update(.init(title: "Disconnected", artist: "", isConnected: false))
        expect(controller.model.lyricsPreviewHeader(live: true) == "LIVE SONG · PAUSED",
            "Disconnected previews do not claim a default music service")
        expect(controller.model.lyricsPreviewHeader(live: false) == "DEMO · ORIGINAL WORDS",
            "Explicit demos never claim a live source")
        controller.update(.init(title: "Test track", artist: "Artist", position: 14, duration: 200, paused: false,
            musicSourceID: "spotify-chrome", musicSourceName: "Spotify · Chrome", musicPlayers: statuses))
        controller.model.navigate(to: .settings); controller.model.navigate(to: .settings, settings: .musicApps)
        expect(controller.model.route.parent?.settings == .overview && controller.model.canGoBack, "Music apps is a layered Settings page")
        expect(controller.model.route.title == "Music apps", "Music app navigation is concise")
        let host = controller.window!.contentView!; settle(host)
        func musicButton(_ id: String) -> NSButton? { descendants(host).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == id } }
        expect(Set(descendants(host).compactMap { ($0 as? NSButton)?.identifier?.rawValue }.filter { $0.hasPrefix("music-service-choice-") }) == Set(serviceValues.map { "music-service-choice-" + $0 }), "Actual UI exposes exactly four top-level service cards")
        expect(musicButton("music-route-app") == nil && musicButton("music-route-safari") == nil && musicButton("music-route-chrome") == nil, "Automatic hides the nested route choices")
        musicButton("music-service-choice-spotify")!.performClick(nil); settle(host)
        expect(musicButton("music-route-app")?.isEnabled == true && musicButton("music-route-safari")?.isEnabled == true && musicButton("music-route-chrome")?.isEnabled == true, "Spotify offers App, Safari and Chrome native hit targets")
        musicButton("music-route-safari")!.performClick(nil); settle(host)
        expect(settings.musicAppPreference == "spotify-safari", "Actual Safari card updates only Spotify's route preference")
        musicButton("music-service-choice-youtubeMusic")!.performClick(nil); settle(host)
        let unsupportedApp = musicButton("music-route-app")!
        expect(!unsupportedApp.isEnabled && unsupportedApp.toolTip?.contains("No supported Mac app") == true, "YouTube Music app route stays visibly unsupported and disabled")
        let beforeUnsupported = settings.musicAppPreference
        unsupportedApp.performClick(nil); settle(host)
        expect(settings.musicAppPreference == beforeUnsupported, "Disabled YouTube Music App cannot force an unsupported endpoint")
        musicButton("music-route-chrome")!.performClick(nil); settle(host)
        expect(settings.musicAppPreference == "youtube-music-chrome", "YouTube Music Chrome card selects the supported route")
        musicButton("music-service-choice-spotify")!.performClick(nil); settle(host)
        expect(settings.musicAppPreference == "spotify-safari", "Service card restores Spotify Safari after choosing YouTube Music Chrome")
        expect(accessRequests.isEmpty && chromeRequests == 0 && audioRequests == 0, "Service/route selection never requests access, opens browsers or captures audio")
        try save(host, out.appendingPathComponent("music-apps-safari-2x.png"))
        musicButton("music-service-choice-automatic")!.performClick(nil); settle(host)
        expect(settings.musicAppPreference == "automatic" && musicButton("music-route-app") == nil, "Automatic clears route forcing and closes nested choices")
        try save(host, out.appendingPathComponent("music-apps-2x.png"))
        if let scroll = descendants(host).compactMap({ $0 as? NSScrollView }).max(by: { ($0.documentView?.bounds.height ?? 0) < ($1.documentView?.bounds.height ?? 0) }) {
            let maximum = max(0, (scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height)
            scroll.contentView.scroll(to: CGPoint(x: 0, y: maximum)); scroll.reflectScrolledClipView(scroll.contentView); settle(host)
            try save(host, out.appendingPathComponent("music-apps-chrome-2x.png"))
            scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView)
        }
        controller.model.goBack()
        expect(controller.model.page == .settings && controller.model.settingsSection == .overview, "Back restores Settings")
        controller.model.navigate(to: .settings, settings: .musicApps)
        let before = controller.model.musicPublications
        for index in 0..<1_000 {
            controller.update(.init(title: "Test track", artist: "Artist", position: Double(index)/100, duration: 200, paused: false,
                musicSourceID: "spotify-chrome", musicSourceName: "Spotify · Chrome", musicPlayers: statuses))
        }
        expect(controller.model.musicPublications == before, "Position heartbeats do not rebuild the music-app settings shell")
        statuses[0].status = "Access allowed"; statuses[0].canRequestAccess = false
        controller.update(.init(title: "Test track", artist: "Artist", position: 15, duration: 200, paused: false,
            musicSourceID: "spotify-chrome", musicSourceName: "Spotify · Chrome", musicPlayers: statuses))
        expect(controller.model.musicPublications == before + 1, "Observed permission status updates the page")
        expect(accessRequests.isEmpty && chromeRequests == 0 && audioRequests == 0, "Opening preferences never requests permission")
        // Construct the actual window controller with its production initializer,
        // then invoke the model action consumed by the rendered Allow controls.
        // A missing controller -> model forwarding argument fails this check.
        controller.model.setupMusicApp("spotify-app")
        controller.model.setupMusicApp("apple-music-app")
        expect(accessRequests == ["spotify-app", "apple-music-app"],
            "Window controller forwards both native Allow actions to the supplied setup callback")
        let controllerAllowActions = accessRequests
        accessRequests.removeAll()
        let resources = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources")
        let onboarding = MacBeatsOnboardingController(settings: settings, enableAudio: { audioRequests += 1 },
            openChromeExtensions: { chromeRequests += 1 }, finish: {}, setupMusicApp: { accessRequests.append($0) }, musicPlayers: { statuses }, openMusicApp: { openedApps.append($0) }, wallpaperResources: resources)
        var stepBounds: [[String: Any]] = []
        for index in 0..<6 {
            let image = onboarding.renderSnapshot(stepIndex: index)!
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
            try png.write(to: out.appendingPathComponent("setup-\(index + 1).png"))
            let content = onboarding.window!.contentView!
            for label in descendants(content).compactMap({ $0 as? NSTextField }).filter({ !$0.isHidden && !$0.stringValue.isEmpty }) {
                let frame = label.convert(label.bounds, to: content)
                expect(frame.minX >= -1 && frame.maxX <= content.bounds.maxX + 1 && frame.minY >= -1 && frame.maxY <= content.bounds.maxY + 1, "Setup label fits the real window: \(label.stringValue)")
            }
            stepBounds.append(["step": index, "boundsPass": true])
        }
        expect(accessRequests.isEmpty && chromeRequests == 0 && audioRequests == 0, "Passive setup checks never request Automation, Chrome or audio consent")
        statuses[0].status = "Allow access"; statuses[0].canRequestAccess = true
        _ = onboarding.renderSnapshot(stepIndex: 1)
        let path = descendants(onboarding.window!.contentView!).compactMap { $0 as? NSTextField }.first { $0.accessibilityIdentifier() == "setup-chrome-extension-path" }!
        expect(path.isSelectable && path.stringValue == FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Mac Beats/Extension").path, "Chrome setup exposes the exact selectable Mac Beats folder path")
        let buttons = descendants(onboarding.window!.contentView!).compactMap { $0 as? NSButton }
        expect(buttons.contains { $0.title == "Copy path" } && buttons.contains { $0.title == "Open folder" }, "Chrome folder has consistent copy/open shortcuts")
        let safariAllow = buttons.first { $0.accessibilityIdentifier() == "setup-safari-allow" }
        expect(safariAllow?.isEnabled == true, "Safari setup offers an explicit native Allow action")
        safariAllow!.performClick(nil)
        expect(accessRequests == ["safari"] && chromeRequests == 0 && audioRequests == 0, "Explicit Safari Allow targets only Safari, separate from Chrome/native/audio access")
        accessRequests.removeAll()
        buttons.first { $0.title == "Open Safari" }!.performClick(nil)
        expect(openedApps == ["youtube-music-safari"], "Explicit Safari Open targets the selected browser without requesting access")
        openedApps.removeAll()
        let safariGuide = descendants(onboarding.window!.contentView!).compactMap { $0 as? NSTextField }.map(\.stringValue).joined(separator: "\n")
        expect(safariGuide.contains("JavaScript from Apple Events") && safariGuide.contains("other apps"), "Setup explains the required Safari toggle and its wider effect")
        let spotify = buttons.first { $0.identifier?.rawValue == "spotify-app" }!
        let apple = buttons.first { $0.identifier?.rawValue == "apple-music-app" }!
        expect(spotify.accessibilityLabel() == "Allow access to Spotify app", "Native Allow has a service-specific accessible name")
        expect(spotify.isEnabled && !apple.isEnabled, "Only an available app needing consent has an active Allow button")
        spotify.performClick(nil)
        expect(accessRequests == ["spotify-app"], "Explicit native Allow dispatches only that player")
        buttons.first { $0.title == "Set up Chrome…" }!.performClick(nil)
        expect(chromeRequests == 1 && audioRequests == 0 && accessRequests == ["spotify-app"], "Chrome setup remains separate from native and audio access")
        statuses[1].canRequestAccess = true; statuses[1].status = "Allow access"
        onboarding.refreshStatus(); apple.performClick(nil)
        expect(accessRequests == ["spotify-app", "apple-music-app"], "Apple Music action works without requiring the real app or authentication")
        statuses[1].canRequestAccess = false; statuses[1].canOpen = true; statuses[1].status = "Open Music to connect"
        onboarding.refreshStatus()
        expect(apple.accessibilityLabel() == "Open Apple Music app", "Native Open has a service-specific accessible name")
        expect(apple.title == "Open" && apple.isEnabled && !apple.isHidden, "Installed closed players have an explicit Open action")
        apple.performClick(nil)
        expect(openedApps == ["apple-music-app"] && accessRequests.count == 2, "Open action launches only the chosen app without requesting Automation")
        let beforeWallpaper = (settings.lyricModeWallpaper, settings.lyricModeWallpaperFollowsStyle)
        _ = onboarding.renderSnapshot(stepIndex: 4)
        expect(settings.lyricModeWallpaper == beforeWallpaper.0 && settings.lyricModeWallpaperFollowsStyle == beforeWallpaper.1, "Opening the wallpaper step preserves saved choices")
        func choices() -> [MacBeatsSetupWallpaperChoice] { descendants(onboarding.window!.contentView!).compactMap { $0 as? MacBeatsSetupWallpaperChoice } }
        expect(choices().map(\.choiceID) == ["black", "match", "later"], "Setup offers fixed Black paint, match style and choose later")
        expect(choices().filter { $0.previewImage != nil }.count == 2, "Both wallpaper choices show actual image previews")
        let expectedBlack = WallpaperLibraryFiles.decode(resources.appendingPathComponent("BlackPaint.png"), maximumPixelSize: 640)!
        let blackCG = choices().first { $0.choiceID == "black" }!.previewImage!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        expect(blackCG.width == expectedBlack.width && blackCG.height == expectedBlack.height && blackCG.dataProvider!.data! as Data == expectedBlack.dataProvider!.data! as Data, "Black paint preview uses the exact decoded bundled wallpaper")
        for choice in choices() {
            let frame = choice.convert(choice.bounds, to: onboarding.window!.contentView!)
            expect(frame.minX >= 0 && frame.maxX <= 960 && frame.minY >= 0 && frame.maxY <= 740, "Wallpaper choice fits the actual setup window")
            expect(choice.bounds.height >= (choice.choiceID == "later" ? 64 : 246), "Wallpaper card keeps its full preview height")
            expect((choice.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold)]).width <= choice.bounds.width - 32, "Wallpaper title remains readable")
        }
        func choose(_ id: String) { choices().first { $0.choiceID == id }!.performClick(nil) }
        choose("later"); expect(settings.lyricModeWallpaper == beforeWallpaper.0 && settings.lyricModeWallpaperFollowsStyle == beforeWallpaper.1, "Choose later never resets the saved wallpaper")
        choose("match"); expect(settings.lyricModeWallpaperFollowsStyle, "Match style is an explicit persisted setup choice")
        expect(choices().filter(\.isChosen).map(\.choiceID) == ["match"], "Selecting a wallpaper gives a single selected indicator")
        choose("black"); expect(settings.lyricModeWallpaper == .blackPaint && !settings.lyricModeWallpaperFollowsStyle, "Black paint opts out of style matching")
        choose("later"); expect(settings.lyricModeWallpaper == .blackPaint && !settings.lyricModeWallpaperFollowsStyle, "Choose later leaves the chosen wallpaper intact")
        let originalLockStyle = settings.lockStyle
        for style in LyricVisualStyle.allCases {
            settings.lockStyle = style
            _ = onboarding.renderSnapshot(stepIndex: 4)
            let matching = choices().first { $0.choiceID == "match" }!
            expect(matching.previewImage != nil && matching.detail == "Preview: " + style.rawValue, "Match style previews its real current style: " + style.rawValue)
        }
        settings.lockStyle = .blueLock
        settings.setWallpaperSelection(.init(wallpaper: .custom, imagePath: resources.appendingPathComponent("BluePaint.png").path), for: .blueLock)
        _ = onboarding.renderSnapshot(stepIndex: 4)
        let expectedCustom = WallpaperLibraryFiles.decode(resources.appendingPathComponent("BluePaint.png"), maximumPixelSize: 640)!
        let customCG = choices().first { $0.choiceID == "match" }!.previewImage!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        expect(customCG.dataProvider!.data! as Data == expectedCustom.dataProvider!.data! as Data, "Style matching preview respects a saved category image")
        settings.setWallpaperSelection(.init(wallpaper: .scene(for: .blueLock)), for: .blueLock)
        settings.lockStyle = .blueLock
        let finalPreview = onboarding.renderSnapshot(stepIndex: 4)!
        try NSBitmapImageRep(cgImage: finalPreview).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("wallpaper-blue-lock.png"))
        choose("match")
        expect(settings.lyricModeWallpaperFollowsStyle && choices().filter(\.isChosen).map(\.choiceID) == ["match"], "Preview card dispatches a persisted match selection")
        var wallpaperAppearances: [[String: Any]] = []
        var visibleWallpaperRegions: [[String: Any]] = []
        for (name, theme, appearance, style) in [
            ("original-light", MacBeatsAppTheme.original, BeatsOriginalAppearance.light, LyricVisualStyle.spiderVerse),
            ("original-dark", .original, .dark, .spiderVerse),
            ("blue-lock", .blueLock, .dark, .blueLock),
            ("haikyuu", .haikyuu, .dark, .haikyuu),
            ("full-metal", .fullmetalAlchemist, .dark, .alchemy)
        ] {
            settings.appTheme = theme; settings.originalAppearance = appearance; settings.lockStyle = style
            let image = onboarding.renderSnapshot(stepIndex: 4)!
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("wallpaper-" + name + ".png"))
            let palette = theme.palette
            var titleContrast = 0.0, detailContrast = 0.0
            onboarding.window!.effectiveAppearance.performAsCurrentDrawingAppearance {
                titleContrast = contrast(palette.text, on: palette.card)
                detailContrast = contrast(palette.muted, on: palette.card)
            }
            expect(titleContrast >= 4.5 && detailContrast >= 4.5, "Wallpaper labels retain readable contrast: " + name)
            expect(choices().filter { $0.previewImage != nil }.count == 2, "Both actual wallpaper previews remain visible: " + name)
            for choice in choices() {
                expect((choice.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold)]).width <= choice.bounds.width - 32,
                    "Theme wallpaper title remains readable: " + name)
                expect((choice.detail as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width <= choice.bounds.width - (choice.choiceID == "later" ? 98 : 32),
                    "Theme wallpaper description remains readable: " + name)
                if choice.choiceID == "black" {
                    let visible = wallpaperRegion(choice, background: palette.card)
                    expect(visible.area >= 15_000 && visible.colors >= 8 && visible.range >= 0.025,
                        "A large wallpaper pixel region is actually visible: \(name)/\(choice.choiceID), area \(visible.area), colors \(visible.colors), range \(visible.range)")
                    visibleWallpaperRegions.append(["appearance": name, "choice": choice.choiceID,
                        "distinctTextureColors": visible.colors, "textureRange": visible.range, "regionAreaPoints": visible.area])
                }
            }
            wallpaperAppearances.append(["name": name, "theme": theme.rawValue, "style": style.rawValue,
                "titleContrast": titleContrast, "detailContrast": detailContrast, "actualPreviews": 2])
        }
        settings.lockStyle = originalLockStyle
        controller.window?.close(); onboarding.window?.close()
        let report: [String: Any] = ["passed": true, "checks": checks, "preferenceValues": AppSettings.musicAppPreferenceValues,
            "playerEndpoints": statuses.map(\.id), "setupSteps": stepBounds, "cheapPositionHeartbeats": 1_000,
            "openingRequestsPermission": false, "dynamicPreviewHeaderServices": ["YouTube Music", "Spotify", "Apple Music"], "dynamicPreviewHeaderPauseAndDisconnect": true, "controllerNativeAllowActions": controllerAllowActions, "nativeAllowActions": accessRequests, "nativeOpenActions": openedApps,
            "wallpaperAppearances": wallpaperAppearances,
            "visibleWallpaperRegions": visibleWallpaperRegions,
            "scope": "Actual native controllers and 2x Settings raster, actual wallpaper thumbnails, isolated preference suite and stub callbacks; no real user playback or OS permissions changed."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        print("PASS \(checks) music-app settings/setup checks; preference persistence, navigation, eight endpoint statuses, nested service-route memory, explicit consent, 6 setup pages and1000 cheap heartbeats")
    }
    static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    static func wallpaperRegion(_ choice: MacBeatsSetupWallpaperChoice, background: NSColor) -> (area: Double, colors: Int, range: Double) {
        let bounds = choice.bounds
        guard bounds.width > 40, bounds.height >= 200,
              let bitmap = choice.bitmapImageRepForCachingDisplay(in: bounds) else { return (0, 0, 0) }
        choice.cacheDisplay(in: bounds, to: bitmap)
        // The canonical paint has real texture in this large central strip.
        // The region is above every caption under either bitmap row orientation.
        // Collapsed strips have no area; a blank card has no texture variation.
        // Matching canvases may deliberately resemble their card surface, so
        // those are checked by actual source image plus the visual matrix.
        let region = NSRect(x: 20, y: bounds.midY - bounds.height * 0.12, width: bounds.width - 40, height: bounds.height * 0.24)
        var colors = Set<Int>(), minimum = 1.0, maximum = 0.0
        for row in 0..<7 { for column in 0..<14 {
            let x = Int((region.minX + (CGFloat(column) + 0.5) / 14 * region.width) / bounds.width * CGFloat(bitmap.pixelsWide))
            let y = Int((region.minY + (CGFloat(row) + 0.5) / 7 * region.height) / bounds.height * CGFloat(bitmap.pixelsHigh))
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            let r = Int(color.redComponent * 255), g = Int(color.greenComponent * 255), b = Int(color.blueComponent * 255)
            colors.insert(r << 16 | g << 8 | b)
            let value = Double((color.redComponent + color.greenComponent + color.blueComponent) / 3)
            minimum = min(minimum, value); maximum = max(maximum, value)
        } }
        return (Double(region.width * region.height), colors.count, maximum - minimum)
    }
    static func contrast(_ foreground: NSColor, on background: NSColor) -> Double {
        let f = foreground.usingColorSpace(.sRGB)!, b = background.usingColorSpace(.sRGB)!
        func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
            func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return linear(r) * 0.2126 + linear(g) * 0.7152 + linear(b) * 0.0722
        }
        let alpha = Double(f.alphaComponent)
        let fl = luminance(Double(f.redComponent) * alpha + Double(b.redComponent) * (1 - alpha),
            Double(f.greenComponent) * alpha + Double(b.greenComponent) * (1 - alpha), Double(f.blueComponent) * alpha + Double(b.blueComponent) * (1 - alpha))
        let bl = luminance(Double(b.redComponent), Double(b.greenComponent), Double(b.blueComponent))
        return (max(fl, bl) + 0.05) / (min(fl, bl) + 0.05)
    }
    static func settle(_ view: NSView) { view.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.4)); view.layoutSubtreeIfNeeded() }
    static func save(_ view: NSView, _ url: URL) throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width*2), pixelsHigh: Int(view.bounds.height*2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }
}

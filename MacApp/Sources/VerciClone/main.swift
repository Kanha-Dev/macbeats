import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = AppSettings()
    private lazy var coordinator = PlaybackCoordinator(settings: settings)
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let lifecycle = MacBeatsApplicationLifecycle()
    private var windowCloseObserver: NSObjectProtocol?
    private lazy var statusMenu = MacBeatsStatusMenu { [weak self] in self?.dispatchMenu($0) }
    private lazy var studio = MacBeatsWindowController(settings: settings, livePresentation: coordinator.livePresentation, control: { [weak self] in self?.coordinator.sendControl($0) }, audioAccess: { [weak self] in self?.toggleAudioAccess() }, setup: { [weak self] in self?.showOnboarding() }, connect: { [weak self] in self?.connectChrome() }, retry: { [weak self] in self?.retryLyrics() }, importLyrics: { [weak self] in self?.importLyrics() }, setupAudio: { [weak self] in self?.enableAudio() }, setupMusicApp: { [weak self] in self?.coordinator.requestMusicAccess($0) })
    private lazy var onboarding: MacBeatsOnboardingController = MacBeatsOnboardingController(settings: settings, enableAudio: { [weak self] in self?.enableAudio() }, openChromeExtensions: { [weak self] in self?.connectChrome() }, finish: { [weak self] in
        guard let self else { return }; self.settings.onboardingComplete = true; self.onboarding.close(); self.showStudio()
    }, audioStatus: { [weak self] in self?.coordinator.audioSetupStatus ?? .unknown }, setupMusicApp: { [weak self] in self?.coordinator.requestMusicAccess($0) }, musicPlayers: { [weak self] in self?.coordinator.musicPlayerStatuses ?? [] }, openMusicApp: { [weak self] in self?.coordinator.sendControl("openMusicApp:" + $0) })

    func applicationDidFinishLaunching(_ notification: Notification) {
        lifecycle.runInBackground()
        windowCloseObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, let closing = notification.object as? NSWindow,
                      (self.lifecycle.hasEditor(.studio) && closing === self.studio.window) ||
                      (self.lifecycle.hasEditor(.setup) && closing === self.onboarding.window) else { return }
                // The close notification precedes AppKit's final visibility
                // update, and finishing setup may open the studio in response.
                DispatchQueue.main.async { [weak self] in self?.lifecycle.editorVisibilityChanged() }
            }
        }
        if let index = CommandLine.arguments.firstIndex(of: "--reel-setup"), CommandLine.arguments.indices.contains(index + 1) {
            settings.apply(CommandLine.arguments[index + 1] == "pink" ? .pinkFisheye : .amberConstellation)
        }
        if CommandLine.arguments.contains("--restore-lock-screen") { settings.restoreLockScreenSetup() }
        if CommandLine.arguments.contains("--lyrics-on-desktop") { settings.alwaysVisible = true }
        if CommandLine.arguments.contains("--lock-screen-only") { settings.alwaysVisible = false }
        if CommandLine.arguments.contains("--perimeter-lights") { settings.ambientMode = .perimeter; settings.ambientEnabled = true }
        if CommandLine.arguments.contains("--album-colors") { settings.autoSync = true; settings.lockAutoSync = true }
        if let index = CommandLine.arguments.firstIndex(of: "--desktop-style"), CommandLine.arguments.indices.contains(index + 1), let style = LyricVisualStyle(rawValue: CommandLine.arguments[index + 1]) { settings.style = style }
        buildApplicationMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Self.mark()
            button.setAccessibilityLabel("Mac Beats")
            button.toolTip = "Mac Beats · Lyrics & light"
        }
        menu.delegate = self
        statusItem.menu = menu
        rebuildMenu()
        coordinator.start()
        coordinator.presentationChanged = { [weak self] model in
            guard let self, self.lifecycle.hasEditor(.studio), self.studio.isVisible else { return }
            self.studio.update(model)
        }
        if CommandLine.arguments.contains("--preview") || CommandLine.arguments.contains("--preview-window") { coordinator.togglePreview() }
        if CommandLine.arguments.contains("--preview-window") || CommandLine.arguments.contains("--live-preview-window") { NSApplication.shared.activate(ignoringOtherApps: true) }
        if CommandLine.arguments.contains("--diagnostics") { writeDiagnostics() }
        if !settings.onboardingComplete || CommandLine.arguments.contains("--onboarding") { showOnboarding() }
        else if !CommandLine.arguments.contains("--background") { showStudio() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "macbeats" || url.scheme == "verci-local" {
            if url.host == "setup" { showOnboarding() }
            else { showStudio(url.host == "settings" ? .settings : nil) }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showStudio(); return true }

    func applicationWillTerminate(_ notification: Notification) {
        if let windowCloseObserver { NotificationCenter.default.removeObserver(windowCloseObserver) }
        coordinator.stop()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        rebuildMenu()
    }

    private func item(_ title: String, action: Selector? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func rebuildMenu() {
        // Capture one coherent state only when the menu opens. Playback samples
        // never remove items while AppKit is tracking a submenu or a click.
        statusMenu.rebuild(menu, state: MacBeatsMenuState(
            trackTitle: coordinator.trackTitle,
            timingDescription: coordinator.timingDescription.isEmpty ? coordinator.status : coordinator.timingDescription,
            sourceTitle: settings.lyricSourcePolicy.menuTitle,
            isConnected: coordinator.menuPlaybackAvailable,
            isPaused: coordinator.menuIsPaused,
            desktopLyrics: settings.alwaysVisible,
            desktopAlbumColors: settings.autoSync,
            lockLyrics: settings.lockLyricsEnabled,
            lockControlsHidden: settings.lockControlsHidden,
            lockControlsCollapsed: settings.lockControlsCollapsed,
            lighting: settings.ambientEnabled,
            trackTimingOffset: settings.trackTimingOffset,
            activeLyricModeDisplayCount: coordinator.activeLyricModeDisplayIDs.count))
    }

    private func dispatchMenu(_ action: MacBeatsMenuAction) {
        switch action {
        case .openApp: showApp()
        case .playPause: coordinator.sendControl("playPause")
        case .previousTrack: coordinator.sendControl("previous")
        case .nextTrack: coordinator.sendControl("next")
        case .openMusic: coordinator.sendControl("openMusicApp")
        case .toggleDesktopLyrics: settings.alwaysVisible.toggle()
        case .toggleDesktopAlbumColors: settings.autoSync.toggle()
        case .desktopSettings: showStudio(.desktop)
        case .toggleLockLyrics: settings.lockLyricsEnabled.toggle()
        case .toggleLockControls: settings.lockControlsHidden.toggle()
        case .toggleCompactControls: coordinator.sendControl("toggleLockControlsCollapsed")
        case .lockSettings: showStudio(.lock)
        case .toggleLighting: settings.ambientEnabled.toggle()
        case .lightingSettings: showStudio(.lighting)
        case .sourceSettings: openSettings(.lyricSources)
        case .studio: showStudio(.styles)
        case .retry: retryLyrics()
        case .importLyrics: importLyrics()
        case .earlier: settings.trackTimingOffset += 0.1
        case .later: settings.trackTimingOffset -= 0.1
        case .resetTiming: settings.trackTimingOffset = 0
        case .playbackSettings: openSettings(.playback)
        case .displaySettings: openSettings(.displays)
        case .setupSettings: openSettings(.setup)
        case .settings: showSettings()
        case .about: about()
        case .runInBackground: runInBackground()
        case .quitCompletely: quitCompletely()
        case .exitLyricModes: coordinator.sendControl("stopAllDisplayLyricModes")
        }
    }
    private func openSettings(_ section: BeatsSettingsSection) {
        studio.model.navigate(to: .settings, settings: section)
        showStudio()
    }
    private func showStudio(_ page: BeatsPage? = nil) {
        let editor = studio
        lifecycle.register(.studio, isVisible: { [weak editor] in editor?.window?.isVisible == true },
                           dismiss: { [weak editor] in editor?.dismissForBackground() })
        lifecycle.present(.studio) { editor.show(page) }
    }
    @objc private func showApp() { showStudio() }
    @objc private func showSettings() { openSettings(.overview) }
    @objc private func showOnboarding() {
        let editor = onboarding
        lifecycle.register(.setup, isVisible: { [weak editor] in editor?.window?.isVisible == true },
                           dismiss: { [weak editor] in editor?.dismissForBackground() })
        lifecycle.present(.setup) { editor.show() }
    }
    private func enableAudio() {
        if !settings.audioReactive || !settings.allMusicAppsAudioConsent { requestAudioAccess() }
        else if !settings.ambientMode.reactsToAudio { settings.ambientMode = .musicSync }
        coordinator.retryAudio()
    }
    @objc private func toggleAudioAccess() {
        if settings.audioReactive { settings.audioReactive = false; return }
        requestAudioAccess()
    }
    private func requestAudioAccess() {
        let alert = NSAlert()
        alert.messageText = "Enable Music Sync"
        alert.informativeText = "Mac Beats analyzes audio from the selected music app to animate the light. Analysis stays on this Mac; audio is never saved or uploaded, and the microphone is never used. When Chrome is selected, other Chrome tabs can also affect the light. macOS may ask for Audio Recording permission."
        alert.addButton(withTitle: "Enable Audio Sync")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            settings.allMusicAppsAudioConsent = true
            if !settings.ambientMode.reactsToAudio { settings.ambientMode = .musicSync }
            settings.audioReactive = true
        }
    }
    @objc private func retryLyrics() { coordinator.retryLyrics() }
    @objc private func importLyrics() {
        let panel = NSOpenPanel()
        panel.title = "Import synced lyrics for the current song"
        panel.message = "Choose LRC, YRC, QRC, TTML, or Lyricsfile YAML with timestamps for this recording. The file stays on this Mac."
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { coordinator.importLyrics(url) }
    }
    @objc private func runInBackground() { lifecycle.runInBackground() }
    @objc private func quitCompletely() { lifecycle.quitCompletely() }

    @objc private func connectChrome() {
        do {
            let support = try MacBeatsChromeSetup.prepare()
            NSWorkspace.shared.activateFileViewerSelecting([support])
            guard let url = URL(string: "chrome://extensions") else { return }
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/Applications/Google Chrome.app"), configuration: config)
        } catch {
            let alert = NSAlert(); alert.messageText = "Chrome setup couldn’t finish"
            alert.informativeText = error.localizedDescription; alert.runModal()
        }
    }
    @objc private func about() {
        let alert = NSAlert()
        alert.messageText = "Mac Beats"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.15.0"
        alert.informativeText = "Music, lyrics and light.\n\nVersion \(version)\n\nMade by\ngithub:kanha-dev"
        alert.icon = Self.mark()
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
    }
    private func writeDiagnostics() {
        let report: [String: Any] = ["started": true, "screens": NSScreen.screens.count, "os": ProcessInfo.processInfo.operatingSystemVersionString]
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/VerciClone")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted]) { try? data.write(to: directory.appendingPathComponent("diagnostics.json"), options: .atomic) }
    }
    private static func mark() -> NSImage {
        BeatsBrandArtwork.templateImage()
    }
    private func buildApplicationMenu() {
        let main = NSMenu()
        let app = NSMenuItem(); let appMenu = NSMenu(title: "Mac Beats")
        appMenu.addItem(item("About Mac Beats", action: #selector(about)))
        appMenu.addItem(.separator())
        let settings = item("Settings…", action: #selector(showSettings)); settings.keyEquivalent = ","; appMenu.addItem(settings)
        appMenu.addItem(item("Setup…", action: #selector(showOnboarding)))
        appMenu.addItem(.separator())
        let background = item("Run in Background", action: #selector(runInBackground))
        background.keyEquivalent = "q"
        background.toolTip = "Close app windows; lyrics, lights and the menu bar keep working."
        appMenu.addItem(background)
        let quit = item("Quit Completely", action: #selector(quitCompletely))
        quit.keyEquivalent = "q"; quit.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(quit)
        app.submenu = appMenu; main.addItem(app); NSApp.mainMenu = main
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    // Relaunches reuse the installed agent rather than creating overlapping windows.
    let bundleID = Bundle.main.bundleIdentifier ?? "local.verciclone.app"
    if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter({ $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }).isEmpty {
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

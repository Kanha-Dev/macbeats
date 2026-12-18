import AppKit
import SwiftUI

enum BeatsPage: String, CaseIterable, Identifiable {
    case listen = "Now Playing", styles = "Styles", desktop = "Desktop", lock = "Lock Screen", lighting = "Lights", browser = "Browser lyrics", settings = "Settings"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .listen: return "waveform"
        case .styles: return "textformat.size"
        case .desktop: return "display"
        case .lock: return "lock.rectangle"
        case .lighting: return "sparkles.rectangle.stack"
        case .browser: return "play.rectangle"
        case .settings: return "slider.horizontal.3"
        }
    }
}

enum BeatsSettingsSection: String, CaseIterable { case overview = "Settings", musicApps = "Music apps", appAppearance = "App theme", lyricSources = "Lyrics & sync", automaticSources = "How automatic works", playback = "Timing", displays = "Displays", setup = "Setup", about = "About" }
enum BeatsAppearanceSection: String, CaseIterable { case overview = "Overview", typography = "Text & motion", palette = "Colors", controls = "Player", placement = "Position", lyricMode = "Lyric Mode", wallpapers = "Wallpapers" }
struct BeatsRoute: Equatable {
    let page: BeatsPage
    let appearance: BeatsAppearanceSection
    let settings: BeatsSettingsSection
    var title: String {
        if page == .settings { return settings.rawValue }
        if (page == .desktop || page == .lock) && appearance != .overview { return appearance.rawValue }
        return page.rawValue
    }
    var parent: BeatsRoute? {
        if page == .browser { return .init(page: .settings, appearance: .overview, settings: .overview) }
        if page == .settings && settings == .automaticSources { return .init(page: .settings, appearance: .overview, settings: .lyricSources) }
        if page == .settings && settings != .overview { return .init(page: .settings, appearance: .overview, settings: .overview) }
        if page == .lock && appearance == .wallpapers { return .init(page: .lock, appearance: .lyricMode, settings: .overview) }
        if (page == .desktop || page == .lock) && appearance != .overview { return .init(page: page, appearance: .overview, settings: .overview) }
        return nil
    }
    var ancestors: [BeatsRoute] { parent.map { $0.ancestors + [$0] } ?? [] }
}

enum BeatsPreviewContent: String, CaseIterable { case live = "Live song", demo = "Demo" }

/// Bounded counters for isolated UI regression runners. Disabled in production.
@MainActor enum MacBeatsUIWork {
    static var enabled = false
    static var shellEvaluations = 0
    static func evaluatedShell() { if enabled { shellEvaluations += 1 } }
}

@MainActor final class MacBeatsViewModel: ObservableObject {
    let settings: AppSettings
    let livePresentation: LiveLyricsPresentation
    let playerPreviewSource: BeatsPlayerPreviewSource
    let control: (String) -> Void
    let audioAccess: () -> Void
    let setupAudio: () -> Void
    let setup: () -> Void
    let connect: () -> Void
    let setupMusicApp: (String) -> Void
    let retry: () -> Void
    let importLyrics: () -> Void
    @Published var page: BeatsPage = .listen
    @Published var previewLocked = false
    @Published var previewContent: BeatsPreviewContent = .live
    @Published var advancedSourcesExpanded = false
    @Published var sourceChecksExpanded = false
    @Published var settingsSection: BeatsSettingsSection = .overview
    @Published var appearanceSection: BeatsAppearanceSection = .overview
    @Published var displayLyricModeEditorID: String?
    @Published private(set) var history: [BeatsRoute] = []
    @Published var placementWallpaper: NSImage? = NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }.flatMap { NSImage(contentsOf: $0) }
    @Published var showsLivePreview: Bool { didSet { settings.settingsPreviewEnabled = showsLivePreview } }
    @Published var revision = 0 { didSet { observedSettingsRevision = settings.presentationRevision } }
    private var observedSettingsRevision: UInt64 = 0
    func refreshSettingsPresentation() {
        if observedSettingsRevision != settings.presentationRevision { revision += 1 }
    }
    var route: BeatsRoute { .init(page: page, appearance: appearanceSection, settings: settingsSection) }
    func lyricsPreviewHeader(live: Bool) -> String {
        guard live else { return "DEMO · ORIGINAL WORDS" }
        let source = music.isConnected ? music.musicSourceName.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return (music.paused ? "LIVE SONG" : "LIVE LYRICS")
            + (source.isEmpty ? "" : " · " + source.uppercased())
            + (music.paused ? " · PAUSED" : "")
    }
    var canGoBack: Bool { !history.isEmpty }
    func chooseStyle(_ style: LyricVisualStyle, locked: Bool) {
        guard (locked ? settings.lockStyle : settings.style) != style else { return }
        if locked { settings.lockStyle = style } else { settings.style = style }
        revision += 1
    }
    func displayLyricProfile(for displayID: String) -> DisplayLyricModeProfile? {
        if let display = DisplayTopology.current().renderDisplays.first(where: { $0.id == displayID }) {
            return settings.displayLyricModeProfile(for: display)
        }
        return settings.effectiveDisplayLyricModeProfile(forSavedID: displayID)
    }
    func updateDisplayLyricProfile(_ displayID: String, _ update: (inout DisplayLyricModeProfile) -> Void) {
        guard var profile = displayLyricProfile(for: displayID) else { return }
        update(&profile)
        if let display = DisplayTopology.current().renderDisplays.first(where: { $0.id == displayID }) { profile.displayName = display.name }
        settings.setDisplayLyricModeProfile(profile, for: displayID)
        revision += 1
    }
    func editDisplayLyricProfile(_ displayID: String) {
        if let display = DisplayTopology.current().renderDisplays.first(where: { $0.id == displayID }) { settings.ensureDisplayLyricModeProfile(for: display) }
        displayLyricModeEditorID = displayID
        navigate(to: .settings, settings: .displays)
    }
    func toggleDisplayLyricMode(_ displayID: String) {
        guard DisplayTopology.current().renderDisplays.contains(where: { $0.id == displayID }) else { return }
        control((music.activeLyricModeDisplayIDs.contains(displayID) ? "stopDisplayLyricMode:" : "startDisplayLyricMode:") + displayID)
    }
    func navigate(to page: BeatsPage, appearance: BeatsAppearanceSection = .overview, settings: BeatsSettingsSection = .overview) {
        let current = BeatsRoute(page: self.page, appearance: appearanceSection, settings: settingsSection)
        let next = BeatsRoute(page: page, appearance: appearance, settings: settings)
        guard current != next else { return }
        history.append(current)
        if history.count > 64 { history.removeFirst(history.count - 64) }
        self.page = page; appearanceSection = appearance; settingsSection = settings
    }
    func goToAncestor(_ ancestor: BeatsRoute) {
        guard route.ancestors.contains(ancestor) else { return }
        if let previous = history.lastIndex(of: ancestor) { history.removeSubrange(previous...) }
        page = ancestor.page; appearanceSection = ancestor.appearance; settingsSection = ancestor.settings
    }
    func goBack() {
        guard let route = history.popLast() else { return }
        page = route.page; appearanceSection = route.appearance; settingsSection = route.settings
    }
    func choosePlacementWallpaper() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.title = "Choose a wallpaper preview"; panel.prompt = "Use preview"
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
        placementWallpaper = image
    }
    private var latestMusic = LumnDashboardModel(title: "Your music. A little more alive.", artist: "Play a song in a connected music app", isConnected: false)
    private var presentedMusic: LumnDashboardModel?
    private(set) var musicSamples = 0
    private(set) var musicPublications = 0
    private var artworkPalette: (NSColor, NSColor, NSColor)?
    private var displayObserver: NSObjectProtocol?
    var previewPalette: (NSColor, NSColor, NSColor) {
        artworkPalette ?? (NSColor(srgbRed: 0.85, green: 0.68, blue: 1, alpha: 1), NSColor(srgbRed: 0.96, green: 0.36, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.38, green: 0.32, blue: 0.54, alpha: 1))
    }
    /// Playback clocks consume the latest sample independently. Position-only
    /// heartbeats must not rebuild settings, menus and the entire theme grid.
    var music: LumnDashboardModel {
        get { latestMusic }
        set {
            musicSamples += 1
            let previous = latestMusic
            let publish = shouldPublish(newValue, previous: previous)
            if publish { objectWillChange.send() }
            latestMusic = newValue
            playerPreviewSource.update(newValue)
            if previous.artwork !== newValue.artwork { artworkPalette = newValue.artwork.flatMap(ArtworkPalette.extract) }
            if publish { presentedMusic = newValue; musicPublications += 1 }
        }
    }
    private func shouldPublish(_ next: LumnDashboardModel, previous: LumnDashboardModel) -> Bool {
        if next.isConnected != previous.isConnected || next.musicSourceID != previous.musicSourceID || next.musicSourceName != previous.musicSourceName
            || next.activeLyricModeDisplayIDs != previous.activeLyricModeDisplayIDs { return true }
        if showsLivePreview && page != .listen && (next.artwork !== previous.artwork || next.trackIdentifier != previous.trackIdentifier || next.paused != previous.paused || next.sourceLabel != previous.sourceLabel) { return true }
        switch page {
        case .settings:
            return ((settingsSection == .setup || settingsSection == .musicApps) && (next.audioStatus != previous.audioStatus || next.musicPlayers != previous.musicPlayers))
                || (settingsSection == .lyricSources && (next.sourceLabel != previous.sourceLabel || next.paused != previous.paused || next.hasImportedLyrics != previous.hasImportedLyrics || next.lyricSources != previous.lyricSources || next.trackIdentifier != previous.trackIdentifier
                    || next.lyricDisplayStatus != previous.lyricDisplayStatus || next.lyricDisplayTiming != previous.lyricDisplayTiming || next.lyricReadingLanguage != previous.lyricReadingLanguage
                    || next.lyricReadingOrigin != previous.lyricReadingOrigin))
        case .browser:
            return next.sourceLabel != previous.sourceLabel
        case .styles, .desktop, .lock, .lighting:
            return next.artwork !== previous.artwork || next.sourceLabel != previous.sourceLabel || next.paused != previous.paused || next.trackIdentifier != previous.trackIdentifier
                || (page == .lock && appearanceSection == .placement && next.lyricLine != previous.lyricLine)
                || (page == .lighting && (next.audioStatus != previous.audioStatus || next.lightColorStatus != previous.lightColorStatus))
        case .listen:
            if next.title != previous.title || next.artist != previous.artist || next.album != previous.album || next.artwork !== previous.artwork
                || next.paused != previous.paused || next.lyricLine != previous.lyricLine || next.sourceLabel != previous.sourceLabel
                || next.trackIdentifier != previous.trackIdentifier || next.lightsEnabled != previous.lightsEnabled
                || abs(next.duration - previous.duration) > 0.05 || next.playbackRate != previous.playbackRate { return true }
            guard let anchor = presentedMusic else { return true }
            let delta = max(0, next.sampledUptime - anchor.sampledUptime)
            let expected = anchor.position + (anchor.isConnected && !anchor.paused ? delta * anchor.playbackRate : 0)
            return abs(expected - next.position) > 0.2
        }
    }
    init(settings: AppSettings, livePresentation: LiveLyricsPresentation, control: @escaping (String) -> Void, audioAccess: @escaping () -> Void,
         setup: @escaping () -> Void, connect: @escaping () -> Void, retry: @escaping () -> Void, importLyrics: @escaping () -> Void, setupAudio: (() -> Void)? = nil, setupMusicApp: ((String) -> Void)? = nil) {
        self.settings = settings; self.showsLivePreview = settings.settingsPreviewEnabled; observedSettingsRevision = settings.presentationRevision; self.livePresentation = livePresentation; self.control = control; self.audioAccess = audioAccess
        self.playerPreviewSource = BeatsPlayerPreviewSource(visibilitySource: livePresentation)
        self.setup = setup; self.connect = connect; self.retry = retry; self.importLyrics = importLyrics
        self.setupAudio = setupAudio ?? audioAccess
        self.setupMusicApp = setupMusicApp ?? { _ in }
        displayObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revision += 1 }
        }
    }
    deinit { if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) } }
    func binding<Value>(_ key: ReferenceWritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(get: { self.settings[keyPath: key] }, set: { self.settings[keyPath: key] = $0; self.revision += 1 })
    }
    func color(_ key: ReferenceWritableKeyPath<AppSettings, NSColor>, locked: Bool) -> Binding<Color> {
        Binding(get: { Color(nsColor: self.settings[keyPath: key]) }, set: {
            if locked { self.settings.lockAutoSync = false } else { self.settings.autoSync = false }
            self.settings[keyPath: key] = NSColor($0); self.revision += 1
        })
    }
}

@MainActor final class MacBeatsWindowController: NSWindowController, NSWindowDelegate {
    let model: MacBeatsViewModel
    private enum FullScreenTransition { case idle, entering, exiting }
    private var fullScreenTransition: FullScreenTransition = .idle
    private var pendingWindowedShow = false
    var isVisible: Bool {
        guard let window, window.isVisible, !window.isMiniaturized else { return false }
        return window.occlusionState.contains(.visible) || (window.isKeyWindow && NSApp.isActive)
    }
    init(settings: AppSettings, livePresentation: LiveLyricsPresentation, control: @escaping (String) -> Void, audioAccess: @escaping () -> Void,
         setup: @escaping () -> Void, connect: @escaping () -> Void, retry: @escaping () -> Void, importLyrics: @escaping () -> Void, setupAudio: (() -> Void)? = nil, previewRefinement: Int = 10, themeArtPass: Int = 0, setupMusicApp: ((String) -> Void)? = nil) {
        model = MacBeatsViewModel(settings: settings, livePresentation: livePresentation, control: control, audioAccess: audioAccess, setup: setup, connect: connect, retry: retry, importLyrics: importLyrics, setupAudio: setupAudio, setupMusicApp: setupMusicApp)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 790), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Mac Beats"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
        window.backgroundColor = settings.appTheme.palette.sidebar
        window.minSize = NSSize(width: 980, height: 700); window.isReleasedWhenClosed = false
        window.isRestorable = false
        super.init(window: window)
        window.delegate = self
        let host = BeatsThemeHostingView(rootView: MacBeatsShell(model: model)
            .environment(\.beatsPreviewRefinement, previewRefinement)
            .environment(\.beatsThemeArtPass, themeArtPass))
        host.themeInputEnabled = { [weak model] in
            model?.page != .listen
        }
        window.contentView = BeatsAppThemeTransitionView(contentView: host, settings: settings)
        synchronizeAppearance()
        window.center(); window.setFrameAutosaveName("MacBeatsMainWindow")
    }
    required init?(coder: NSCoder) { nil }
    func update(_ music: LumnDashboardModel) {
        model.refreshSettingsPresentation(); model.music = music
        synchronizeAppearance()
    }
    private func synchronizeAppearance() {
        let background = model.settings.appTheme.palette.sidebar
        if window?.backgroundColor != background { window?.backgroundColor = background }
        let appearance: NSAppearance?
        if model.settings.appTheme != .original { appearance = NSAppearance(named: model.settings.appTheme.prefersLightInterface ? .aqua : .darkAqua) }
        else {
            switch model.settings.originalAppearance {
            case .system: appearance = nil
            case .light: appearance = NSAppearance(named: .aqua)
            case .dark: appearance = NSAppearance(named: .darkAqua)
            }
        }
        if window?.appearance?.name != appearance?.name { window?.appearance = appearance }
    }
    func show(_ page: BeatsPage? = nil) {
        if let page { model.navigate(to: page) }
        pendingWindowedShow = true
        model.revision += 1; showWindow(nil); window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        completeWindowedShow()
    }
    func dismissForBackground() {
        // A later Space callback must not undo a newer Background action.
        pendingWindowedShow = false
        window?.orderOut(nil)
    }
    /// A hidden full-screen editor retains its Space and auto-hidden title bar.
    /// Reopening explicitly leaves that Space before restoring native controls.
    private func completeWindowedShow() {
        guard pendingWindowedShow, fullScreenTransition == .idle, let window else { return }
        if window.styleMask.contains(.fullScreen) {
            fullScreenTransition = .exiting
            window.toggleFullScreen(nil)
            return
        }
        pendingWindowedShow = false
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = false
        }
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillEnterFullScreen(_ notification: Notification) { fullScreenTransition = .entering }
    func windowDidEnterFullScreen(_ notification: Notification) {
        fullScreenTransition = .idle
        completeWindowedShow()
    }
    func windowWillExitFullScreen(_ notification: Notification) { fullScreenTransition = .exiting }
    func windowDidExitFullScreen(_ notification: Notification) {
        fullScreenTransition = .idle
        completeWindowedShow()
    }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        fullScreenTransition = .idle
        completeWindowedShow()
    }
    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        fullScreenTransition = .idle
        let shouldShow = pendingWindowedShow
        pendingWindowedShow = false
        if shouldShow { window.makeKeyAndOrderFront(nil) }
    }
    func windowWillClose(_ notification: Notification) {
        pendingWindowedShow = false
        // Closing does not finish an in-flight AppKit Space transition. Its
        // terminal callback still owns the gate if the editor reopens quickly.
    }
}

@MainActor private struct MacBeatsShell: View {
    @ObservedObject var model: MacBeatsViewModel
    @BeatsUIState(wrappedValue: [:]) private var listenHeights: [String: CGFloat]
    @BeatsUIState(wrappedValue: false) private var extensionPathCopied: Bool
    private var previewLocked: Bool { model.previewLocked }
    private var appTheme: MacBeatsAppTheme { model.settings.appTheme }
    private var appPalette: BeatsAppPalette { appTheme.palette }
    private var beatsAccent: Color { Color(nsColor: appPalette.accent) }
    private var beatsMuted: Color { Color(nsColor: appPalette.muted) }
    private var originalColorScheme: ColorScheme? {
        guard appTheme == .original else { return appTheme.prefersLightInterface ? .light : .dark }
        switch model.settings.originalAppearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
    var body: some View {
        let _ = MacBeatsUIWork.evaluatedShell()
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Color(nsColor: appPalette.border)).frame(width: 1)
            GeometryReader { geometry in
                let sideBySide = previewRefinement >= 8 && geometry.size.width >= 820
                HStack(alignment: .top, spacing: 0) {
                    if model.page == .listen {
                        listenPage(size: geometry.size)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: BeatsAppLayout.pageGap) {
                                pageHeader
                                if showInspector && !sideBySide { settingsInspector }
                                pageContent
                            }.padding(BeatsAppLayout.pageInset).padding(.top, 16).frame(maxWidth: .infinity, alignment: .leading)
                        }.id("\(model.page.rawValue)|\(model.appearanceSection.rawValue)|\(model.settingsSection.rawValue)")
                    }
                    if showInspector && sideBySide {
                        ScrollView { settingsInspector.padding(BeatsAppLayout.railInset).padding(.top, 20) }
                            .frame(width: BeatsAppLayout.railWidth)
                            .background(Color(nsColor: appPalette.sidebar).opacity(0.28))
                            .overlay(alignment: .leading) { Rectangle().fill(Color(nsColor: appPalette.border).opacity(0.45)).frame(width: 1) }
                            .transition(.opacity)
                    }
                }.background {
                    ZStack {
                        BeatsThemeBackdrop(theme: appTheme, separatesBlueLockForeground: true)
                        BeatsThemeMotionLayer(theme: appTheme, enabled: model.settings.appThemeMotionEnabled)
                        if appTheme == .blueLock {
                            if !model.settings.appThemeMotionEnabled { BeatsBlueLockPuzzleStillLayer() }
                            BeatsBlueLockForegroundLayer()
                        }
                    }.allowsHitTesting(false)
                }
                    .animation(previewRefinement >= 10 && !reduceMotion ? .easeInOut(duration: 0.22) : nil, value: model.showsLivePreview)
            }
        }.overlay { BeatsThemeActivationLayer(enabled: model.settings.appThemeMotionEnabled && appTheme != .original).allowsHitTesting(false).accessibilityHidden(true) }
            .beatsFont(13).foregroundStyle(Color(nsColor: appPalette.text))
            .tint(Color(nsColor: appTheme == .original ? .controlAccentColor : appPalette.accent))
            .environment(\.macBeatsTheme, appTheme)
            .environment(\.beatsNavigationState, { model.page.rawValue + "|" + model.appearanceSection.rawValue + "|" + model.settingsSection.rawValue })
            .buttonStyle(BeatsActionButtonStyle(theme: appTheme))
            .toggleStyle(BeatsSettingsToggleStyle())
            .preferredColorScheme(originalColorScheme)
            .background(BeatsAppWindowAppearance(theme: appTheme, original: model.settings.originalAppearance)
                .frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true))
    }
    @Environment(\.beatsPreviewRefinement) private var previewRefinement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var showInspector: Bool { model.page != .listen && (previewRefinement < 7 || model.showsLivePreview) }
    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: BeatsAppLayout.sectionGap) {
            if model.canGoBack || !model.route.ancestors.isEmpty || (model.page != .listen && previewRefinement >= 7) {
                HStack(alignment: .center, spacing: BeatsAppLayout.rowGap) {
                    if model.canGoBack {
                        Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { model.goBack() } } label: {
                            Label("Back", systemImage: "chevron.left").beatsFont(12, weight: .semibold)
                                .padding(.horizontal, 12).frame(height: BeatsAppLayout.actionHeight)
                                .background(Color(nsColor: appPalette.text).opacity(0.06), in: Capsule())
                        }.buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true)).keyboardShortcut("[", modifiers: .command)
                            .accessibilityLabel("Back").help("Back")
                    }
                    Spacer(minLength: 8)
                    if model.page != .listen && previewRefinement >= 7 {
                        Toggle("Live preview", isOn: $model.showsLivePreview)
                            .toggleStyle(.checkbox).beatsFont(11).fixedSize()
                            .frame(minHeight: BeatsAppLayout.actionHeight)
                            .accessibilityIdentifier("settings-live-preview-toggle")
                            .help("Show changes alongside your settings")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if !model.route.ancestors.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(model.route.ancestors.enumerated()), id: \.offset) { _, route in
                            Button(route.title) { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { model.goToAncestor(route) } }
                                .buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true)).foregroundStyle(beatsAccent)
                                .accessibilityIdentifier("settings-breadcrumb-\(route.title)")
                            Image(systemName: "chevron.right").beatsFont(8, weight: .semibold).foregroundStyle(beatsMuted)
                        }
                        Text(model.route.title).foregroundStyle(beatsMuted).lineLimit(1)
                    }.beatsFont(11)
                }
                Text(model.route.title).beatsFont(32, weight: appTheme.design.headingWeight, heading: true).tracking(appTheme.design.headingTracking)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle).beatsFont(13).foregroundStyle(beatsMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    @ViewBuilder private var pageContent: some View {
                    switch model.page {
                    case .listen: listenDashboard(size: NSSize(width: 900, height: 700))
                    case .styles: studio
                    case .desktop: appearance(locked: false)
                    case .lock: appearance(locked: true)
                    case .lighting: lighting
                    case .browser: browser
                    case .settings: general
                    }
    }
    private var inspectorLocked: Bool { model.page == .lock || (model.page == .styles && model.previewLocked) }
    private var inspectorImmersive: Bool { model.page == .lock && [.lyricMode, .wallpapers].contains(model.appearanceSection) }
    private var inspectorHasLyrics: Bool {
        model.page != .settings || [.lyricSources, .automaticSources, .playback].contains(model.settingsSection)
            || (model.settingsSection == .displays && model.displayLyricModeEditorID != nil)
    }
    private var inspectorFacts: [(String, String)] {
        let s = model.settings
        switch model.page {
        case .styles:
            let style = inspectorLocked ? s.lockStyle : s.style
            let facts = [("Editing", inspectorLocked ? "Lock Screen" : "Desktop"), ("Style", style.rawValue)]
            return facts
        case .desktop: return [("Lyrics", s.alwaysVisible ? "On" : "Off"), ("Style", s.style.rawValue), ("Colors", s.autoSync ? "Album artwork" : "Custom"), ("Text size", "\(Int(s.fontScale * 100))%")]
        case .lock:
            if inspectorImmersive {
                let resolved = s.resolveWallpaper(style: s.lockStyle, manual: s.lyricModeWallpaper, manualURL: s.lyricModeWallpaperURL,
                    manualVariant: s.lyricModeWallpaperDesignVariant, follows: s.lyricModeWallpaperFollowsStyle)
                let name = resolved.wallpaper.sceneStyle.map { LyricSceneWallpaper.variantName(for: $0, designVariant: resolved.designVariant) }
                    ?? (resolved.wallpaper == .custom ? (resolved.url?.deletingPathExtension().lastPathComponent ?? "Custom image") : resolved.wallpaper.rawValue)
                return [("Style", s.lockStyle.rawValue), ("Wallpaper", name), ("Clock", s.lyricModeClockStyle.rawValue)]
            }
            return [("Lyrics", s.lockLyricsEnabled ? "While playing" : "Off"), ("Style", s.lockStyle.rawValue), ("Player", s.lockControlsHidden ? "Hidden" : s.lockControlsCollapsed ? "Compact" : "Expanded"), ("Area", s.lockCustomRegionEnabled ? "Custom" : "Full display")]
        case .lighting:
            var facts = [("Lights", s.ambientEnabled ? (model.previewContent == .demo ? "Demo preview" : model.music.paused ? "Paused · off" : "On") : "Off"), ("Style", s.ambientMode.rawValue)]
            if let pattern = s.ambientMode.fixedVersion { facts.append(("Pattern", pattern.title(for: s.ambientMode))) }
            facts.append(("Colors", s.lightColorSource.title))
            facts.append(contentsOf: [("Desktop", s.ambientAlwaysVisible ? "On" : "Off"), ("Lock screen", s.lockLightsEnabled ? "On" : "Off")])
            return facts
        case .browser: return [("Lyrics tab", s.browserLyricsMode == "default" ? "YouTube default" : "Mac Beats"), ("Style", s.browserLyricsStyle.rawValue)]
        case .settings:
            switch model.settingsSection {
            case .lyricSources, .automaticSources, .playback:
                return [("Preference", s.lyricSourcePolicy.title), ("Writing", s.lyricTextMode.title),
                        ("Original timing", model.music.lyricSources.selectedTiming?.label ?? "No timeline"),
                        ("Displayed timing", model.music.lyricDisplayTiming ?? "No timeline"),
                        ("Offset", String(format: "%+.2f s", s.timingOffset))]
            case .musicApps: return [("Active player", model.music.isConnected ? model.music.musicSourceName : "Waiting"), ("Preference", AppSettings.musicAppPreferenceLabel(s.musicAppPreference))]
            case .setup: return [("Music app", model.music.isConnected ? model.music.musicSourceName : "Waiting"), ("Audio", model.music.audioStatus.isEmpty ? "Waiting for music" : model.music.audioStatus)]
            case .displays:
                if let id = model.displayLyricModeEditorID, let profile = model.displayLyricProfile(for: id) {
                    return [("Display", profile.displayName), ("Style", profile.style.rawValue), ("Wallpaper", profile.wallpaper.rawValue),
                            ("Clock", profile.clockStyle.rawValue), ("Lyric Mode", model.music.activeLyricModeDisplayIDs.contains(id) ? "Active" : "Off")]
                }
                return [("Connected displays", "\(DisplayTopology.current().renderDisplays.count)"), ("Lyric Mode", "\(model.music.activeLyricModeDisplayIDs.count) active"), ("Desktop lyrics", s.displayRouting.desktop.mode.rawValue)]
            case .appAppearance:
                var facts = [("Theme", appTheme.rawValue), ("Design", appTheme.design.name)]
                if appTheme == .blueLock { facts.append(("Artwork", "Portrait sketch")); facts.append(("Puzzles", "Ego drift")) }
                if appTheme == .spiderman { facts.append(("Sidebar web", "Snap")) }
                if appTheme == .haikyuu { facts.append(("Sidebar spike", "Whip spike")) }
                return facts
            default: return [("Theme", appTheme.rawValue), ("Design", appTheme.design.name)]
            }
        case .listen: return []
        }
    }
    private var inspectorDetail: String {
        if model.page == .settings && model.settingsSection == .displays && model.displayLyricModeEditorID != nil { return "This display’s full-screen scene. Changes apply immediately; drag the clock to move it." }
        if inspectorImmersive { return "Drag the clock here. Lyric Mode uses your lock-screen style and a temporary wallpaper." }
        if model.page == .browser { return "Native style preview. Chrome lays out the same style within the available Lyrics tab area." }
        if model.page == .lock && model.appearanceSection == .controls { return "The actual player design, enlarged for preview. Use Now Playing to control your song." }
        if model.page == .lock { return "Display proportions and your lyric area. This uses your wallpaper preview; macOS sign-in controls are not simulated." }
        if model.page == .settings && !inspectorHasLyrics { return "Changes apply immediately. The preview follows app themes and menu changes too." }
        return model.previewContent == .demo ? "Original demo words. Choose Live song to follow your music app." : model.music.sourceLabel
    }
    private var settingsInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            if inspectorHasLyrics && model.page != .browser && !(model.page == .lock && model.appearanceSection == .controls) && previewRefinement >= 6 {
                Picker("Preview content", selection: $model.previewContent) {
                    ForEach(BeatsPreviewContent.allCases, id: \.rawValue) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("settings-preview-content")
            }
            BeatsInspectorFrame(title: inspectorImmersive ? "Lyric Mode" : model.route.title, detail: inspectorDetail, facts: inspectorFacts) {
                inspectorScene
            }
        }.accessibilityIdentifier("settings-preview-inspector")
    }
    @ViewBuilder private var inspectorScene: some View {
        if model.page == .settings && model.settingsSection == .displays {
            if let id = model.displayLyricModeEditorID { BeatsDisplayLyricProfilePreview(model: model, displayID: id).frame(height: 240) }
            else { BeatsDisplaySettingsPreview(routing: model.settings.displayRouting) }
        } else if !inspectorHasLyrics {
            BeatsThemeMiniature(theme: appTheme)
        } else if model.page == .browser && model.settings.browserLyricsMode == "default" {
            VStack(spacing: 12) {
                Image(systemName: "play.rectangle").beatsFont(32, heading: true)
                Text("YouTube default").beatsFont(14, weight: .semibold)
                Text("YouTube Music supplies this view.").beatsFont(11).foregroundStyle(beatsMuted)
            }.frame(maxWidth: .infinity).frame(height: 210).background(.black.opacity(0.3))
        } else if model.page == .lock && model.appearanceSection == .controls {
            playerSettingsPreview
        } else if model.page == .lock || model.page == .desktop {
            screenSettingsPreview
        } else {
            livePreview(locked: inspectorLocked, includeLighting: model.page == .lighting,
                        styleOverride: model.page == .browser ? model.settings.browserLyricsStyle : nil)
                .frame(height: 210)
        }
    }
    private var playerSettingsPreview: some View {
        let s = model.settings, p = s.appearance(forLocked: true)
        let colors = p.autoSync ? previewPalette : (p.primary, p.highlight, p.secondary)
        return BeatsPlayerSettingsPreview(presentation: .init(model: s.lockPlayer ? model.music : nil,
            theme: .init(style: p.style, primary: colors.0, accent: colors.1, secondary: colors.2),
            collapsed: s.lockControlsCollapsed || !s.lockPlayer, hidden: s.lockControlsHidden,
            showsStylePicker: s.lockStyleButton, positionSampledUptime: model.music.sampledUptime,
            playbackRate: model.music.playbackRate, trackIdentifier: model.music.trackIdentifier,
            textMode: s.lyricTextMode, readingOrigin: model.music.lyricReadingOrigin,
            readingStatus: model.music.lyricDisplayStatus), source: model.playerPreviewSource)
            .frame(height: 265)
    }
    private var screenSettingsPreview: some View {
        let locked = inspectorLocked, s = model.settings, p = s.appearance(forLocked: locked)
        let colors = p.autoSync ? previewPalette : (p.primary, p.highlight, p.secondary)
        let resolved = s.resolveWallpaper(style: p.style, manual: s.lyricModeWallpaper, manualURL: s.lyricModeWallpaperURL,
            manualVariant: s.lyricModeWallpaperDesignVariant, follows: s.lyricModeWallpaperFollowsStyle)
        let presentation = LyricModePresentation(clockStyle: s.lyricModeClockStyle, clockPosition: s.lyricModeClockPosition,
            wallpaper: resolved.wallpaper, wallpaperURL: resolved.url, wallpaperDesignVariant: resolved.designVariant)
        return BeatsModePreview(presentation: presentation,
            theme: LockControlsTheme(style: p.style, primary: colors.0, accent: colors.1, secondary: colors.2),
            artwork: model.music.artwork, source: model.livePresentation, appearance: p,
            clockPositionChanged: { s.lyricModeClockPosition = $0; model.revision += 1 },
            immersive: inspectorImmersive, wallpaper: model.placementWallpaper,
            showsLyrics: locked ? s.lockLyricsEnabled : s.alwaysVisible,
            region: locked && s.lockCustomRegionEnabled ? s.lockLyricsRegion.rect : nil,
            live: model.previewContent == .live, controlsCollapsed: s.lockControlsCollapsed, controlsHidden: s.lockControlsHidden).frame(height: 220)
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                BeatsBrandMark(theme: appTheme).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) { Text("Mac Beats").beatsFont(18, weight: .bold, heading: true); Text("FEEL EVERY WORD").beatsFont(8, weight: .semibold).tracking(1.6).foregroundStyle(beatsMuted) }
            }.padding(.top, 33).padding(.bottom, 10)
            VStack(alignment: .leading, spacing: 18) {
                sidebarGroup("LISTEN", pages: [.listen, .styles])
                sidebarGroup("CUSTOMIZE", pages: [.desktop, .lock, .lighting])
                sidebarGroup("APP", pages: [.settings])
            }
            Spacer()
            VStack(alignment: .leading, spacing: 8) {
                Text("Made by").beatsFont(11, weight: .medium)
                Link("github:kanha-dev", destination: URL(string: "https://github.com/kanha-dev")!).beatsFont(11).foregroundStyle(beatsAccent)
            }.padding(.horizontal, 11)
            appThemeMenu
            Button { model.navigate(to: .settings, settings: .setup) } label: {
                HStack(spacing: 6) { Image(systemName: "checkmark.circle"); BeatsSidebarTitle("Setup"); Spacer(minLength: 0) }
                    .padding(.leading, 11).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
                .buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true))
                .beatsNavigationFeedback(.sidebar, eligible: { !(model.page == .settings && model.settingsSection == .setup) })
                .foregroundStyle(beatsMuted).beatsFont(12)
        }.padding(.horizontal, 16).frame(width: BeatsAppLayout.sidebarWidth).background(BeatsSidebarSurface(theme: appTheme))
            .background(BeatsWorkspaceBoundary(identifier: "workspace-navigation-boundary"))
    }
    private var appThemeMenu: some View {
        Button { model.navigate(to: .settings, settings: .appAppearance) } label: {
            HStack(spacing: 9) {
                BeatsBrandMark(theme: appTheme).frame(width: 17, height: 17)
                VStack(alignment: .leading, spacing: 2) {
                    BeatsSidebarTitle("App theme").beatsFont(10, weight: .medium).foregroundStyle(beatsMuted)
                    BeatsSidebarTitle(appTheme.rawValue).beatsFont(11, weight: .semibold).foregroundStyle(Color(nsColor: appPalette.text))
                }
                Spacer(); Image(systemName: "chevron.right").beatsFont(9).foregroundStyle(beatsMuted)
            }.padding(12).frame(maxWidth: .infinity).background(Color(nsColor: appPalette.selected), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true))
            .beatsNavigationFeedback(.sidebarFooter, eligible: { !(model.page == .settings && model.settingsSection == .appAppearance) })
            .accessibilityLabel("App appearance, \(appTheme.rawValue) theme")
            .accessibilityIdentifier("app-appearance-settings").help("Choose an app theme")
    }
    private func sidebarGroup(_ name: String, pages: [BeatsPage]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).beatsFont(10, weight: .semibold).tracking(0.8).foregroundStyle(beatsMuted).padding(.leading, 12).padding(.bottom, 5)
            ForEach(pages) { page in
                let selected = model.page == page || (page == .settings && model.page == .browser)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        model.navigate(to: page)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: page.symbol).frame(width: 18)
                        BeatsSidebarTitle(page.rawValue).lineLimit(1).layoutPriority(1)
                        Spacer(minLength: 2)
                        if selected { Circle().fill(beatsAccent).frame(width: 4, height: 4) }
                    }.beatsFont(13, weight: selected ? .semibold : .regular)
                        .padding(.horizontal, 11).padding(.vertical, 10)
                        .foregroundStyle(selected ? Color(nsColor: appPalette.text) : beatsMuted)
                        .modifier(BeatsThemeNavigationModifier(theme: appTheme, selected: selected))
                }.buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true))
                    .beatsNavigationFeedback(.sidebar, eligible: { !(model.page == page || (page == .settings && model.page == .browser)) })
            }
        }
    }
    private var subtitle: String {
        switch model.page {
        case .listen: return "Lyrics you can feel. Light that follows the music."
        case .styles: return "Choose a look. Preview it with your song."
        case .desktop: return "Your everyday scene, independent of the lock screen."
        case .lock: return "A different mood when the Mac is locked."
        case .lighting: return "Let the beat travel around your screen."
        case .browser: return "Bring Mac Beats into YouTube Music’s Lyrics tab."
        case .settings:
            switch model.settingsSection {
            case .overview: return "Your music, appearance and setup."
            case .musicApps: return "Choose which player Mac Beats follows."
            case .lyricSources: return "Choose how your lyrics follow the music."
            case .automaticSources: return "Recording evidence decides the timeline for each song."
            case .appAppearance: return "Choose the atmosphere of the Mac Beats app."
            case .playback: return "Keep your song, lyrics and playback clock together."
            case .displays: return "Route desktop lyrics, lock-screen lyrics and light independently."
            case .setup: return "Connect your music, allow beat sync and choose your screens."
            case .about: return "Version, local data and app information."
            }
        }
    }
    private func listenPage(size: CGSize) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BeatsAppLayout.pageGap) {
                pageHeader.measureListenHeight("header")
                listenDashboard(size: size)
            }.padding(BeatsAppLayout.pageInset).padding(.top, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.id("now-playing-dashboard")
            .onPreferenceChange(BeatsListenHeightKey.self) { values in
                var next = listenHeights
                for (key, value) in values where abs((next[key] ?? 0) - value) > 0.5 { next[key] = value }
                if next != listenHeights { listenHeights = next }
            }
    }
    private func listenDashboard(size: CGSize) -> some View {
        let width = max(0, size.width - BeatsAppLayout.pageInset * 2)
        let compact = width < 900
        // Measure only the non-growing rows. The scene receives the remaining
        // viewport height, while small windows retain ordinary vertical scrolling.
        let fixed = (listenHeights["header"] ?? 100) + (listenHeights["music"] ?? 185)
            + (listenHeights["links"] ?? 64) + BeatsAppLayout.pageInset * 2 + 16
            + BeatsAppLayout.pageGap * 3 + BeatsAppLayout.cardInset * 2 + (listenHeights["sceneHeader"] ?? 32) + 12
        let sceneHeight = max(220, size.height - fixed)
        return VStack(spacing: BeatsAppLayout.pageGap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    artwork.frame(width: compact ? 72 : 88, height: compact ? 72 : 88)
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.music.title).beatsFont(21, weight: .semibold).lineLimit(2)
                        Text(model.music.artist).foregroundStyle(beatsMuted).beatsFont(12).lineLimit(1)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                Label(model.music.musicSourceName, systemImage: "music.note").fixedSize()
                                Text("·").foregroundStyle(beatsMuted)
                                Text(model.music.sourceLabel).lineLimit(1)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Label(model.music.musicSourceName, systemImage: "music.note")
                                Text(model.music.sourceLabel).lineLimit(2)
                            }
                        }.beatsFont(10, weight: .medium).foregroundStyle(beatsAccent)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if !compact { listeningControls }
                }
                HStack(spacing: 16) {
                    if compact { listeningControls }
                    BeatsSongProgress(model: model.music, accent: appPalette.accent, control: model.control, visibilitySource: model.livePresentation)
                        .frame(height: 45).accessibilityIdentifier("mac-beats-song-progress")
                }
            }.padding(BeatsAppLayout.cardInset).frame(maxWidth: .infinity, alignment: .leading).beatsCard()
                .measureListenHeight("music")
                .background(BeatsWorkspaceBoundary(identifier: "now-playing-transport-boundary"))
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { listenSceneTitle; Spacer(minLength: 8); listenSceneActions }
                    VStack(alignment: .leading, spacing: 10) { listenSceneTitle; HStack { listenSceneActions; Spacer(minLength: 0) } }
                }.measureListenHeight("sceneHeader")
                livePreview(locked: false, expandsCanvas: true).frame(height: sceneHeight)
            }.padding(BeatsAppLayout.cardInset).modifier(BeatsThemeSceneCardModifier()).background(BeatsWorkspaceBoundary(identifier: "now-playing-scene"))
            HStack(spacing: BeatsAppLayout.rowGap) {
                metric("Desktop", model.settings.alwaysVisible ? model.settings.style.rawValue : "Hidden", "display") { model.navigate(to: .desktop) }
                metric("Lock screen", model.settings.lockLyricsEnabled ? model.settings.lockStyle.rawValue : "Hidden", "lock.rectangle") { model.navigate(to: .lock) }
                metric("Lighting", model.settings.ambientEnabled ? model.settings.ambientMode.rawValue : "Off", "sparkles") { model.navigate(to: .lighting) }
            }.measureListenHeight("links")
        }
    }
    private var listenSceneTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("YOUR SCENE").beatsFont(10, weight: .bold).tracking(1.8)
            Text(model.lyricsPreviewHeader(live: true)).beatsFont(8, weight: .medium).tracking(1.1).lineLimit(1)
        }.foregroundStyle(Color(nsColor: appTheme.sceneInk?.muted ?? appPalette.muted)).fixedSize(horizontal: true, vertical: false)
    }
    private var listenSceneActions: some View {
        HStack(spacing: 8) {
            Button { model.navigate(to: .styles) } label: {
                Label("Edit style", systemImage: "chevron.right").beatsFont(11, weight: .semibold)
                    .padding(.horizontal, 12).frame(height: 32)
                    .foregroundStyle(Color(nsColor: appTheme.sceneInk?.text ?? appPalette.text))
                    .background(Color(nsColor: appTheme.sceneInk?.text ?? appPalette.text).opacity(0.06), in: Capsule())
            }.buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true)).accessibilityIdentifier("now-playing-edit-style")
            BeatsDisplayLyricModeLaunchButton(model: model)
        }.fixedSize(horizontal: true, vertical: false)
    }
    private var listeningControls: some View {
        HStack(spacing: 8) {
            control("backward.fill", "previous", "Previous track")
            control(model.music.paused ? "play.fill" : "pause.fill", "playPause", "Play or pause", large: true)
            control("forward.fill", "next", "Next track")
            Button { model.control("openMusicApp") } label: {
                Image(systemName: "arrow.up.right").beatsFont(13, weight: .semibold)
                    .frame(width: 32, height: 36).contentShape(Rectangle())
            }.buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true)).help("Open " + model.music.musicSourceName)
        }.fixedSize(horizontal: true, vertical: false)
    }
    @ViewBuilder private var artwork: some View {
        if let image = model.music.artwork { Image(nsImage: image).resizable().scaledToFill() }
        else { ZStack { LinearGradient(colors: [Color.pink.opacity(0.5), beatsAccent.opacity(0.4), Color.blue.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing); Image(systemName: "waveform").beatsFont(48, weight: .medium).foregroundStyle(.white.opacity(0.75)) } }
    }
    private func control(_ symbol: String, _ action: String, _ label: String, large: Bool = false) -> some View {
        Button { model.control(action) } label: { Image(systemName: symbol).font(.system(size: large ? 19 : 15, weight: .semibold)).frame(width: large ? 48 : 36, height: large ? 48 : 36).foregroundStyle(Color(nsColor: large ? appPalette.onAccent : appPalette.text)).background(large ? beatsAccent : .clear, in: Circle()).contentShape(Circle()) }
            .buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true)).help(label).accessibilityLabel(label).disabled(!model.music.isConnected)
    }
    private func metric(_ name: String, _ value: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(beatsAccent).frame(width: BeatsAppLayout.iconSide, height: BeatsAppLayout.iconSide)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).foregroundStyle(beatsMuted).beatsFont(10)
                    Text(value).beatsFont(12, weight: .medium).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").beatsFont(8, weight: .semibold).foregroundStyle(beatsMuted)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).modifier(BeatsThemeCardModifier(matte: true))
        }.buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true))
            .background(BeatsWorkspaceBoundary(identifier: "now-playing-shortcut-\(name)"))
    }
    private var studio: some View {
        VStack(alignment: .leading, spacing: 20) {
            Picker("Customize", selection: $model.previewLocked) { Text("Desktop").tag(false); Text("Lock Screen").tag(true) }
                .pickerStyle(.segmented).labelsHidden().frame(width: 270).accessibilityLabel("Customize")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(LyricVisualStyle.allCases, id: \.rawValue) { style in
                    let selected = (previewLocked ? model.settings.lockStyle : model.settings.style) == style
                    HStack(spacing: 13) {
                            Image(systemName: styleIcon(style)).font(.system(size: 22)).foregroundStyle(selected ? beatsAccent : Color(nsColor: appPalette.muted)).frame(width: 42, height: 48)
                            VStack(alignment: .leading, spacing: 5) { Text(style.rawValue).beatsFont(14, weight: .semibold); Text(styleCaption(style)).beatsFont(10).foregroundStyle(beatsMuted) }
                            Spacer(); if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(beatsAccent) }
                    }.padding(14).background(selected ? beatsAccent.opacity(0.10) : Color(nsColor: appPalette.text).opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? beatsAccent.opacity(0.55) : Color(nsColor: appPalette.border), lineWidth: 1))
                        .overlay(BeatsSelectionControl(identifier: "lyric-style-choice-\(style.rendererIndex)",
                            label: "\(style.rawValue) for \(previewLocked ? "lock screen" : "desktop")", selected: selected,
                            help: styleCaption(style)) { model.chooseStyle(style, locked: previewLocked) }.allowsWindowActivationEvents())
                }
            }

        }
    }
    private func appearance(locked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            switch model.appearanceSection {
            case .overview:
                group("Visibility", caption: locked ? "Lyrics appear while music is playing. Choose your lock-screen look in Styles." : "Choose your desktop look in Styles.") {
                    Toggle(locked ? "Show lyrics on lock screen" : "Show lyrics while unlocked", isOn: model.binding(locked ? \.lockLyricsEnabled : \.alwaysVisible))
                }
                destination("Text & motion", detail: "Font, size, opacity and animation", symbol: "textformat.size") { model.navigate(to: locked ? .lock : .desktop, appearance: .typography) }
                destination("Colors", detail: "Album colors and your own palette", symbol: "paintpalette") { model.navigate(to: locked ? .lock : .desktop, appearance: .palette) }
                if locked { destination("Position", detail: "Move and resize lyrics around your wallpaper", symbol: "viewfinder") { model.navigate(to: .lock, appearance: .placement) }
                    destination("Lyric Mode", detail: "Painted wallpaper, clock style and clock position", symbol: "clock") { model.navigate(to: .lock, appearance: .lyricMode) }
                    destination("Player", detail: "Show, hide or collapse lock-screen controls", symbol: "slider.horizontal.3") { model.navigate(to: .lock, appearance: .controls) } }
            case .typography:
                group("Text & motion", caption: "Choose the size and feel of your lyrics.") {
                    BeatsPreferenceGallery(label: "Typeface", selection: model.binding(locked ? \.lockFontName : \.fontName), choices: typefaceChoices)
                    valueSlider("Text size", value: model.binding(locked ? \.lockFontScale : \.fontScale), range: 0.45...1.8, format: "%.0f%%", multiplier: 100)
                    valueSlider("Opacity", value: model.binding(locked ? \.lockLyricsOpacity : \.lyricsOpacity), range: 0.2...1, format: "%.0f%%", multiplier: 100)
                    valueSlider("Motion", value: model.binding(locked ? \.lockAnimationIntensity : \.animationIntensity), range: 0...1.6, format: "%.0f%%", multiplier: 100)
                }
            case .palette:
                group("Colors", caption: "Follow the album artwork or choose your own colors.") {
                    Toggle("Use colors from album artwork", isOn: model.binding(locked ? \.lockAutoSync : \.autoSync))
                    HStack(spacing: 8) {
                        ForEach(0..<3) { index in
                            let colors = [previewPalette.0, previewPalette.1, previewPalette.2]
                            Circle().fill(Color(nsColor: colors[index])).frame(width: 18, height: 18)
                        }
                        Text(model.music.artwork == nil ? "Album colors appear when artwork is available" : "Current album palette").beatsFont(10).foregroundStyle(beatsMuted)
                    }
                    HStack(spacing: 20) {
                        ColorPicker("Text", selection: model.color(locked ? \.lockPrimary : \.primary, locked: locked), supportsOpacity: false)
                        ColorPicker("Accent", selection: model.color(locked ? \.lockHighlight : \.highlight, locked: locked), supportsOpacity: false)
                        ColorPicker("Secondary", selection: model.color(locked ? \.lockSecondary : \.secondary, locked: locked), supportsOpacity: false)
                    }
                    Toggle("Dark listening backdrop", isOn: model.binding(locked ? \.lockDarkListeningBackdrop : \.darkListeningBackdrop))
                }
            case .placement:
                placement
            case .lyricMode:
                lyricModeSettings
            case .wallpapers:
                wallpaperStudio
            case .controls:
                group("Lock-screen player", caption: "Hide or collapse the player. A small Show controls button stays available to bring it back.") {
                    Toggle("Show lock-screen controls", isOn: Binding(get: { !model.settings.lockControlsHidden }, set: { model.settings.lockControlsHidden = !$0; model.revision += 1 }))
                    Toggle("Compact controls", isOn: model.binding(\.lockControlsCollapsed)).disabled(model.settings.lockControlsHidden)
                    Toggle("Include music controls", isOn: model.binding(\.lockPlayer))
                    Toggle("Include style selector", isOn: model.binding(\.lockStyleButton))
                }
            }
        }
    }
    private var placement: some View {
        group("Lyric placement", caption: "Drag the area or its corners. More space reveals more lyric context while keeping your text size. The selected area applies to the wallpaper view; Lyric Mode uses the full display.") {
            Toggle("Use a custom lyric area", isOn: model.binding(\.lockCustomRegionEnabled))
            BeatsPlacementEditor(region: model.settings.lockLyricsRegion, wallpaper: model.placementWallpaper,
                lyricLine: model.music.lyricLine, context: placementContext.lines, activeLine: placementContext.active,
                fontScale: model.settings.lockFontScale) { region in
                    model.settings.lockCustomRegionEnabled = true
                    model.settings.lockLyricsRegion = region; model.revision += 1
                }.frame(height: 250).clipShape(RoundedRectangle(cornerRadius: 14)).frame(maxWidth: .infinity)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    placementPresets
                    Spacer(minLength: 8)
                    Button("Choose wallpaper preview…", action: model.choosePlacementWallpaper)
                }
                VStack(alignment: .leading, spacing: BeatsAppLayout.rowGap) {
                    HStack(spacing: 8) { placementPresets }
                    Button("Choose wallpaper preview…", action: model.choosePlacementWallpaper)
                }
            }
            regionSlider("Left", field: \.x, range: 0...1)
            regionSlider("Bottom", field: \.y, range: 0...1)
            regionSlider("Width", field: \.width, range: 0.12...1)
            regionSlider("Height", field: \.height, range: 0.10...1)
            valueSlider("Text size", value: model.binding(\.lockFontScale), range: 0.45...1.8, format: "%.0f%%", multiplier: 100)
            HStack {
                Text("Leave room for the clock and sign-in controls. Wallpaper preview stays local and never changes your wallpaper.").beatsFont(11).foregroundStyle(beatsMuted)
                Spacer()
                Button("Reset placement") { model.settings.lockCustomRegionEnabled = false; model.settings.lockLyricsRegion = .init(); model.revision += 1 }
            }
        }
    }
    @ViewBuilder private var placementPresets: some View {
        Button("Left") { setRegion(.init(x: 0.03, y: 0.28, width: 0.47, height: 0.48)) }
        Button("Center") { setRegion(.init()) }
        Button("Right") { setRegion(.init(x: 0.50, y: 0.28, width: 0.47, height: 0.48)) }
        Button("Lower") { setRegion(.init(x: 0.10, y: 0.13, width: 0.80, height: 0.40)) }
    }
    private var placementContext: (lines: [String], active: Int) {
        guard let frame = model.livePresentation.frame else { return (model.music.lyricLine.map { [$0] } ?? [], 0) }
        guard let state = frame.sample(at: ProcessInfo.processInfo.systemUptime),
              state.words.indices.contains(state.activeIndex) else { return ([], 0) }
        var ids: [Int] = [], grouped: [Int: [String]] = [:]
        for word in state.words { if grouped[word.lineID] == nil { ids.append(word.lineID) }; grouped[word.lineID, default: []].append(word.text) }
        guard let active = ids.firstIndex(of: state.words[state.activeIndex].lineID) else { return ([], 0) }
        let start = max(0, active - 12), end = min(ids.count, active + 13)
        return (ids[start..<end].map { grouped[$0, default: []].joined(separator: " ") }, active - start)
    }
    private var lyricModeSettings: some View {
        let p = model.settings.appearance(forLocked: true)
        let colors = p.autoSync ? previewPalette : (p.primary, p.highlight, p.secondary)
        return VStack(alignment: .leading, spacing: 20) {
            Text("Lyric Mode uses your lock-screen lyric style. Turn on Live preview to see the full composition and drag the clock.")
                .beatsFont(11).foregroundStyle(beatsMuted)
            destination("Wallpapers", detail: "Match lyric styles, browse artwork and add your own images", symbol: "photo.on.rectangle") { model.navigate(to: .lock, appearance: .wallpapers) }
            group("Clock", caption: "Choose a face or match your lock-screen lyrics. Every tile shows the actual clock design.") {
                BeatsClockGallery(selection: model.binding(\.lyricModeClockStyle),
                    lyricTheme: LockControlsTheme(style: p.style, primary: colors.0, accent: colors.1, secondary: colors.2)).frame(height: 330)
                clockPositionSlider("Horizontal position", horizontal: true)
                clockPositionSlider("Vertical position", horizontal: false)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { clockPresets; Spacer(minLength: 8); resetClockPosition }
                    VStack(alignment: .leading, spacing: BeatsAppLayout.rowGap) {
                        HStack(spacing: 8) { clockPresets }
                        resetClockPosition
                    }
                }
            }
            group("Text size", caption: "The style follows Lock Screen. More available area fits more words; text size is controlled separately.") {
                valueSlider("Text size", value: model.binding(\.lockFontScale), range: 0.45...1.8, format: "%.0f%%", multiplier: 100)
            }
        }
    }
    private var wallpaperStudio: some View {
        let s = model.settings
        return group("Wallpapers", caption: "Complementary scenes keep the center clear for your lyrics. Your system wallpaper stays unchanged.") {
            BeatsWallpaperStudio(settings: s, artwork: model.music.artwork, lyricStyle: s.lockStyle,
                followsStyle: Binding(get: { s.lyricModeWallpaperFollowsStyle }, set: { value in
                    s.lyricModeWallpaperFollowsStyle = value; model.revision += 1
                }), manual: .init(scopeID: "lock", read: { (s.lyricModeWallpaper, s.lyricModeWallpaperPath, s.lyricModeCustomImageURL) },
                    selectWallpaper: { s.lyricModeWallpaper = $0 }, selectImage: { s.selectLyricModeImage($0, bookmark: WallpaperLibraryFiles.bookmark($0)) },
                    lyricStyle: { s.lockStyle }, designVariant: { s.lyricModeWallpaperDesignVariant }, selectDesign: { s.lyricModeWallpaper = $0; s.lyricModeWallpaperDesignVariant = $1 }),
                onChange: { model.revision += 1 })
        }
    }
    @ViewBuilder private var clockPresets: some View {
        Button("Top left") { setClockPosition(.init(x: 0.18, y: 0.84)) }
        Button("Top center") { setClockPosition(.init(x: 0.50, y: 0.86)) }
        Button("Lower left") { setClockPosition(.init(x: 0.18, y: 0.34)) }
    }
    private var resetClockPosition: some View {
        Button("Reset") { model.settings.lyricModeClockStyle = .automatic; setClockPosition(.init(x: 0.18, y: 0.84)) }
    }
    private func setClockPosition(_ point: NSPoint) { model.settings.lyricModeClockPosition = point; model.revision += 1 }
    private func clockPositionSlider(_ title: String, horizontal: Bool) -> some View {
        valueSlider(title, value: Binding(get: { horizontal ? model.settings.lyricModeClockPosition.x : model.settings.lyricModeClockPosition.y }, set: { value in
            var point = model.settings.lyricModeClockPosition; if horizontal { point.x = value } else { point.y = value }; setClockPosition(point)
        }), range: 0...1, format: "%.0f%%", multiplier: 100)
    }
    private func setRegion(_ value: LockLyricsRegion) {
        model.settings.lockCustomRegionEnabled = true; model.settings.lockLyricsRegion = value; model.revision += 1
    }
    private func regionSlider(_ title: String, field: WritableKeyPath<LockLyricsRegion, Double>, range: ClosedRange<Double>) -> some View {
        valueSlider(title, value: Binding(get: { model.settings.lockLyricsRegion[keyPath: field] }, set: { value in
            var region = model.settings.lockLyricsRegion; region[keyPath: field] = value; setRegion(region)
        }), range: range, format: "%.0f%%", multiplier: 100)
    }
    private func destination(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.easeInOut(duration: 0.18), action) }) {
            HStack(spacing: BeatsAppLayout.rowGap) {
                Image(systemName: symbol).beatsFont(19, heading: true).foregroundStyle(beatsAccent)
                    .frame(width: BeatsAppLayout.iconSide, height: BeatsAppLayout.actionHeight)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).beatsFont(14, weight: .semibold)
                    Text(detail).beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").beatsFont(11, weight: .semibold).foregroundStyle(beatsMuted).frame(width: 12)
            }.padding(BeatsAppLayout.cardInset).frame(maxWidth: .infinity, alignment: .leading).beatsCard()
        }.buttonStyle(BeatsActionButtonStyle(theme: appTheme, plain: true))
    }
    private var typefaceChoices: [BeatsPreferenceChoice<String>] {
        let names = ["SF Pro", "SF Rounded", "New York", "Helvetica Neue", "Avenir Next", "Futura", "Didot"]
        let details = ["Clean and familiar", "Soft rounded forms", "Expressive serif", "Quiet and readable", "Warm modern shapes", "Geometric character", "High-contrast editorial"]
        return zip(names, details).map { name, detail in
            BeatsPreferenceChoice(value: name, title: name, detail: detail, symbol: "textformat",
                identifier: "typeface-choice-\(name)", fontName: name)
        }
    }
    private var lightChoices: [BeatsPreferenceChoice<AmbientAnimationMode>] {
        AmbientAnimationMode.allCases.map { mode in
            let detail: String
            let symbol: String
            switch mode {
            case .standard: detail = "Soft light around the screen"; symbol = "rectangle.inset.filled"
            case .musicSync: detail = "Pulse with the music"; symbol = "waveform"
            case .idle: detail = "Slow, flowing movement"; symbol = "wind"
            case .still: detail = "A steady rim of color"; symbol = "rectangle"
            case .perimeter: detail = "A light that travels around the edge"; symbol = "arrow.trianglehead.2.clockwise.rotate.90"
            case .wavePerimeter: detail = "Surge · A filled water ribbon with smooth, rolling motion"; symbol = "waveform.path"
            case .cometTrail: detail = "Meteor Rush · Two fast meteors with luminous trails"; symbol = "sparkles"
            case .plasmaStorm: detail = "Arc · Electric light with a fine charged filament"; symbol = "bolt.fill"
            case .emberWake: detail = "Flare · Curling flame tongues and rising sparks"; symbol = "flame.fill"
            }
            return BeatsPreferenceChoice(value: mode, title: mode.rawValue, detail: detail, symbol: symbol,
                identifier: "light-style-choice-\(mode.rawValue)", lightMode: mode)
        }
    }
    private var browserStyleChoices: [BeatsPreferenceChoice<LyricVisualStyle>] {
        LyricVisualStyle.allCases.map { style in
            BeatsPreferenceChoice(value: style, title: style.rawValue, detail: styleCaption(style), symbol: styleIcon(style),
                identifier: "browser-style-choice-\(style.rendererIndex)")
        }
    }
    private var musicPlayerChoices: [BeatsPreferenceChoice<String>] {
        [("automatic", "Automatic", "Follow the most recently started player", "wand.and.stars"),
         ("appleMusic", "Apple Music", "Music app, Safari or Chrome", "music.note"),
         ("youtubeMusic", "YouTube Music", "Safari or Chrome", "play.rectangle.fill"),
         ("spotify", "Spotify", "Spotify app, Safari or Chrome", "waveform.circle.fill")].map { value, title, detail, symbol in
            BeatsPreferenceChoice(value: value, title: title, detail: detail, symbol: symbol, identifier: "music-service-choice-" + value)
        }
    }
    private var musicRouteChoices: [BeatsPreferenceChoice<String>] {
        let service = model.settings.musicServicePreference
        let prefix = service == "youtubeMusic" ? "youtube-music" : service == "appleMusic" ? "apple-music" : "spotify"
        return [
            BeatsPreferenceChoice(value: prefix + "-app", title: "App", detail: service == "youtubeMusic" ? "No supported Mac app; use a browser" : "Native Mac player", symbol: "app.fill", identifier: "music-route-app", isEnabled: service != "youtubeMusic"),
            BeatsPreferenceChoice(value: prefix + "-safari", title: "Safari", detail: "Local Safari connection", symbol: "safari", identifier: "music-route-safari"),
            BeatsPreferenceChoice(value: prefix + "-chrome", title: "Chrome", detail: "Mac Beats music bridge", symbol: "globe", identifier: "music-route-chrome")
        ]
    }
    private var lighting: some View {
        let mode = model.settings.ambientMode
        return VStack(alignment: .leading, spacing: 20) {
            Text([model.music.paused ? "Lights off" : "Live music", mode.rawValue, model.music.audioStatus]
                .filter { !$0.isEmpty }.joined(separator: " · ")).beatsFont(11).foregroundStyle(beatsMuted)
            group("Screen light", caption: "Choose how light moves around your screen. Lights fade out when music pauses or stops.") {
                Toggle("Show lights", isOn: model.binding(\.ambientEnabled))
                BeatsPreferenceGallery(label: "Screen light style", selection: model.binding(\.ambientMode), choices: lightChoices)
                BeatsLightColorControls(settings: model.settings, status: model.music.lightColorStatus,
                    onChange: { model.revision += 1 })
                Toggle("Desktop", isOn: model.binding(\.ambientAlwaysVisible))
                Toggle("Lock screen", isOn: model.binding(\.lockLightsEnabled))
                DisclosureGroup("Light appearance") {
                    VStack(alignment: .leading, spacing: 16) {
                        valueSlider("Thickness", value: model.binding(\.ambientThickness), range: 0...1, format: "%.0f%%", multiplier: 100)
                        valueSlider("Glow", value: model.binding(\.ambientGlow), range: 0...1, format: "%.0f%%", multiplier: 100)
                        Toggle("Two colors", isOn: model.binding(\.ambientTwoColors))
                        Toggle("Follow the notch", isOn: model.binding(\.ambientNotch))
                    }.padding(.top, 12)
                }
            }
            group("Beat sync", caption: "The active music app’s sound is analyzed locally. No microphone, saved audio or uploads.") {
                Button(model.settings.audioReactive ? "Turn off beat sync" : "Enable beat sync…", action: model.audioAccess)
                Button("Setup help") { model.navigate(to: .settings, settings: .setup) }
            }
        }
    }
    private var browser: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 18) {
                Label("Browser lyrics · YouTube Music", systemImage: "play.rectangle.fill").beatsFont(22, weight: .semibold, heading: true)
                Text("Open the Lyrics tab in YouTube Music. Switch between YouTube’s original lyrics and Mac Beats at any time.").foregroundStyle(beatsMuted).lineSpacing(5)
                Picker("Lyrics tab", selection: model.binding(\.browserLyricsMode)) { Text("YouTube default").tag("default"); Text("Mac Beats").tag("macBeats") }.pickerStyle(.segmented)
                BeatsPreferenceGallery(label: "Browser lyric style", selection: model.binding(\.browserLyricsStyle), choices: browserStyleChoices)
                    .disabled(model.settings.browserLyricsMode == "default")
                Text("Simple matches the readable line view in the browser. Other styles bring their own motion and composition into the Lyrics tab.").beatsFont(11).foregroundStyle(beatsMuted)
                Button { model.navigate(to: .settings, settings: .lyricSources) } label: { Label("Lyrics & sync", systemImage: "text.magnifyingglass") }
                Text(model.music.sourceLabel).beatsFont(11).foregroundStyle(beatsAccent)
            }.padding(BeatsAppLayout.cardInset).beatsCard()
            group("Connection", caption: "Animated lyrics in the browser are available in YouTube Music’s Lyrics tab. Spotify and Apple Music in Safari or Chrome supply playback to the Mac overlays.") {
                HStack { Label(model.music.musicPlayers.first(where: { $0.id == "youtube-music-chrome" })?.status ?? "Play YouTube Music to connect", systemImage: model.music.musicPlayers.first(where: { $0.id == "youtube-music-chrome" })?.status.localizedCaseInsensitiveContains("playing") == true ? "checkmark.circle.fill" : "play.rectangle"); Spacer(); Button("Open YouTube Music") { model.control("openYouTubeMusic") } }
                Button("Setup help") { model.navigate(to: .settings, settings: .setup) }
            }
            destination("Timing", detail: "Adjust lyrics that arrive early or late", symbol: "waveform.path") { model.navigate(to: .settings, settings: .playback) }
        }
    }
    private var musicApps: some View {
        VStack(alignment: .leading, spacing: 20) {
            group("Follow your music", caption: "Mac Beats detects YouTube Music, Spotify and Apple Music in Safari or Chrome, plus the Spotify and Music apps.") {
                HStack {
                    Label(model.music.isConnected ? model.music.musicSourceName : "Waiting for music", systemImage: model.music.isConnected ? "waveform.circle.fill" : "circle.dotted")
                        .foregroundStyle(beatsAccent)
                    Spacer()
                    if model.music.isConnected { Text(model.music.paused ? "Paused" : "Playing").beatsFont(12).foregroundStyle(beatsMuted) }
                }.accessibilityIdentifier("active-music-app")
                Text("Follows whichever supported app is playing. If several play together, prefer your choice below. A paused favorite never interrupts another app.")
                    .beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                BeatsPreferenceGallery(label: "Preferred music service", selection: model.binding(\.musicServicePreference), choices: musicPlayerChoices)
                    .accessibilityIdentifier("music-app-preference")
                if model.settings.musicServicePreference != "automatic" {
                    Text("Play in").beatsFont(13, weight: .semibold).padding(.top, 6)
                    BeatsPreferenceGallery(label: "Preferred player", selection: model.binding(\.musicAppPreference), choices: musicRouteChoices, columnCount: 3)
                        .accessibilityIdentifier("music-route-preference")
                }
                Text("Your preference wins when several players are playing. If it stops or is unavailable, Mac Beats follows another active player.")
                    .beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
            }
            group("Desktop apps", caption: "Click Allow to request macOS Automation access. Mac Beats never launches a player just to detect it.") {
                ForEach(["spotify-app", "apple-music-app"], id: \.self) { id in
                    let player = model.music.musicPlayers.first { $0.id == id }
                    HStack(alignment: .center, spacing: 14) {
                        Image(systemName: id == "spotify-app" ? "waveform.circle" : "music.note").beatsFont(22).foregroundStyle(beatsAccent).frame(width: 28)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(player?.name ?? (id == "spotify-app" ? "Spotify" : "Apple Music")).beatsFont(14, weight: .semibold)
                            Text(player?.status ?? "Checking availability…").beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if player?.canOpen == true {
                            Button("Open") { model.control("openMusicApp:" + id) }.accessibilityIdentifier("open-" + id)
                                .accessibilityLabel("Open " + (player?.name ?? (id == "spotify-app" ? "Spotify" : "Apple Music")))
                        }
                        if player?.canRequestAccess == true {
                            Button("Allow…") { model.setupMusicApp(id) }.accessibilityIdentifier("connect-" + id)
                                .accessibilityLabel("Allow " + (player?.name ?? (id == "spotify-app" ? "Spotify" : "Apple Music")) + " access")
                        }
                    }.padding(.vertical, 5)
                }
                Text("If access was denied, enable Mac Beats under System Settings → Privacy & Security → Automation.").beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                Button("Open Automation settings") { if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(url) } }
            }
            safariConnection
            group("Chrome", caption: "One extension follows all three supported music websites. Switching tabs does not change your preferred service.") {
                ForEach(["youtube-music-chrome", "spotify-chrome", "apple-music-chrome"], id: \.self) { id in
                    let fallback = id == "youtube-music-chrome" ? "YouTube Music" : id == "spotify-chrome" ? "Spotify Web" : "Apple Music Web"
                    let player = model.music.musicPlayers.first { $0.id == id }
                    HStack(alignment: .firstTextBaseline) {
                        Text(player?.name ?? fallback).beatsFont(13, weight: .medium)
                        Spacer()
                        Text(player?.status ?? "Open its music tab in Chrome").beatsFont(11).foregroundStyle(beatsMuted).multilineTextAlignment(.trailing)
                    }.padding(.vertical, 5)
                }
                HStack {
                    Button("Set up Chrome…", action: model.connect)
                    Button("Browser lyrics") { model.navigate(to: .browser) }
                }
                chromeExtensionLocation
                Text("The in-tab Mac Beats lyric panel is specific to YouTube Music. All supported players can drive desktop and lock-screen lyrics.").beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityIdentifier("music-apps-settings")
    }
    private var safariConnection: some View {
        let safari = model.music.musicPlayers.first { $0.id == "youtube-music-safari" }
        return group("Safari", caption: "Connect the three music websites locally. Safari does not need the Chrome extension.") {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "safari").beatsFont(22).foregroundStyle(beatsAccent).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Safari connection").beatsFont(14, weight: .semibold)
                    Text(safari?.status ?? "Open Safari to connect").beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Open Safari") { model.control("openMusicApp:youtube-music-safari") }
                Button("Allow…") { model.setupMusicApp("safari") }.accessibilityIdentifier("connect-safari")
            }
            ForEach(["youtube-music-safari", "spotify-safari", "apple-music-safari"], id: \.self) { id in
                if let player = model.music.musicPlayers.first(where: { $0.id == id }) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(player.name).beatsFont(12, weight: .medium)
                        Spacer()
                        Text(player.status).beatsFont(11).foregroundStyle(beatsMuted).multilineTextAlignment(.trailing)
                    }.padding(.vertical, 3)
                }
            }
            Text("1. Click Allow and approve Safari Automation.\n2. In Safari → Settings → Advanced, enable features for web developers.\n3. In Safari’s Develop menu, enable Allow JavaScript from Apple Events. Some versions place it under Developer Settings.")
                .beatsFont(12).foregroundStyle(beatsMuted).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
            Text("Safari’s JavaScript option also applies to other apps you allow to automate Safari. Mac Beats processes song data only from supported music sites. No microphone or browsing history is used.")
                .beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
        }.accessibilityIdentifier("safari-connection-settings")
    }
    private var general: some View {
        VStack(alignment: .leading, spacing: 20) {
            switch model.settingsSection {
            case .overview:
                navigationCategory("MUSIC") {
                    destination("Music apps", detail: "Automatic detection, preference and access", symbol: "music.note.list") { model.navigate(to: .settings, settings: .musicApps) }
                    destination("Lyrics & sync", detail: "Source, sync quality and lyric files", symbol: "text.magnifyingglass") { model.navigate(to: .settings, settings: .lyricSources) }
                    destination("Timing", detail: "Adjust lyrics that arrive early or late", symbol: "waveform.path") { model.navigate(to: .settings, settings: .playback) }
                    destination("Browser lyrics", detail: "YouTube Music Lyrics tab", symbol: "play.rectangle") { model.navigate(to: .browser) }
                }
                navigationCategory("APPEARANCE") {
                    destination("App theme", detail: appTheme.rawValue, symbol: "paintpalette") { model.navigate(to: .settings, settings: .appAppearance) }
                    destination("Displays", detail: "Choose the screens for your lyrics and lighting", symbol: "display.2") { model.navigate(to: .settings, settings: .displays) }
                }
                navigationCategory("APP") {
                    destination("Setup", detail: "Guided connection and permission steps", symbol: "checkmark.shield") { model.navigate(to: .settings, settings: .setup) }
                    destination("About", detail: "Version, creator and privacy", symbol: "info.circle") { model.navigate(to: .settings, settings: .about) }
                }
            case .musicApps:
                musicApps
            case .appAppearance:
                group("App theme", caption: "Give Mac Beats a different atmosphere. This changes the app interface; your lyric styles, colors and lock-screen wallpaper stay as you chose them.") {
                    if appTheme == .original {
                        Picker("Appearance", selection: model.binding(\.originalAppearance)) {
                            ForEach(BeatsOriginalAppearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented).accessibilityIdentifier("original-theme-appearance")
                        Text("Uses macOS materials and Liquid Glass on supported versions of macOS.")
                            .beatsFont(11).foregroundStyle(beatsMuted)
                    }
                    if appTheme != .original {
                        Toggle("Animate theme artwork", isOn: model.binding(\.appThemeMotionEnabled))
                            .accessibilityIdentifier("theme-artwork-motion")
                        Text("Subtle motion while this window is active. Respects Reduce Motion; theme thumbnails stay still.")
                            .beatsFont(11).foregroundStyle(beatsMuted)
                    }
                    BeatsAppThemePicker(selection: model.binding(\.appTheme))
                }
            case .lyricSources:
                group("Current song", caption: model.music.isConnected ? model.music.title + " · " + model.music.artist : "Play a song in a connected music app.") {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: model.music.lyricSources.selectedTiming?.symbol ?? "circle.dotted").beatsFont(23).foregroundStyle(beatsAccent)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Original source timing").beatsFont(11, weight: .medium).foregroundStyle(beatsMuted)
                            Text(model.music.lyricSources.selectedTiming?.label ?? (model.music.lyricSources.phase == .checking ? "Finding lyrics…" : "No lyrics selected"))
                                .beatsFont(19, weight: .semibold, heading: true)
                            if let provider = model.music.lyricSources.selectedProvider {
                                Text(provider.displayName).beatsFont(13, weight: .medium).foregroundStyle(beatsAccent)
                            }
                            if let detail = model.music.lyricSources.selectedTimingDetail {
                                Text(detail).beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                            }
                            if model.music.lyricSources.selectedSource?.contains("catalog lyrics; YouTube Music text differs") == true {
                                Text("Catalog lyrics differ from YouTube Music’s text.").beatsFont(12).foregroundStyle(beatsMuted)
                            }
                            if model.music.lyricSources.rows.first(where: { $0.selected })?.verification == .unverified {
                                Text("Recording match is unverified.").beatsFont(12).foregroundStyle(beatsMuted)
                            }
                            if model.music.lyricSources.rows.first(where: { $0.selected })?.check == .incomplete {
                                Text("Latest check incomplete · keeping available lyrics.").beatsFont(12).foregroundStyle(beatsMuted)
                            }
                        }
                        Spacer()
                        if model.music.lyricSources.phase == .checking { ProgressView().controlSize(.small).accessibilityLabel("Checking lyric sources") }
                    }.accessibilityIdentifier("lyric-source-current")
                    Text("Exact means the source supplies word timings. Audio alignment can still vary.")
                        .beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                    HStack { Button("Retry", action: model.retry); Button("Import lyrics…", action: model.importLyrics) }.beatsFont(12)
                    if model.music.hasImportedLyrics {
                        HStack(alignment: .top, spacing: 12) {
                            Button("Remove import") { model.control("removeImportedLyrics") }.accessibilityIdentifier("remove-imported-timeline")
                            Text("Use your source preference again. Your original file is kept.")
                                .beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    DisclosureGroup("Source checks", isExpanded: $model.sourceChecksExpanded) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Results for this song and preference. Opening this page adds no requests.")
                                .beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true).padding(.top, 7)
                            ForEach(model.music.lyricSources.rows) { observation in sourceObservation(observation) }
                        }
                    }.beatsFont(12).accessibilityIdentifier("lyric-source-results")
                }
                group("Lyric writing", caption: "Original script or Latin letters with the same language.") {
                    Picker("Show lyrics in", selection: model.binding(\.lyricTextMode)) {
                        ForEach(LyricTextMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("lyric-text-mode")
                    Text("Default displays the selected provider’s text. Song title, artist, version and duration identify the recording; there is no forced English-language search.")
                        .beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                    Text("Romanized looks for supplied Latin-letter lyrics using Automatic’s source order. If no eligible reading is found, Mac Beats converts locally and labels it Locally converted. It keeps the original language rather than translating into English; generated pronunciation can vary.")
                        .beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                    if !model.music.lyricDisplayStatus.isEmpty {
                        Text(model.music.lyricDisplayStatus).beatsFont(12, weight: .medium).foregroundStyle(beatsAccent)
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("lyric-display-status")
                    }
                    if let language = model.music.lyricReadingLanguage {
                        Text("Reading language: " + (Locale.current.localizedString(forLanguageCode: language) ?? language))
                            .beatsFont(11).foregroundStyle(beatsMuted)
                    }
                    if let timing = model.music.lyricDisplayTiming {
                        Text("Displayed lyrics: " + timing).beatsFont(12).foregroundStyle(beatsMuted)
                            .accessibilityIdentifier("lyric-display-timing")
                    }
                    Text("Line fallback has real line timestamps, with optional word estimates inside each line. Text-only lyrics have no timestamps and cannot follow the song word by word.")
                        .beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                }
                group("Sync preference", caption: "Your imported lyrics always take priority.") {
                    if !LyricSourcePolicy.preferenceGroups[0].policies.contains(model.settings.lyricSourcePolicy) {
                        Text("Using: " + model.settings.lyricSourcePolicy.title).beatsFont(12, weight: .medium).foregroundStyle(beatsAccent)
                    }
                    ForEach(LyricSourcePolicy.preferenceGroups[0].policies) { policy in
                        sourceChoice(policy)
                        if policy == .bestAutomatic { automaticSourceOrder }
                    }
                    DisclosureGroup("Choose a provider", isExpanded: $model.advancedSourcesExpanded) {
                        VStack(alignment: .leading, spacing: 15) {
                            ForEach(Array(LyricSourcePolicy.preferenceGroups.dropFirst())) { category in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(category.title).beatsFont(12, weight: .semibold).foregroundStyle(beatsMuted)
                                    ForEach(category.policies) { sourceChoice($0) }
                                }
                            }
                        }.padding(.top, 12)
                    }.beatsFont(12).accessibilityIdentifier("lyric-source-advanced")
                }.accessibilityIdentifier("lyric-source-policy")
                destination("How automatic works", detail: "Priority, sync labels and recording checks", symbol: "list.number") { model.navigate(to: .settings, settings: .automaticSources) }
            case .automaticSources:
                group("How automatic works", caption: "Use the best matching sync available for this recording.") {
                    ForEach(Array(LyricSourcePolicy.automaticSelectionSteps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 13) {
                            Text("\(index + 1)").beatsFont(12, weight: .bold).foregroundStyle(beatsAccent)
                                .frame(width: 27, height: 27).background(beatsAccent.opacity(0.10), in: Circle())
                            VStack(alignment: .leading, spacing: 5) {
                                Text(step.title).beatsFont(13, weight: .semibold)
                                Text(step.detail).beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true).lineSpacing(3)
                            }
                        }.padding(.vertical, 5)
                    }
                }
                group("The four sync labels", caption: "These describe the selected song’s actual lyrics.") {
                    ForEach([LyricObservedTiming.sourceWords, .estimated, .line, .untimed], id: \.rawValue) { timing in
                        VStack(alignment: .leading, spacing: 4) {
                            Label(timing.label, systemImage: timing.symbol).beatsFont(13, weight: .semibold).foregroundStyle(beatsAccent)
                            Text(timing.detail()).beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                        }.padding(.vertical, 4)
                    }
                    Text("Mixed timelines use the estimated label, with separate counts for supplied and estimated words.").beatsFont(12).foregroundStyle(beatsMuted)
                    DisclosureGroup("Recording checks") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Title, performer, version and duration must match. Timed YouTube lines also check offset and drift, so remixes and speed changes cannot borrow another recording’s clock.")
                            Text("The YouTube bridge supplies line timing or lyrics text. Word cues come from catalogs or imports. A different catalog lyric body is labeled.")
                            Text("QQ needs independent recording proof in Automatic and exact-only choices. Its manual fallback choice may have unverified duration, which stays labeled.")
                        }.beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                    }.beatsFont(12)
                }
            case .playback:
                group("Playback & timing", caption: "Corrections apply to desktop, lock screen and Mac Beats in Chrome.") {
                    Toggle("Keep display awake during playback", isOn: model.binding(\.keepAwake))
                    Toggle("Keep desktop & browser lyrics visible while paused", isOn: model.binding(\.keepLyricsVisible))
                    Text("Lock-screen lyrics hide whenever music is paused or stopped.").beatsFont(11).foregroundStyle(beatsMuted)
                    valueSlider("Current song offset", value: model.binding(\.trackTimingOffset), range: -5...5, format: "%+.2f s")
                    valueSlider("Global offset", value: model.binding(\.timingOffset), range: -3...3, format: "%+.2f s")
                    Text("Positive values show lyrics earlier. Estimated word timings remain labeled.").beatsFont(11).foregroundStyle(beatsMuted)
                    HStack { Button("Retry current song", action: model.retry); Button("Import synced lyrics…", action: model.importLyrics) }
                }
            case .displays:
                BeatsDisplayLyricModeSettings(model: model)
                if model.displayLyricModeEditorID == nil {
                    displaySelection("Desktop lyrics", selection: model.binding(\.desktopDisplaySelection))
                    displaySelection("Lock-screen lyrics", selection: model.binding(\.lockDisplaySelection))
                    displaySelection("Screen lighting", selection: model.binding(\.lightsDisplaySelection))
                    Text("Mirrored displays share one picture. Disconnected selections are kept for when the display returns.").beatsFont(11).foregroundStyle(beatsMuted)
                }
            case .setup:
                group("Set up Mac Beats", caption: "Connect Spotify, Apple Music, Safari or Chrome. Permissions are requested only when you choose Allow. Your saved preferences are kept.") {
                    Button("Start setup assistant", action: model.setup).accessibilityIdentifier("start-setup-assistant")
                }
                group("1. Connect your music", caption: "Spotify and Apple Music desktop apps work directly after you allow access. Chrome playback needs the extension.") {
                    Button("Music apps & permissions") { model.navigate(to: .settings, settings: .musicApps) }
                    Text("Choose Allow next to a desktop app on the Music apps page. macOS asks for Automation access; Chrome is optional.").beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                }
                safariConnection
                group("Chrome extension", caption: "For YouTube Music, Spotify Web and Apple Music Web in Chrome.") {
                    Label("YouTube Music · Spotify · Apple Music", systemImage: "globe")
                    HStack { Button("Set up Chrome…", action: model.connect); Button("Open YouTube Music") { model.control("openYouTubeMusic") } }
                    chromeExtensionLocation
                    Text("1. Set up Chrome prepares the folder and opens Extensions.\n2. Enable Developer mode → Load unpacked → choose the folder above.\n3. Refresh your music tab and play a song.")
                        .beatsFont(12).foregroundStyle(beatsMuted).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                }
                group("2. Enable beat sync", caption: "Optional. Lyrics work without audio permission.") {
                    Text(model.music.audioStatus.isEmpty ? "Play music in a connected app to check beat sync." : model.music.audioStatus).foregroundStyle(beatsMuted)
                    Text("Mac Beats analyzes the selected music app’s sound locally. Chrome capture includes its other tabs. It never uses the microphone, saves audio or uploads it.").beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(model.settings.audioReactive ? "Check audio access…" : "Enable beat sync…", action: model.setupAudio)
                        Button("Open audio permissions") { if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") { NSWorkspace.shared.open(url) } }
                    }
                }
                group("3. Choose your screens", caption: "Desktop and lock-screen appearances are independent.") {
                    HStack {
                        Button("Desktop") { model.navigate(to: .desktop) }
                        Button("Lock Screen") { model.navigate(to: .lock) }
                        Button("Displays") { model.navigate(to: .settings, settings: .displays) }
                    }
                    Text("On the lock screen, use Lyric Mode for full-screen lyrics. Return to wallpaper brings back the normal sign-in view.").beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                }
            case .about:
                group("Mac Beats", caption: "Music, lyrics and light.") {
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development")")
                    Text("Made by").beatsFont(13, weight: .medium).foregroundStyle(beatsMuted)
                    Link("github:kanha-dev", destination: URL(string: "https://github.com/kanha-dev")!).beatsFont(17, weight: .semibold, heading: true).foregroundStyle(beatsAccent)
                }
                group("Your privacy", caption: "Preferences, lyric imports, album colors and audio analysis stay on this Mac.") {
                    Text("Lyric searches send the current song’s title and artist to the selected providers. Safari and Chrome send playback details locally. Audio is never saved or uploaded.").beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private var chromeExtensionLocation: some View {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Mac Beats/Extension")
        return VStack(alignment: .leading, spacing: 10) {
            Label("Folder to choose in Load unpacked", systemImage: "folder").beatsFont(12, weight: .semibold)
            Text(folder.path).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("chrome-extension-folder-path")
            HStack(spacing: 10) {
                Button(extensionPathCopied ? "Copied ✓" : "Copy path") {
                    NSPasteboard.general.clearContents()
                    extensionPathCopied = NSPasteboard.general.setString(folder.path, forType: .string)
                }.accessibilityIdentifier("copy-chrome-extension-path")
                Button("Open folder") {
                    if FileManager.default.fileExists(atPath: folder.path) { NSWorkspace.shared.open(folder) }
                    else { model.connect() }
                }.accessibilityIdentifier("open-chrome-extension-folder")
            }
            Text("In Chrome’s folder picker, press ⌘⇧G, paste this path, then choose Open.")
                .beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
        }.padding(14).background(beatsAccent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
    private var automaticSourceOrder: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Tries one source at a time").beatsFont(11, weight: .semibold).foregroundStyle(beatsMuted)
            ForEach(Array(LyricSourcePolicy.automaticSelectionSteps.dropFirst().dropLast().enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(index + 1)").beatsFont(10,weight:.bold).foregroundStyle(beatsAccent)
                        .frame(width:21,height:21).background(beatsAccent.opacity(0.12),in:Circle())
                    VStack(alignment:.leading,spacing:4) {
                        Text(step.title).beatsFont(12,weight:.semibold)
                        Text(step.detail).beatsFont(11).foregroundStyle(beatsMuted).fixedSize(horizontal:false,vertical:true).lineSpacing(2)
                    }
                }
            }
        }.padding(.leading,13).padding(.trailing,6).padding(.bottom,9)
            .accessibilityIdentifier("automatic-source-order")
    }
    private func navigationCategory<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).beatsFont(11, weight: .semibold).tracking(0.8).foregroundStyle(beatsMuted).padding(.leading, 4)
            content()
        }
    }
    private func sourceChoice(_ policy: LyricSourcePolicy) -> some View {
        let selected = model.settings.lyricSourcePolicy == policy
        let choose = {
            guard model.settings.lyricSourcePolicy != policy else { return }
            model.settings.lyricSourcePolicy = policy; model.revision += 1
        }
        return HStack(alignment: .top, spacing: 12) {
                Image(systemName: policy == .bestAutomatic ? "wand.and.stars" : (policy.requiresWordTiming ? "checkmark.seal" : "music.note.list"))
                    .beatsFont(17, heading: true).foregroundStyle(selected ? beatsAccent : beatsMuted).frame(width: 27, height: 27)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(policy.title).beatsFont(13, weight: .semibold)
                        if let badge = policy.recommendationBadge {
                            Text(badge).beatsFont(10, weight: .semibold).foregroundStyle(policy == .bestAutomatic ? Color(nsColor: appPalette.onAccent) : beatsAccent)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(policy == .bestAutomatic ? beatsAccent : beatsAccent.opacity(0.10), in: Capsule())
                        }
                    }
                    Text(policy.summary).beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 2)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").beatsFont(17, heading: true).foregroundStyle(selected ? beatsAccent : beatsMuted.opacity(0.6)).padding(.top, 4)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? beatsAccent.opacity(0.08) : Color(nsColor: appPalette.text).opacity(0.025), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? beatsAccent.opacity(0.4) : Color(nsColor: appPalette.border), lineWidth: 1))
                .contentShape(Rectangle())
                .overlay(BeatsSelectionControl(identifier: "lyric-source-choice-\(policy.rawValue)", label: policy.menuTitle,
                    selected: selected, help: policy.detail, action: choose).allowsWindowActivationEvents())
    }
    private func sourceObservation(_ observation: LyricProviderObservation) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: observation.selected ? "checkmark.circle.fill" : (observation.timing?.symbol ?? (observation.check == .checking ? "ellipsis.circle" : "circle.dotted")))
                .beatsFont(15).foregroundStyle(observation.selected ? beatsAccent : beatsMuted).frame(width: 20).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(observation.provider.displayName).beatsFont(12, weight: .semibold)
                    if observation.selected { Text("Selected").beatsFont(11, weight: .medium).foregroundStyle(beatsAccent).padding(.horizontal, 6).padding(.vertical, 2).background(beatsAccent.opacity(0.10), in: Capsule()) }
                    Spacer(minLength: 5)
                }
                Text(observation.statusLabel + (observation.sourceWordCount > 0 || observation.estimatedWordCount > 0 ? " · \(observation.sourceWordCount) source / \(observation.estimatedWordCount) estimated" : ""))
                    .beatsFont(12, weight: .medium).foregroundStyle(observation.selected ? beatsAccent : beatsMuted).fixedSize(horizontal: false, vertical: true)
                if observation.check == .notAccepted || observation.check == .referenceOnly || observation.check == .incomplete || observation.verification == .unverified || observation.check == .noUsableResult {
                    Text(observation.detail).beatsFont(12).foregroundStyle(beatsMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(.vertical, 7).accessibilityElement(children: .combine).accessibilityIdentifier("lyric-provider-\(observation.id)")
    }
    private func displaySelection(_ title: String, selection: Binding<DisplaySelection>) -> some View {
        let topology = DisplayTopology.current(), value = selection.wrappedValue
        let resolution = topology.resolve(value)
        return group(title, caption: "Choose all screens, the primary screen, or specific displays independently.") {
            BeatsPreferenceGallery(label: title + " display target", selection: Binding(get: { selection.wrappedValue.mode }, set: { mode in
                var next = selection.wrappedValue; next.mode = mode; selection.wrappedValue = next
            }), choices: DisplayTargetMode.allCases.map { mode in
                BeatsPreferenceChoice(value: mode, title: mode.rawValue,
                    detail: mode == .all ? "Every connected screen" : mode == .primary ? "Your primary screen" : "Choose individual screens below",
                    symbol: mode == .all ? "display.2" : mode == .primary ? "display" : "checkmark.rectangle.stack",
                    identifier: "display-choice-\(title)-\(mode.rawValue)")
            })
            if value.mode == .selected {
                ForEach(topology.renderDisplays, id: \.id) { display in
                    Toggle(isOn: Binding(get: { selection.wrappedValue.selectedIDs.contains { topology.canonicalID($0) == display.id } }, set: { enabled in
                        var next = selection.wrappedValue
                        if enabled { next.selectedIDs.insert(display.id) }
                        else { next.selectedIDs = next.selectedIDs.filter { topology.canonicalID($0) != display.id } }
                        selection.wrappedValue = next
                    })) {
                        HStack { Text(display.name); Spacer(); if display.isPrimary { Text("Primary").beatsFont(10).foregroundStyle(beatsMuted) } }
                    }
                }
                Toggle("Use the primary display when selected displays are unavailable", isOn: Binding(get: { selection.wrappedValue.fallbackToPrimary }, set: { enabled in
                    var next = selection.wrappedValue; next.fallbackToPrimary = enabled; selection.wrappedValue = next
                }))
                if !resolution.missingIDs.isEmpty { Text("\(resolution.missingIDs.count) saved display selection\(resolution.missingIDs.count == 1 ? " is" : "s are") disconnected.").beatsFont(11).foregroundStyle(beatsMuted) }
            }
            if value.mode == .all && !value.excludedIDs.isEmpty {
                HStack { Text("Previous display exclusions are preserved.").beatsFont(11).foregroundStyle(beatsMuted); Spacer()
                    Button("Include all displays") { selection.wrappedValue = DisplaySelection() }
                }
            }
            Text(resolution.ids.isEmpty ? "No active display selected" : "\(resolution.ids.count) active display\(resolution.ids.count == 1 ? "" : "s")\(resolution.usedFallback ? " · using primary fallback" : "")")
                .beatsFont(11).foregroundStyle(beatsMuted)
        }
    }
    private func livePreview(locked: Bool, includeLighting: Bool = false, styleOverride: LyricVisualStyle? = nil, expandsCanvas: Bool = false) -> some View {
        let p = model.settings.appearance(forLocked: locked)
        let primary = p.autoSync ? previewPalette.0 : p.primary
        let accent = p.autoSync ? previewPalette.1 : p.highlight
        let secondary = p.autoSync ? previewPalette.2 : p.secondary
        let live = model.page == .listen || model.previewContent == .live
        let available = model.livePresentation.hasLyrics
        let emptyText: NSColor = expandsCanvas ? appTheme.sceneInk?.text ?? appPalette.text : .white
        let emptyMuted: NSColor = expandsCanvas ? appTheme.sceneInk?.muted ?? appPalette.muted : NSColor(white: 0.78, alpha: 1)
        let emptyAccent: NSColor = expandsCanvas ? appTheme.sceneInk?.accent ?? appPalette.accent : .white
        return ZStack(alignment: .bottomLeading) {
            if !expandsCanvas || (appTheme == .original && (!live || available)) {
                // Native/compact previews retain a functional media artboard.
                // Illustrated Now Playing cards own their continuous surface.
                RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [.black.opacity(0.8), Color(red: 0.08, green: 0.065, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            BeatsLyricPreview(source: model.livePresentation, live: live, style: styleOverride ?? p.style, primary: primary, highlight: accent, secondary: secondary,
                fontName: p.fontName, fontScale: p.fontScale, intensity: p.animationIntensity, opacity: p.opacity, blueLockDesign: p.blueLockDesign, fillsAvailableCanvas: expandsCanvas)
                .frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 16))
            if live && !available {
                VStack(spacing: 10) {
                    Image(systemName: "music.note").beatsFont(28, heading: true).foregroundStyle(Color(nsColor: emptyAccent))
                    Text(!model.music.isConnected ? "Play a song in a connected music app" : (model.music.sourceLabel.localizedCaseInsensitiveContains("no matching") || model.music.sourceLabel.localizedCaseInsensitiveContains("unavailable") ? "No synced lyrics for this recording" : "Waiting for this song’s synced lyrics")).beatsFont(15, weight: .medium).foregroundStyle(Color(nsColor: emptyText))
                    Text(model.music.sourceLabel).beatsFont(11).foregroundStyle(Color(nsColor: emptyMuted))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if includeLighting {
                BeatsLightPreview(source: model.livePresentation, settings: model.settings, primary: accent, secondary: primary, live: live)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
            }
            if !expandsCanvas {
                Text(model.lyricsPreviewHeader(live: live))
                    .beatsFont(8, weight: .bold).tracking(1.7).foregroundStyle(.white.opacity(0.42)).padding(14)
            }
        }
    }
    private var previewPalette: (NSColor, NSColor, NSColor) {
        model.previewPalette
    }
    private func group<Content: View>(_ title: String, caption: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: BeatsAppLayout.sectionGap) {
            VStack(alignment: .leading, spacing: 8) {
                if title != model.route.title { Text(title).beatsFont(16, weight: .semibold, heading: true) }
                Text(caption).beatsFont(11).foregroundStyle(beatsMuted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider().overlay(.white.opacity(0.04))
            content()
        }.padding(BeatsAppLayout.cardInset).frame(maxWidth: .infinity, alignment: .leading).beatsCard()
    }
    private func valueSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String, multiplier: Double = 1) -> some View {
        VStack(spacing: 8) { HStack(alignment: .firstTextBaseline) { Text(title); Spacer(); Text(String(format: format, value.wrappedValue * multiplier)).font(.system(size: 11, design: .monospaced)).foregroundStyle(beatsMuted) }; Slider(value: value, in: range).accessibilityLabel(title).frame(minHeight: BeatsAppLayout.actionHeight) }
    }
    private func styleIcon(_ style: LyricVisualStyle) -> String {
        ["Ship": "text.aligncenter", "Fisheye Visual": "sparkles", "Visual": "text.bubble", "Constellation": "sparkle", "Spotlight": "light.beacon.max", "Ribbon": "wind", "Divide Ink": "paintbrush.pointed", "Punk Rocker": "scissors", "Michael Jackson": "figure.dance", "Blue Lock": "soccerball", "Fullmetal Alchemist": "seal", "Naruto": "hurricane", "Haikyuu": "volleyball", "Sunflower": "text.bubble", "Spider-Verse": "burst", "Sharks": "triangle.lefthalf.filled", "Simple": "text.alignleft"][style.rawValue] ?? "textformat"
    }
    private func styleCaption(_ style: LyricVisualStyle) -> String {
        ["Ship": "Words rise with quiet momentum", "Fisheye Visual": "Words and symbols, in motion", "Visual": "Expressive type and tiny stories", "Constellation": "Living stars and singing connections", "Spotlight": "Big type. A moment in the light.", "Ribbon": "A flowing trail of kinetic type", "Divide Ink": "Hand lettering across dry-brush paint", "Punk Rocker": "Torn lettering, a hopeful crest and flowing cape", "Michael Jackson": "Cinematic marquee, satin lettering and stage lights", "Blue Lock": "A perspective pitch, football and drifting puzzles", "Fullmetal Alchemist": "A charged seal, forged lettering and metal sparks", "Naruto": "Brush seals, chakra spirals and speed trails", "Haikyuu": "Court geometry, soaring type and rally motion", "Sunflower": "Projected city lettering and print texture", "Spider-Verse": "Multiword comic panels, web paths and print texture", "Sharks": "Tall type and paper-cut ocean geometry", "Simple": "Readable lines with a timed word fill"][style.rawValue] ?? "A different rhythm for your words"
    }
}

/// Apply appearance immediately when a theme is chosen, including native
/// progress labels and menus. No playback heartbeat or window recreation.
private struct BeatsAppWindowAppearance: NSViewRepresentable {
    let theme: MacBeatsAppTheme
    let original: BeatsOriginalAppearance
    func makeNSView(context: Context) -> BeatsAppearanceAnchor { BeatsAppearanceAnchor() }
    func updateNSView(_ view: BeatsAppearanceAnchor, context: Context) {
        view.requested = theme == .original ? original : (theme.prefersLightInterface ? .light : .dark)
        view.applyAppearance()
    }
}
private final class BeatsAppearanceAnchor: NSView {
    var requested = BeatsOriginalAppearance.system
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); applyAppearance() }
    func applyAppearance() {
        let name: NSAppearance.Name?
        switch requested {
        case .system: name = nil
        case .light: name = .aqua
        case .dark: name = .darkAqua
        }
        if window?.appearance?.name != name { window?.appearance = name.flatMap(NSAppearance.init(named:)) }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private extension View {
    func beatsCard() -> some View { modifier(BeatsThemeCardModifier()) }
    func measureListenHeight(_ name: String) -> some View {
        background(GeometryReader { geometry in
            Color.clear.preference(key: BeatsListenHeightKey.self, value: [name: geometry.size.height])
        })
    }
}

private struct BeatsListenHeightKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] { [:] }
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}


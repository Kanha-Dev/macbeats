import AppKit

/// Report observed capture state, not a saved preference or microphone consent.
enum MacBeatsAudioSetupStatus: Equatable {
    case unknown
    case starting
    case ready
    case needsPermission
    case unavailable(String)
}

@MainActor
final class MacBeatsOnboardingController: NSWindowController, NSWindowDelegate {
    private enum Step: Int, CaseIterable {
        case welcome, chrome, audio, appearance, wallpaper, ready
        var name: String { ["Welcome", "Music apps", "Beat sync", "Your screens", "Wallpaper", "Finish"][rawValue] }
        var symbol: String { ["sparkles", "link", "waveform", "display.2", "photo", "checkmark"][rawValue] }
    }
    private enum StatusKind { case chrome, audio }
    private let settings: AppSettings
    private var accent: NSColor { settings.appTheme.palette.accent }
    private let brandMark = NSImageView()
    private let enableAudio: () -> Void
    private let openChromeExtensions: () -> Void
    private let finish: () -> Void
    private let audioStatus: () -> MacBeatsAudioSetupStatus
    private let setupMusicApp: (String) -> Void
    private let musicPlayers: () -> [MusicPlayerStatus]
    private let openMusicApp: (String) -> Void
    private var musicAccessViews: [(String, NSTextField, NSButton)] = []
    private let page = NSStackView()
    private let sidebar = NSStackView()
    private let back = NSButton()
    private let next = NSButton()
    private let later = NSButton()
    private let footerNote = mbSetupLabel("Your existing preferences are kept.", size: 11, role: .secondary)
    private var statusViews: [(StatusKind, MacBeatsSetupStatusView)] = []
    private var audioButton: NSButton?
    private var timer: Timer?
    private var step: Step = .welcome
    private var finished = false
    private var requestedAudio = false
    private var appliedTheme: MacBeatsAppTheme?
    private var wallpaperChoice: String?
    private var wallpaperChoices: [MacBeatsSetupWallpaperChoice] = []
    private let wallpaperResources: URL?
    private var extensionURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Mac Beats/Extension")
    }

    init(settings: AppSettings, enableAudio: @escaping () -> Void,
         openChromeExtensions: @escaping () -> Void, finish: @escaping () -> Void,
         audioStatus: @escaping () -> MacBeatsAudioSetupStatus = { .unknown },
         setupMusicApp: @escaping (String) -> Void = { _ in },
         musicPlayers: @escaping () -> [MusicPlayerStatus] = { [] },
         openMusicApp: @escaping (String) -> Void = { _ in },
         wallpaperResources: URL? = Bundle.main.resourceURL) {
        self.settings = settings
        self.enableAudio = enableAudio
        self.openChromeExtensions = openChromeExtensions
        self.finish = finish
        self.audioStatus = audioStatus
        self.setupMusicApp = setupMusicApp; self.musicPlayers = musicPlayers; self.openMusicApp = openMusicApp
        self.wallpaperResources = wallpaperResources
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 740),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Welcome to Mac Beats"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        synchronizeTheme()
        window.delegate = self
        buildShell()
        rebuildPage()
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func show() {
        finished = false
        wallpaperChoice = nil
        step = .welcome
        synchronizeTheme()
        rebuildPage()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        timer?.invalidate()
        let ticker = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard self != nil else { timer.invalidate(); return }
            MainActor.assumeIsolated { self?.refreshStatus() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        timer = ticker
        refreshStatus()
    }

    /// Background mode must stop setup polling without finishing the wizard:
    /// completing it would open the studio again and mark unfinished setup done.
    func dismissForBackground() {
        timer?.invalidate(); timer = nil
        window?.orderOut(nil)
    }

    func refreshStatus() {
        let themeChanged = appliedTheme != settings.appTheme
        synchronizeTheme()
        if themeChanged { rebuildPage(); return }
        let bridge = bridgeStatus()
        let audio = audioPresentation()
        for (kind, view) in statusViews {
            let value = kind == .chrome ? bridge : audio
            view.update(title: value.0, detail: value.1, tone: value.2)
        }
        let players = musicPlayers()
        for (id, label, button) in musicAccessViews {
            let status = players.first { $0.id == id }
            label.stringValue = status?.status ?? "Check Music apps in Settings"
            button.isEnabled = status?.canRequestAccess == true || status?.canOpen == true
            button.title = status?.canRequestAccess == true ? "Allow…" : "Open"
            button.isHidden = !button.isEnabled
            button.setAccessibilityLabel((status?.canRequestAccess == true ? "Allow access to " : "Open ") + (status?.name ?? id))
        }
        if let audioButton {
            let ready = audioStatus() == .ready
            audioButton.isEnabled = !ready
            audioButton.title = ready ? "Beat sync ready" : requestedAudio ? "Check audio access…" : "Enable beat sync…"
        }
    }

    func windowWillClose(_ notification: Notification) {
        // The red close button dismisses setup without completing it or opening
        // another window. Explicit Finish/Set up later still call complete().
        timer?.invalidate(); timer = nil
    }

    /// Useful for native visual QA; it never starts playback or requests access.
    func renderSnapshot(stepIndex: Int? = nil) -> CGImage? {
        let themeChanged = appliedTheme != settings.appTheme
        synchronizeTheme()
        if let stepIndex, let requested = Step(rawValue: stepIndex) { step = requested; rebuildPage() }
        else if themeChanged { rebuildPage() }
        guard let content = window?.contentView else { return nil }
        content.layoutSubtreeIfNeeded()
        guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return nil }
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap.cgImage
    }

    private func synchronizeTheme() {
        let name: NSAppearance.Name?
        if settings.appTheme != .original { name = settings.appTheme.prefersLightInterface ? .aqua : .darkAqua }
        else {
            switch settings.originalAppearance {
            case .system: name = nil
            case .light: name = .aqua
            case .dark: name = .darkAqua
            }
        }
        if window?.appearance?.name != name { window?.appearance = name.flatMap(NSAppearance.init(named:)) }
        let palette = settings.appTheme.palette
        if window?.backgroundColor != palette.sidebar { window?.backgroundColor = palette.sidebar }
        if appliedTheme != settings.appTheme {
            brandMark.image = BeatsBrandArtwork.image(theme: settings.appTheme, size: 32)
            brandMark.contentTintColor = nil
        }
        if next.bezelColor != accent { next.bezelColor = accent }
        if next.contentTintColor != palette.onAccent { next.contentTintColor = palette.onAccent }
        if later.contentTintColor != palette.muted { later.contentTintColor = palette.muted }
        func update(_ view: NSView) {
            if let label = view as? MacBeatsSetupLabel { label.applyTheme(settings.appTheme) }
            if let backdrop = view as? MacBeatsSetupBackdrop { backdrop.theme = settings.appTheme }
            if let card = view as? MacBeatsSetupCard { card.theme = settings.appTheme }
            if let status = view as? MacBeatsSetupStatusView { status.theme = settings.appTheme }
            view.subviews.forEach(update)
        }
        if let content = window?.contentView { update(content) }
        appliedTheme = settings.appTheme
    }

    private func buildShell() {
        guard let window else { return }
        let root = MacBeatsSetupBackdrop(frame: NSRect(x: 0, y: 0, width: 960, height: 740), theme: settings.appTheme)
        window.contentView = root
        let brand = NSStackView()
        brand.orientation = .horizontal; brand.spacing = 12; brand.alignment = .centerY
        let mark = brandMark
        mark.image = BeatsBrandArtwork.image(theme: settings.appTheme, size: 32)
        mark.contentTintColor = nil
        NSLayoutConstraint.activate([mark.widthAnchor.constraint(equalToConstant: 32), mark.heightAnchor.constraint(equalToConstant: 32)])
        brand.addArrangedSubview(mark)
        brand.addArrangedSubview(mbSetupLabel("Mac Beats", size: 20, weight: .bold))
        place(brand, in: root)
        sidebar.orientation = .vertical; sidebar.alignment = .leading; sidebar.spacing = 12
        place(sidebar, in: root)
        let sidebarNote = mbSetupLabel("Made by\ngithub:kanha-dev", size: 12, role: .secondary)
        sidebarNote.maximumNumberOfLines = 2
        place(sidebarNote, in: root)
        let divider = NSBox(); divider.boxType = .separator
        place(divider, in: root)
        page.orientation = .vertical; page.alignment = .leading; page.spacing = 18
        place(page, in: root)
        back.title = "Back"; back.target = self; back.action = #selector(previousStep)
        back.bezelStyle = .rounded; back.controlSize = .large
        next.target = self; next.action = #selector(nextStep)
        next.bezelStyle = .rounded; next.controlSize = .large; next.keyEquivalent = "\r"
        next.bezelColor = accent; next.contentTintColor = settings.appTheme.palette.onAccent
        later.title = "Set up later"; later.target = self; later.action = #selector(skipSetup)
        later.bezelStyle = .inline; later.contentTintColor = settings.appTheme.palette.muted
        later.keyEquivalent = "\u{1b}"
        let footer = NSStackView(views: [back, NSView(), later, next])
        footer.orientation = .horizontal; footer.alignment = .centerY; footer.spacing = 12
        footer.views[1].setContentHuggingPriority(.defaultLow, for: .horizontal)
        place(footer, in: root)
        place(footerNote, in: root)
        NSLayoutConstraint.activate([
            brand.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            brand.topAnchor.constraint(equalTo: root.topAnchor, constant: 64),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            sidebar.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 40),
            sidebar.widthAnchor.constraint(equalToConstant: 174),
            sidebarNote.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            sidebarNote.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -40),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 220),
            divider.topAnchor.constraint(equalTo: root.topAnchor, constant: 32),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),
            divider.widthAnchor.constraint(equalToConstant: 1),
            page.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 32),
            page.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -32),
            page.topAnchor.constraint(equalTo: root.topAnchor, constant: 64),
            page.bottomAnchor.constraint(lessThanOrEqualTo: footerNote.topAnchor, constant: -24),
            footer.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),
            footer.heightAnchor.constraint(equalToConstant: 36),
            footerNote.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            footerNote.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -17),
            next.widthAnchor.constraint(greaterThanOrEqualToConstant: 132),
        ])
    }

    private func rebuildPage() {
        page.arrangedSubviews.forEach { page.removeArrangedSubview($0); $0.removeFromSuperview() }
        sidebar.arrangedSubviews.forEach { sidebar.removeArrangedSubview($0); $0.removeFromSuperview() }
        statusViews = []; audioButton = nil; musicAccessViews = []; wallpaperChoices = []
        page.spacing = step == .chrome ? 12 : 16
        for value in Step.allCases {
            let row = NSStackView(); row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 12
            let icon = NSImageView(image: NSImage(systemSymbolName: value.rawValue < step.rawValue ? "checkmark.circle.fill" : value.symbol, accessibilityDescription: nil) ?? NSImage())
            if settings.appTheme == .original {
                icon.contentTintColor = value == step ? accent : value.rawValue < step.rawValue ? NSColor.systemGreen : .tertiaryLabelColor
            } else {
                icon.contentTintColor = value.rawValue <= step.rawValue ? accent : settings.appTheme.palette.muted
            }
            icon.symbolConfiguration = .init(pointSize: 17, weight: .medium)
            NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 24), icon.heightAnchor.constraint(equalToConstant: 24)])
            let label = mbSetupLabel(value.name, size: 12, weight: value == step ? .semibold : .regular,
                                     role: value == step ? .primary : .secondary)
            row.addArrangedSubview(icon); row.addArrangedSubview(label)
            row.heightAnchor.constraint(equalToConstant: 38).isActive = true
            sidebar.addArrangedSubview(row)
        }
        switch step {
        case .welcome:
            heading("Welcome to Mac Beats", subtitle: "Connect your music, choose where lyrics appear and set up optional beat-reactive light.", eyebrow: "SETUP")
            let illustration = MacBeatsSetupIllustration(accent: accent)
            fill(illustration, height: 226)
            statusPair()
        case .chrome:
            heading("Connect your music", subtitle: "Use Spotify or Apple Music directly, or connect supported music websites in Safari or Chrome. Choose only the players you use.", eyebrow: "STEP 1 OF 4")
            nativeMusicAccess()
            safariAccess()
            let guide = card()
            guide.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20); guide.spacing = 12
            guide.addArrangedSubview(instruction("1", title: "Click Set up Chrome", detail: "For browser playback: the bridge is prepared, and Finder shows the extension folder."))
            guide.addArrangedSubview(instruction("2", title: "Enable the extension", detail: "Turn on Developer mode → Load unpacked. Press ⌘⇧G, paste the folder path below, then choose Select."))
            page.addArrangedSubview(guide); guide.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
            let actions = NSStackView(views: [actionButton("Set up Chrome…", action: #selector(connectChrome)),
                actionButton("Copy path", action: #selector(copyExtensionPath)),
                actionButton("Open folder", action: #selector(showExtensionFolder))])
            actions.orientation = .horizontal; actions.spacing = 10
            page.addArrangedSubview(actions)
            let folder = card(); folder.spacing = 6
            folder.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
            folder.addArrangedSubview(mbSetupLabel("EXTENSION FOLDER", size: 10, weight: .semibold, role: .secondary))
            let path = mbSetupLabel(extensionURL.path, size: 11)
            path.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            path.isSelectable = true; path.maximumNumberOfLines = 3
            path.lineBreakMode = .byCharWrapping; path.cell?.wraps = true
            path.setAccessibilityIdentifier("setup-chrome-extension-path")
            folder.addArrangedSubview(path)
            path.widthAnchor.constraint(equalTo: folder.widthAnchor, constant: -32).isActive = true
            page.addArrangedSubview(folder); folder.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
            paragraph("Refresh your music tab after loading the extension. Chrome requires this one-time approval; the bridge shares song details and playback time only on supported music websites.")
        case .audio:
            heading("Enable beat sync", subtitle: "Optional. Let the screen light react to the selected music app. Lyrics work without this permission.", eyebrow: "STEP 2 OF 4")
            statusCard(.audio)
            let privacy = card()
            privacy.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
            privacy.addArrangedSubview(feature("waveform", title: "Music stays on this Mac", detail: "The selected app is analyzed locally; Chrome includes its other tabs. No microphone, saved audio or uploads."))
            page.addArrangedSubview(privacy); privacy.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
            let button = actionButton("Enable beat sync…", action: #selector(setupAudio))
            audioButton = button
            let permissions = actionButton("Open audio permissions", action: #selector(openAudioPermissions))
            let actions = NSStackView(views: [button, permissions]); actions.spacing = 12; actions.orientation = .horizontal
            page.addArrangedSubview(actions)
            paragraph("macOS may ask for Audio Recording access while music is playing. You can review access any time in System Settings.")
        case .appearance:
            heading("Choose your screens", subtitle: "Pick a starting look. Desktop and lock screen have separate styles and colors; customize more later.", eyebrow: "STEP 3 OF 4")
            let screens = NSStackView(views: [appearanceCard(locked: false), appearanceCard(locked: true)])
            screens.orientation = .horizontal; screens.spacing = 12; screens.distribution = .fillEqually; screens.alignment = .top
            page.addArrangedSubview(screens); screens.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
            paragraph("These are your saved choices. Album colors follow the current artwork; turn them off later for a custom palette.")
        case .wallpaper:
            heading("Choose a Lyric Mode wallpaper", subtitle: "Black paint is the default. Keep it, match each lyric style automatically, or choose your own later in Settings → Lyric Mode → Wallpapers.", eyebrow: "STEP 4 OF 4")
            wallpaperOptions()
            paragraph("Your clock continues to follow the lyric style. Existing preferences change only when you choose an option.")
        case .ready:
            heading("You’re ready to listen", subtitle: "Play a song in your connected music app. Mac Beats follows the playing app automatically. You can return to Setup from Settings.", eyebrow: "MAC BEATS")
            let illustration = MacBeatsSetupIllustration(accent: accent)
            fill(illustration, height: 185)
            statusPair()
            let look = mbSetupLabel("Desktop: \(settings.style.rawValue)  ·  Lock screen: \(settings.lockStyle.rawValue)", size: 12, role: .secondary)
            page.addArrangedSubview(look)
        }
        back.isEnabled = step != .welcome
        next.title = step == .ready ? "Open Mac Beats" : step == .welcome ? "Get started" : "Continue"
        later.isHidden = step == .ready
        footerNote.stringValue = step == .appearance ? "Changes apply only when you choose them." : "Your existing preferences are kept."
        refreshStatus()
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    private func heading(_ title: String, subtitle: String, eyebrow: String) {
        let header = NSStackView(); header.orientation = .vertical; header.alignment = .leading; header.spacing = 10
        header.addArrangedSubview(mbSetupLabel(eyebrow, size: 10, weight: .bold, role: .accent))
        header.addArrangedSubview(mbSetupLabel(title, size: 32, weight: .bold))
        let body = mbSetupLabel(subtitle, size: 14, role: .secondary)
        body.maximumNumberOfLines = 3; body.lineBreakMode = .byWordWrapping; body.cell?.wraps = true
        header.addArrangedSubview(body)
        page.addArrangedSubview(header); header.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
        body.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
    }
    private func paragraph(_ text: String) {
        let label = mbSetupLabel(text, size: 11, role: .secondary)
        label.maximumNumberOfLines = 3; label.lineBreakMode = .byWordWrapping; label.cell?.wraps = true
        page.addArrangedSubview(label); label.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
    }
    private func fill(_ view: NSView, height: CGFloat) {
        page.addArrangedSubview(view)
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalTo: page.widthAnchor), view.heightAnchor.constraint(equalToConstant: height)])
    }
    private func statusPair() {
        let chrome = makeStatus(.chrome), audio = makeStatus(.audio)
        let row = NSStackView(views: [chrome, audio]); row.orientation = .horizontal; row.spacing = 12; row.distribution = .fillEqually
        page.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
    }
    private func makeStatus(_ kind: StatusKind, compact: Bool = false) -> MacBeatsSetupStatusView {
        let view = MacBeatsSetupStatusView(caption: kind == .chrome ? "MUSIC" : "BEAT SYNC", height: compact ? 86 : 102, theme: settings.appTheme)
        statusViews.append((kind, view)); return view
    }
    private func statusCard(_ kind: StatusKind) {
        let view = makeStatus(kind, compact: true); page.addArrangedSubview(view); view.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
    }
    private func card() -> NSStackView {
        let view = MacBeatsSetupCard(theme: settings.appTheme); view.orientation = .vertical; view.alignment = .leading; view.spacing = 18
        view.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        return view
    }
    private func instruction(_ number: String, title: String, detail: String) -> NSView {
        let mark = mbSetupLabel(number, size: 13, weight: .semibold, role: .accent)
        mark.alignment = .center; mark.widthAnchor.constraint(equalToConstant: 24).isActive = true
        return detailRow(mark, title: title, detail: detail)
    }
    private func feature(_ symbol: String, title: String, detail: String) -> NSView {
        let mark = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        mark.contentTintColor = accent; mark.symbolConfiguration = .init(pointSize: 18, weight: .regular)
        mark.widthAnchor.constraint(equalToConstant: 24).isActive = true
        return detailRow(mark, title: title, detail: detail)
    }
    private func detailRow(_ mark: NSView, title: String, detail: String) -> NSView {
        let copy = NSStackView(); copy.orientation = .vertical; copy.alignment = .leading; copy.spacing = 5
        copy.addArrangedSubview(mbSetupLabel(title, size: 13, weight: .semibold))
        let note = mbSetupLabel(detail, size: 11, role: .secondary)
        note.maximumNumberOfLines = 2; note.lineBreakMode = .byWordWrapping; note.cell?.wraps = true
        note.preferredMaxLayoutWidth = 520; copy.addArrangedSubview(note)
        let row = NSStackView(views: [mark, copy]); row.orientation = .horizontal; row.spacing = 12; row.alignment = .top
        return row
    }
    private func safariAccess() {
        let result = card(); result.spacing = 10
        result.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        let title = mbSetupLabel("Safari", size: 14, weight: .semibold)
        let allow = actionButton("Allow…", action: #selector(connectSafari))
        allow.setAccessibilityIdentifier("setup-safari-allow")
        let open = actionButton("Open Safari", action: #selector(openSafari))
        let header = NSStackView(views: [title, NSView(), open, allow]); header.orientation = .horizontal; header.spacing = 10
        let status = mbSetupLabel("Open Safari to connect", size: 11, role: .secondary)
        status.maximumNumberOfLines = 2; status.cell?.wraps = true
        result.addArrangedSubview(header); result.addArrangedSubview(status)
        let guide = mbSetupLabel("1. Allow Mac Beats to automate Safari.\n2. Safari → Settings → Advanced → Show features for web developers.\n3. Develop → Allow JavaScript from Apple Events (or Develop → Developer Settings).", size: 11, role: .secondary)
        guide.maximumNumberOfLines = 0; guide.cell?.wraps = true; result.addArrangedSubview(guide)
        let privacy = mbSetupLabel("This Safari option also applies to other apps you permit to automate Safari. Mac Beats processes song data only from supported music sites. No extension is needed.", size: 10, role: .secondary)
        privacy.maximumNumberOfLines = 0; privacy.cell?.wraps = true; result.addArrangedSubview(privacy)
        for view in [header, status, guide, privacy] { view.widthAnchor.constraint(equalTo: result.widthAnchor, constant: -32).isActive = true }
        musicAccessViews.append(("youtube-music-safari", status, allow))
        page.addArrangedSubview(result); result.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
    }
    private func nativeMusicAccess() {
        let row = NSStackView(); row.orientation = .horizontal; row.spacing = 12; row.distribution = .fillEqually
        for (id, name) in [("spotify-app", "Spotify app"), ("apple-music-app", "Apple Music app")] {
            let result = card(); result.spacing = 8; result.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
            let title = mbSetupLabel(name, size: 13, weight: .semibold)
            let button = actionButton("Allow…", action: #selector(connectNativeMusic(_:))); button.controlSize = .regular
            button.identifier = .init(id); button.setAccessibilityIdentifier("setup-" + id)
            let header = NSStackView(views: [title, NSView(), button]); header.orientation = .horizontal; header.alignment = .centerY; header.spacing = 8
            let status = mbSetupLabel("", size: 10, role: .secondary)
            status.maximumNumberOfLines = 2; status.lineBreakMode = .byWordWrapping; status.cell?.wraps = true
            result.addArrangedSubview(header); result.addArrangedSubview(status)
            header.widthAnchor.constraint(equalTo: result.widthAnchor, constant: -32).isActive = true
            status.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
            musicAccessViews.append((id, status, button))
            row.addArrangedSubview(result)
        }
        page.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
    }
    private func appearanceCard(locked: Bool) -> NSView {
        let result = card(); result.spacing = 10
        result.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        result.addArrangedSubview(mbSetupLabel(locked ? "Lock screen" : "Desktop", size: 17, weight: .semibold))
        result.addArrangedSubview(mbSetupLabel(locked ? "When your Mac is locked" : "While you work", size: 11, role: .secondary))
        result.addArrangedSubview(toggle("Show lyrics", key: locked ? "lockLyrics" : "desktopLyrics", enabled: locked ? settings.lockLyricsEnabled : settings.alwaysVisible))
        let styles = MacBeatsNativeChoiceGroup(layout: .grid)
        let prefix = locked ? "setup-lock-style:" : "setup-desktop-style:"
        styles.identifier = .init(locked ? "lockStyle" : "desktopStyle")
        styles.setAccessibilityLabel(locked ? "Lock screen lyric styles" : "Desktop lyric styles")
        styles.configure(options: LyricVisualStyle.allCases.map { .init(id: prefix + $0.rawValue, title: $0.rawValue, symbol: Self.styleSymbol($0)) },
            selected: prefix + (locked ? settings.lockStyle : settings.style).rawValue, accent: accent)
        styles.onSelect = { [weak self] id in
            guard let self, let style = LyricVisualStyle(rawValue: String(id.dropFirst(prefix.count))) else { return }
            if locked { settings.lockStyle = style } else { settings.style = style }
        }
        result.addArrangedSubview(styles)
        styles.widthAnchor.constraint(equalTo: result.widthAnchor, constant: -32).isActive = true
        styles.heightAnchor.constraint(equalToConstant: 236).isActive = true
        result.addArrangedSubview(toggle("Colors from album art", key: locked ? "lockAlbum" : "desktopAlbum", enabled: locked ? settings.lockAutoSync : settings.autoSync))
        return result
    }
    private func wallpaperOptions() {
        let matched = settings.resolveWallpaper(style: settings.lockStyle, manual: settings.lyricModeWallpaper,
            manualURL: settings.lyricModeWallpaperURL, manualVariant: settings.lyricModeWallpaperDesignVariant, follows: true)
        let black = MacBeatsSetupWallpaperChoice(id: "black", title: "Black paint", detail: "A dark, painted canvas",
            preview: wallpaperPreview(.init(wallpaper: .blackPaint, designVariant: 0, url: nil)), theme: settings.appTheme)
        let match = MacBeatsSetupWallpaperChoice(id: "match", title: "Match style", detail: "Preview: " + settings.lockStyle.rawValue,
            preview: wallpaperPreview(matched), theme: settings.appTheme)
        let later = MacBeatsSetupWallpaperChoice(id: "later", title: "Choose later", detail: "Keep your choice and browse all wallpapers in Settings",
            preview: nil, theme: settings.appTheme, compact: true)
        wallpaperChoices = [black, match, later]
        for choice in wallpaperChoices { choice.target = self; choice.action = #selector(chooseWallpaper(_:)) }
        let row = NSStackView(views: [black, match]); row.orientation = .horizontal; row.spacing = 14; row.distribution = .fillEqually
        row.identifier = .init("setup-wallpaper"); row.setAccessibilityLabel("Lyric Mode wallpaper")
        fill(row, height: 246); fill(later, height: 64)
        black.heightAnchor.constraint(equalTo: row.heightAnchor).isActive = true
        match.heightAnchor.constraint(equalTo: row.heightAnchor).isActive = true
        updateWallpaperChoices()
    }
    private func wallpaperPreview(_ selection: ResolvedStyleWallpaper) -> NSImage? {
        // These are the same bounded image decoder and native scene renderer
        // used by Wallpapers in Settings; setup does not invent a mock canvas.
        let image: CGImage?
        if let style = selection.wallpaper.resolvedSceneStyle(lyrics: settings.lockStyle) {
            image = LyricSceneWallpaper.thumbnail(style: style, size: CGSize(width: 640, height: 360), designVariant: selection.designVariant)
        } else {
            let url = selection.url ?? selection.wallpaper.resourceName.flatMap { wallpaperResources?.appendingPathComponent($0 + ".png") }
            image = url.flatMap { WallpaperLibraryFiles.decode($0, maximumPixelSize: 640) }
        }
        return image.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }
    private func updateWallpaperChoices() {
        let selected = wallpaperChoice ?? (settings.lyricModeWallpaperFollowsStyle ? "match" : settings.lyricModeWallpaper == .blackPaint ? "black" : "later")
        for choice in wallpaperChoices { choice.isChosen = choice.choiceID == selected }
    }
    @objc private func chooseWallpaper(_ sender: MacBeatsSetupWallpaperChoice) {
        wallpaperChoice = sender.choiceID
        switch sender.choiceID {
        case "black": settings.lyricModeWallpaper = .blackPaint; settings.lyricModeWallpaperFollowsStyle = false
        case "match": settings.lyricModeWallpaperFollowsStyle = true
        default: break
        }
        updateWallpaperChoices()
    }
    private static func styleSymbol(_ style: LyricVisualStyle) -> String {
        switch style {
        case .simple: return "text.alignleft"
        case .ship: return "sailboat.fill"
        case .fisheyeVisual: return "viewfinder.circle"
        case .visual: return "waveform"
        case .constellation: return "sparkles"
        case .spotlight: return "light.beacon.max"
        case .ribbon: return "scribble.variable"
        case .divideInk: return "paintbrush.pointed.fill"
        case .sharks: return "water.waves"
        case .moonwalk: return "star.fill"
        case .sunflower: return "sun.max.fill"
        case .spiderVerse: return "burst"
        case .punkRocker: return "bolt.fill"
        case .haikyuu: return "volleyball"
        case .blueLock: return "soccerball"
        case .shinobi: return "hurricane"
        case .alchemy: return "seal"
        default: return "text.quote"
        }
    }
    private func toggle(_ title: String, key: String, enabled: Bool) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: #selector(preferenceChanged(_:)))
        button.state = enabled ? .on : .off; button.identifier = .init(key); button.font = .systemFont(ofSize: 12)
        return button
    }
    private func actionButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded; button.controlSize = .large; return button
    }
    private func place(_ view: NSView, in parent: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(view)
    }

    private func bridgeStatus() -> (String, String, NSColor) {
        if let player = musicPlayers().first(where: { $0.status.hasPrefix("Connected") }) {
            return ("Music is connected", player.name + " · " + player.status, .systemGreen)
        }
        if let snapshot = try? ChromePlaybackReader.readLatest(), snapshot.isAvailableForPresentation(maxAge: 5) {
            let detail = snapshot.title.isEmpty ? "Your music tab is connected." : snapshot.title + (snapshot.artist.isEmpty ? "" : " · " + snapshot.artist)
            return ("Music is connected", detail, .systemGreen)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let manifest = home.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts/com.local.verciclone.bridge.json")
        let bridge = extensionURL.appendingPathComponent("manifest.json")
        if FileManager.default.fileExists(atPath: manifest.path) && FileManager.default.fileExists(atPath: bridge.path) {
            return ("Chrome bridge installed", "Connect a desktop app or play a supported Chrome tab.", accent)
        }
        return ("Choose a music app", "Allow a desktop app, or connect Chrome in the next step.", .secondaryLabelColor)
    }
    private func audioPresentation() -> (String, String, NSColor) {
        switch audioStatus() {
        case .starting:
            return ("Audio is starting…", "You can keep setting up while this finishes.", accent)
        case .ready:
            return ("Audio analysis is working", "The selected music app’s audio is processed on this Mac.", .systemGreen)
        case .needsPermission:
            return ("Audio access needed", "Check Mac Beats in System Settings → Privacy & Security.", accent)
        case .unavailable(let message):
            if message.localizedCaseInsensitiveContains("allow selected-app audio") {
                return ("Allow music-app audio", "Choose Enable beat sync to allow audio from the selected player.", accent)
            }
            if message.localizedCaseInsensitiveContains("pending") || message.localizedCaseInsensitiveContains("starting") {
                return ("Audio is starting…", "You can keep setting up while this finishes.", accent)
            }
            return ("Music Sync isn’t ready yet", "Play music in a connected app, then check audio access.", accent)
        case .unknown:
            return settings.audioReactive
                ? ("Your Music Sync choice is kept", "Play music in a connected app to check audio access.", .secondaryLabelColor)
                : ("Music Sync is optional", "Lyrics and other lighting modes need no audio access.", .secondaryLabelColor)
        }
    }

    @objc private func nextStep() {
        if step == .ready { complete() }
        else if let next = Step(rawValue: step.rawValue + 1) { step = next; rebuildPage() }
    }
    @objc private func previousStep() { if let previous = Step(rawValue: step.rawValue - 1) { step = previous; rebuildPage() } }
    @objc private func skipSetup() { complete() }
    @objc private func connectSafari() { setupMusicApp("safari"); refreshStatus() }
    @objc private func openSafari() { openMusicApp("youtube-music-safari") }
    @objc private func connectChrome() { openChromeExtensions() }
    @objc private func copyExtensionPath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(extensionURL.path, forType: .string)
        footerNote.stringValue = "Folder path copied. In Load unpacked, press ⌘⇧G, then paste."
    }
    @objc private func showExtensionFolder() {
        guard FileManager.default.fileExists(atPath: extensionURL.path) else {
            footerNote.stringValue = "Choose Set up Chrome first to prepare the extension folder."
            return
        }
        NSWorkspace.shared.open(extensionURL)
    }
    @objc private func connectNativeMusic(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue, ["spotify-app", "apple-music-app"].contains(id) else { return }
        let status = musicPlayers().first { $0.id == id }
        if status?.canRequestAccess == true { setupMusicApp(id) }
        else if status?.canOpen == true { openMusicApp(id) }
        refreshStatus()
    }
    @objc private func setupAudio() { requestedAudio = true; enableAudio(); refreshStatus() }
    @objc private func openAudioPermissions() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") { NSWorkspace.shared.open(url) }
    }
    @objc private func preferenceChanged(_ sender: NSButton) {
        let value = sender.state == .on
        switch sender.identifier?.rawValue {
        case "desktopLyrics": settings.alwaysVisible = value
        case "lockLyrics": settings.lockLyricsEnabled = value
        case "desktopAlbum": settings.autoSync = value
        case "lockAlbum": settings.lockAutoSync = value
        default: break
        }
    }
    private func complete() {
        guard !finished else { return }
        finished = true
        timer?.invalidate(); timer = nil
        window?.orderOut(nil)
        finish()
    }
}

private enum MacBeatsSetupTextRole { case primary, secondary, accent }

/// Retain semantic roles when the wizard changes theme. Original keeps native
/// dynamic colors; illustrated themes use their tested primary/muted palette.
@MainActor private final class MacBeatsSetupLabel: NSTextField {
    var role: MacBeatsSetupTextRole = .primary
    func applyTheme(_ theme: MacBeatsAppTheme) {
        let palette = theme.palette
        let color: NSColor
        switch role {
        case .primary: color = palette.text
        case .secondary: color = palette.muted
        case .accent: color = palette.accent
        }
        if textColor != color { textColor = color }
    }
}

/// Setup-only choice cards. Wallpaper pixels come from the actual bundled or
/// categorized image; selecting a card never starts a lyric renderer or clock.
@MainActor final class MacBeatsSetupWallpaperChoice: NSButton {
    let choiceID: String
    let previewImage: NSImage?
    let detail: String
    private let theme: MacBeatsAppTheme
    private let compact: Bool
    var isChosen = false {
        didSet { state = isChosen ? .on : .off; setAccessibilityValue(isChosen ? 1 : 0); needsDisplay = true }
    }
    override var isFlipped: Bool { false }
    init(id: String, title: String, detail: String, preview: NSImage?, theme: MacBeatsAppTheme, compact: Bool = false) {
        self.choiceID = id; self.previewImage = preview; self.detail = detail; self.theme = theme; self.compact = compact
        super.init(frame: .zero)
        self.title = title; self.isBordered = false; setButtonType(.toggle)
        identifier = .init("setup-wallpaper-" + id)
        setAccessibilityIdentifier("setup-wallpaper-" + id)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title + ". " + detail)
        toolTip = compact ? "Keep your saved wallpaper and choose from Wallpapers in Settings later" : title + ": " + detail
    }
    required init?(coder: NSCoder) { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 14, yRadius: 14)
        palette.card.setFill(); outline.fill()
        (isChosen ? palette.accent : palette.border).setStroke(); outline.lineWidth = isChosen ? 2 : 1; outline.stroke()
        if cell?.isHighlighted == true { palette.accent.withAlphaComponent(0.08).setFill(); outline.fill() }
        if compact {
            drawSymbol("slider.horizontal.3", in: NSRect(x: 18, y: bounds.midY - 10, width: 20, height: 20), color: palette.muted)
            drawText(title, in: NSRect(x: 51, y: bounds.midY + 1, width: bounds.width - 98, height: 20), font: .systemFont(ofSize: 13, weight: .semibold), color: palette.text)
            drawText(detail, in: NSRect(x: 51, y: bounds.midY - 18, width: bounds.width - 98, height: 17), font: .systemFont(ofSize: 11), color: palette.muted)
            if isChosen { drawSelection(in: NSRect(x: bounds.maxX - 35, y: bounds.midY - 10, width: 20, height: 20), fill: palette.accent, ink: palette.onAccent) }
        } else {
            let preview = NSRect(x: 12, y: 66, width: max(1, bounds.width - 24), height: max(1, bounds.height - 78))
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: preview, xRadius: 9, yRadius: 9).addClip()
            if let image = previewImage, image.size.width > 0, image.size.height > 0 {
                let scale = max(preview.width / image.size.width, preview.height / image.size.height)
                image.draw(in: NSRect(x: preview.midX - image.size.width * scale / 2, y: preview.midY - image.size.height * scale / 2,
                    width: image.size.width * scale, height: image.size.height * scale), from: .zero, operation: .sourceOver, fraction: 1)
            } else {
                palette.sidebar.setFill(); preview.fill()
                drawText("Preview unavailable", in: preview.insetBy(dx: 15, dy: preview.height / 2 - 9), font: .systemFont(ofSize: 11), color: palette.muted)
            }
            NSGraphicsContext.restoreGraphicsState()
            drawText(title, in: NSRect(x: 16, y: 35, width: bounds.width - 32, height: 23), font: .systemFont(ofSize: 15, weight: .semibold), color: palette.text)
            drawText(detail, in: NSRect(x: 16, y: 15, width: bounds.width - 32, height: 18), font: .systemFont(ofSize: 11), color: palette.muted)
            if isChosen {
                let badge = NSRect(x: preview.maxX - 29, y: preview.maxY - 29, width: 22, height: 22)
                drawSelection(in: badge, fill: NSColor.black.withAlphaComponent(0.66), ink: .white)
            }
        }
        if window?.firstResponder === self {
            palette.accent.withAlphaComponent(0.6).setStroke()
            let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 4), xRadius: 11, yRadius: 11); focus.lineWidth = 1; focus.stroke()
        }
    }
    private func drawText(_ text: String, in rect: NSRect, font: NSFont, color: NSColor) {
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }
    private func drawSymbol(_ name: String, in rect: NSRect, color: NSColor) {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(paletteColors: [color])) else { return }
        symbol.draw(in: rect)
    }
    private func drawSelection(in rect: NSRect, fill: NSColor, ink: NSColor) {
        fill.setFill(); NSBezierPath(ovalIn: rect).fill()
        ink.setStroke(); let check = NSBezierPath()
        check.move(to: NSPoint(x: rect.minX + rect.width * 0.27, y: rect.minY + rect.height * 0.50))
        check.line(to: NSPoint(x: rect.minX + rect.width * 0.43, y: rect.minY + rect.height * 0.34))
        check.line(to: NSPoint(x: rect.minX + rect.width * 0.74, y: rect.minY + rect.height * 0.67))
        check.lineWidth = 2; check.lineCapStyle = .round; check.lineJoinStyle = .round; check.stroke()
    }
}

@MainActor
private func mbSetupLabel(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, role: MacBeatsSetupTextRole = .primary) -> NSTextField {
    let label = MacBeatsSetupLabel(labelWithString: text)
    label.role = role; label.applyTheme(.original)
    label.font = .systemFont(ofSize: size, weight: weight)
    label.lineBreakMode = .byTruncatingTail
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return label
}

/// CGColor is a resolved value. Refresh layer-backed card colors when the
/// effective drawing appearance changes instead of retaining the first RGB.
@MainActor private func mbSetupCardSurface(_ view: NSView, theme: MacBeatsAppTheme) {
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
        view.layer?.backgroundColor = theme.palette.card.cgColor
        view.layer?.borderColor = theme.palette.border.cgColor
    }
}

@MainActor private final class MacBeatsSetupCard: NSStackView {
    var theme: MacBeatsAppTheme { didSet { if oldValue != theme { refreshSurface() } } }
    init(theme: MacBeatsAppTheme) {
        self.theme = theme; super.init(frame: .zero)
        wantsLayer = true; layer?.cornerRadius = 16; layer?.borderWidth = 1
        refreshSurface()
    }
    required init?(coder: NSCoder) { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refreshSurface() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshSurface() }
    private func refreshSurface() { mbSetupCardSurface(self, theme: theme) }
}

@MainActor
private final class MacBeatsSetupStatusView: NSView {
    private let title = mbSetupLabel("", size: 12, weight: .semibold)
    private let detail = mbSetupLabel("", size: 11, role: .secondary)
    private let dot = NSImageView()
    var theme: MacBeatsAppTheme { didSet { if oldValue != theme { refreshSurface() } } }
    init(caption: String, height: CGFloat, theme: MacBeatsAppTheme) {
        self.theme = theme
        super.init(frame: .zero)
        wantsLayer = true; layer?.cornerRadius = 14
        layer?.borderWidth = 1; refreshSurface()
        let heading = mbSetupLabel(caption, size: 9, weight: .bold, role: .secondary)
        dot.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)
        dot.symbolConfiguration = .init(pointSize: 7, weight: .regular)
        let status = NSStackView(views: [dot, title]); status.orientation = .horizontal; status.alignment = .centerY; status.spacing = 7
        let stack = NSStackView(views: [heading, status, detail]); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false; addSubview(stack)
        detail.maximumNumberOfLines = 2; detail.lineBreakMode = .byWordWrapping; detail.cell?.wraps = true
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            detail.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }
    required init?(coder: NSCoder) { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refreshSurface() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshSurface() }
    private func refreshSurface() { mbSetupCardSurface(self, theme: theme) }
    func update(title: String, detail: String, tone: NSColor) {
        self.title.stringValue = title; self.detail.stringValue = detail; dot.contentTintColor = tone
        setAccessibilityLabel(title + ". " + detail)
    }
}

@MainActor
private final class MacBeatsSetupBackdrop: NSView {
    var theme: MacBeatsAppTheme { didSet { if oldValue != theme { needsDisplay = true } } }
    init(frame: NSRect, theme: MacBeatsAppTheme) { self.theme = theme; super.init(frame: frame) }
    required init?(coder: NSCoder) { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        palette.sidebar.setFill(); bounds.fill()
        guard theme != .original else { return }
        let tint = NSGradient(starting: palette.accent.withAlphaComponent(0.11), ending: .clear)
        tint?.draw(in: NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 490, y: bounds.maxY - 440, width: 720, height: 600)), angle: -45)
        NSColor.white.withAlphaComponent(0.016).setFill()
        NSRect(x: 0, y: 0, width: 220, height: bounds.height).fill()
    }
}

@MainActor
private final class MacBeatsSetupIllustration: NSView {
    private let accent: NSColor
    init(accent: NSColor) { self.accent = accent; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        let screen = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: screen, xRadius: 18, yRadius: 18)
        NSColor(srgbRed: 0.025, green: 0.025, blue: 0.035, alpha: 1).setFill(); path.fill()
        NSGraphicsContext.saveGraphicsState(); path.addClip()
        let colors = [accent.blended(withFraction: 0.3, of: .white) ?? accent, accent.withAlphaComponent(0.8)]
        let rim = NSGradient(colors: colors)
        let outer = NSBezierPath(roundedRect: screen.insetBy(dx: 9, dy: 9), xRadius: 13, yRadius: 13)
        let glow = NSShadow(); glow.shadowColor = accent.withAlphaComponent(0.45); glow.shadowBlurRadius = 20; glow.shadowOffset = .zero
        NSGraphicsContext.saveGraphicsState(); glow.set()
        rim?.draw(in: outer, angle: 25)
        NSGraphicsContext.restoreGraphicsState()
        NSColor(srgbRed: 0.025, green: 0.025, blue: 0.035, alpha: 1).setFill()
        NSBezierPath(roundedRect: screen.insetBy(dx: 12, dy: 12), xRadius: 10, yRadius: 10).fill()
        let center = NSPoint(x: bounds.midX, y: bounds.midY + 1)
        let points = [NSPoint(x: center.x - 178, y: center.y + 32), NSPoint(x: center.x - 96, y: center.y - 47),
                      NSPoint(x: center.x + 92, y: center.y + 42), NSPoint(x: center.x + 181, y: center.y - 27)]
        NSColor.white.withAlphaComponent(0.13).setStroke()
        for point in points { let line = NSBezierPath(); line.move(to: center); line.line(to: point); line.lineWidth = 0.6; line.stroke() }
        for (index, point) in points.enumerated() {
            let star = NSBezierPath(); star.move(to: NSPoint(x: point.x - 4, y: point.y)); star.line(to: NSPoint(x: point.x + 4, y: point.y))
            star.move(to: NSPoint(x: point.x, y: point.y - 4)); star.line(to: NSPoint(x: point.x, y: point.y + 4)); star.lineWidth = 0.8
            accent.withAlphaComponent(index.isMultiple(of: 2) ? 0.75 : 0.4).setStroke(); star.stroke()
        }
        let title = "FEEL THE MUSIC" as NSString
        let titleFont = NSFont.systemFont(ofSize: 30, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: NSColor.white.withAlphaComponent(0.94), .kern: -0.8]
        let titleSize = title.size(withAttributes: attributes)
        title.draw(at: NSPoint(x: center.x - titleSize.width / 2, y: center.y - titleSize.height / 2), withAttributes: attributes)
        let caption = "LYRICS  ·  LIGHT  ·  ONE RHYTHM" as NSString
        let captionAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 8, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.78), .kern: 1.5]
        let captionSize = caption.size(withAttributes: captionAttributes)
        caption.draw(at: NSPoint(x: center.x - captionSize.width / 2, y: screen.minY + 30), withAttributes: captionAttributes)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.08).setStroke(); path.lineWidth = 1; path.stroke()
    }
}

import AppKit

/// The status item is a shortcut surface. Detailed customization has one home
/// in the app, rather than a second collection of font and color controls.
enum MacBeatsMenuAction: Hashable, CaseIterable {
    case openApp, playPause, previousTrack, nextTrack, openMusic
    case toggleDesktopLyrics, toggleDesktopAlbumColors, desktopSettings
    case toggleLockLyrics, toggleLockControls, toggleCompactControls, lockSettings
    case toggleLighting, lightingSettings
    case sourceSettings, studio, retry, importLyrics, earlier, later, resetTiming
    case playbackSettings, displaySettings, setupSettings
    case settings, about, runInBackground, quitCompletely, exitLyricModes
}

struct MacBeatsMenuState {
    var trackTitle = ""
    var timingDescription = "Waiting for music"
    var sourceTitle = "Automatic"
    var isConnected = false
    var isPaused = true
    var desktopLyrics = false
    var desktopAlbumColors = true
    var lockLyrics = true
    var lockControlsHidden = false
    var lockControlsCollapsed = false
    var lighting = false
    var trackTimingOffset = 0.0
    var activeLyricModeDisplayCount = 0
}

@MainActor final class MacBeatsStatusMenu: NSObject {
    /// AppKit sizes a menu to its widest row. Character counts do not bound
    /// emoji, CJK or provider attribution widths in the actual menu font.
    static let maximumStatusTextWidth: CGFloat = 220
    private final class Command: NSObject {
        let action: MacBeatsMenuAction
        init(_ action: MacBeatsMenuAction) { self.action = action }
    }
    private let dispatch: (MacBeatsMenuAction) -> Void
    init(dispatch: @escaping (MacBeatsMenuAction) -> Void) { self.dispatch = dispatch }

    func rebuild(_ menu: NSMenu, state: MacBeatsMenuState) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let menuFont = menu.font ?? NSFont.menuFont(ofSize: 0)
        menu.addItem(information(state.trackTitle.isEmpty ? "Mac Beats" : state.trackTitle, font: menuFont))
        menu.addItem(information(state.timingDescription, font: menuFont))
        menu.addItem(.separator())
        menu.addItem(item("Open Mac Beats", .openApp))
        if state.activeLyricModeDisplayCount > 0 {menu.addItem(item("Exit All Lyric Modes", .exitLyricModes))}

        menu.addItem(group("Playback", symbol: "playpause", [
            item(state.isPaused ? "Play" : "Pause", .playPause, enabled: state.isConnected),
            item("Previous", .previousTrack, enabled: state.isConnected),
            item("Next", .nextTrack, enabled: state.isConnected),
            .separator(), item("Open Music App", .openMusic)
        ]))

        menu.addItem(group("Appearance", symbol: "sparkles", [
            group("Desktop", [
                item("Show Lyrics", .toggleDesktopLyrics, checked: state.desktopLyrics),
                item("Album Colors", .toggleDesktopAlbumColors, checked: state.desktopAlbumColors),
                .separator(), item("Customize…", .desktopSettings)
            ]),
            group("Lock Screen", [
                item("Show Lyrics", .toggleLockLyrics, checked: state.lockLyrics),
                item("Show Controls", .toggleLockControls, checked: !state.lockControlsHidden),
                item("Compact Controls", .toggleCompactControls, enabled: !state.lockControlsHidden, checked: state.lockControlsCollapsed),
                .separator(), item("Customize…", .lockSettings)
            ]),
            group("Lights", [
                item("Show Lights", .toggleLighting, checked: state.lighting),
                .separator(), item("Customize…", .lightingSettings)
            ])
        ]))

        let source = item("Source & Sync…", .sourceSettings)
        source.toolTip = "Current preference: \(state.sourceTitle)"
        let timing = state.trackTimingOffset.isFinite ? state.trackTimingOffset : 0
        let timingTitle = abs(timing) < 0.0001 ? "Timing" : String(format: "Timing (%+.1f s)", timing)
        let timingMenu = group(compactTitle(timingTitle, font: menuFont), [
            item("Earlier (+0.1 s)", .earlier, enabled: state.isConnected),
            item("Later (−0.1 s)", .later, enabled: state.isConnected),
            item("Reset Timing", .resetTiming, enabled: state.isConnected && abs(timing) >= 0.0001),
            .separator(), item("Timing Settings…", .playbackSettings)
        ])
        timingMenu.toolTip = timingTitle
        menu.addItem(group("Lyrics", symbol: "text.quote", [
            source,
            item("Try Again", .retry, enabled: state.isConnected),
            item("Import Lyrics…", .importLyrics, enabled: state.isConnected),
            timingMenu,
            .separator(), item("Styles…", .studio)
        ]))

        menu.addItem(group("Settings", symbol: "slider.horizontal.3", [
            item("All Settings…", .settings, key: ","),
            item("Displays…", .displaySettings),
            item("Setup…", .setupSettings),
            .separator(), item("About Mac Beats", .about)
        ]))
        menu.addItem(.separator())
        let background = item("Run in Background", .runInBackground, key: "q")
        background.toolTip = "Close app windows; lyrics, lights and the menu bar keep working."
        menu.addItem(background)
        let quit = item("Quit Completely", .quitCompletely)
        quit.toolTip = "Stop Mac Beats, lyrics and lights until you open it again."
        menu.addItem(quit)
    }

    private func item(_ title: String, _ action: MacBeatsMenuAction, enabled: Bool = true, checked: Bool? = nil, key: String = "") -> NSMenuItem {
        let result = NSMenuItem(title: title, action: #selector(invoke(_:)), keyEquivalent: key)
        result.target = self
        result.representedObject = Command(action)
        result.isEnabled = enabled
        if let checked { result.state = checked ? .on : .off }
        return result
    }

    private func group(_ title: String, symbol: String? = nil, _ children: [NSMenuItem]) -> NSMenuItem {
        let result = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        submenu.autoenablesItems = false
        for child in children { submenu.addItem(child) }
        result.submenu = submenu
        if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) {
            image.size = NSSize(width: 16, height: 16)
            image.isTemplate = true
            result.image = image
        }
        return result
    }

    private func information(_ text: String, font: NSFont) -> NSMenuItem {
        let normalized = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let result = NSMenuItem(title: compactTitle(normalized, font: font), action: nil, keyEquivalent: "")
        result.isEnabled = false
        result.toolTip = normalized
        return result
    }

    private func compactTitle(_ text: String, font: NSFont) -> String {
        func width(_ value: String) -> CGFloat { (value as NSString).size(withAttributes: [.font: font]).width }
        guard width(text) > Self.maximumStatusTextWidth else { return text }
        // Swift Character boundaries preserve joined emoji, flags, combining
        // marks and Japanese graphemes when choosing the longest fitting prefix.
        let characters = Array(text)
        var lower = 0, upper = characters.count
        while lower < upper {
            let midpoint = (lower + upper + 1) / 2
            let title = String(characters.prefix(midpoint)) + "…"
            if width(title) <= Self.maximumStatusTextWidth { lower = midpoint }
            else { upper = midpoint - 1 }
        }
        return String(characters.prefix(lower)) + "…"
    }

    @objc private func invoke(_ item: NSMenuItem) {
        guard item.isEnabled, let command = item.representedObject as? Command else { return }
        dispatch(command.action)
    }
}

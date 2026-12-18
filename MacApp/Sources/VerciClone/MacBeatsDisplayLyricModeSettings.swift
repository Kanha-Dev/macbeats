import AppKit
import SwiftUI

/// The launcher uses the same physical-display inventory as the renderer.
/// Sessions are temporary; only each display's appearance is saved.
@MainActor struct BeatsDisplayLyricModeLaunchButton: View {
    @ObservedObject var model: MacBeatsViewModel
    @BeatsUIState(wrappedValue: false) private var showsDisplays: Bool
    @Environment(\.macBeatsTheme) private var theme
    private var displays: [DisplayDescriptor] { DisplayTopology.current().renderDisplays }
    private var singleActive: Bool { displays.count == 1 && model.music.activeLyricModeDisplayIDs.contains(displays[0].id) }
    var body: some View {
        Button {
            if displays.count == 1 { model.toggleDisplayLyricMode(displays[0].id) }
            else { showsDisplays.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: singleActive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                Text(singleActive ? "Exit Lyric Mode" : "Lyric Mode")
                if displays.count > 1 { Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)) }
            }.beatsFont(11, weight: .semibold).padding(.horizontal, 12).frame(height: 32)
                .foregroundStyle(Color(nsColor: theme.palette.onAccent))
                .background(Color(nsColor: theme.palette.accent), in: Capsule())
        }.buttonStyle(BeatsActionButtonStyle(theme: theme, plain: true))
            .disabled(displays.isEmpty)
            .accessibilityIdentifier("now-playing-lyric-mode")
            .help(displays.count == 1 ? (singleActive ? "Exit Lyric Mode on \(displays[0].name)" : "Show a full-screen scene on \(displays[0].name)") : "Choose a display for full-screen lyrics")
            .popover(isPresented: $showsDisplays, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Lyric Mode").beatsFont(18, weight: .semibold, heading: true)
                        Spacer()
                        Button { showsDisplays = false } label: { Image(systemName: "xmark").frame(width: 28, height: 28) }
                            .accessibilityLabel("Close display chooser")
                    }
                    Text(model.settings.displaySettingsLinked ? "Choose a display. Appearance is shared; playback stays independent." : "Choose a display. Each keeps its own scene.").beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted))
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(displays, id: \.id) { display in
                                Button { model.toggleDisplayLyricMode(display.id); showsDisplays = false } label: {
                                    BeatsDisplayLyricModeRow(display: display, active: model.music.activeLyricModeDisplayIDs.contains(display.id))
                                }.buttonStyle(BeatsActionButtonStyle(theme: theme, plain: true))
                                    .accessibilityIdentifier("lyric-mode-launch-" + display.id)
                            }
                        }
                    }.frame(maxHeight: min(360, CGFloat(displays.count) * 82))
                    if !model.music.activeLyricModeDisplayIDs.isEmpty {
                        Button("Exit on all displays") { model.control("stopAllDisplayLyricModes"); showsDisplays = false }
                            .accessibilityIdentifier("lyric-mode-stop-all")
                    }
                    Button("Display settings") { showsDisplays = false; model.displayLyricModeEditorID = nil; model.navigate(to: .settings, settings: .displays) }
                        .accessibilityIdentifier("lyric-mode-open-display-settings")
                }.padding(20).frame(width: 370).environment(\.macBeatsTheme, theme)
                    .buttonStyle(BeatsActionButtonStyle(theme: theme))
                    .foregroundStyle(Color(nsColor: theme.palette.text))
            }
    }
}

@MainActor private struct BeatsDisplayLyricModeRow: View {
    let display: DisplayDescriptor
    let active: Bool
    @Environment(\.macBeatsTheme) private var theme
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display").font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color(nsColor: theme.palette.accent)).frame(width: 34)
            VStack(alignment: .leading, spacing: 5) {
                Text(display.name).beatsFont(12, weight: .semibold).lineLimit(2)
                Text(BeatsDisplayLyricModeSettings.displayDetail(display)).beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.muted))
            }.frame(maxWidth: .infinity, alignment: .leading)
            Label(active ? "Exit" : "Start", systemImage: active ? "stop.fill" : "play.fill").beatsFont(11, weight: .semibold)
                .foregroundStyle(Color(nsColor: theme.palette.accent))
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: theme.palette.accent).opacity(active ? 0.12 : 0.045), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(nsColor: theme.palette.border)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

@MainActor struct BeatsDisplayLyricModeSettings: View {
    @ObservedObject var model: MacBeatsViewModel
    @Environment(\.macBeatsTheme) private var theme
    private var topology: DisplayTopology { DisplayTopology.current() }
    private var disconnected: [(String, DisplayLyricModeProfile)] {
        model.settings.displayLyricModeProfiles.filter { topology.canonicalID($0.key) == nil }
            .sorted { $0.value.displayName.localizedStandardCompare($1.value.displayName) == .orderedAscending }
    }
    var body: some View {
        if let id = model.displayLyricModeEditorID, model.displayLyricProfile(for: id) != nil {
            BeatsDisplayLyricModeEditor(model: model, displayID: id).id(id)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Full-screen Lyric Mode").beatsFont(16, weight: .semibold, heading: true)
                    Text("An immersive scene while your Mac is unlocked. Customize each display, or share one appearance across all screens. High refresh animations follow each display.")
                        .beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted)).fixedSize(horizontal: false, vertical: true)
                }
                BeatsDisplaySettingsSyncCard(model:model)
                ForEach(topology.renderDisplays, id: \.id) { display in
                    HStack(spacing: 12) {
                        Button { model.editDisplayLyricProfile(display.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display").font(.system(size: 23)).foregroundStyle(Color(nsColor: theme.palette.accent)).frame(width: 34)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(display.name).beatsFont(13, weight: .semibold).lineLimit(2)
                                    Text(Self.displayDetail(display)).beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.muted))
                                    Text(model.settings.displayLyricModeProfile(for: display).style.rawValue + " · " + (model.music.activeLyricModeDisplayIDs.contains(display.id) ? "Active" : "Ready"))
                                        .beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.accent))
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(BeatsActionButtonStyle(theme: theme, plain: true)).accessibilityIdentifier("display-lyric-profile-" + display.id)
                        Button(model.music.activeLyricModeDisplayIDs.contains(display.id) ? "Exit" : "Start") { model.toggleDisplayLyricMode(display.id) }
                            .accessibilityIdentifier("display-lyric-toggle-" + display.id)
                    }.padding(14).background(Color(nsColor: theme.palette.text).opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                }
                if topology.renderDisplays.isEmpty { Text("No display is available.").beatsFont(12).foregroundStyle(Color(nsColor: theme.palette.muted)) }
                if !model.music.activeLyricModeDisplayIDs.isEmpty {
                    Button("Exit Lyric Mode on all displays") { model.control("stopAllDisplayLyricModes") }.accessibilityIdentifier("display-lyric-stop-all")
                }
                if !disconnected.isEmpty {
                    Divider()
                    Text("Disconnected displays").beatsFont(12, weight: .semibold)
                    Text("Their settings are kept. A scene starts only on its own display when you reconnect it.").beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted))
                    ForEach(disconnected, id: \.0) { id, profile in
                        Button { model.editDisplayLyricProfile(id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "display.trianglebadge.exclamationmark").frame(width: 24)
                                VStack(alignment: .leading, spacing: 4) { Text(profile.displayName).beatsFont(12, weight: .medium); Text((model.displayLyricProfile(for: id)?.style ?? profile.style).rawValue + " · Settings saved").beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.muted)) }
                                Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                            }.padding(.vertical, 6).contentShape(Rectangle())
                        }.buttonStyle(BeatsActionButtonStyle(theme: theme, plain: true)).accessibilityIdentifier("display-lyric-disconnected-" + id)
                    }
                }
                Text("Mirrored displays share one scene. Exit from the player or the Mac Beats menu bar.").beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted))
            }.padding(BeatsAppLayout.cardInset).modifier(BeatsThemeCardModifier()).background(BeatsWorkspaceBoundary(identifier: "display-lyric-mode-settings"))
        }
    }
    static func displayDetail(_ display: DisplayDescriptor) -> String {
        let size = "\(Int(display.frame.width)) × \(Int(display.frame.height))"
        let refresh = DisplayTopology.screen(for: display.id).map { " · Up to \(BeatsRefreshRatePolicy.framesPerSecond(hardwareMaximum: $0.maximumFramesPerSecond)) Hz" } ?? ""
        return size + refresh + (display.isPrimary ? " · Main display" : "") + (display.identityIsPersistent ? "" : " · Temporary display identity")
    }
}

private enum BeatsDisplayProfileSection: String, CaseIterable {
    case overview = "Display scene", style = "Lyric style", wallpaper = "Wallpapers", clock = "Clock", colors = "Colors", text = "Text & motion", player = "Player & lights"
    var symbol: String {
        switch self {
        case .overview: return "display"
        case .style: return "textformat.size"
        case .wallpaper: return "photo"
        case .clock: return "clock"
        case .colors: return "paintpalette"
        case .text: return "textformat"
        case .player: return "play.rectangle"
        }
    }
}

@MainActor private struct BeatsDisplayLyricModeEditor: View {
    @ObservedObject var model: MacBeatsViewModel
    let displayID: String
    @BeatsUIState(wrappedValue: .overview) private var section: BeatsDisplayProfileSection
    @Environment(\.macBeatsTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var profile: DisplayLyricModeProfile { model.displayLyricProfile(for: displayID) ?? .init() }
    private var display: DisplayDescriptor? { DisplayTopology.current().renderDisplays.first { $0.id == displayID } }
    private var accent: Color { Color(nsColor: theme.palette.accent) }
    private var muted: Color { Color(nsColor: theme.palette.muted) }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                Button { if section == .overview { model.displayLyricModeEditorID = nil } else { changeSection(.overview) } } label: {
                    Label(section == .overview ? "Displays" : "Display scene", systemImage: "chevron.left").beatsFont(12, weight: .semibold)
                }.accessibilityIdentifier("display-profile-back")
                Spacer(minLength: 8)
                if display != nil {
                    Button(model.music.activeLyricModeDisplayIDs.contains(displayID) ? "Exit Lyric Mode" : "Start Lyric Mode") { model.toggleDisplayLyricMode(displayID) }
                        .accessibilityIdentifier("display-profile-start")
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(display?.name ?? profile.displayName).beatsFont(22, weight: .semibold, heading: true)
                Text(display.map(BeatsDisplayLyricModeSettings.displayDetail) ?? "Disconnected · Your settings are kept").beatsFont(11).foregroundStyle(muted)
            }
            if section == .overview {
                Text(model.settings.displaySettingsLinked ? "These appearance settings are shared by all displays. Starting and exiting stays independent." : "These settings affect only this display’s unlocked Lyric Mode.").beatsFont(11).foregroundStyle(muted)
                ForEach(BeatsDisplayProfileSection.allCases.filter { $0 != .overview }, id: \.self) { target in
                    Button { changeSection(target) } label: {
                        HStack(spacing: 13) {
                            Image(systemName: target.symbol).font(.system(size: 19)).foregroundStyle(accent).frame(width: 28)
                            VStack(alignment: .leading, spacing: 5) { Text(target.rawValue).beatsFont(13, weight: .semibold); Text(summary(target)).beatsFont(11).foregroundStyle(muted).lineLimit(2) }
                            Spacer(minLength: 8); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(muted)
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).modifier(BeatsThemeCardModifier())
                    }.buttonStyle(BeatsActionButtonStyle(theme: theme, plain: true)).accessibilityIdentifier("display-profile-section-" + target.rawValue)
                }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    Text(section.rawValue).beatsFont(16, weight: .semibold, heading: true)
                    editorContent
                }.padding(BeatsAppLayout.cardInset).modifier(BeatsThemeCardModifier())
            }
        }.background(BeatsWorkspaceBoundary(identifier: "display-profile-editor"))
    }
    @ViewBuilder private var editorContent: some View {
        switch section {
        case .overview: EmptyView()
        case .style:
            BeatsPreferenceGallery(label: "Display lyric style", selection: binding(\.style), choices: LyricVisualStyle.allCases.map {
                BeatsPreferenceChoice(value: $0, title: $0.rawValue, detail: "Full-screen lyric composition", symbol: "textformat.size", identifier: "display-lyric-style-\($0.rendererIndex)")
            })
        case .wallpaper:
            BeatsWallpaperStudio(settings: model.settings, artwork: model.music.artwork, lyricStyle: profile.style,
                followsStyle: Binding(get: { profile.wallpaperFollowsStyle ?? (profile.wallpaper == .matchLyrics) }, set: { value in
                    model.updateDisplayLyricProfile(displayID) { p in
                        p.wallpaperFollowsStyle = value
                    }
                }), manual: wallpaperAdapter, onChange: { model.revision += 1 }).id(displayID)
        case .clock:
            Text("Choose a face, then drag the clock in Live preview or adjust its position below.").beatsFont(11).foregroundStyle(muted)
            BeatsClockGallery(selection: binding(\.clockStyle), lyricTheme: lyricTheme).frame(height: 330)
            slider("Horizontal position", value: binding(\.clockX), range: 0...1)
            slider("Vertical position", value: binding(\.clockY), range: 0...1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { clockPresets }
                VStack(alignment: .leading, spacing: 8) { clockPresets }
            }
        case .colors:
            Toggle("Match album artwork", isOn: binding(\.autoSync)).accessibilityIdentifier("display-profile-auto-colors")
            Text(model.settings.displaySettingsLinked ? "These custom colors apply to every display while sharing is on." : "Custom colors are saved separately for this display.").beatsFont(11).foregroundStyle(muted)
            ColorPicker("Lyrics", selection: color(\.primary), supportsOpacity: false)
            ColorPicker("Active word", selection: color(\.highlight), supportsOpacity: false)
            ColorPicker("Details", selection: color(\.secondary), supportsOpacity: false)
        case .text:
            slider("Text size", value: binding(\.fontScale), range: 0.45...1.8)
            slider("Animation", value: binding(\.animationIntensity), range: 0...2)
            slider("Opacity", value: binding(\.opacity), range: 0.2...1)
            Text("More screen area fits more words. Text size remains independent.").beatsFont(11).foregroundStyle(muted)
            BeatsPreferenceGallery(label: "Display typeface", selection: binding(\.fontName), choices: ["System", "SF Rounded", "New York", "Helvetica Neue", "Avenir Next", "Futura", "Didot"].map {
                BeatsPreferenceChoice(value: $0, title: $0 == "System" ? "SF Pro" : $0, detail: "Base typeface for flexible styles", symbol: "textformat", identifier: "display-typeface-" + $0, fontName: $0 == "System" ? "SF Pro" : $0)
            })
        case .player:
            Toggle("Start with compact player", isOn: binding(\.controlsCollapsed)).accessibilityIdentifier("display-profile-compact-player")
            Toggle("Show screen lights", isOn: binding(\.showLights)).accessibilityIdentifier("display-profile-lights")
            Text("Uses your screen-light design. Lights fade when playback pauses or stops.").beatsFont(11).foregroundStyle(muted)
        }
    }
    private var colors: (NSColor, NSColor, NSColor) { profile.autoSync ? model.previewPalette : (profile.primary.nsColor, profile.highlight.nsColor, profile.secondary.nsColor) }
    private var lyricTheme: LockControlsTheme { .init(style: profile.style, primary: colors.0, accent: colors.1, secondary: colors.2) }
    private var wallpaperAdapter: MacBeatsWallpaperSelectionAdapter {
        .init(scopeID: displayID, read: {
            var p = model.displayLyricProfile(for: displayID) ?? .init(); p.wallpaper = .custom
            return (model.displayLyricProfile(for: displayID)?.wallpaper ?? .chocolate, p.customImagePath, p.wallpaperURL)
        }, selectWallpaper: { selected in model.updateDisplayLyricProfile(displayID) { $0.wallpaper = selected } },
              selectImage: { url in model.updateDisplayLyricProfile(displayID) { $0.setCustomImage(url) } },
              lyricStyle: { model.displayLyricProfile(for: displayID)?.style ?? .simple },
               designVariant: { profile.wallpaperDesignVariant ?? 0 }, selectDesign: { selected, variant in
                   model.updateDisplayLyricProfile(displayID) { $0.wallpaper = selected; $0.wallpaperDesignVariant = variant }
               })
    }
    private func binding<Value>(_ key: WritableKeyPath<DisplayLyricModeProfile, Value>) -> Binding<Value> {
        Binding(get: { (model.displayLyricProfile(for: displayID) ?? .init())[keyPath: key] }, set: { value in model.updateDisplayLyricProfile(displayID) { $0[keyPath: key] = value } })
    }
    private func color(_ key: WritableKeyPath<DisplayLyricModeProfile, DisplayLyricColor>) -> Binding<Color> {
        Binding(get: { Color(nsColor: (model.displayLyricProfile(for: displayID) ?? .init())[keyPath: key].nsColor) }, set: { value in
            model.updateDisplayLyricProfile(displayID) { $0.autoSync = false; $0[keyPath: key] = DisplayLyricColor(NSColor(value)) }
        })
    }
    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(spacing: 8) {
            HStack { Text(title); Spacer(); Text("\(Int(value.wrappedValue * 100))%").font(.system(size: 11, design: .monospaced)).foregroundStyle(muted) }
            Slider(value: value, in: range).accessibilityLabel(title).frame(minHeight: BeatsAppLayout.actionHeight)
        }
    }
    @ViewBuilder private var clockPresets: some View {
        Button("Top left") { model.updateDisplayLyricProfile(displayID) { $0.clockPosition = .init(x: 0.18, y: 0.84) } }
        Button("Top center") { model.updateDisplayLyricProfile(displayID) { $0.clockPosition = .init(x: 0.5, y: 0.86) } }
        Button("Lower left") { model.updateDisplayLyricProfile(displayID) { $0.clockPosition = .init(x: 0.18, y: 0.34) } }
    }
    private func changeSection(_ next: BeatsDisplayProfileSection) { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { section = next } }
    private func summary(_ target: BeatsDisplayProfileSection) -> String {
        switch target {
        case .overview: return ""
        case .style: return profile.style.rawValue
        case .wallpaper: return profile.wallpaper == .custom ? URL(fileURLWithPath: profile.customImagePath).deletingPathExtension().lastPathComponent : profile.wallpaper.rawValue
        case .clock: return profile.clockStyle.rawValue
        case .colors: return profile.autoSync ? "Album artwork" : "Custom palette"
        case .text: return "\(Int(profile.fontScale * 100))% text size"
        case .player: return (profile.controlsCollapsed ? "Compact player" : "Expanded player") + (profile.showLights ? " · Lights on" : " · Lights off")
        }
    }
}

@MainActor struct BeatsDisplayLyricProfilePreview: View {
    @ObservedObject var model: MacBeatsViewModel
    let displayID: String
    var body: some View {
        if let p = model.displayLyricProfile(for: displayID) {
            let colors = p.autoSync ? model.previewPalette : (p.primary.nsColor, p.highlight.nsColor, p.secondary.nsColor)
            let size = DisplayTopology.current().renderDisplays.first { $0.id == displayID }?.frame.size
            let resolved = model.settings.resolveWallpaper(style: p.style, manual: p.wallpaper,
                manualURL: model.settings.displayLyricModeWallpaperURL(for: displayID, profile: p), manualVariant: p.wallpaperDesignVariant ?? 0,
                follows: p.wallpaperFollowsStyle ?? (p.wallpaper == .matchLyrics))
            BeatsModePreview(presentation: .init(clockStyle: p.clockStyle, clockPosition: p.clockPosition, wallpaper: resolved.wallpaper,
                wallpaperURL: resolved.url, reservesAuthenticationArea: false, wallpaperDesignVariant: resolved.designVariant),
                theme: .init(style: p.style, primary: colors.0, accent: colors.1, secondary: colors.2),
                artwork: model.music.artwork, source: model.livePresentation,
                appearance: .init(style: p.style, primary: colors.0, highlight: colors.1, secondary: colors.2,
                    fontName: p.fontName, fontScale: p.fontScale, autoSync: p.autoSync, darkBackdrop: true, opacity: p.opacity, animationIntensity: p.animationIntensity,
                    blueLockDesign: p.blueLockDesign ?? model.settings.blueLockDesign),
                clockPositionChanged: { point in model.updateDisplayLyricProfile(displayID) { $0.clockPosition = point } },
                live: model.previewContent == .live, displaySize: size, controlsCollapsed: p.controlsCollapsed, controlsHidden: p.controlsHidden)
        }
    }
}

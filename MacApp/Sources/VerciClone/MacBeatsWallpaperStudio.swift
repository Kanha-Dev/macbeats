import AppKit
import SwiftUI

/// A shared category library with a separate follow/manual policy per surface or display.
@MainActor struct BeatsWallpaperStudio: View {
    let settings: AppSettings
    let artwork: NSImage?
    let lyricStyle: LyricVisualStyle
    @Binding var followsStyle: Bool
    let manual: MacBeatsWallpaperSelectionAdapter
    let onChange: () -> Void
    @BeatsUIState(wrappedValue: nil) private var category: MacBeatsWallpaperCategory?
    @BeatsUIState(wrappedValue: false) private var showsAll: Bool
    @Environment(\.macBeatsTheme) private var theme
    private var editing: MacBeatsWallpaperCategory {
        category ?? (!followsStyle && manual.read().wallpaper.resourceName != nil ? .original : .style(lyricStyle))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            albumArtworkChoice
            Toggle("Match wallpaper to lyric style", isOn: Binding(get: { followsStyle }, set: { value in
                if !value && followsStyle { freezeMatchedWallpaper() }
                followsStyle = value
            }))
                .accessibilityIdentifier("wallpaper-follow-style")
            Text(followsStyle ? "Each lyric style uses your selected wallpaper from its category. Your own images and folders can join the same category." : "The selected wallpaper stays fixed when you change lyric styles.")
                .beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(showsAll ? "All wallpapers" : "Style wallpapers").beatsFont(14, weight: .semibold)
                Spacer(minLength: 8)
                Button(showsAll ? "Style wallpapers" : "All wallpapers") { showsAll.toggle() }
                    .accessibilityIdentifier("wallpaper-browse-all")
            }
            if !showsAll {
                BeatsWallpaperCategoryStrip(selection: Binding(get: { editing }, set: { category = $0 }))
                    .frame(height: 36).accessibilityIdentifier("wallpaper-style-categories")
                if followsStyle, let style = editing.style, style != lyricStyle {
                    Text("Saved for \(style.rawValue). It will appear when that lyric style is active.")
                        .beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted))
                }
            }
            BeatsWallpaperGallery(settings: settings, artwork: artwork, onChange: onChange,
                selectionAdapter: showsAll ? allAdapter : editing == .original ? originalAdapter : categoryAdapter)
                .frame(height: 420).accessibilityIdentifier("wallpaper-category-gallery")
        }
    }
    private var albumArtworkSelected: Bool { !followsStyle && manual.read().wallpaper == .albumArt }
    func selectAlbumArtwork() {
        guard !albumArtworkSelected else { return }
        if let select = manual.selectDesign { select(.albumArt, 0) }
        else { manual.selectWallpaper(.albumArt) }
        followsStyle = false
        onChange()
    }
    private var albumArtworkChoice: some View {
        Button(action: selectAlbumArtwork) {
            HStack(spacing: 12) {
                Group {
                    if let artwork { Image(nsImage: artwork).resizable().scaledToFill() }
                    else { Image(systemName: "opticaldisc").resizable().scaledToFit().padding(12) }
                }
                .frame(width: 76, height: 54).clipped().clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Album artwork").beatsFont(13, weight: .semibold)
                    Text("Use the current song’s cover as your wallpaper.")
                        .beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: albumArtworkSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Color(nsColor: albumArtworkSelected ? theme.palette.accent : theme.palette.muted))
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: theme.palette.card).opacity(albumArtworkSelected ? 0.9 : 0.6))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(nsColor: albumArtworkSelected ? theme.palette.accent : theme.palette.muted).opacity(albumArtworkSelected ? 0.65 : 0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Album artwork wallpaper")
        .accessibilityValue(albumArtworkSelected ? "Selected" : "Not selected")
        .accessibilityHint("Follows the playing song, with a dark overlay for readable lyrics")
        .accessibilityIdentifier("wallpaper-album-art-choice")
    }
    private func freezeMatchedWallpaper() {
        let resolved = settings.resolveWallpaper(style: lyricStyle, manual: .charcoal, manualURL: nil, follows: true)
        if resolved.wallpaper == .custom, let url = resolved.url { manual.selectImage(url) }
        else if let select = manual.selectDesign { select(resolved.wallpaper, resolved.designVariant) }
        else { manual.selectWallpaper(resolved.wallpaper) }
    }
    private var categoryAdapter: MacBeatsWallpaperSelectionAdapter {
        let style = editing.style ?? lyricStyle
        return .init(scopeID: manual.scopeID + "|category|" + style.rawValue, read: {
            if !followsStyle { return manual.read() }
            let choice = settings.wallpaperSelection(for: style)
            let resolved = settings.resolveWallpaper(style: style, manual: choice.wallpaper, manualURL: nil, follows: true)
            return (choice.wallpaper, choice.imagePath, resolved.url)
        }, selectWallpaper: { selected in choose(selected, variant: 0, category: style) }, selectImage: { url in
            settings.selectCategoryImage(url, for: style)
            if !followsStyle { manual.selectImage(url) }
        }, lyricStyle: { style }, designVariant: { followsStyle ? settings.wallpaperSelection(for: style).designVariant : (manual.designVariant?() ?? 0) },
        selectDesign: { selected, variant in choose(selected, variant: variant, category: style) }, category: { style })
    }
    private func choose(_ selected: LyricModeWallpaper, variant: Int, category: LyricVisualStyle) {
        settings.setWallpaperSelection(.init(wallpaper: selected, designVariant: variant), for: category)
        if !followsStyle {
            if let select = manual.selectDesign { select(selected, variant) } else { manual.selectWallpaper(selected) }
        }
    }
    private var allAdapter: MacBeatsWallpaperSelectionAdapter {
        libraryAdapter(scopeID: manual.scopeID + "|all", originalCategory: false)
    }
    private var originalAdapter: MacBeatsWallpaperSelectionAdapter {
        libraryAdapter(scopeID: manual.scopeID + "|original", originalCategory: true)
    }
    private func libraryAdapter(scopeID: String, originalCategory: Bool) -> MacBeatsWallpaperSelectionAdapter {
        .init(scopeID: scopeID, read: { followsStyle ? (.matchLyrics, "", nil) : manual.read() }, selectWallpaper: { selected in
            if selected == .matchLyrics { followsStyle = true }
            else { manual.selectWallpaper(selected); followsStyle = false }
        }, selectImage: { url in manual.selectImage(url); followsStyle = false }, lyricStyle: { lyricStyle },
        designVariant: manual.designVariant, selectDesign: { selected, variant in
            if selected == .matchLyrics { followsStyle = true; return }
            if let style = selected.sceneStyle { settings.setWallpaperSelection(.init(wallpaper: selected, designVariant: variant), for: style) }
            if let select = manual.selectDesign { select(selected, variant) } else { manual.selectWallpaper(selected) }
            followsStyle = false
        }, initialCollection: originalCategory ? "scenes" : nil, originalCategory: originalCategory)
    }
}

@MainActor private struct BeatsWallpaperCategoryStrip: NSViewRepresentable {
    @Binding var selection: MacBeatsWallpaperCategory
    @Environment(\.macBeatsTheme) private var theme
    func makeNSView(context: Context) -> MacBeatsNativeChoiceGroup {
        let view = MacBeatsNativeChoiceGroup(layout: .row)
        view.identifier = .init("wallpaper-style-categories")
        view.setAccessibilityLabel("Wallpaper style categories")
        return view
    }
    func updateNSView(_ view: MacBeatsNativeChoiceGroup, context: Context) {
        view.onSelect = { value in if let category = MacBeatsWallpaperCategory(id: value) { selection = category } }
        view.configure(options: MacBeatsWallpaperCategory.choices, selected: selection.id, accent: theme.palette.accent)
    }
}

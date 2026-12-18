import AppKit
import SwiftUI

/// Sharing appearance never starts a scene or changes an independent backup.
@MainActor struct BeatsDisplaySettingsSyncCard: View {
    @ObservedObject var model: MacBeatsViewModel
    @BeatsUIState(wrappedValue: "") private var sourceID: String
    @Environment(\.macBeatsTheme) private var theme
    private var displays: [DisplayDescriptor] { DisplayTopology.current().renderDisplays }
    private var source: DisplayDescriptor? { displays.first { $0.id == sourceID } ?? displays.first }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Display settings").beatsFont(13, weight: .semibold)
            BeatsPreferenceGallery(label: "Share display appearance", selection: Binding(get: { model.settings.displaySettingsLinked }, set: { linked in
                model.settings.setDisplaySettingsLinked(linked, from: source); model.revision += 1
            }), choices: [
                .init(value: false, title: "Independent", detail: "Customize each display", symbol: "rectangle.on.rectangle", identifier: "display-sync-independent"),
                .init(value: true, title: "Same on all displays", detail: "Share one scene and its settings", symbol: "rectangle.on.rectangle.angled", identifier: "display-sync-shared")
            ])
            if !model.settings.displaySettingsLinked && displays.count > 1 {
                BeatsPreferenceGallery(label: "Start sharing from", selection: Binding(get: { source?.id ?? "" }, set: { sourceID = $0 }), choices: displays.map {
                    .init(value: $0.id, title: $0.name, detail: "Use this display’s current scene", symbol: $0.isBuiltIn ? "laptopcomputer" : "display", identifier: "display-sync-source-" + $0.id)
                })
            }
            Text(model.settings.displaySettingsLinked
                 ? "Lyrics, wallpaper, clock, colors and player appearance stay in sync. You can still start and exit each screen separately."
                 : "Sharing starts with the chosen display’s appearance. Switch back to Independent to restore each display’s saved setup.")
                .beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted)).fixedSize(horizontal: false, vertical: true)
        }.padding(16).background(Color(nsColor: theme.palette.text).opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("display-settings-sharing")
    }
}


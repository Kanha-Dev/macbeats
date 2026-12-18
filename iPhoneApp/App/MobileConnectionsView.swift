import SwiftUI

/// Device setup is part of the transferable app. No Client ID, developer team,
/// credential or consent from this Mac is bundled into another person's build.
struct MobileConnectionsView: View {
    @ObservedObject var model: MobileAppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Current connection") {
                    Text(model.state.sourceName).font(.headline)
                    Text(model.state.status).font(.callout).foregroundStyle(.secondary)
                }
                #if os(iOS) && canImport(MusicKit)
                Section {
                    Button("Follow the Music app", action: model.followAppleMusic)
                    Text("Follows the Music app while Mac Beats is open. This connection does not keep Mac Beats running while locked.")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        TextField("Find an Apple Music song or artist", text: $model.musicSearchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { model.searchAppleMusic() }
                        Button("Search", action: model.searchAppleMusic)
                            .disabled(model.musicSearchBusy || model.musicSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if model.musicSearchBusy { ProgressView("Searching Apple Music…") }
                    ForEach(model.musicResults) { song in
                        Button { model.playAppleMusic(id: song.id) } label: {
                            HStack(spacing: 12) {
                                AsyncImage(url: song.artworkURL) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { Image(systemName: "music.note").frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary) }
                                }
                                .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.title).foregroundStyle(.primary).lineLimit(2)
                                    Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill").font(.title2)
                            }
                            .padding(.vertical, 3)
                        }
                        .accessibilityLabel("Play \(song.title) by \(song.artist) in Mac Beats")
                    }
                } header: {
                    Text("Apple Music")
                } footer: {
                    Text("For ongoing locked updates, search and play a song here. This starts real Apple Music audio in Mac Beats and can replace other playback. Catalog playback needs an eligible Apple Music subscription and MusicKit provisioning. Live Activity updates remain controlled by iOS.")
                }
                Section {
                    TextField("Public Spotify Client ID", text: $model.spotifyClientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                    LabeledContent("Registered redirect") {
                        Text(MobileConnectionConfiguration.spotifyRedirectURL.absoluteString)
                            .font(.caption.monospaced()).textSelection(.enabled)
                    }
                    Button("Connect Spotify — may resume music", action: model.connectSpotify)
                        .disabled(MobileConnectionConfiguration.clientID(model.spotifyClientID) == nil)
                    Button("Disconnect Spotify", role: .destructive, action: model.disconnectSpotify)
                    Link("Open Spotify developer dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                } header: {
                    Text("Spotify app")
                } footer: {
                    Text("Register your own developer app and this exact redirect. Enter only its public Client ID; never enter a client secret. Connect saves the Client ID on this device and opens Spotify for consent. The official SDK disconnects while Mac Beats is inactive, so Spotify cannot provide ongoing locked lyrics in this build.")
                }
                #else
                Section("Device connections") {
                    Text("Apple Music and Spotify setup is available in the iPhone/iPad target. This Mac preview reads the existing Chrome bridge or plays the silent original demo.")
                }
                #endif
                Section("YouTube Music") {
                    Label("Native connection unsupported", systemImage: "info.circle")
                    Text("YouTube Music has no public iOS interface for Mac Beats to read its current recording and playback clock. This build does not pretend to follow it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Lock Screen") {
                    Text("Start a Live Activity from Studio, then lock. The card’s Lyric view / Compact button changes its layout in place; Open full app is separate.")
                    Text("Full-display locked lyrics require iPhone StandBy: charge the phone, place it landscape and stationary, then tap its minimal Live Activity. The ordinary iPhone/iPad Lock Screen remains a bounded card.")
                    Text("Only real Apple Music audio played by Mac Beats enables background lyric work. The silent demo, Spotify and following the separate Music app become stale when Mac Beats stops observing them.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Text("Made by\ngithub:kanha-dev").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Music connections")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

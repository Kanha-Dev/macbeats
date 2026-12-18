import Foundation
import SwiftUI
import MacBeatsCore

// Explicit wrapper alias avoids the optional SwiftUIMacros plugin in CLT-only builds.
private typealias MobileViewState<Value> = SwiftUI.State<Value>

public struct MobileStudioView: View {
    public var state: MobileStudioState
    public var actions: MobileStudioActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var lyricSpace
    @MobileViewState private var page: StudioPage = .studio
    @MobileViewState private var standbyPreview = false

    public init(state: MobileStudioState, actions: MobileStudioActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                PaintedBackdrop(accent: state.style.accent, immersive: state.fullScreenLyrics)
                    .ignoresSafeArea()
                if standbyPreview {
                    standbyMode(size: geometry.size)
                        .transition(.opacity)
                        .zIndex(2)
                } else if state.fullScreenLyrics {
                    fullScreenMode(size: geometry.size)
                        .transition(.opacity)
                        .zIndex(1)
                } else {
                    ordinaryStudio(size: geometry.size)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.62, dampingFraction: 0.91), value: state.fullScreenLyrics)
            .animation(reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.62, dampingFraction: 0.91), value: standbyPreview)
            .animation(.easeInOut(duration: 0.35), value: state.style)
            .preferredColorScheme(.dark)
            .tint(state.style.accent)
        }
    }

    private func ordinaryStudio(size: CGSize) -> some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, size.width > 650 ? 32 : 20)
                .padding(.top, 20)
                .padding(.bottom, 22)
            ScrollView {
                if page == .studio {
                    studioContent(wide: size.width > 850)
                } else {
                    setupContent
                        .frame(maxWidth: 900)
                        .frame(maxWidth: .infinity)
                }
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, size.width > 650 ? 32 : 20)
            footer
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(state.style.accent.opacity(0.13))
                    Image(systemName: "waveform.path")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(state.style.accent)
                }
                .frame(width: 47, height: 47)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Mac Beats")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("A little closer to the music.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.46))
                }
                Spacer(minLength: 8)
                Circle()
                    .fill(state.isPlaying ? state.style.accent : Color.white.opacity(0.25))
                    .frame(width: 7, height: 7)
                    .accessibilityLabel(state.isPlaying ? "Playing" : "Paused")
            }
            HStack(spacing: 5) {
                ForEach(StudioPage.allCases) { item in
                    Button {
                        withAnimation(reduceMotion ? .none : .easeInOut(duration: 0.2)) { page = item }
                        if item == .setup { actions.openSetup() }
                    } label: {
                        Label(item.rawValue, systemImage: item == .studio ? "slider.horizontal.3" : "cable.connector")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(page == item ? .white : .white.opacity(0.46))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background {
                                if page == item {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(.white.opacity(0.09))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }
            .padding(4)
            .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
    }

    @ViewBuilder
    private func studioContent(wide: Bool) -> some View {
        if wide {
            HStack(alignment: .top, spacing: 22) {
                VStack(spacing: 20) {
                    nowPlayingCard
                    lyricCard
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 20) {
                    styleCard
                    activityCard
                }
                .frame(width: 340)
            }
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 20) {
                nowPlayingCard
                lyricCard
                styleCard
                activityCard
            }
            .frame(maxWidth: 670)
            .frame(maxWidth: .infinity)
        }
    }

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                sectionEyebrow(state.isDemo ? "ORIGINAL DEMO" : "NOW PLAYING")
                Spacer()
                Text(state.sourceName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(state.style.accent.opacity(0.9))
                    .lineLimit(1)
            }
            HStack(spacing: 17) {
                MobileArtwork(track: state.track, accent: state.style.accent)
                    .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 6) {
                    Text(state.track?.title ?? "Find your next moment")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(state.track?.artist ?? "Connect music to bring your lyrics to life")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.52))
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: actions.playPause) {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(red: 0.05, green: 0.09, blue: 0.13))
                        .frame(width: 48, height: 48)
                        .background(state.style.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canControl)
                .opacity(state.canControl ? 1 : 0.4)
                .accessibilityLabel(state.isPlaying ? "Pause music" : "Play music")
            }
            MobileProgressBar(state: state, seek: actions.seek)
            if !state.status.isEmpty {
                Label(state.status, systemImage: state.isDemo ? "info.circle" : "checkmark.circle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22)
        .studioCard()
    }

    private var lyricCard: some View {
        VStack(spacing: 0) {
            HStack {
                sectionEyebrow("LYRIC STUDIO")
                Spacer()
                Image(systemName: state.style.symbol)
                    .foregroundStyle(state.style.accent)
                    .font(.system(size: 12, weight: .semibold))
                Text(state.style.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 22)
            .padding(.top, 22)
            MobileLyricsCanvas(state: state)
                .frame(height: 290)
                .matchedGeometryEffect(id: "lyricCanvas", in: lyricSpace)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.timingLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.58))
                    Text(state.timeline?.source ?? "Connect a source to load real lyrics")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.33))
                        .lineLimit(1)
                }
                Spacer(minLength: 10)
                Button(action: actions.openLyricMode) {
                    Label("Full-screen app", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(state.style.accent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(state.style.accent.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a full-screen view inside Mac Beats. This does not replace the system Lock Screen.")
            }
            .padding(22)
            .background(.black.opacity(0.12))
        }
        .studioCard()
    }

    private var styleCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            sectionEyebrow("FIND YOUR LOOK")
            ForEach(MobileLyricStyle.allCases) { style in
                Button { actions.setStyle(style) } label: {
                    HStack(spacing: 13) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(style.accent.opacity(0.09))
                            if style == .constellation {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 23, weight: .light))
                            } else if style == .visual {
                                Text("Aa")
                                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                            } else {
                                Text("Aa")
                                    .font(.system(size: 23, weight: .light))
                            }
                        }
                        .foregroundStyle(style.accent)
                        .frame(width: 53, height: 53)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(style.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.93))
                            Text(style.detail)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.4))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: state.style == style ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(state.style == style ? style.accent : Color.white.opacity(0.15))
                    }
                    .padding(11)
                    .background(state.style == style ? style.accent.opacity(0.055) : .clear, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .stroke(state.style == style ? style.accent.opacity(0.27) : Color.white.opacity(0.06), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(style.title) lyric style")
                .accessibilityAddTraits(state.style == style ? .isSelected : [])
            }
        }
        .padding(22)
        .studioCard()
    }

    private var activityCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                sectionEyebrow("LOCK SCREEN PREVIEW")
                Spacer()
                Text("SIMULATION")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.38))
            }
            MobileActivitySurfaceView(snapshot: activityPreviewSnapshot, isStale: false, isFullscreen: false)
                .frame(maxWidth: .infinity)
                .frame(height: 155)
                .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(.white.opacity(0.09), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .allowsHitTesting(false)
                .accessibilityLabel("Compact Live Activity layout preview")
            Text("The system controls Live Activity size. This bounded preview does not replace the Lock Screen or demonstrate full-screen lyrics while locked.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.43))
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(.white.opacity(0.07))
            Label("StandBy on iPhone", systemImage: "iphone.gen3.landscape")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("For a larger locked presentation, place a supported iPhone on its side while charging and stationary. StandBy is separate from the ordinary Lock Screen and from the full-screen app.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.43))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                standbyPreview = true
            } label: {
                Label("Preview StandBy layout", systemImage: "rectangle.expand.vertical")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(state.style.accent)
                    .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            HStack {
                Text(state.liveActivityStatus)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                Spacer()
                Button("Start", action: actions.startLiveActivity)
                    .disabled(!state.canStartLiveActivity)
                Button("End", action: actions.endLiveActivity)
                    .disabled(!state.canStartLiveActivity)
            }
            .font(.system(size: 11, weight: .semibold))
            .buttonStyle(.borderless)
        }
        .padding(22)
        .studioCard()
    }

    private var setupContent: some View {
        VStack(alignment: .leading, spacing: 23) {
            VStack(alignment: .leading, spacing: 9) {
                Text("Bring your music.")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(setupIntroduction)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            #if os(macOS)
            setupRow(number: "01", title: "This Mac’s Chrome session", subtitle: companionDescription, symbol: "laptopcomputer", button: "Use Chrome session", action: actions.useMac)
            #else
            setupRow(number: "01", title: "Music connections", subtitle: "Connect the Music app, play Apple Music inside Mac Beats, or configure Spotify with your own Client ID. Native YouTube Music remains unsupported.", symbol: "music.note.list", button: "Configure Apple Music & Spotify", action: actions.openSetup)
            #endif
            if !state.connectionDetail.isEmpty {
                Text(state.connectionDetail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(state.style.accent.opacity(0.7))
                    .padding(.horizontal, 20)
                    .textSelection(.enabled)
            }
            setupRow(number: "02", title: "Explore the original demo", subtitle: "An original lyric fixture with supplied test word times. No commercial recording or audio is bundled. It demonstrates layout and motion, not a measured sync result.", symbol: "play.rectangle", button: "Try demo", action: actions.useDemo)
            #if os(macOS)
            setupRow(number: "03", title: "Apple Music on iPhone & iPad", subtitle: "The iOS adapter requests Music access when you choose it. This Mac preview does not request access to native Music. MusicKit provides playback metadata, not downloadable word timestamps.", symbol: "music.note", button: "Available in the iOS build", enabled: false, action: actions.requestAppleMusic)
            #else
            setupRow(number: "03", title: "Apple Music", subtitle: "Follow Music while this app is open, or search and play inside Mac Beats for the supported background-audio path. Lyrics come from the shared catalog engine.", symbol: "music.note", button: "Music connections", action: actions.openSetup)
            #endif
            VStack(alignment: .leading, spacing: 18) {
                sectionEyebrow("SUPPORTED CONNECTIONS")
                serviceRow("YouTube Music", detail: youtubeDescription, symbol: "play.rectangle.fill")
                serviceRow("Spotify", detail: spotifyDescription, symbol: "antenna.radiowaves.left.and.right")
                serviceRow("Apple Music", detail: appleDescription, symbol: "music.note")
                Divider().overlay(.white.opacity(0.08))
                Label("No CarPlay integration in this build.", systemImage: "car.side")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(22)
            .studioCard()
            VStack(alignment: .leading, spacing: 9) {
                Label(platformNoticeTitle, systemImage: "info.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state.style.accent.opacity(0.9))
                Text(platformNoticeDescription)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(22)
            .background(state.style.accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .padding(.bottom, 18)
    }

    private var activityPreviewSnapshot: MobileActivitySnapshot {
        let index = state.currentLineIndex
        let wordIndex = index.flatMap { state.timeline?.activeWordIndex(in: $0, at: state.lyricPosition ?? state.position) }
        let nextLine = index.flatMap { index -> String? in
            guard let lines = state.timeline?.lines, lines.indices.contains(index + 1) else { return nil }
            return lines[index + 1].text
        }
        return MobileActivitySnapshot(
            sessionID: "00000000-0000-4000-8000-000000000001",
            trackID: state.track?.id ?? "preview:not-connected",
            title: state.track?.title ?? "No song connected",
            artist: state.track?.artist ?? "Mac Beats",
            currentLine: state.currentLine?.text ?? "",
            currentWord: wordIndex.flatMap { state.currentLine?.words[$0].text },
            nextLine: nextLine,
            source: state.timeline?.source ?? "Lyrics unavailable",
            timing: state.timingLabel,
            sampledPosition: state.position,
            duration: max(1, state.duration),
            isPlaying: state.isPlaying,
            style: state.style.rawValue,
            wordTexts: wordIndex != nil ? state.currentLine?.words.map(\.text) : nil,
            currentWordIndex: wordIndex)
    }

    private var companionDescription: String {
        #if os(macOS)
        return "Read the local Chrome bridge for music.youtube.com, open.spotify.com or music.apple.com. This preview reads metadata, lyrics and timing without controlling playback. Native Spotify and Music sessions are not read here."
        #else
        return "A Mac companion will provide recording, lyrics and playback position. Network pairing is not connected in this foundation; the original demo is available now."
        #endif
    }

    private var setupIntroduction: String {
        #if os(macOS)
        return "Preview real lyrics from this Mac’s supported Chrome session, or explore the original demo. The preview does not control your music or request permissions."
        #else
        return "Connect Apple Music or Spotify, or explore the original demo. StandBy and compact Lock Screen cards are system presentations; the full-screen app is separate."
        #endif
    }

    private var youtubeDescription: String {
        #if os(macOS)
        return "Reads music.youtube.com through the already-installed Mac Beats Chrome bridge."
        #else
        return "Native connection unsupported. YouTube Music does not expose a public iOS playback observer."
        #endif
    }

    private var spotifyDescription: String {
        #if os(macOS)
        return "Reads open.spotify.com through the existing Chrome bridge. This preview does not observe the native Spotify app."
        #else
        return "Official Spotify App Remote after your Client ID setup and Spotify consent. Follows playback while Mac Beats is open; inactive connections become stale."
        #endif
    }

    private var appleDescription: String {
        #if os(macOS)
        return "Reads music.apple.com in Chrome. Native Music access belongs to the separate iOS MusicKit adapter."
        #else
        return "Follow Music while open, or search and play real Apple Music audio in Mac Beats for background lyric work. Lyric availability depends on matching sources."
        #endif
    }

    private var platformNoticeTitle: String {
        #if os(macOS)
        return "A Mac preview, not an iOS Simulator"
        #else
        return "The system owns the Lock Screen"
        #endif
    }

    private var platformNoticeDescription: String {
        #if os(macOS)
        return "The shared interface runs natively here. ActivityKit, device permissions and real iPhone/iPad behavior need an iOS SDK, signing and a physical-device test. No Xcode or simulator runtime is installed by this preview."
        #else
        return "Live Activity size, updates and animations are controlled by iOS. StandBy offers a larger iPhone presentation in its supported charging setup. Full-screen app lyrics remain a separate view."
        #endif
    }

    private func standbyMode(size: CGSize) -> some View {
        let short = size.height < 500
        return VStack(spacing: short ? 8 : 16) {
            HStack {
                Button { standbyPreview = false } label: {
                    Label("Return", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(13)
                        .background(.white.opacity(0.07), in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                Text("LIVE ACTIVITY LAYOUT PREVIEW")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.3)
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .padding(.horizontal, 22)
            .padding(.top, short ? 12 : 20)
            GeometryReader { geometry in
                let scale = min(2.0, max(0.4, min((geometry.size.width - 40) / 350, geometry.size.height / 165)))
                MobileActivitySurfaceView(snapshot: activityPreviewSnapshot, isStale: false, isFullscreen: true, lyricMode: true)
                    .frame(width: 350, height: 165)
                    .background(Color(red: 0.075, green: 0.085, blue: 0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .scaleEffect(scale)
                    .frame(width: 350 * scale, height: 165 * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
            Text("StandBy · iPhone · charging · landscape · stationary")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(state.style.accent.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Text(short ? "Shared Live Activity view · system presentation varies." : "This is the shared Live Activity view. iOS controls its final size, scaling, updates and animation. Real StandBy behavior still needs an iPhone test.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.35))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 25)
                .padding(.bottom, short ? 12 : 24)
        }
        .background(.black.opacity(0.6))
    }

    private func setupRow(number: String, title: String, subtitle: String, symbol: String, button: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(state.style.accent)
                    .frame(width: 31)
                Text(title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.94))
                Spacer()
                Text(number)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.22))
            }
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.47))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: action) {
                HStack {
                    Text(button)
                    Image(systemName: "arrow.right")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(state.style.accent)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
                .background(state.style.accent.opacity(0.1), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
        }
        .padding(22)
        .studioCard()
    }

    private func serviceRow(_ name: String, detail: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(state.style.accent.opacity(0.75))
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 5) {
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.42))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func fullScreenMode(size: CGSize) -> some View {
        if size.width > size.height && size.height < 500 {
            landscapeFullScreenMode(size: size)
        } else {
            portraitFullScreenMode(size: size)
        }
    }

    private func landscapeFullScreenMode(size: CGSize) -> some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: actions.closeLyricMode) {
                    Label("Return", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 10)
                        .background(.white.opacity(0.07), in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                Menu {
                    ForEach(MobileLyricStyle.allCases) { style in
                        Button { actions.setStyle(style) } label: {
                            Label(style.title, systemImage: state.style == style ? "checkmark" : style.symbol)
                        }
                    }
                } label: {
                    Label(state.style.title, systemImage: state.style.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(state.style.accent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(state.style.accent.opacity(0.08), in: Capsule())
                }
                .fixedSize()
                .accessibilityLabel("Choose lyric style")
            }
            HStack(spacing: 16) {
                MobileLyricsCanvas(state: state)
                    .frame(minHeight: 150, maxHeight: .infinity)
                    .frame(maxWidth: .infinity)
                    .matchedGeometryEffect(id: "lyricCanvas", in: lyricSpace)
                    .layoutPriority(1)
                landscapePlayer
                    .frame(width: min(260, max(210, size.width * 0.30)))
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var landscapePlayer: some View {
        VStack(spacing: 14) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 3) {
                    Text(context.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                    Text(context.date, style: .time)
                        .font(.system(size: 35, weight: .thin, design: state.style == .constellation ? .serif : .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                MobileArtwork(track: state.track, accent: state.style.accent)
                    .frame(width: 39, height: 39)
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.track?.title ?? "Mac Beats")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(2)
                    Text(state.track?.artist ?? "No music connected")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.4))
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 11) {
                Button(action: actions.playPause) {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(state.style.accent)
                        .frame(width: 36, height: 36)
                        .background(state.style.accent.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!state.canControl)
                .accessibilityLabel(state.isPlaying ? "Pause music" : "Play music")
                MobileProgressBar(state: state, seek: actions.seek)
            }
            Text(state.isDemo ? "Original demo · \(state.timingLabel)" : state.timingLabel)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.3))
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(17)
        .frame(maxHeight: .infinity)
        .background(.black.opacity(0.15), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func portraitFullScreenMode(size: CGSize) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: actions.closeLyricMode) {
                    Label("Return", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 12)
                        .background(.white.opacity(0.07), in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                Menu {
                    ForEach(MobileLyricStyle.allCases) { style in
                        Button { actions.setStyle(style) } label: {
                            Label(style.title, systemImage: state.style == style ? "checkmark" : style.symbol)
                        }
                    }
                } label: {
                    Label(state.style.title, systemImage: state.style.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(state.style.accent)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 12)
                        .background(state.style.accent.opacity(0.08), in: Capsule())
                }
                .fixedSize()
                .accessibilityLabel("Choose lyric style")
            }
            .padding(.horizontal, size.width > 650 ? 38 : 20)
            .padding(.top, 20)
            Spacer(minLength: 15)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 3) {
                    Text(context.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                    Text(context.date, style: .time)
                        .font(.system(size: min(72, max(43, size.width * 0.10)), weight: .thin, design: state.style == .constellation ? .serif : .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding(.top, 10)
            MobileLyricsCanvas(state: state)
                .frame(maxWidth: 1100, maxHeight: .infinity)
                .matchedGeometryEffect(id: "lyricCanvas", in: lyricSpace)
                .padding(.vertical, 15)
            VStack(spacing: 20) {
                HStack(spacing: 13) {
                    MobileArtwork(track: state.track, accent: state.style.accent)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.track?.title ?? "Mac Beats")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                        Text(state.track?.artist ?? "No music connected")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.4))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button(action: actions.playPause) {
                        Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(state.style.accent)
                            .frame(width: 50, height: 50)
                            .background(state.style.accent.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!state.canControl)
                    .accessibilityLabel(state.isPlaying ? "Pause music" : "Play music")
                }
                MobileProgressBar(state: state, seek: actions.seek)
                HStack(spacing: 5) {
                    if state.isDemo { Text("Original demo ·") }
                    Text(state.timingLabel)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.3))
            }
            .frame(maxWidth: 520)
            .padding(24)
            .background(.black.opacity(0.15), in: RoundedRectangle(cornerRadius: 27, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.bottom, max(24, size.height * 0.035))
        }
    }

    private var footer: some View {
        HStack(spacing: 5) {
            Text("MADE BY")
                .font(.system(size: 8, weight: .medium))
                .tracking(1.1)
            Text("github:kanha-dev")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
        }
        .foregroundStyle(.white.opacity(0.25))
        .padding(.vertical, 18)
    }

    private func sectionEyebrow(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.55)
            .foregroundStyle(.white.opacity(0.4))
    }
}

private enum StudioPage: String, CaseIterable, Identifiable {
    case studio = "Studio"
    case setup = "Connections & setup"
    var id: String { rawValue }
}

private struct MobileProgressBar: View {
    var state: MobileStudioState
    var seek: (TimeInterval) -> Void
    @MobileViewState private var scrub: Double?

    var body: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { scrub ?? min(state.duration, max(0, state.position)) }, set: { scrub = $0 }), in: 0...max(1, state.duration), onEditingChanged: { editing in
                if !editing, let value = scrub {
                    seek(value)
                    scrub = nil
                }
            })
            .controlSize(.small)
            .disabled(!state.canSeek || state.duration <= 0)
            .accessibilityLabel("Song position")
            .accessibilityValue("\(mobileClock(scrub ?? state.position)) of \(mobileClock(state.duration))")
            HStack {
                Text(mobileClock(scrub ?? state.position))
                Spacer()
                Text(state.duration > 0 ? "−" + mobileClock(max(0, state.duration - (scrub ?? state.position))) : "—")
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.35))
            .monospacedDigit()
        }
    }
}

private struct MobileArtwork: View {
    var track: MobileTrack?
    var accent: Color

    var body: some View {
        ZStack {
            LinearGradient(colors: [accent.opacity(0.55), Color(red: 0.10, green: 0.16, blue: 0.23), Color(red: 0.05, green: 0.07, blue: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().stroke(accent.opacity(0.5), lineWidth: 1).padding(12)
            Circle().stroke(accent.opacity(0.18), lineWidth: 6).padding(22)
            Image(systemName: "waveform.path")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.white.opacity(0.8))
            if let url = track?.artworkURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.1), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

private struct PaintedBackdrop: View {
    var accent: Color
    var immersive: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(red: 0.037, green: 0.048, blue: 0.065)
                RadialGradient(colors: [accent.opacity(immersive ? 0.12 : 0.055), .clear], center: .topLeading, startRadius: 20, endRadius: geometry.size.width * 0.9)
                RadialGradient(colors: [Color(red: 0.20, green: 0.12, blue: 0.11).opacity(immersive ? 0.55 : 0.18), .clear], center: .bottomTrailing, startRadius: 0, endRadius: geometry.size.height * 0.8)
                Canvas { context, size in
                    for index in 0..<32 {
                        let y = size.height * CGFloat(index) / 31
                        var path = Path()
                        path.move(to: CGPoint(x: -40, y: y))
                        path.addCurve(to: CGPoint(x: size.width + 30, y: y - 70), control1: CGPoint(x: size.width * 0.26, y: y + CGFloat(index % 3) * 11), control2: CGPoint(x: size.width * 0.68, y: y - 100))
                        context.stroke(path, with: .color(accent.opacity(index % 4 == 0 ? 0.012 : 0.004)), style: StrokeStyle(lineWidth: CGFloat(5 + index % 8), lineCap: .round))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct StudioCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.white.opacity(0.026), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.075), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private extension View {
    func studioCard() -> some View { modifier(StudioCardModifier()) }
}

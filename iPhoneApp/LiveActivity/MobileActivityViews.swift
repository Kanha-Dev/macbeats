import SwiftUI
#if os(iOS) && canImport(AppIntents)
import AppIntents
#endif

/// The shared visual component is compiled on Mac for layout validation.
/// Only iOS chooses its real system presentation; preview hosts pass a mode.
struct MobileActivitySurfaceView: View {
    let snapshot: MobileActivitySnapshot
    let isStale: Bool
    let isFullscreen: Bool
    var lyricMode: Bool = false
    var activityID: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var reducedLuminance

    var body: some View {
        Group {
            if isFullscreen && lyricMode {
                MacBeatsStandByCard(snapshot: snapshot, isStale: isStale,
                                   lyricMode: lyricMode, activityID: activityID)
            } else {
                MacBeatsActivityCard(snapshot: snapshot, isStale: isStale,
                                    lyricMode: lyricMode, activityID: activityID)
            }
        }
        .transaction { transaction in
            if reduceMotion || reducedLuminance { transaction.disablesAnimations = true }
        }
    }
}

/// Render in logical ActivityKit points; iPhone StandBy scales this surface to
/// fill the display. Font sizes stay bounded so the system's 2x scale remains
/// legible rather than doubling an already screen-sized app canvas.
private struct MacBeatsStandByCard: View {
    let snapshot: MobileActivitySnapshot
    let isStale: Bool
    let lyricMode: Bool
    let activityID: String?

    private var accent: Color {
        switch snapshot.style {
        case "constellation": return Color(red: 0.98, green: 0.76, blue: 0.43)
        case "simple": return Color(red: 0.83, green: 0.88, blue: 0.98)
        default: return Color(red: 0.62, green: 0.96, blue: 0.83)
        }
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(showNextLine: true, maximumLines: 3, fontScale: 1)
            content(showNextLine: false, maximumLines: 2, fontScale: 0.88)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(colors: [accent.opacity(0.13), .clear, accent.opacity(0.045)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // Static native vectors remain crisp at StandBy's larger scale.
                // No repeating doodle/word timer runs inside the system extension.
                HStack {
                    Spacer()
                    Image(systemName: snapshot.style == "constellation" ? "sparkle" : "waveform.path")
                        .font(.system(size: 88, weight: .ultraLight))
                        .foregroundStyle(accent.opacity(0.075)).padding(.trailing, 14)
                }
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func content(showNextLine: Bool, maximumLines: Int, fontScale: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: snapshot.style == "constellation" ? "sparkles" : "waveform")
                    .foregroundStyle(accent)
                Text(snapshot.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(snapshot.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: isStale ? "clock.badge.exclamationmark" :
                        snapshot.isPlaying ? "play.fill" : "pause.fill")
                    .font(.caption).foregroundStyle(accent)
            }
            MobileActivityLyricText(snapshot: snapshot, isStale: isStale,
                                    emphasizesWords: true, accent: accent)
                .font(.system(size: (snapshot.style == "visual" ? 29 : 27) * fontScale,
                              weight: snapshot.style == "simple" ? .semibold : .bold,
                              design: snapshot.style == "constellation" ? .serif : .rounded))
                .foregroundStyle(isStale || !snapshot.isPlaying ? Color.secondary : accent)
                .lineLimit(maximumLines).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
                .transition(.opacity)
            if showNextLine, let nextLine = snapshot.visibleNextLine(isStale: isStale) {
                Text(nextLine).font(.subheadline).foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            HStack(spacing: 6) {
                Text(isStale ? "Updates paused" : snapshot.source)
                    .font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                if !isStale {
                    Text("·").foregroundStyle(.secondary)
                    Text(snapshot.timing).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                MobileActivityModeControl(snapshot: snapshot, isStale: isStale,
                                          lyricMode: lyricMode, activityID: activityID)
                if let url = snapshot.lyricModeURL {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.caption).foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open full app")
                }
            }
        }
    }
}

private struct MacBeatsActivityCard: View {
    let snapshot: MobileActivitySnapshot
    let isStale: Bool
    let lyricMode: Bool
    let activityID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var reducedLuminance

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(showNextLine: lyricMode, maximumLines: 2, compact: false)
            content(showNextLine: false, maximumLines: 2, compact: true)
            content(showNextLine: false, maximumLines: 1, compact: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        // iOS owns the card's height. These layouts shed secondary information
        // before shrinking text or overflowing its bounded Lock Screen region.
        .transaction { transaction in
            if reduceMotion || reducedLuminance { transaction.disablesAnimations = true }
        }
        .accessibilityElement(children: .contain)
    }

    private func content(showNextLine: Bool, maximumLines: Int, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            HStack(spacing: 8) {
                Image(systemName: "waveform").foregroundStyle(.mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if !lyricMode && !compact {
                        Text(snapshot.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: isStale ? "clock.badge.exclamationmark" :
                        snapshot.isPlaying ? "play.fill" : "pause.fill")
                    .font(.caption).foregroundStyle(.mint)
            }
            MobileActivityLyricText(snapshot: snapshot, isStale: isStale,
                                    emphasizesWords: lyricMode, accent: .mint)
                .font(.system(lyricMode && !compact ? .title2 : .title3,
                              design: .rounded, weight: .semibold))
                .foregroundStyle(lyricMode ? Color.mint : Color.white).lineLimit(maximumLines)
                .contentTransition(.opacity)
                .transition(.opacity)
            if showNextLine, let nextLine = snapshot.visibleNextLine(isStale: isStale) {
                Text(nextLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 8) {
                Text(isStale ? "Updates paused" : snapshot.timing)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                MobileActivityModeControl(snapshot: snapshot, isStale: isStale,
                                          lyricMode: lyricMode, activityID: activityID)
                if let url = snapshot.lyricModeURL {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.caption.weight(.semibold)).foregroundStyle(.mint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open full app")
                }
            }
        }
    }
}

/// Only the selected source token is emphasized. Text outside its exact range
/// remains unchanged, including Japanese scripts and repeated-word spelling.
struct MobileActivityLyricText: View {
    let snapshot: MobileActivitySnapshot
    let isStale: Bool
    var emphasizesWords: Bool = true
    var accent: Color = .mint

    var body: some View { renderedText }

    private var renderedText: Text {
        guard emphasizesWords, let nsRange = snapshot.highlightedWordRange(isStale: isStale),
              let range = Range(nsRange, in: snapshot.currentLine) else {
            return Text(snapshot.visibleLine(isStale: isStale))
        }
        let before = Text(String(snapshot.currentLine[..<range.lowerBound])).foregroundColor(.white.opacity(0.58))
        let active = Text(String(snapshot.currentLine[range])).foregroundColor(accent).bold()
        let after = Text(String(snapshot.currentLine[range.upperBound...])).foregroundColor(.white.opacity(0.58))
        return Text("\(before)\(active)\(after)")
    }
}

/// No ordinary closure-backed Button is used in the widget: iOS archives widget
/// views, so the actual action must be an App Intent with explicit parameters.
private struct MobileActivityModeControl: View {
    let snapshot: MobileActivitySnapshot
    let isStale: Bool
    let lyricMode: Bool
    let activityID: String?

    var body: some View {
        #if os(iOS) && canImport(ActivityKit) && canImport(AppIntents)
        if let activityID {
            Button(intent: ToggleLyricModeIntent(activityID: activityID,
                                                 sessionID: snapshot.sessionID,
                                                 trackID: snapshot.trackID,
                                                 lyricMode: !lyricMode)) {
                label
            }
            .buttonStyle(.plain)
            .disabled(isStale)
            .accessibilityLabel(lyricMode ? "Return to compact lyrics" : "Show lyric view")
            .accessibilityHint("Changes this Live Activity. Full-display lyrics require iPhone StandBy.")
        } else {
            label.opacity(0.5).accessibilityLabel("Lyric view control preview")
        }
        #else
        label.opacity(0.5).accessibilityLabel("Lyric view control preview; requires iPhone or iPad")
        #endif
    }

    private var label: some View {
        Label(lyricMode ? "Compact" : "Lyric view",
              systemImage: lyricMode ? "rectangle.compress.vertical" : "text.quote")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.mint)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.mint.opacity(lyricMode ? 0.15 : 0.08), in: Capsule())
    }
}

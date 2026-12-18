#if os(iOS) && canImport(ActivityKit) && canImport(WidgetKit)
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Compile ONLY in the WidgetKit extension, never the containing app target.
@main
struct MacBeatsLiveActivityBundle: WidgetBundle {
    var body: some Widget { MacBeatsLiveActivityWidget() }
}

struct MacBeatsLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MacBeatsActivityAttributes.self) { context in
            MacBeatsActivitySurface(snapshot: context.state.snapshot, isStale: context.isStale,
                                    lyricMode: context.state.lyricMode, activityID: context.activityID)
                .activityBackgroundTint(Color(red: 0.075, green: 0.085, blue: 0.12))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(context.state.snapshot.lyricModeURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Mac Beats", systemImage: "waveform")
                        .font(.caption.weight(.semibold)).foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.isStale ? "clock.badge.exclamationmark" :
                            context.state.snapshot.isPlaying ? "play.fill" : "pause.fill")
                        .font(.caption).foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.snapshot.title).font(.caption.weight(.medium)).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        MobileActivityLyricText(snapshot: context.state.snapshot, isStale: context.isStale,
                                                emphasizesWords: context.state.lyricMode)
                            .font(.headline).lineLimit(2)
                        if context.state.lyricMode,
                           let nextLine = context.state.snapshot.visibleNextLine(isStale: context.isStale) {
                            Text(nextLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Button(intent: ToggleLyricModeIntent(activityID: context.activityID,
                                                             sessionID: context.state.snapshot.sessionID,
                                                             trackID: context.state.snapshot.trackID,
                                                             lyricMode: !context.state.lyricMode)) {
                            Label(context.state.lyricMode ? "Compact" : "Lyric view", systemImage: "text.quote")
                                .font(.caption.weight(.semibold)).foregroundStyle(.mint)
                        }
                        .disabled(context.isStale)
                        if let url = context.state.snapshot.lyricModeURL {
                            Link(destination: url) {
                                Label("Open full app", systemImage: "arrow.up.right")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.mint)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "waveform").foregroundStyle(.mint)
            } compactTrailing: {
                Image(systemName: context.isStale ? "clock.badge.exclamationmark" :
                        context.state.snapshot.isPlaying ? "music.note" : "pause.fill")
                    .foregroundStyle(.mint)
            } minimal: {
                Image(systemName: "waveform").foregroundStyle(.mint)
            }
            .widgetURL(context.state.snapshot.lyricModeURL)
            .keylineTint(.mint)
        }
    }
}

/// iOS chooses the mode; no button forces an ordinary Lock Screen fullscreen.
private struct MacBeatsActivitySurface: View {
    let snapshot: MobileActivitySnapshot
    let isStale: Bool
    let lyricMode: Bool
    let activityID: String
    @Environment(\.isActivityFullscreen) private var isFullscreen

    var body: some View {
        MobileActivitySurfaceView(snapshot: snapshot, isStale: isStale, isFullscreen: isFullscreen,
                                  lyricMode: lyricMode, activityID: activityID)
    }
}
#endif

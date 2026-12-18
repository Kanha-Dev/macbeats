import Foundation

#if os(iOS) && canImport(ActivityKit) && canImport(AppIntents)
import ActivityKit
import AppIntents

/// This display-only intent runs in the containing app process without opening
/// the app. It changes a bounded Lock Screen card, or the current StandBy view;
/// it cannot make an ordinary Lock Screen fullscreen or enter StandBy for iOS.
struct ToggleLyricModeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Change lyric view" }
    static var description: IntentDescription {
        IntentDescription("Change the current Mac Beats Live Activity layout without opening its app.")
    }
    static var openAppWhenRun: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Activity") var activityID: String
    @Parameter(title: "Session") var sessionID: String
    @Parameter(title: "Track") var trackID: String
    @Parameter(title: "Lyric view") var lyricMode: Bool

    init() {}

    init(activityID: String, sessionID: String, trackID: String, lyricMode: Bool) {
        self.activityID = activityID
        self.sessionID = sessionID
        self.trackID = trackID
        self.lyricMode = lyricMode
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await MobileActivityUpdateCoordinator.shared.setLyricMode(
            lyricMode, activityID: activityID, sessionID: sessionID, trackID: trackID)
        return .result()
    }
}

/// Both foreground source publications and display intents use this queue in
/// the app process. Serializing their ActivityKit calls keeps a layout tap from
/// overwriting a newer song sample, and keeps a source update from losing a tap.
@MainActor
final class MobileActivityUpdateCoordinator {
    static let shared = MobileActivityUpdateCoordinator()
    private var tail: Task<Void, Never>?
    private var revision: UInt64 = 0

    func publish(_ snapshot: MobileActivitySnapshot,
                 to activity: Activity<MacBeatsActivityAttributes>,
                 sampledAt: Date,
                 stillAuthorized: @escaping @MainActor () -> Bool) async -> Bool {
        var published = false
        await enqueue {
            guard stillAuthorized(),
                  activity.activityState == .active || activity.activityState == .stale,
                  activity.attributes.sessionID == snapshot.sessionID else { return }
            let deadline = sampledAt.addingTimeInterval(20)
            guard Date() < deadline else { return }
            let state = MobileActivityPresentation(snapshot: snapshot,
                                                   lyricMode: activity.content.state.lyricMode)
            await activity.update(ActivityContent(state: state, staleDate: deadline))
            published = true
        }
        return published
    }

    func setLyricMode(_ enabled: Bool, activityID: String, sessionID: String,
                      trackID: String) async {
        await enqueue {
            guard let activity = Activity<MacBeatsActivityAttributes>.activities.first(where: {
                $0.id == activityID && $0.attributes.sessionID == sessionID
            }), activity.activityState == .active else { return }
            let content = activity.content
            guard let state = content.state.changingLyricMode(
                to: enabled, requestedActivityID: activityID, activityID: activity.id,
                sessionID: sessionID, trackID: trackID, staleDate: content.staleDate) else { return }
            // Preserve the original stale deadline and every source field. A
            // display toggle is not a new observation or background heartbeat.
            await activity.update(ActivityContent(state: state, staleDate: content.staleDate,
                                                  relevanceScore: content.relevanceScore))
        }
    }

    func end(_ activity: Activity<MacBeatsActivityAttributes>) async {
        await enqueue {
            await activity.end(ActivityContent(state: activity.content.state, staleDate: Date()),
                               dismissalPolicy: .immediate)
        }
    }

    func markStale(_ activity: Activity<MacBeatsActivityAttributes>) async {
        await enqueue {
            guard activity.activityState == .active || activity.activityState == .stale else { return }
            let content = activity.content
            await activity.update(ActivityContent(state: content.state, staleDate: Date(),
                                                  relevanceScore: content.relevanceScore))
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) async {
        let previous = tail
        revision &+= 1
        let thisRevision = revision
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        tail = task
        await task.value
        if revision == thisRevision { tail = nil }
    }
}
#endif

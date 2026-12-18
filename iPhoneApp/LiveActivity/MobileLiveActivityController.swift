import Foundation
import Combine

#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import UIKit
#endif

/// The app owns lifecycle; the extension only renders prepared display data.
/// Starting is an explicit UI action, never an automatic permission request.
@MainActor
final class MobileLiveActivityController: ObservableObject {
    @Published private(set) var status = MobileLiveActivityController.initialStatus
    @Published private(set) var isActive = false

    #if os(iOS) && canImport(ActivityKit)
    private var activity: Activity<MacBeatsActivityAttributes>?
    private var lastSnapshot: MobileActivitySnapshot?
    private var lastPublishedAt: Date?
    private var isStarting = false
    private var generation = 0
    private var publicationGate = MobileActivityPublicationGate()
    #endif

    private static var initialStatus: String {
        #if os(iOS) && canImport(ActivityKit)
        "Start a compact Live Activity. Full-screen Lock Screen presentation is available in iPhone StandBy."
        #else
        "Preview only — Live Activities require iPhone or iPad."
        #endif
    }

    func start(snapshot: MobileActivitySnapshot) async {
        #if os(iOS) && canImport(ActivityKit)
        guard !isStarting else { return }
        guard UIApplication.shared.applicationState == .active else {
            status = "Open Mac Beats before starting a Live Activity."
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            status = "Live Activities are off. Enable them for Mac Beats in iOS Settings."
            return
        }
        do {
            let prepared = try snapshot.prepared()
            if let activity, activity.attributes.sessionID == prepared.sessionID {
                await update(snapshot: prepared)
                return
            }
            if activity != nil { await end() }
            isStarting = true
            defer { isStarting = false }
            generation += 1
            let requestGeneration = generation
            // An explicit new start replaces this app's abandoned prior card.
            // It never ends another app's activity or starts source playback.
            for previous in Activity<MacBeatsActivityAttributes>.activities {
                await MobileActivityUpdateCoordinator.shared.end(previous)
            }
            guard generation == requestGeneration else { return }
            let content = Self.content(prepared, now: Date())
            let requested = try Activity.request(
                attributes: MacBeatsActivityAttributes(sessionID: prepared.sessionID),
                content: content,
                pushType: nil
            )
            activity = requested
            lastSnapshot = prepared
            lastPublishedAt = Date()
            isActive = true
            _ = publicationGate.authorize(isForeground: true, allowsOwnedBackgroundPlayback: false)
            status = "Compact Live Activity started. iOS manages its Lock Screen presentation."
        } catch {
            status = "Couldn't start Live Activity: \(error.localizedDescription)"
        }
        #else
        status = Self.initialStatus
        #endif
    }

    /// The host must prepare this from a currently verified playback sample.
    /// Replaying cached source data would incorrectly renew its stale deadline.
    func update(snapshot: MobileActivitySnapshot, allowBackgroundPlayback: Bool = false,
                includeWordChanges: Bool = false,
                sourceObservationUptime: TimeInterval? = nil) async {
        #if os(iOS) && canImport(ActivityKit)
        // This flag is only for fresh observations while this app is genuinely
        // playing Apple Music audio. It must not be set for another app, cached
        // data, a silent keep-alive, or a timer pretending to observe playback.
        let isForeground = UIApplication.shared.applicationState == .active
        guard isForeground || allowBackgroundPlayback else { return }
        guard let activity else { return }
        guard activity.activityState == .active || activity.activityState == .stale else {
            self.activity = nil
            lastSnapshot = nil
            lastPublishedAt = nil
            isActive = false
            status = "Live Activity ended. Start it again from Mac Beats when needed."
            return
        }
        do {
            let prepared = try snapshot.prepared()
            guard prepared.sessionID == activity.attributes.sessionID else {
                await end()
                status = "Playback session changed. Start a new Live Activity from Mac Beats."
                return
            }
            guard let publicationRevision = publicationGate.authorize(
                isForeground: isForeground, allowsOwnedBackgroundPlayback: allowBackgroundPlayback,
                sourceObservationUptime: sourceObservationUptime) else { return }
            let now = Date()
            // The host must prove that real, owned audio is active before opting
            // into background publication. A bounded held-line renewal remains
            // based on a fresh sample, never the display intent or cached clock.
            let renewalInterval: TimeInterval? = isForeground || allowBackgroundPlayback ? 15 : nil
            if let lastSnapshot, let lastPublishedAt,
               !prepared.requiresPublication(after: lastSnapshot, elapsed: now.timeIntervalSince(lastPublishedAt),
                                             maximumUnchangedInterval: renewalInterval,
                                             includeWordChanges: includeWordChanges) {
                return
            }
            let identity = activity.id
            let updateGeneration = generation
            guard await MobileActivityUpdateCoordinator.shared.publish(prepared, to: activity,
                sampledAt: now, stillAuthorized: { [weak self] in
                    guard let self else { return false }
                    return self.activity?.id == identity && self.generation == updateGeneration &&
                        self.publicationGate.accepts(publicationRevision,
                            sourceObservationUptime: sourceObservationUptime)
                }) else { return }
            guard self.activity?.id == identity, generation == updateGeneration else { return }
            lastSnapshot = prepared
            lastPublishedAt = now
            if !prepared.isPlaying {
                status = "Live Activity shows playback paused."
            } else if includeWordChanges, prepared.wordTexts != nil, prepared.currentWordIndex != nil {
                status = "Live Activity receives word cues; iOS controls update timing."
            } else {
                status = "Live Activity shows the current lyric line."
            }
        } catch {
            status = "Live Activity update skipped: \(error.localizedDescription)"
        }
        #else
        status = Self.initialStatus
        #endif
    }

    /// An external source connection stopped; its song may still be playing.
    /// Keep the snapshot and layout, but stop presenting it as current playback.
    func markStale() async {
        #if os(iOS) && canImport(ActivityKit)
        guard let activity else { return }
        generation += 1
        publicationGate.suspend()
        lastPublishedAt = nil // The next verified foreground sample must publish.
        let identity = activity.id
        let staleGeneration = generation
        await MobileActivityUpdateCoordinator.shared.markStale(activity)
        guard self.activity?.id == identity, generation == staleGeneration,
              publicationGate.isSuspended else { return }
        status = "Updates paused. Open Mac Beats to refresh."
        #else
        status = Self.initialStatus
        #endif
    }

    func end() async {
        #if os(iOS) && canImport(ActivityKit)
        generation += 1
        publicationGate.suspend()
        let ending = activity
        activity = nil
        lastSnapshot = nil
        lastPublishedAt = nil
        isActive = false
        if let ending {
            await MobileActivityUpdateCoordinator.shared.end(ending)
        }
        status = "Live Activity ended."
        #else
        status = Self.initialStatus
        #endif
    }

    #if os(iOS) && canImport(ActivityKit)
    private static func content(_ snapshot: MobileActivitySnapshot, now: Date) -> ActivityContent<MacBeatsActivityAttributes.ContentState> {
        // A stale badge is preferable to pretending that an unobserved or
        // suspended external player still follows its last sample.
        ActivityContent(state: .init(snapshot: snapshot), staleDate: now.addingTimeInterval(20))
    }
    #endif
}

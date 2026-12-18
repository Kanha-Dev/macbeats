import Foundation
import SwiftUI
import MacBeatsCore

public enum MobileLyricStyle: String, CaseIterable, Identifiable {
    case simple, visual, constellation

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .simple: return "Simple"
        case .visual: return "Visual"
        case .constellation: return "Constellation"
        }
    }
    public var symbol: String {
        switch self {
        case .simple: return "text.alignleft"
        case .visual: return "waveform"
        case .constellation: return "sparkles"
        }
    }
    public var detail: String {
        switch self {
        case .simple: return "Quiet type. Every word in focus."
        case .visual: return "Bold words with a little pulse."
        case .constellation: return "Connected stars, floating type."
        }
    }
    public var accent: Color {
        switch self {
        case .simple: return Color(red: 0.83, green: 0.88, blue: 0.98)
        case .visual: return Color(red: 0.62, green: 0.96, blue: 0.83)
        case .constellation: return Color(red: 0.98, green: 0.76, blue: 0.43)
        }
    }
}

/// Presentation values only. The host owns playback, permissions and ActivityKit.
public struct MobileStudioState: Equatable {
    public var track: MobileTrack?
    public var timeline: MobileLyricsTimeline?
    public var position: TimeInterval
    public var lyricPosition: TimeInterval?
    public var isPlaying: Bool
    public var sourceName: String
    public var status: String
    public var isDemo: Bool
    public var fullScreenLyrics: Bool
    public var style: MobileLyricStyle
    public var liveActivityStatus: String
    public var canStartLiveActivity: Bool
    public var canControl: Bool
    public var canSeek: Bool
    public var connectionDetail: String

    public init(
        track: MobileTrack? = nil,
        timeline: MobileLyricsTimeline? = nil,
        position: TimeInterval = 0,
        lyricPosition: TimeInterval? = nil,
        isPlaying: Bool = false,
        sourceName: String = "Not connected",
        status: String = "Choose a music source",
        isDemo: Bool = false,
        fullScreenLyrics: Bool = false,
        style: MobileLyricStyle = .visual,
        liveActivityStatus: String = "Not started",
        canStartLiveActivity: Bool = false,
        canControl: Bool = false,
        canSeek: Bool? = nil,
        connectionDetail: String = ""
    ) {
        self.track = track
        self.timeline = timeline
        self.position = position
        self.lyricPosition = lyricPosition
        self.isPlaying = isPlaying
        self.sourceName = sourceName
        self.status = status
        self.isDemo = isDemo
        self.fullScreenLyrics = fullScreenLyrics
        self.style = style
        self.liveActivityStatus = liveActivityStatus
        self.canStartLiveActivity = canStartLiveActivity
        self.canControl = canControl
        self.canSeek = canSeek ?? canControl
        self.connectionDetail = connectionDetail
    }

    var duration: Double { max(0, track?.duration ?? timeline?.duration ?? 0) }
    var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
    var currentLineIndex: Int? {
        guard let lines = timeline?.lines, !lines.isEmpty else { return nil }
        return timeline?.activeLineIndex(at: lyricPosition ?? position)
    }
    var currentLine: MobileLyricLine? {
        guard let index = currentLineIndex else { return nil }
        return timeline?.lines[index]
    }
    var timingLabel: String { timeline?.timingQuality.displayName ?? "Lyrics not loaded" }
}

public struct MobileStudioActions {
    public var openLyricMode: () -> Void
    public var closeLyricMode: () -> Void
    public var setStyle: (MobileLyricStyle) -> Void
    public var seek: (TimeInterval) -> Void
    public var playPause: () -> Void
    public var useDemo: () -> Void
    public var useMac: () -> Void
    public var startLiveActivity: () -> Void
    public var endLiveActivity: () -> Void
    public var requestAppleMusic: () -> Void
    public var openSetup: () -> Void

    public init(
        openLyricMode: @escaping () -> Void = {},
        closeLyricMode: @escaping () -> Void = {},
        setStyle: @escaping (MobileLyricStyle) -> Void = { _ in },
        seek: @escaping (TimeInterval) -> Void = { _ in },
        playPause: @escaping () -> Void = {},
        useDemo: @escaping () -> Void = {},
        useMac: @escaping () -> Void = {},
        startLiveActivity: @escaping () -> Void = {},
        endLiveActivity: @escaping () -> Void = {},
        requestAppleMusic: @escaping () -> Void = {},
        openSetup: @escaping () -> Void = {}
    ) {
        self.openLyricMode = openLyricMode
        self.closeLyricMode = closeLyricMode
        self.setStyle = setStyle
        self.seek = seek
        self.playPause = playPause
        self.useDemo = useDemo
        self.useMac = useMac
        self.startLiveActivity = startLiveActivity
        self.endLiveActivity = endLiveActivity
        self.requestAppleMusic = requestAppleMusic
        self.openSetup = openSetup
    }
}

func mobileClock(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "0:00" }
    let value = max(0, Int(seconds))
    return String(format: "%d:%02d", value / 60, value % 60)
}

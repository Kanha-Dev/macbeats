import Foundation

/// Sources and combinations; the number of preferences is not a provider count.
/// Recording-specific imports always take precedence over this preference.
enum LyricSourcePolicy: String, Codable, CaseIterable, Sendable, Identifiable {
    case bestAutomatic
    case nativeYouTube
    case netEase
    case lrclib
    case communityTTML
    case betterLyricsTTML
    case qqWordTiming
    case trueWordOnly
    case netEaseWords
    case lrclibWords
    case communityTTMLWords
    case betterLyricsTTMLWords
    case qqWords
    case nativeAndNetEase
    case nativeAndLRCLIB
    case catalogsOnly

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bestAutomatic: "Automatic"
        case .nativeYouTube: "YouTube Music"
        case .netEase: "NetEase (with estimates)"
        case .lrclib: "LRCLIB (with estimates)"
        case .communityTTML: "Community TTML (with estimates)"
        case .betterLyricsTTML: "Better Lyrics TTML (with estimates)"
        case .qqWordTiming: "QQ (with estimates)"
        case .trueWordOnly: "Exact words only"
        case .netEaseWords: "NetEase · exact words only"
        case .lrclibWords: "LRCLIB · exact words only"
        case .communityTTMLWords: "Community TTML · exact words only"
        case .betterLyricsTTMLWords: "Better Lyrics TTML · exact words only"
        case .qqWords: "QQ · exact words only"
        case .nativeAndNetEase: "YouTube + NetEase"
        case .nativeAndLRCLIB: "YouTube + LRCLIB"
        case .catalogsOnly: "Catalogs (all available sources)"
        }
    }
    /// Short choice text; recording/parser details stay in the explanation layer.
    var summary: String {
        switch self {
        case .bestAutomatic: "Try ranked exact sources first, then estimated sync, then lyrics text."
        case .trueWordOnly: "Show lyrics only when every word has a supplied timestamp."
        case .nativeYouTube: "Use native line timing when supplied; otherwise lyrics text. Words may be estimated from timed lines."
        case .netEaseWords: "NetEase with supplied timing for every word."
        case .lrclibWords: "LRCLIB with supplied timing for every word."
        case .communityTTMLWords: "Linked community lyrics with supplied timing for every word."
        case .betterLyricsTTMLWords: "Public TTML with complete word timing and recording checks."
        case .qqWords: "Complete QQ word timing, with independent recording checks."
        case .netEase, .lrclib, .communityTTML, .betterLyricsTTML: "Use exact word cues when available; allow estimated sync."
        case .qqWordTiming: "QQ word cues or estimates. Recording duration may be unverified."
        case .nativeAndNetEase: "Keep YouTube lyrics available while checking NetEase."
        case .nativeAndLRCLIB: "Keep YouTube lyrics available while checking LRCLIB."
        case .catalogsOnly: "Search all catalogs, allowing estimated sync as a fallback."
        }
    }
    var detail: String {
        switch self {
        case .bestAutomatic: "Checks each exact-word source in order and stops at the first verified match. Then tries eligible catalog estimates, then YouTube Music line-based fallback, then untimed text. Imports remain first."
        case .nativeYouTube: "Uses exact-video text and real line windows. Timed lines can produce estimated words; plain native text stays untimed. Automatic uses this fallback after eligible catalog estimates."
        case .netEase: "NetEase YRC or enhanced LRC; labeled line estimates if word cues are unavailable."
        case .lrclib: "LRCLIB Lyricsfile or enhanced LRC; labeled line estimates if word cues are unavailable."
        case .communityTTML: "AMLL word/syllable spans can supply true timing; line-only TTML uses estimates. Files are linked to a verified NetEase recording ID."
        case .betterLyricsTTML: "Public TTML word timestamps; coarse spans remain estimated. Requires exact-video text or independent catalog timing anchors, plus the source duration. Missing recording proof and unsupported versions are rejected."
        case .qqWordTiming: "QRC word timestamps when supplied; whole-phrase cues use estimates. Explicit QQ results may have unverified recording duration."
        case .trueWordOnly: "Available catalogs, with actual source word timestamps required. May return no timeline. Imports retain priority."
        case .netEaseWords: "NetEase only, with actual source word timestamps required."
        case .lrclibWords: "LRCLIB only, with actual source word timestamps required."
        case .communityTTMLWords: "Linked AMLL recordings only, with actual source word/syllable timestamps required. Coarse or mixed files are rejected."
        case .betterLyricsTTMLWords: "Public TTML only, with actual source word timestamps and native or independent catalog recording proof required. Mixed files and unsupported recordings are rejected."
        case .qqWords: "QQ source word timestamps only, with independent recording and timing-anchor proof required. Unverified or estimated results are rejected."
        case .nativeAndNetEase: "NetEase word cues preferred over native line cues; native text and estimates remain available."
        case .nativeAndLRCLIB: "LRCLIB word cues preferred over native line cues; native text and estimates remain available."
        case .catalogsOnly: "NetEase, LRCLIB, community/public TTML and verified QQ; source word cues first, then labeled estimates."
        }
    }

    /// Describes possible output, never the actual timing of the current song.
    /// Strict configurations reject every catalog estimate.
    var timingCapability: LyricTimingCapability {
        switch self {
        case .trueWordOnly, .netEaseWords, .lrclibWords, .communityTTMLWords, .betterLyricsTTMLWords, .qqWords: .trueWordsOnly
        case .nativeYouTube: .nativeLinesOrUntimed
        default: .trueWordsOrEstimates
        }
    }

    /// A recommendation for how to use the app, not a fixed quality score for
    /// a provider. Catalog quality and coverage change with the recording.
    var recommendationRank: Int? {
        switch self {
        case .bestAutomatic: 1
        case .trueWordOnly: 2
        default: nil
        }
    }
    var recommendationBadge: String? {
        switch self {
        case .bestAutomatic: "Recommended"
        default: nil
        }
    }
    var menuTitle: String {
        let ranked = recommendationRank.map { "\($0). \(title)" } ?? title
        return ranked + (self == .bestAutomatic ? " · Recommended" : "") + (requiresWordTiming ? "" : " · " + timingCapability.menuLabel)
    }
    static var preferenceGroups: [LyricSourcePreferenceGroup] {
        [
            .init(title: "Recommended", policies: [.bestAutomatic, .trueWordOnly]),
            .init(title: "Exact words only · by provider", policies: [.netEaseWords, .communityTTMLWords, .lrclibWords, .betterLyricsTTMLWords, .qqWords]),
            .init(title: "Allow estimated sync", policies: [.netEase, .communityTTML, .lrclib, .betterLyricsTTML, .qqWordTiming]),
            .init(title: "Combinations", policies: [.catalogsOnly, .nativeAndNetEase, .nativeAndLRCLIB]),
            .init(title: "Line sync or lyrics text", policies: [.nativeYouTube])
        ]
    }
    /// Ranked by recording proof, direct catalog access and observed format
    /// availability. This is a deterministic preference, not an audio score.
    static let automaticExactOrder: [LyricCatalogSource] = [.netEase, .communityTTML, .lrclib, .betterLyricsTTML, .qq]
    static let automaticEstimatedOrder: [LyricCatalogSource] = automaticExactOrder + [.nativeYouTube]
    static var automaticSelectionSteps: [(title: String, detail: String)] {
        [
            ("Your import", "A valid import for this recording takes priority."),
            ("Exact word by word sync", "Try NetEase → Community TTML → LRCLIB → Better Lyrics TTML → verified QQ. Use the first eligible match; skip later requests."),
            ("Estimated word by word sync", "Only when no exact source passes: NetEase → Community TTML → LRCLIB → Better Lyrics TTML → verified QQ. Use the first eligible catalog estimate."),
            ("YouTube Music line fallback", "After eligible catalog estimates, use native line timing if supplied. Estimated words may be derived from those lines; they are never labeled exact."),
            ("Only lyrics text", "Only when no timed result passes, use YouTube Music’s untimed lyrics. A provider failure is shown as incomplete, never proof that lyrics do not exist."),
            ("Recording checks stay on", "Title/version, primary performer, duration and native timing evidence still have to match. Exact means supplied word timestamps; audio alignment has not been independently measured.")
        ]
    }
    var allowsNative: Bool {
        [.bestAutomatic, .nativeYouTube, .trueWordOnly, .nativeAndNetEase, .nativeAndLRCLIB].contains(self)
    }
    var allowsNetEase: Bool {
        [.bestAutomatic, .netEase, .trueWordOnly, .netEaseWords, .nativeAndNetEase, .catalogsOnly].contains(self)
    }
    var allowsLRCLIB: Bool {
        [.bestAutomatic, .lrclib, .trueWordOnly, .lrclibWords, .nativeAndLRCLIB, .catalogsOnly].contains(self)
    }
    var allowsCommunityTTML: Bool {
        [.bestAutomatic, .communityTTML, .communityTTMLWords, .trueWordOnly, .catalogsOnly].contains(self)
    }
    var allowsBetterLyricsTTML: Bool { [.bestAutomatic, .betterLyricsTTML, .betterLyricsTTMLWords, .trueWordOnly, .catalogsOnly].contains(self) }
    var allowsQQ: Bool { [.bestAutomatic, .qqWordTiming, .qqWords, .trueWordOnly, .catalogsOnly].contains(self) }
    var requiresWordTiming: Bool { [.trueWordOnly, .netEaseWords, .lrclibWords, .communityTTMLWords, .betterLyricsTTMLWords, .qqWords].contains(self) }
    var prefersCatalogWordsOverUntimedText: Bool { [.bestAutomatic, .trueWordOnly, .nativeAndNetEase, .nativeAndLRCLIB].contains(self) }
    /// Includes reference-only lookups; these do not become selectable sources.
    var checkedCatalogProviders: Set<LyricCatalogSource> {
        var result = Set<LyricCatalogSource>()
        if allowsNetEase { result.insert(.netEase) }
        if allowsLRCLIB || [.betterLyricsTTML, .betterLyricsTTMLWords, .qqWords].contains(self) { result.insert(.lrclib) }
        if allowsCommunityTTML { result.insert(.communityTTML) }
        if allowsBetterLyricsTTML { result.insert(.betterLyricsTTML) }
        if allowsQQ { result.insert(.qq) }
        return result
    }
}

struct LyricSourcePreferenceGroup: Identifiable {
    let title: String
    let policies: [LyricSourcePolicy]
    var id: String { title }
}

enum LyricTimingCapability: String, CaseIterable, Sendable {
    case trueWordsOnly, trueWordsOrEstimates, nativeLinesOrUntimed
    var label: String {
        switch self {
        case .trueWordsOnly: "Exact words only"
        case .trueWordsOrEstimates: "Exact or estimated words"
        case .nativeLinesOrUntimed: "Line sync or lyrics text"
        }
    }
    var menuLabel: String {
        switch self {
        case .trueWordsOnly: "Exact words only"
        case .trueWordsOrEstimates: "Words / estimates"
        case .nativeLinesOrUntimed: "Line sync / text"
        }
    }
}

extension LyricCatalogSource {
    static var displayedProviders: [Self] { [.imported, .netEase, .communityTTML, .lrclib, .betterLyricsTTML, .qq, .nativeYouTube] }
    var displayName: String {
        switch self {
        case .imported: "Imported timeline"
        case .netEase: "NetEase"
        case .communityTTML: "Community TTML · AMLL"
        case .betterLyricsTTML: "Better Lyrics TTML"
        case .lrclib: "LRCLIB"
        case .qq: "QQ"
        case .nativeYouTube: "YouTube Music native"
        case .unknown: "Unknown source"
        }
    }
}

extension TimedLyrics {
    /// The native bridge predates provenance records. Its exact source prefix
    /// remains an explicit identity, rather than a provider inferred from text.
    var timingProvider: LyricCatalogSource {
        if let provider = provenance?.provider, provider != .unknown { return provider }
        if source.hasPrefix("YouTube Music") { return .nativeYouTube }
        if source.hasPrefix("Imported") { return .imported }
        return .unknown
    }
    var syncDisplayLabel: String { LyricObservedTiming(self).label }
    var syncDisplayDetail: String { LyricObservedTiming(self).detail(sourceWords: sourceWordCount, estimatedWords: estimatedWordCount) }
    var syncDisplayDescription: String {
        syncDisplayLabel + " · " + timingProvider.displayName
            + (hasMixedWordTiming ? " · \(sourceWordCount) source / \(estimatedWordCount) estimated" : "")
            + (provenance?.verification == .unverified ? " · recording unverified" : "")
            + (source.contains("catalog lyrics; YouTube Music text differs") ? " · catalog text differs from YouTube Music" : "")
    }
}

enum LyricObservedTiming: String, Equatable, Sendable {
    case sourceWords, mixed, estimated, line, untimed
    init(_ lyrics: TimedLyrics) {
        if lyrics.isUntimed { self = .untimed }
        else if lyrics.isWordSynced { self = .sourceWords }
        else if lyrics.hasMixedWordTiming { self = .mixed }
        else if lyrics.source.contains("native line timing") && !lyrics.source.contains("estimated words") { self = .line }
        else { self = .estimated }
    }
    var label: String {
        switch self {
        case .sourceWords: "Exact word by word sync"
        case .mixed, .estimated: "Estimated word by word sync"
        case .line: "Line by line sync"
        case .untimed: "Only lyrics text"
        }
    }
    var symbol: String {
        switch self {
        case .sourceWords: "checkmark.seal.fill"
        case .mixed: "circle.lefthalf.filled"
        case .estimated: "waveform.path"
        case .line: "text.alignleft"
        case .untimed: "text.bubble"
        }
    }
    func detail(sourceWords: Int = 0, estimatedWords: Int = 0) -> String {
        switch self {
        case .sourceWords: sourceWords > 0 ? "\(sourceWords) \(sourceWords == 1 ? "word" : "words") with supplied timing." : "The source supplies a timestamp for each word."
        case .mixed: "\(sourceWords) \(sourceWords == 1 ? "word uses" : "words use") source timing; \(estimatedWords) \(estimatedWords == 1 ? "is" : "are") estimated."
        case .estimated: "Word positions are estimated within timed lines or phrases."
        case .line: "Lines have timestamps; individual words do not."
        case .untimed: "The source supplied lyrics without timestamps."
        }
    }
}

enum LyricSourceCheck: String, Equatable, Sendable { case notChecked, checking, incomplete, available, referenceOnly, notAccepted, noUsableResult }
struct LyricProviderObservation: Equatable, Sendable, Identifiable {
    let provider: LyricCatalogSource
    var check: LyricSourceCheck
    var timing: LyricObservedTiming?
    var sourceWordCount: Int
    var estimatedWordCount: Int
    var selected: Bool
    var detail: String
    var verification: LyricRecordingVerification? = nil
    var id: String { provider.rawValue }
    var statusLabel: String {
        switch check {
        case .notChecked: "Not checked"
        case .checking: "Checking…"
        case .incomplete: timing.map { $0.label + " · check incomplete" } ?? "Check incomplete"
        case .available: timing?.label ?? "Available"
        case .referenceOnly: (timing?.label ?? "Result found") + " · reference only"
        case .notAccepted: (timing?.label ?? "Result found") + " · not accepted"
        case .noUsableResult: "No usable result this check"
        }
    }
}

/// A bounded snapshot of real lookup work. Reading this report never fetches a
/// catalog, and a provider's possible formats are not current-song evidence.
struct LyricSourceReport: Equatable, Sendable {
    enum Phase: String, Equatable, Sendable { case idle, checking, complete }
    let trackIdentity: String?
    let policy: LyricSourcePolicy?
    var phase: Phase
    var selectedProvider: LyricCatalogSource?
    var selectedTiming: LyricObservedTiming?
    var selectedSource: String?
    var rows: [LyricProviderObservation]

    static var empty: Self {
        .init(trackIdentity: nil, policy: nil, phase: .idle, selectedProvider: nil, selectedTiming: nil, selectedSource: nil,
              rows: LyricCatalogSource.displayedProviders.map { .init(provider: $0, check: .notChecked, timing: nil, sourceWordCount: 0,
                    estimatedWordCount: 0, selected: false, detail: "Play a song to check this source.") })
    }

    static func make(for request: LyricsTrackRequest, policy: LyricSourcePolicy, native: TimedLyrics?, nativeObserved: Bool,
                     candidates: [LyricsCandidate], checkedProviders: Set<LyricCatalogSource>, phase: Phase,
                     selected: TimedLyrics?) -> Self {
        var report = Self.empty
        report = .init(trackIdentity: request.playbackIdentity, policy: policy, phase: phase,
                       selectedProvider: nil, selectedTiming: nil, selectedSource: nil, rows: report.rows)
        for index in report.rows.indices {
            let provider = report.rows[index].provider
            if provider == .nativeYouTube {
                if let native {
                    report.rows[index] = observation(native, check: .available, detail: "Observed for this YouTube video.")
                } else if nativeObserved {
                    report.rows[index].check = .noUsableResult
                    report.rows[index].detail = "YouTube Music returned no usable lyrics for this video."
                } else { report.rows[index].detail = "No matching native response received for this video." }
                continue
            }
            if provider == .imported {
                report.rows[index].detail = "No imported timeline selected for this recording."
                continue
            }
            let observed = candidates.filter { $0.lyrics.timingProvider == provider }
            if let raw = LyricsCandidateSelection.best(observed) {
                // Selection can return native fallback after rejecting a catalog;
                // only this provider's actual returned timeline proves admission.
                let admitted = LyricPolicySelection.select(for: request, native: native, candidates: observed, policy: policy,
                                                           includeNativeFallback: policy != .bestAutomatic,
                                                           independentReferences: candidates)
                if let admitted, admitted.timingProvider == provider {
                    report.rows[index] = observation(admitted, check: .available,
                        detail: admitted.provenance?.verification == .unverified ? "Recording duration is unverified in this manual choice." : "Passed this preference’s recording and timing checks.")
                } else if provider == .lrclib, checkedProviders.contains(provider), !policy.allowsLRCLIB {
                    report.rows[index] = observation(raw.lyrics, check: .referenceOnly,
                        detail: "Checked only as independent recording/timing evidence. This preference does not select this provider’s timeline.")
                } else {
                    report.rows[index] = observation(raw.lyrics, check: .notAccepted,
                        detail: "Cues were returned, but this preference’s source, recording or timing checks did not accept them.")
                }
            } else if checkedProviders.contains(provider) {
                report.rows[index].check = .noUsableResult
                report.rows[index].detail = "No matching supported timeline returned by this check; retry may give a different result."
            } else if phase == .checking && policy.checkedCatalogProviders.contains(provider) {
                report.rows[index].check = .checking
                report.rows[index].detail = "Using this preference’s existing lookup; opening Settings adds no requests."
            } else { report.rows[index].detail = "This preference has not checked this provider for the current song." }
        }
        return report.selecting(selected)
    }

    func selecting(_ lyrics: TimedLyrics?) -> Self {
        var copy = self
        copy.selectedProvider = lyrics?.timingProvider
        copy.selectedTiming = lyrics.map(LyricObservedTiming.init)
        copy.selectedSource = lyrics?.source
        for index in copy.rows.indices { copy.rows[index].selected = false }
        if let lyrics, let index = copy.rows.firstIndex(where: { $0.provider == lyrics.timingProvider }) {
            copy.rows[index] = Self.observation(lyrics, check: .available,
                detail: lyrics.provenance?.verification == .unverified ? "Selected · recording duration unverified." : "Selected timeline for this song.")
            copy.rows[index].selected = true
        }
        return copy
    }

    func markingIncomplete(_ providers: Set<LyricCatalogSource>) -> Self {
        var copy = self
        copy.phase = .complete
        for index in copy.rows.indices where providers.contains(copy.rows[index].provider) {
            if [.notChecked, .checking, .noUsableResult].contains(copy.rows[index].check) {
                copy.rows[index].check = .incomplete
                copy.rows[index].detail = "The lookup did not finish. Retry this song; this does not mean the provider has no lyrics."
            } else if copy.rows[index].check == .available {
                copy.rows[index].check = .incomplete
                copy.rows[index].detail = "This timeline remains available; some requests in the latest provider check did not finish."
            }
        }
        return copy
    }

    var diagnostics: [String: Any] {
        ["trackIdentity": trackIdentity ?? "", "policy": policy?.rawValue ?? "", "phase": phase.rawValue,
         "selectedProvider": selectedProvider?.rawValue ?? "", "selectedTiming": selectedTiming?.rawValue ?? "",
         "providers": rows.map { row in
             ["provider": row.provider.rawValue, "check": row.check.rawValue, "timing": row.timing?.rawValue ?? "",
              "sourceWords": row.sourceWordCount, "estimatedWords": row.estimatedWordCount, "selected": row.selected] as [String: Any]
         }]
    }
    var selectedTimingDetail: String? {
        guard let timing = selectedTiming else { return nil }
        let row = rows.first { $0.selected }
        return timing.detail(sourceWords: row?.sourceWordCount ?? 0, estimatedWords: row?.estimatedWordCount ?? 0)
    }

    private static func observation(_ lyrics: TimedLyrics, check: LyricSourceCheck, detail: String) -> LyricProviderObservation {
        let timing = LyricObservedTiming(lyrics)
        return .init(provider: lyrics.timingProvider, check: check, timing: timing, sourceWordCount: timing == .line ? 0 : lyrics.sourceWordCount,
                     estimatedWordCount: timing == .line ? 0 : lyrics.estimatedWordCount, selected: false, detail: detail, verification: lyrics.provenance?.verification)
    }
}

/// Pure selection shared by production and the reproducible source benchmark.
enum LyricPolicySelection {
    static func sourceAllowed(_ lyrics: TimedLyrics, policy: LyricSourcePolicy) -> Bool {
        switch lyrics.provenance?.provider {
        case .netEase: policy.allowsNetEase
        case .lrclib: policy.allowsLRCLIB
        case .communityTTML: policy.allowsCommunityTTML
        case .betterLyricsTTML: policy.allowsBetterLyricsTTML
        case .qq: policy.allowsQQ && (policy == .qqWordTiming || lyrics.provenance?.verification == .crossSourceAnchors)
        case .nativeYouTube: policy.allowsNative
        case .imported: true
        default: false
        }
    }

    static func select(for request: LyricsTrackRequest, native: TimedLyrics?, candidates: [LyricsCandidate],
                       policy: LyricSourcePolicy, includeNativeFallback: Bool = true,
                       independentReferences: [LyricsCandidate] = []) -> TimedLyrics? {
        let usableNative = native.flatMap { value in
            (LyricsTimingQuality.isUsableUntimed(value) || LyricsTimingQuality.isUsable(value, duration: request.duration)) ? value : nil
        }
        if includeNativeFallback, policy.allowsNative, let native = usableNative, native.isWordSynced,
           LyricsTimingQuality.hasWordGranularity(native.lines) { return native }
        let evidence = usableNative.map(NativeLyricsTimingAssist.plainEvidence)
        var exact: [LyricsCandidate] = [], other: [LyricsCandidate] = [], direct: [LyricsCandidate] = []
        for candidate in candidates {
            if candidate.lyrics.provenance?.provider == .betterLyricsTTML {
                guard sourceAllowed(candidate.lyrics, policy: policy),
                      let verified = usableNative.flatMap({ verifiedPublicTTML(candidate, request: request, native: $0) })
                        ?? (usableNative == nil ? verifiedCatalogTTML(candidate, request: request,
                                                                   references: candidates + independentReferences) : nil),
                      !policy.requiresWordTiming || verified.lyrics.isWordSynced else { continue }
                direct.append(verified); exact.append(verified)
                continue
            }
            guard sourceAllowed(candidate.lyrics, policy: policy),
                  LyricsTimingQuality.isUsable(candidate.lyrics, duration: request.duration),
                  NativeLyricsTimingAssist.hasCoherentSourceCues(candidate.lyrics),
                  !candidate.lyrics.isWordSynced || LyricsTimingQuality.hasWordGranularity(candidate.lyrics.lines),
                  !policy.requiresWordTiming || (candidate.lyrics.isWordSynced && LyricsTimingQuality.hasWordGranularity(candidate.lyrics.lines)),
                  let title = candidate.recordingTitle, let artist = candidate.recordingArtist,
                  LyricsMatch.samePrimaryArtist(request.artist, artist),
                  LyricsMatch.score(request: request, title: title, artist: artist, duration: candidate.recordedDuration,
                                    album: candidate.recordingAlbum,
                                    maximumDurationDifference: request.duration == nil || (policy == .qqWordTiming && candidate.lyrics.provenance?.verification == .unverified) ? nil : 1) != nil else { continue }
            direct.append(candidate)
            guard let evidence else { continue }
            if let native = usableNative, !native.isUntimed, native.source.contains("native line timing") {
                if let anchored = NativeLyricsTimingAssist.anchoredToNativeLines(native: native, catalog: candidate.lyrics,
                                                                                duration: request.duration, catalogDuration: candidate.recordedDuration) {
                    exact.append(copy(candidate, lyrics: anchored))
                }
                continue
            }
            if let aligned = NativeLyricsTimingAssist.align(native: evidence, catalog: candidate.lyrics,
                                                            duration: request.duration, catalogDuration: candidate.recordedDuration) {
                exact.append(copy(candidate, lyrics: aligned))
            } else if candidate.matchScore >= 8,
                      let alternative = NativeLyricsTimingAssist.catalogAlternative(native: evidence, catalog: candidate.lyrics,
                                                                                   duration: request.duration, catalogDuration: candidate.recordedDuration) {
                other.append(copy(candidate, lyrics: alternative))
            }
        }
        if policy == .bestAutomatic {
            var admitted = exact + other
            if usableNative == nil { admitted += direct }
            // Untimed native shelves can differ from a recording-matched
            // catalog body. Both exact and estimated catalog words precede
            // text-only fallback, retaining the real timing quality label.
            // Timed native clocks still require alignment above: this is not
            // an exception for contradictory source timing or a wrong version.
            if usableNative?.isUntimed == true {
                for candidate in direct where !candidate.lyrics.isUntimed
                    && [.catalogMetadata, .linkedRecordingID, .crossSourceAnchors].contains(candidate.lyrics.provenance?.verification ?? .unverified) {
                    if !admitted.contains(where: { $0.lyrics.timingProvider == candidate.lyrics.timingProvider
                        && $0.lyrics.isWordSynced == candidate.lyrics.isWordSynced }) {
                        admitted.append(copy(candidate, lyrics: TimedLyrics(lines: candidate.lyrics.lines,
                            source: candidate.lyrics.source + " · catalog lyrics; YouTube Music text differs",
                            isWordSynced: candidate.lyrics.isWordSynced, provenance: candidate.lyrics.provenance)))
                    }
                }
            }
            for provider in LyricSourcePolicy.automaticExactOrder {
                if let exact = LyricsCandidateSelection.best(admitted.filter { $0.lyrics.timingProvider == provider && $0.lyrics.isWordSynced }) { return exact.lyrics }
            }
            for provider in LyricSourcePolicy.automaticEstimatedOrder {
                if includeNativeFallback, provider == .nativeYouTube, let native = usableNative, !native.isUntimed {
                    return LyricsParser.estimatedNativeLines(native) ?? native
                }
                if let timed = LyricsCandidateSelection.best(admitted.filter { $0.lyrics.timingProvider == provider && !$0.lyrics.isUntimed }) { return timed.lyrics }
            }
            return includeNativeFallback && usableNative?.isUntimed == true ? usableNative : nil
        }
        let preferred = LyricsCandidateSelection.best(exact), alternative = LyricsCandidateSelection.best(other)
        if let preferred, preferred.lyrics.isWordSynced { return preferred.lyrics }
        if let alternative, alternative.lyrics.isWordSynced { return alternative.lyrics }
        // A native description shelf may omit or edit sung lines. The selected
        // preference favors authored catalog words with actual recording proof,
        // without claiming the catalog body is YouTube's original text. Timed
        // native clocks remain authoritative against offset/drift mismatches.
        if policy.prefersCatalogWordsOverUntimedText, usableNative?.isUntimed == true,
           let catalog = LyricsCandidateSelection.best(direct.filter({ candidate in
               candidate.lyrics.isWordSynced && [.catalogMetadata, .linkedRecordingID, .crossSourceAnchors]
                   .contains(candidate.lyrics.provenance?.verification ?? .unverified)
           })) {
            return TimedLyrics(lines: catalog.lyrics.lines,
                source: catalog.lyrics.source + " · catalog lyrics; YouTube Music text differs",
                isWordSynced: true, provenance: catalog.lyrics.provenance)
        }
        if let preferred, preferred.lyrics.timingQualityRank > 0 { return preferred.lyrics }
        if let alternative, alternative.lyrics.timingQualityRank > 0 { return alternative.lyrics }
        if policy.allowsNative, let native = usableNative {
            if let estimated = LyricsParser.estimatedNativeLines(native), !policy.requiresWordTiming { return estimated }
            if let preferred { return preferred.lyrics }
            if let alternative { return alternative.lyrics }
            return policy.requiresWordTiming ? nil : native
        }
        // Explicit catalog selection may intentionally publish that catalog's
        // body. Its metadata and known duration still have to identify recording.
        return LyricsCandidateSelection.best(direct)?.lyrics
    }

    /// Spotify and Music do not supply YouTube's native text evidence. An
    /// already calibrated public TTML result can still identify its recording
    /// through the independently returned catalog reference. Recheck the real
    /// accompanying reference instead of trusting a provenance label alone.
    private static func verifiedCatalogTTML(_ candidate: LyricsCandidate, request: LyricsTrackRequest,
                                            references: [LyricsCandidate]) -> LyricsCandidate? {
        guard let provenance = candidate.lyrics.provenance,
              provenance.provider == .betterLyricsTTML, provenance.verification == .crossSourceAnchors,
              let referenceID = provenance.calibrationReference, !referenceID.isEmpty,
              LyricsMatch.titleIdentity(request.title, artist: request.artist, album: request.album).versions.isEmpty,
              let duration = candidate.recordedDuration, let title = candidate.recordingTitle,
              let artist = candidate.recordingArtist, LyricsMatch.samePrimaryArtist(request.artist, artist),
              LyricsMatch.score(request: request, title: title, artist: artist, duration: duration,
                                album: candidate.recordingAlbum, maximumDurationDifference: 1) != nil,
              candidate.lyrics.timingQualityRank > 0,
              LyricsTimingQuality.isUsable(candidate.lyrics, duration: request.duration),
              LyricsTimingQuality.hasWordGranularity(candidate.lyrics.lines),
              NativeLyricsTimingAssist.hasCoherentSourceCues(candidate.lyrics) else { return nil }
        for reference in references {
            guard let referenceProvenance = reference.lyrics.provenance,
                  [.netEase, .lrclib, .communityTTML].contains(referenceProvenance.provider),
                  [.catalogMetadata, .linkedRecordingID].contains(referenceProvenance.verification),
                  referenceID == reference.lyrics.source + " · " + (referenceProvenance.recordID ?? "matched recording"),
                  let rechecked = LyricAnchorVerification.calibrate(candidate.lyrics, against: reference, for: request,
                                                                   declaredDuration: duration),
                  abs(rechecked.offset) <= 0.001 else { continue }
            return candidate
        }
        return nil
    }

    /// This endpoint returns TTML rather than catalog search metadata. Its query
    /// fields are never accepted as returned title, performer or duration proof.
    private static func verifiedPublicTTML(_ candidate: LyricsCandidate, request: LyricsTrackRequest, native: TimedLyrics) -> LyricsCandidate? {
        guard let expectedDuration = request.duration, let actualDuration = candidate.recordedDuration,
              expectedDuration.isFinite, actualDuration.isFinite, abs(expectedDuration - actualDuration) <= 1,
              let performer = candidate.recordingArtist, LyricsMatch.samePrimaryArtist(request.artist, performer),
              candidate.lyrics.timingQualityRank > 0,
              LyricsTimingQuality.isUsable(candidate.lyrics, duration: expectedDuration),
              NativeLyricsTimingAssist.hasCoherentSourceCues(candidate.lyrics) else { return nil }
        if candidate.lyrics.provenance?.verification == .crossSourceAnchors,
           !LyricsMatch.titleIdentity(request.title, artist: request.artist, album: request.album).versions.isEmpty { return nil }
        if let title = candidate.recordingTitle {
            guard LyricsMatch.score(request: request, title: title, artist: performer, duration: actualDuration,
                                    maximumDurationDifference: 1) != nil else { return nil }
        } else {
            guard LyricsMatch.titleIdentity(request.title, artist: request.artist, album: request.album).versions.isEmpty else { return nil }
        }
        let aligned: TimedLyrics?
        if !native.isUntimed, native.source.contains("native line timing") {
            aligned = NativeLyricsTimingAssist.anchoredToNativeLines(native: native, catalog: candidate.lyrics,
                duration: expectedDuration, catalogDuration: actualDuration)
        } else {
            let evidence = NativeLyricsTimingAssist.plainEvidence(native)
            aligned = NativeLyricsTimingAssist.align(native: evidence, catalog: candidate.lyrics,
                duration: expectedDuration, catalogDuration: actualDuration)
                ?? NativeLyricsTimingAssist.catalogAlternative(native: evidence, catalog: candidate.lyrics,
                    duration: expectedDuration, catalogDuration: actualDuration)
        }
        guard let aligned else { return nil }
        let provenance = LyricTimestampProvenance(provider: .betterLyricsTTML, format: "TTML",
            recordID: candidate.lyrics.provenance?.recordID, sourceURL: candidate.lyrics.provenance?.sourceURL,
            verification: .nativeTextAndDuration, calibrationReference: candidate.lyrics.provenance?.calibrationReference
                ?? "Exact-video native text + TTML performer/body duration",
            offsetSeconds: aligned.provenance?.offsetSeconds)
        return LyricsCandidate(lyrics: aligned.withProvenance(provenance), matchScore: 9,
            recordedDuration: actualDuration, recordingArtist: performer,
            recordingTitle: candidate.recordingTitle, recordingAlbum: candidate.recordingAlbum)
    }

    private static func copy(_ candidate: LyricsCandidate, lyrics: TimedLyrics) -> LyricsCandidate {
        LyricsCandidate(lyrics: lyrics, matchScore: candidate.matchScore, recordedDuration: candidate.recordedDuration,
                        recordingArtist: candidate.recordingArtist, recordingTitle: candidate.recordingTitle, recordingAlbum: candidate.recordingAlbum)
    }
}

/// QRC has no recording duration field. A query's requested duration is not
/// evidence. Automatic selection therefore requires independently matched line
/// anchors over the song; only a constant offset may be applied, never warping.
enum LyricAnchorVerification {
    struct Evidence: Sendable { let lyrics: TimedLyrics; let offset: Double; let anchorCount: Int; let residual90: Double }

    static func calibrate(_ wordLyrics: TimedLyrics, against reference: LyricsCandidate, for request: LyricsTrackRequest,
                          declaredDuration: Double? = nil) -> Evidence? {
        let publicTTML = wordLyrics.provenance?.provider == .betterLyricsTTML
        guard [.netEase, .lrclib, .communityTTML].contains(reference.lyrics.provenance?.provider ?? .unknown),
              [.catalogMetadata, .linkedRecordingID].contains(reference.lyrics.provenance?.verification ?? .unverified),
              (wordLyrics.isWordSynced || publicTTML && wordLyrics.timingQualityRank > 0), LyricsTimingQuality.hasWordGranularity(wordLyrics.lines),
              let duration = request.duration, let recordingDuration = reference.recordedDuration,
              abs(duration - recordingDuration) <= 1, let artist = reference.recordingArtist, let title = reference.recordingTitle,
              LyricsMatch.samePrimaryArtist(request.artist, artist),
              LyricsMatch.score(request: request, title: title, artist: artist, duration: recordingDuration,
                                album: reference.recordingAlbum, maximumDurationDifference: 1) != nil,
              LyricsTimingQuality.isUsable(wordLyrics, duration: duration), LyricsTimingQuality.isUsable(reference.lyrics, duration: duration) else { return nil }
        if publicTTML {
            guard let declaredDuration, declaredDuration.isFinite,
                  abs(declaredDuration - duration) <= 1, abs(declaredDuration - recordingDuration) <= 1 else { return nil }
        }
        let plain = NativeLyricsTimingAssist.plainEvidence(reference.lyrics)
        guard NativeLyricsTimingAssist.align(native: plain, catalog: wordLyrics, duration: duration, catalogDuration: recordingDuration) != nil
            || NativeLyricsTimingAssist.catalogAlternative(native: plain, catalog: wordLyrics, duration: duration, catalogDuration: recordingDuration) != nil else { return nil }
        func keyed(_ lines: [LyricLine]) -> [String: [Double]] {
            var result: [String: [Double]] = [:]
            for line in lines {
                let units = NativeLyricsTimingAssist.lexicalValues(line.text)
                guard units.count >= 3 else { continue }
                result[units.joined(separator: "\u{1f}"), default: []].append(line.start)
            }
            return result
        }
        let raw = keyed(wordLyrics.lines), anchor = keyed(reference.lyrics.lines)
        let pairs = raw.compactMap { key, times -> (Double, Double)? in
            guard times.count == 1, let other = anchor[key], other.count == 1 else { return nil }
            return (times[0], other[0])
        }.sorted { $0.0 < $1.0 }
        guard pairs.count >= 6, let first = pairs.first, let last = pairs.last,
              last.0 - first.0 >= max(30, ((wordLyrics.words.last?.end ?? 0) - (wordLyrics.words.first?.start ?? 0)) * 0.5) else { return nil }
        func median(_ values: [Double]) -> Double { let sorted = values.sorted(); return sorted[sorted.count / 2] }
        let offsets = pairs.map { $0.1 - $0.0 }, offset = median(offsets)
        let residuals = offsets.map { abs($0 - offset) }.sorted()
        let p90 = residuals[min(residuals.count - 1, Int(Double(residuals.count - 1) * 0.9))]
        let third = max(2, offsets.count / 3)
        guard abs(offset) <= 5, p90 <= 0.65, residuals.last! <= 1.25,
              abs(median(Array(offsets.prefix(third))) - median(Array(offsets.suffix(third)))) <= 0.3 else { return nil }
        let lines = wordLyrics.lines.map { line in
            LyricLine(words: line.words.map { LyricWord(text: $0.text, start: $0.start + offset, end: $0.end + offset, timing: $0.timing) },
                      start: line.start + offset, end: line.end + offset, originalText: line.text)
        }
        let provenance = LyricTimestampProvenance(provider: publicTTML ? .betterLyricsTTML : .qq,
                                                 format: publicTTML ? "TTML" : "QRC", recordID: wordLyrics.provenance?.recordID,
                                                 sourceURL: wordLyrics.provenance?.sourceURL,
                                                 verification: .crossSourceAnchors,
                                                 calibrationReference: reference.lyrics.source + " · " + (reference.lyrics.provenance?.recordID ?? "matched recording"),
                                                 offsetSeconds: offset)
        let result = TimedLyrics(lines: lines, source: (publicTTML ? "Better Lyrics TTML · source word cues" : "QQ · word timing") + " · recording checked against " + reference.lyrics.source,
                                 isWordSynced: wordLyrics.isWordSynced, provenance: provenance)
        guard LyricsTimingQuality.isUsable(result, duration: duration) else { return nil }
        return Evidence(lyrics: result, offset: offset, anchorCount: pairs.count, residual90: p90)
    }
}

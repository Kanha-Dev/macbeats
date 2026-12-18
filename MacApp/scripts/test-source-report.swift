import Foundation

private enum ReportFailure: Error { case assertion(String) }

/// Pure in-memory fixtures: this runner contains no provider, session or network.
@main @MainActor struct SourceReportTests {
    private static var checks = 0

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw ReportFailure.assertion(message) }
        checks += 1
        print("PASS \(message)")
    }

    private static let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 100, mediaID: "AbCdEfGhI03")

    private static func fixture(provider: LyricCatalogSource = .netEase, estimatedIndices: Set<Int> = [],
                                genuine: Bool = true, verification: LyricRecordingVerification = .catalogMetadata) -> TimedLyrics {
        let lines = (0..<7).map { row in
            let text = ["original\(row)", "morning\(row)", "window\(row)"]
            let start = 5 + Double(row) * 10
            let words = text.enumerated().map { index, value in
                LyricWord(text: value, start: start + Double(index), end: start + Double(index) + 0.7,
                    timing: estimatedIndices.isEmpty ? nil : (estimatedIndices.contains(row * 3 + index) ? .estimated : .sourceWord))
            }
            return LyricLine(words: words, start: start, end: start + 3, originalText: text.joined(separator: " "))
        }
        return TimedLyrics(lines: lines, source: provider.displayName, isWordSynced: genuine,
            provenance: .init(provider: provider, format: "fixture", recordID: "fixture-recording", verification: verification))
    }

    private static func candidate(_ lyrics: TimedLyrics, title: String = "Signal", artist: String = "Paper Moon",
                                  duration: Double? = 100) -> LyricsCandidate {
        .init(lyrics: lyrics, matchScore: 9, recordedDuration: duration, recordingArtist: artist, recordingTitle: title)
    }

    private static func report(policy: LyricSourcePolicy = .bestAutomatic, native: TimedLyrics? = nil,
                               nativeObserved: Bool = false, candidates: [LyricsCandidate] = [],
                               checked: Set<LyricCatalogSource> = [], phase: LyricSourceReport.Phase = .complete,
                               selected: TimedLyrics? = nil) -> LyricSourceReport {
        .make(for: request, policy: policy, native: native, nativeObserved: nativeObserved, candidates: candidates,
              checkedProviders: checked, phase: phase, selected: selected)
    }

    private static func row(_ report: LyricSourceReport, _ provider: LyricCatalogSource) throws -> LyricProviderObservation {
        guard let value = report.rows.first(where: { $0.provider == provider }) else {
            throw ReportFailure.assertion("Missing provider row: \(provider)")
        }
        return value
    }

    static func main() throws {
        let real = fixture()
        try expect(real.syncDisplayLabel == "Exact word by word sync" && real.syncDisplayDetail.contains("21 words"), "Supplied timestamps use the exact label with actual cue count")
        let native = NativeLyricsTimingAssist.plainEvidence(TimedLyrics(lines: real.lines, source: "YouTube Music · Fixture attribution", isWordSynced: false))
        let empty = LyricSourceReport.empty
        try expect(empty.trackIdentity == nil && empty.phase == .idle && empty.selectedProvider == nil, "An idle report has no recording or selection")
        try expect(empty.rows.count == 7 && Set(empty.rows.map(\.id)).count == 7 && empty.rows.allSatisfy { $0.check == .notChecked && $0.timing == nil }, "Provider rows remain distinct from the sixteen preference combinations")

        let untouched = report()
        let checkedEmpty = report(checked: [.netEase])
        try expect(try row(untouched, .netEase).check == .notChecked, "An unqueried catalog remains not checked")
        try expect(try row(checkedEmpty, .netEase).check == .noUsableResult && row(checkedEmpty, .netEase).timing == nil, "A completed empty check is distinct from an unqueried source")
        try expect(try row(checkedEmpty, .lrclib).check == .notChecked, "An empty result for one catalog cannot mark another catalog unavailable")
        try expect(try row(checkedEmpty.markingIncomplete([.netEase]), .netEase).check == .incomplete,
                   "Authoritative transport failure evidence overrides an otherwise empty completed result")
        let checking = report(policy: .netEaseWords, phase: .checking)
        try expect(try row(checking, .netEase).check == .checking && row(checking, .lrclib).check == .notChecked, "Only providers planned by the active preference show checking")
        let incomplete = checking.markingIncomplete([.netEase])
        try expect(incomplete.phase == .complete && row(incomplete, .netEase).check == .incomplete && row(incomplete, .lrclib).check == .notChecked,
                   "A failed attempted lookup is incomplete while unrelated providers remain unqueried")
        try expect(try row(incomplete, .netEase).detail.contains("does not mean"), "Incomplete work cannot claim that the provider has no lyrics")
        let noNative = report()
        let unavailableNative = report(nativeObserved: true)
        try expect(try row(noNative, .nativeYouTube).check == .notChecked && row(unavailableNative, .nativeYouTube).check == .noUsableResult, "Missing native response differs from an observed unavailable response")

        let selected = LyricPolicySelection.select(for: request, native: native, candidates: [candidate(real)], policy: .bestAutomatic)
        let words = report(native: native, nativeObserved: true, candidates: [candidate(real)], checked: [.netEase], selected: selected)
        let wordRow = try row(words, .netEase)
        try expect(words.trackIdentity == request.playbackIdentity && words.policy == .bestAutomatic, "A report is bound to its recording and policy")
        try expect(words.selectedProvider == .netEase && words.selectedTiming == .sourceWords && wordRow.selected && wordRow.check == .available, "The selected actual source exposes genuine word timing")
        try expect(wordRow.sourceWordCount == 21 && wordRow.estimatedWordCount == 0, "Legacy genuine-word timelines retain accurate source counts")
        try expect(words.rows.filter(\.selected).count == 1, "Exactly one provider is marked selected")
        let partialWords = words.markingIncomplete([.netEase])
        try expect(try row(partialWords, .netEase).check == .incomplete && partialWords.selectedTiming == .sourceWords
                   && row(partialWords, .netEase).selected && row(partialWords, .netEase).sourceWordCount == 21,
                   "Incomplete secondary work preserves the selected observed timeline and honest source counts")
        try expect(try row(words, .nativeYouTube).timing == .untimed && !row(words, .nativeYouTube).selected, "Observed native text remains visible when catalog words win")

        for rejected in [candidate(real, title: "Signal (Live)"), candidate(real, artist: "Another Performer"), candidate(real, duration: 103)] {
            let rejectedReport = report(native: native, nativeObserved: true, candidates: [rejected], checked: [.netEase])
            let rejectedRow = try row(rejectedReport, .netEase)
            try expect(rejectedRow.check == .notAccepted && rejectedRow.timing == .sourceWords && !rejectedRow.selected,
                       "Rejected title, performer or duration evidence cannot inherit native fallback acceptance")
        }

        let estimates = fixture(provider: .lrclib, genuine: false)
        let estimatedSelection = LyricPolicySelection.select(for: request, native: nil, candidates: [candidate(estimates)], policy: .lrclib)
        let estimatedReport = report(policy: .lrclib, candidates: [candidate(estimates)], checked: [.lrclib], selected: estimatedSelection)
        try expect(estimatedReport.selectedTiming == .estimated && row(estimatedReport, .lrclib).sourceWordCount == 0 && row(estimatedReport, .lrclib).estimatedWordCount == 21, "Line-derived estimates never claim source word timestamps")
        try expect(estimates.syncDisplayLabel == "Estimated word by word sync", "Computed word times use the estimated label")
        let strictEstimates = report(policy: .lrclibWords, candidates: [candidate(estimates)], checked: [.lrclib])
        try expect(try row(strictEstimates, .lrclib).check == .notAccepted && row(strictEstimates, .lrclib).timing == .estimated, "Strict source preference reports observed estimates as rejected")

        let nativeOnly = report(policy: .nativeYouTube, native: native, nativeObserved: true, selected: native)
        try expect(native.provenance == nil && nativeOnly.selectedProvider == .nativeYouTube && nativeOnly.selectedTiming == .untimed, "Untimed native selection has an identity even without legacy provenance")
        try expect(native.syncDisplayLabel == "Only lyrics text", "Text without a clock uses the lyrics-text label")
        try expect(try row(nativeOnly, .nativeYouTube).sourceWordCount == 0 && row(nativeOnly, .nativeYouTube).estimatedWordCount == 0, "Untimed text has no fabricated karaoke counts")
        let nativeLines = TimedLyrics(lines: real.lines.map { line in
            LyricLine(words: [LyricWord(text: line.text, start: line.start, end: line.end)], start: line.start, end: line.end, originalText: line.text)
        }, source: "YouTube Music · native line timing", isWordSynced: false)
        let lineReport = report(native: nativeLines, nativeObserved: true, selected: nativeLines)
        try expect(lineReport.selectedTiming == .line && row(lineReport, .nativeYouTube).sourceWordCount == 0 && row(lineReport, .nativeYouTube).estimatedWordCount == 0, "Raw native line cues do not count whole lines as estimated words")
        try expect(nativeLines.syncDisplayLabel == "Line by line sync", "Unsplit native lines use the line-sync label")
        let nativeEstimate = LyricsParser.estimatedNativeLines(nativeLines)!
        let nativeEstimateReport = report(native: nativeLines, nativeObserved: true, selected: nativeEstimate)
        try expect(nativeEstimateReport.selectedTiming == .estimated && row(nativeEstimateReport, .nativeYouTube).estimatedWordCount == 21, "The selected expanded native timeline reports its actual estimated words")

        let catalogEstimate = fixture(provider: .netEase, genuine: false)
        let preferredEstimate = LyricPolicySelection.select(for: request, native: nativeLines, candidates: [candidate(catalogEstimate)], policy: .bestAutomatic)
        let catalogPreferred = report(native: nativeLines, nativeObserved: true, candidates: [candidate(catalogEstimate)], checked: [.netEase], selected: preferredEstimate)
        try expect(try row(catalogPreferred, .netEase).check == .available && row(catalogPreferred, .netEase).selected
                   && catalogPreferred.selectedProvider == .netEase && catalogPreferred.selectedTiming == .estimated,
                   "The current-song report marks the eligible catalog estimate selected ahead of native line estimates")

        let publicWords = fixture(provider: .betterLyricsTTML, verification: .unverified)
        let rawPublic = candidate(publicWords)
        let publicNoProof = report(policy: .betterLyricsTTMLWords, candidates: [rawPublic], checked: [.betterLyricsTTML])
        try expect(try row(publicNoProof, .betterLyricsTTML).check == .notAccepted && row(publicNoProof, .betterLyricsTTML).timing == .sourceWords, "Public TTML word cues without native proof remain observed but rejected")
        let verifiedPublic = LyricPolicySelection.select(for: request, native: native, candidates: [rawPublic], policy: .betterLyricsTTMLWords)
        let publicReport = report(policy: .betterLyricsTTMLWords, native: native, nativeObserved: true, candidates: [rawPublic], checked: [.betterLyricsTTML], selected: verifiedPublic)
        try expect(publicReport.selectedProvider == .betterLyricsTTML && verifiedPublic?.provenance?.verification == .nativeTextAndDuration, "Strict public TTML becomes available only through actual native recording proof")

        let mixed = fixture(provider: .betterLyricsTTML, estimatedIndices: [1], genuine: false, verification: .unverified)
        let mixedSelection = LyricPolicySelection.select(for: request, native: native, candidates: [candidate(mixed)], policy: .betterLyricsTTML)
        let mixedReport = report(policy: .betterLyricsTTML, native: native, nativeObserved: true, candidates: [candidate(mixed)], checked: [.betterLyricsTTML], selected: mixedSelection)
        try expect(mixedReport.selectedTiming == .mixed && row(mixedReport, .betterLyricsTTML).sourceWordCount == 20 && row(mixedReport, .betterLyricsTTML).estimatedWordCount == 1, "Admitted mixed TTML exposes each actual timing count")
        try expect(mixed.syncDisplayLabel == "Estimated word by word sync" && mixed.syncDisplayDetail.contains("20 words use source timing; 1 is estimated"), "Mixed timing uses the estimated main label and keeps both timing counts")
        try expect(mixedReport.selectedTimingDetail == mixedSelection?.syncDisplayDetail && mixed.syncDisplayDescription.contains("20 source / 1 estimated"), "Current-song, menu and detailed mixed descriptions preserve the same evidence")
        let mixedStrict = report(policy: .betterLyricsTTMLWords, native: native, nativeObserved: true, candidates: [candidate(mixed)], checked: [.betterLyricsTTML])
        try expect(try row(mixedStrict, .betterLyricsTTML).check == .notAccepted && row(mixedStrict, .betterLyricsTTML).timing == .mixed, "Strict words rejects mixed TTML without hiding its observed timing quality")
        let lowMixed = fixture(estimatedIndices: [1, 4, 7, 10, 13, 16, 19], genuine: false)
        let lowMixedReport = report(native: native, nativeObserved: true, candidates: [candidate(lowMixed)], checked: [.netEase])
        try expect(try row(lowMixedReport, .netEase).timing == .mixed && row(lowMixedReport, .netEase).sourceWordCount == 14 && row(lowMixedReport, .netEase).estimatedWordCount == 7, "Mixed observation remains honest even below the automatic admission threshold")

        let unverifiedQQ = fixture(provider: .qq, verification: .unverified)
        let qqCandidate = candidate(unverifiedQQ, duration: nil)
        for policy in [LyricSourcePolicy.bestAutomatic, .trueWordOnly, .qqWords] {
            let qqReport = report(policy: policy, candidates: [qqCandidate], checked: [.qq])
            try expect(try row(qqReport, .qq).check == .notAccepted && row(qqReport, .qq).timing == .sourceWords && qqReport.selectedProvider == nil,
                       "\(policy.rawValue) rejects unverified QQ word cues")
        }
        let manualQQ = LyricPolicySelection.select(for: request, native: nil, candidates: [qqCandidate], policy: .qqWordTiming)
        let manualQQReport = report(policy: .qqWordTiming, candidates: [qqCandidate], checked: [.qq], selected: manualQQ)
        try expect(manualQQReport.selectedProvider == .qq && row(manualQQReport, .qq).detail.localizedCaseInsensitiveContains("unverified"), "Manual QQ preserves a visible unverified recording label")
        try expect(unverifiedQQ.syncDisplayDescription.contains("recording unverified"), "Simplified exact-word wording preserves manual recording uncertainty")
        let anchoredQQ = fixture(provider: .qq, verification: .crossSourceAnchors)
        let verifiedQQ = LyricPolicySelection.select(for: request, native: nil, candidates: [candidate(anchoredQQ)], policy: .qqWords)
        let duplicateQQReport = report(policy: .qqWords, candidates: [qqCandidate, candidate(anchoredQQ)], checked: [.qq], selected: verifiedQQ)
        try expect(duplicateQQReport.selectedProvider == .qq && row(duplicateQQReport, .qq).check == .available && duplicateQQReport.rows.filter { $0.provider == .qq }.count == 1, "Raw and calibrated QQ candidates produce one admitted provider row")
        let estimatedQQ = fixture(provider: .qq, genuine: false, verification: .crossSourceAnchors)
        let strictQQEstimate = report(policy: .qqWords, candidates: [candidate(estimatedQQ)], checked: [.qq])
        try expect(try row(strictQQEstimate, .qq).check == .notAccepted && row(strictQQEstimate, .qq).timing == .estimated, "Independent recording proof cannot make estimated QQ a strict word result")
        try expect(LyricSourcePolicy.qqWords.checkedCatalogProviders == [.qq, .lrclib], "Strict QQ tracks its reference-only LRCLIB lookup without selecting it")
        let referenceOnly = report(policy: .qqWords, candidates: [candidate(estimates)], checked: [.lrclib])
        try expect(try row(referenceOnly, .lrclib).check == .referenceOnly && referenceOnly.selectedProvider == nil, "Reference-only LRCLIB cues are identified without becoming selectable under strict QQ")

        let imported = fixture(provider: .imported, genuine: false, verification: .importedRecording)
        let importedReport = report(policy: .trueWordOnly, selected: imported)
        try expect(importedReport.selectedProvider == .imported && importedReport.selectedTiming == .estimated && row(importedReport, .netEase).check == .notChecked, "An authoritative recording import short circuit leaves unqueried catalogs unqueried")
        let reselection = words.selecting(imported)
        try expect(reselection.rows.filter(\.selected).count == 1 && reselection.selectedProvider == .imported && !row(reselection, .netEase).selected, "Selection replacement clears the previous provider marker")
        try expect(reselection.selecting(nil).selectedProvider == nil && !reselection.selecting(nil).rows.contains(where: \.selected), "Clearing a selection removes all current-source markers")
        try expect(report(native: native, nativeObserved: true, candidates: [candidate(real)], checked: [.netEase], selected: selected) == words,
                   "Identical observations compare equal for redraw coalescing")
        let differentRequest = LyricsTrackRequest(title: "Another song", artist: "Paper Moon", duration: 100, mediaID: "AbCdEfGhI04")
        let changed = LyricSourceReport.make(for: differentRequest, policy: .bestAutomatic, native: nil, nativeObserved: false,
            candidates: [], checkedProviders: [], phase: .checking, selected: nil)
        try expect(changed != words && changed.trackIdentity != words.trackIdentity && changed.selectedProvider == nil, "A new recording starts without the previous selected source")
        try expect(LyricSourceReport.empty != words && LyricSourceReport.empty.rows.allSatisfy { !$0.selected && $0.timing == nil }, "Disconnect reset can discard all prior recording evidence")
        print("Source report passed: \(checks) pure checks; no network, playback changes or app-state writes.")
    }
}

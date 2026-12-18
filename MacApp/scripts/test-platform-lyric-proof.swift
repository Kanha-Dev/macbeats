import Foundation

private final class PlatformProofProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        var status = 200
        let body: [String: Any]
        if url.path.contains("search/get") {
            body = ["result": ["songs": [["id": 123, "name": "Signal", "artists": [["name": "Paper Moon"]], "duration": 100000]]]]
        } else if url.path.contains("song/lyric") {
            let lyricLines: [String] = (0..<7).map { row in
                let seconds = 5 + row * 10
                let stamp = String(format: "[%02d:%05.2f]", seconds / 60, Double(seconds % 60))
                return stamp + "original\(row) morning\(row) window\(row)"
            }
            let lines = lyricLines.joined(separator: "\n") + "\n[01:08.00]"
            body = ["lrc": ["lyric": lines]]
        } else if url.host == "api.betterlyrics.org", url.path == "/getLyrics" {
            let paragraphs = (0..<7).map { row -> String in
                let start = 6.5 + Double(row) * 10
                let tokens = ["original\(row)", "morning\(row)", "window\(row)"]
                let spans = tokens.enumerated().map { index, token in
                    "<span begin='\(start + Double(index))' end='\(start + Double(index) + 0.7)'>\(token)\(index < 2 ? " " : "")</span>"
                }.joined()
                return "<p begin='\(start)' end='\(start + 3)'>\(spans)</p>"
            }.joined()
            // The source omits title and performer; search parameters alone
            // cannot verify it. The earlier real catalog line clocks must.
            body = ["ttml": "<tt><body dur='100.0'>\(paragraphs)</body></tt>"]
        } else { status = 404; body = [:] }
        let data = try! JSONSerialization.data(withJSONObject: body)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}

@main @MainActor struct PlatformLyricProofTests {
    static var checks = 0
    static func check(_ value: @autoclosure () -> Bool, _ name: String) {
        precondition(value(), name); checks += 1
    }
    static func timeline(shift: Double = 0, provider: LyricCatalogSource, mixed: Bool = false) -> TimedLyrics {
        let lines = (0..<7).map { row -> LyricLine in
            let start = 5 + Double(row) * 10 + shift
            let text = ["original\(row)", "morning\(row)", "window\(row)"]
            return LyricLine(words: text.enumerated().map { index, word in
                LyricWord(text: word, start: start + Double(index), end: start + Double(index) + 0.7,
                          timing: mixed && row == 0 && index == 1 ? .estimated : .sourceWord)
            }, start: start, end: start + 3, originalText: text.joined(separator: " "))
        }
        let source = provider == .netEase ? "NetEase" : provider == .lrclib ? "LRCLIB" : provider == .communityTTML ? "AMLL TTML DB" : "Better Lyrics TTML"
        return TimedLyrics(lines: lines, source: source, isWordSynced: provider == .betterLyricsTTML && !mixed,
                           provenance: .init(provider: provider, format: provider == .betterLyricsTTML ? "TTML" : "line reference",
                                             recordID: "fixture-record", verification: provider == .communityTTML ? .linkedRecordingID : provider == .betterLyricsTTML ? .unverified : .catalogMetadata))
    }
    static func request(_ mediaID: String = "spotify:track:test", title: String = "Signal", duration: Double? = 100) -> LyricsTrackRequest {
        .init(title: title, artist: "Paper Moon", duration: duration, mediaID: mediaID)
    }
    static func candidate(_ lyrics: TimedLyrics, title: String = "Signal", artist: String = "Paper Moon", duration: Double? = 100) -> LyricsCandidate {
        .init(lyrics: lyrics, matchScore: 9, recordedDuration: duration, recordingArtist: artist, recordingTitle: title)
    }
    static func proof(reference: LyricsCandidate, mixed: Bool = false) -> LyricsCandidate {
        let evidence = LyricAnchorVerification.calibrate(timeline(shift: 1.5, provider: .betterLyricsTTML, mixed: mixed),
            against: reference, for: request(), declaredDuration: 100)!
        check(evidence.anchorCount == 7 && evidence.offset == -1.5, "Fixture has actual spread temporal anchors")
        return candidate(evidence.lyrics)
    }
    static func changedProvenance(_ lyrics: TimedLyrics, verification: LyricRecordingVerification = .crossSourceAnchors,
                                  reference: String?) -> TimedLyrics {
        lyrics.withProvenance(.init(provider: .betterLyricsTTML, format: "TTML", recordID: "fixture-record",
                                   verification: verification, calibrationReference: reference))
    }
    static func main() async throws {
        for provider in [LyricCatalogSource.netEase, .lrclib, .communityTTML] {
            let reference = candidate(timeline(provider: provider))
            let verified = proof(reference: reference)
            for mediaID in ["spotify:track:app", "spotify:track:web", "apple-music:persistent:app", "apple-music:song:123"] {
                for policy in [LyricSourcePolicy.bestAutomatic, .trueWordOnly, .catalogsOnly] {
                    let result = LyricPolicySelection.select(for: request(mediaID), native: nil, candidates: [reference, verified], policy: policy)
                    check(result?.timingProvider == .betterLyricsTTML && result?.isWordSynced == true,
                          "Verified authored TTML is usable independently of playback platform")
                    check(result?.provenance?.offsetSeconds == -1.5 && result?.words.first?.start == 5,
                          "Admission preserves original calibration and source cue boundaries")
                }
            }
        }
        let reference = candidate(timeline(provider: .lrclib))
        let verified = proof(reference: reference)
        let referenceID = verified.lyrics.provenance!.calibrationReference!
        let availableReport = LyricSourceReport.make(for: request(), policy: .bestAutomatic, native: nil, nativeObserved: false,
            candidates: [reference, verified], checkedProviders: [.lrclib, .betterLyricsTTML], phase: .complete, selected: nil)
        check(availableReport.rows.first { $0.provider == .betterLyricsTTML }?.check == .available,
              "Provider report uses independent evidence without letting a different provider take its row")
        let selectedReport = availableReport.selecting(verified.lyrics)
        check(selectedReport.selectedProvider == .betterLyricsTTML && selectedReport.selectedTiming == .sourceWords,
              "Active source report retains exact timing and provider identity")
        func selected(_ value: LyricsCandidate, references: [LyricsCandidate] = [reference],
                      req: LyricsTrackRequest = request(), policy: LyricSourcePolicy = .bestAutomatic) -> TimedLyrics? {
            LyricPolicySelection.select(for: req, native: nil, candidates: references + [value], policy: policy)
        }
        check(selected(verified, references: []) == nil, "A proof flag without its real catalog reference rejects")
        check(selected(candidate(changedProvenance(verified.lyrics, reference: nil)))?.timingProvider != .betterLyricsTTML,
              "Missing reference identity rejects")
        check(selected(candidate(changedProvenance(verified.lyrics, reference: "Unknown · fixture-record")))?.timingProvider != .betterLyricsTTML,
              "Unknown reference identity rejects")
        check(selected(candidate(changedProvenance(verified.lyrics, verification: .unverified, reference: referenceID)))?.timingProvider != .betterLyricsTTML,
              "Query-only provenance cannot stand in for actual anchor proof")
        let queryOnly = candidate(timeline(provider: .betterLyricsTTML))
        check(selected(queryOnly)?.timingProvider != .betterLyricsTTML, "Matching query metadata alone remains insufficient")
        check(selected(candidate(verified.lyrics, title: "Signal (Live)"))?.timingProvider != .betterLyricsTTML,
              "A conflicting declared version rejects")
        check(selected(verified, req: request(title: "Signal (Remix)")) == nil, "A named remix cannot reuse generic catalog proof")
        check(selected(candidate(verified.lyrics, artist: "Other Artist"))?.timingProvider != .betterLyricsTTML,
              "Wrong performer rejects")
        check(selected(candidate(verified.lyrics, duration: 102))?.timingProvider != .betterLyricsTTML,
              "Source body duration mismatch rejects")
        check(selected(verified, req: request(duration: nil))?.timingProvider != .betterLyricsTTML,
              "Missing playback duration cannot certify recording proof")
        let wrongReference = candidate(reference.lyrics, duration: 102)
        check(selected(verified, references: [wrongReference]) == nil, "Reference duration is independently verified")
        let changedLines = verified.lyrics.lines.enumerated().map { index, line in
            LyricLine(words: line.words.map { LyricWord(text: $0.text, start: $0.start + Double(index), end: $0.end + Double(index), timing: $0.timing) },
                      start: line.start + Double(index), end: line.end + Double(index), originalText: line.text)
        }
        let drifted = TimedLyrics(lines: changedLines, source: verified.lyrics.source, isWordSynced: true, provenance: verified.lyrics.provenance)
        check(selected(candidate(drifted))?.timingProvider != .betterLyricsTTML, "Changed cue drift cannot reuse old proof")
        let shifted = TimedLyrics(lines: verified.lyrics.lines.map { line in
            LyricLine(words: line.words.map { LyricWord(text: $0.text, start: $0.start + 1, end: $0.end + 1, timing: $0.timing) },
                      start: line.start + 1, end: line.end + 1, originalText: line.text)
        }, source: verified.lyrics.source, isWordSynced: true, provenance: verified.lyrics.provenance)
        check(selected(candidate(shifted))?.timingProvider != .betterLyricsTTML,
              "An unapplied nonzero offset cannot reuse old proof")
        let wrongProviderReference = candidate(reference.lyrics.withProvenance(.init(provider: .qq, format: "LRC", recordID: "fixture-record", verification: .catalogMetadata)))
        check(selected(verified, references: [wrongProviderReference])?.timingProvider != .betterLyricsTTML,
              "Only the independent catalog allowlist can supply reference evidence")
        let mixed = proof(reference: reference, mixed: true)
        check(selected(mixed, policy: .trueWordOnly) == nil, "Exact-only rejects even one estimated word")
        check(selected(mixed, policy: .bestAutomatic)?.isWordSynced == false, "Mixed timing never becomes exact")
        let native = NativeLyricsTimingAssist.plainEvidence(reference.lyrics)
        check(LyricPolicySelection.select(for: request(), native: native, candidates: [queryOnly], policy: .bestAutomatic)?.isWordSynced == true,
              "Existing native text plus performer and duration verification is preserved")
        check(LyricPolicySelection.select(for: request(), native: nil, candidates: [queryOnly], policy: .bestAutomatic) == nil,
              "The same raw result without any independent evidence still rejects")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlatformProofProtocol.self]
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: URLSession(configuration: configuration))
        let actual = try await provider.lyrics(for: request(), policy: .bestAutomatic)
        check(actual?.timingProvider == .betterLyricsTTML && actual?.isWordSynced == true,
              "Production Automatic lookup admits independently calibrated words without a YouTube lyric response")
        check(actual?.words.first?.start == 5 && actual?.provenance?.offsetSeconds == -1.5,
              "Real provider parsing and calibration preserve the catalog anchor and authored word timestamps")
        let actualReport = await provider.sourceReport(for: request(), nativeLyrics: nil, nativeObserved: false,
                                                       policy: .bestAutomatic, selected: actual)
        check(actualReport.selectedProvider == .betterLyricsTTML && actualReport.selectedTiming == .sourceWords,
              "Production report exposes exact provenance after the platform-independent lookup")
        print("Platform lyric recording-proof tests passed: \(checks) checks; no live accounts, playback or provider network used.")
    }
}

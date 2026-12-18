import Foundation

@main
struct SnapshotChecks {
    static func main() throws {
        var checks = 0
        func require(_ value: @autoclosure () throws -> Bool, _ message: String) {
            precondition(try! value(), message); checks += 1
        }
        let base = MobileActivitySnapshot(sessionID: "session/日本", trackID: "spotify:track:1&x=2",
            title: "Song", artist: "Artist", currentLine: "君と the stars", currentWord: "stars",
            nextLine: "Next line", source: "Spotify app", timing: "Exact word timing",
            sampledPosition: 12, duration: 180, isPlaying: true, style: "simple")
        let ready = try base.prepared()
        require(ready == base, "valid sample preserved")
        require(try JSONEncoder().encode(ready).count < 3_000, "bounded payload")
        let url = ready.lyricModeURL!
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        require(components.scheme == "macbeats" && components.host == "lyrics", "route")
        require(components.queryItems?.first(where: { $0.name == "track" })?.value == base.trackID, "escaped track")
        require(components.queryItems?.first(where: { $0.name == "session" })?.value == base.sessionID, "escaped session")
        require(!ready.requiresPublication(after: ready, elapsed: 0), "duplicate ignored")
        var sample = ready; sample.currentWord = "new"
        require(!sample.requiresPublication(after: ready, elapsed: 0), "word heartbeat ignored")
        sample.sampledPosition += 1
        require(!sample.requiresPublication(after: ready, elapsed: 1), "clock heartbeat ignored")
        sample.sampledPosition += 5
        require(sample.requiresPublication(after: ready, elapsed: 1), "seek published")
        sample = ready; sample.currentLine = "Another line"
        require(sample.requiresPublication(after: ready, elapsed: 1), "line published")
        sample = ready; sample.isPlaying = false
        require(sample.requiresPublication(after: ready, elapsed: 1), "pause published")
        sample = ready; sample.trackID = "another"
        require(sample.requiresPublication(after: ready, elapsed: 1), "track published")
        sample = ready; sample.sessionID = "new-session"
        require(sample.requiresPublication(after: ready, elapsed: 1), "session published")
        sample = ready; sample.style = "visual"
        require(sample.requiresPublication(after: ready, elapsed: 1), "style published")
        sample = ready; sample.timing = "Estimated word timing"
        require(sample.requiresPublication(after: ready, elapsed: 1), "honest timing update")
        sample = ready; sample.sampledPosition += 14
        require(!sample.requiresPublication(after: ready, elapsed: 14, maximumUnchangedInterval: 15),
                "held line not renewed early")
        sample.sampledPosition += 1
        require(sample.requiresPublication(after: ready, elapsed: 15, maximumUnchangedInterval: 15),
                "fresh foreground held line renewed before stale deadline")
        require(!sample.requiresPublication(after: ready, elapsed: 15),
                "background policy does not renew unchanged held line")
        require(!sample.requiresPublication(after: ready, elapsed: 15, maximumUnchangedInterval: 0.1),
                "sub15second renewal interval rejected")
        require(!sample.requiresPublication(after: ready, elapsed: 15, maximumUnchangedInterval: .infinity),
                "invalid renewal interval rejected")
        sample = ready; sample.isPlaying = false
        var paused = sample
        require(sample.requiresPublication(after: paused, elapsed: 15, maximumUnchangedInterval: 15),
                "foreground paused card can remain verified fresh")
        require(!sample.requiresPublication(after: paused, elapsed: 15),
                "background paused card not renewed")
        paused.currentLine = "A newer line"
        require(sample.requiresPublication(after: paused, elapsed: 1),
                "meaningful background changes still publish")
        sample = ready; sample.title = "A\n B\u{0} C"
        require(try sample.prepared().title == "A B C", "text sanitization")
        sample = ready; sample.currentLine = String(repeating: "日本語👨‍👩‍👧‍👦", count: 1_000)
        let clipped = try sample.prepared()
        require(clipped.currentLine.utf8.count <= 640, "Japanese bytes bounded")
        require(!clipped.currentLine.contains("�"), "no broken unicode")
        require(try JSONEncoder().encode(clipped).count < 3_000, "unicode payload bounded")
        sample = ready; sample.currentLine = String(repeating: "\\\"", count: 5_000)
        require(try JSONEncoder().encode(sample.prepared()).count < 3_000, "escaping payload bounded")
        for invalid in [Double.nan, Double.infinity, -1, 190] {
            sample = ready; sample.sampledPosition = invalid
            do { _ = try sample.prepared(); preconditionFailure("invalid clock accepted") }
            catch { checks += 1 }
        }
        for invalid in ["", " whitespace", "control\u{0}", String(repeating: "x", count: 161)] {
            sample = ready; sample.sessionID = invalid
            require(sample.lyricModeURL == nil, "invalid identity deep link rejected")
            do { _ = try sample.prepared(); preconditionFailure("invalid identity accepted") }
            catch { checks += 1 }
        }
        sample = ready; sample.sampledPosition = 181
        require(try sample.prepared().sampledPosition == 180, "small end drift clamped")
        require(ready.visibleLine(isStale: false) == ready.currentLine, "playing lyric shown")
        require(ready.visibleLine(isStale: true) == "Open Mac Beats to refresh", "stale sample hidden")
        require(ready.visibleNextLine(isStale: true) == nil, "stale next line hidden")
        require(ready.visibleNextLine(isStale: false) == ready.nextLine, "playing next line shown")
        sample = ready; sample.isPlaying = false
        require(sample.visibleLine(isStale: false) == "Playback paused", "paused lyric hidden")
        require(sample.visibleNextLine(isStale: false) == nil, "paused next line hidden")
        sample = ready; sample.currentLine = ""
        require(sample.visibleLine(isStale: false) == "Waiting for lyrics", "missing lyric honest")
        sample.nextLine = ""
        require(sample.visibleNextLine(isStale: false) == nil, "empty next line omitted")
        var words = ready
        words.currentLine = "Go go go"
        words.currentWord = "go"
        words.wordTexts = ["Go", "go", "go"]
        words.currentWordIndex = 2
        let wordReady = try words.prepared()
        require(wordReady.wordTexts == words.wordTexts && wordReady.currentWordIndex == 2,
                "valid source tokens and index retained")
        require(wordReady.highlightedWordRange() == NSRange(location: 6, length: 2),
                "last repeated token highlighted by index")
        var firstRepeat = wordReady; firstRepeat.currentWordIndex = 1
        require(firstRepeat.highlightedWordRange() == NSRange(location: 3, length: 2),
                "middle repeated token has its own range")
        require(wordReady.highlightedWordRange(isStale: true) == nil,
                "stale source cannot highlight words")
        sample = wordReady; sample.isPlaying = false
        require(sample.highlightedWordRange() == nil, "paused source cannot highlight words")
        sample = wordReady; sample.currentWord = "different"
        require(sample.highlightedWordRange() == nil, "word provenance mismatch never highlights")
        sample = wordReady; sample.wordTexts = ["Go", "go"]
        sample.currentWordIndex = 1
        require(sample.highlightedWordRange() == nil, "incomplete token coverage never highlights")
        sample = wordReady; sample.currentLine = "Gone go go"
        require(sample.highlightedWordRange() == nil, "substring token mapping never highlights")
        sample = wordReady; sample.currentLine = "君と 星 星"; sample.currentWord = "星"
        sample.wordTexts = ["君と", "星", "星"]; sample.currentWordIndex = 2
        require(sample.highlightedWordRange() == NSRange(location: 5, length: 1),
                "Japanese repeated token maps to correct UTF16 range")
        sample.currentLine = "👩🏽‍🚀 go go"; sample.currentWord = "go"
        sample.wordTexts = ["👩🏽‍🚀", "go", "go"]
        let finalGo = (sample.currentLine as NSString).range(of: "go", options: .backwards)
        require(sample.highlightedWordRange() == finalGo, "emoji prefix preserves grapheme and UTF16 range")
        for invalidIndex in [-1, 3, 1000] {
            sample = wordReady; sample.currentWordIndex = invalidIndex
            let invalid = try sample.prepared()
            require(invalid.wordTexts == nil && invalid.currentWordIndex == nil,
                    "invalid token index drops optional highlight data")
            require(invalid.currentLine == wordReady.currentLine && invalid.currentWord == wordReady.currentWord,
                    "invalid token index retains lyric and source word provenance")
        }
        sample = ready; sample.wordTexts = Array(repeating: String(repeating: "a", count: 80), count: 120)
        sample.currentWordIndex = 119
        let budgeted = try sample.prepared()
        require(budgeted == ready, "oversized optional words drop without changing verified snapshot")
        require(try JSONEncoder().encode(budgeted).count <= MobileActivitySnapshot.maximumEncodedBytes,
                "optional token budget remains bounded")
        sample = wordReady; sample.wordTexts = [String(repeating: "a", count: 81)]
        sample.currentWordIndex = 0
        require(try sample.prepared().wordTexts == nil, "truncated source token suppresses highlight payload")
        sample = wordReady; sample.wordTexts = Array(repeating: "go", count: 121)
        require(try sample.prepared().wordTexts == nil, "excessive token count suppresses highlight payload")
        sample = wordReady; sample.wordTexts = ["", "go"]
        require(try sample.prepared().wordTexts == nil, "empty source token suppresses highlight payload")
        sample = wordReady; sample.currentWordIndex = nil
        require(sample.highlightedWordRange() == nil, "token array without active source index has no highlight")
        let legacySnapshotData = try JSONEncoder().encode(ready)
        let decodedLegacySnapshot = try JSONDecoder().decode(MobileActivitySnapshot.self, from: legacySnapshotData)
        require(decodedLegacySnapshot.wordTexts == nil && decodedLegacySnapshot.currentWordIndex == nil,
                "legacy snapshots decode absent optional word data")
        require(try JSONDecoder().decode(MobileActivitySnapshot.self,
                from: JSONEncoder().encode(wordReady)) == wordReady, "source word data round trip")
        sample = wordReady; sample.currentWordIndex = 1; sample.sampledPosition += 0.1
        require(!sample.requiresPublication(after: wordReady, elapsed: 0.1, includeWordChanges: true),
                "word-only updates respect minimum interval")
        sample.sampledPosition = wordReady.sampledPosition + 0.18
        require(sample.requiresPublication(after: wordReady, elapsed: 0.18, includeWordChanges: true),
                "repeated-word source index change publishes at bounded cadence")
        require(!sample.requiresPublication(after: wordReady, elapsed: 0.18),
                "default source-word policy remains disabled")
        sample = wordReady; sample.sampledPosition += 0.2
        require(!sample.requiresPublication(after: wordReady, elapsed: 0.2, includeWordChanges: true),
                "unchanged word and advancing clock never create heartbeat")
        sample.currentLine = "New line"
        require(sample.requiresPublication(after: wordReady, elapsed: 0.01, includeWordChanges: true),
                "line changes are immediate despite word throttle")
        sample = wordReady; sample.sampledPosition += 5
        require(sample.requiresPublication(after: wordReady, elapsed: 0.01, includeWordChanges: true),
                "seek changes are immediate despite word throttle")
        sample = wordReady; sample.currentWordIndex = 1
        require(!sample.requiresPublication(after: wordReady, elapsed: .nan, includeWordChanges: true),
                "invalid interval cannot create a word-only update")
        let presentation = MobileActivityPresentation(snapshot: ready)
        require(!presentation.lyricMode, "new card starts compact")
        let legacyData = try JSONEncoder().encode(["snapshot": ready])
        let legacyState = try JSONDecoder().decode(MobileActivityPresentation.self, from: legacyData)
        require(legacyState == presentation, "legacy content defaults compact")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let deadline = now.addingTimeInterval(20)
        let toggled = presentation.changingLyricMode(to: true, requestedActivityID: "card-1",
            activityID: "card-1", sessionID: ready.sessionID, trackID: ready.trackID,
            staleDate: deadline, now: now)
        require(toggled?.lyricMode == true, "fresh exact activity toggles in place")
        require(toggled?.snapshot == ready, "layout toggle preserves every source field and word cue")
        require(toggled?.snapshot.sampledPosition == ready.sampledPosition,
                "layout toggle never advances source clock")
        require(toggled?.snapshot.currentWord == ready.currentWord,
                "layout toggle preserves current word provenance")
        let wordPresentation = MobileActivityPresentation(snapshot: wordReady)
        let toggledWords = wordPresentation.changingLyricMode(to: true, requestedActivityID: "card-words",
            activityID: "card-words", sessionID: wordReady.sessionID, trackID: wordReady.trackID,
            staleDate: deadline, now: now)
        require(toggledWords?.snapshot == wordReady,
                "display toggle preserves tokens and exact repeated-word index")
        let roundTrip = try JSONDecoder().decode(MobileActivityPresentation.self,
                                                 from: JSONEncoder().encode(toggled!))
        require(roundTrip == toggled, "lyric mode survives content coding")
        let compact = toggled!.changingLyricMode(to: false, requestedActivityID: "card-1",
            activityID: "card-1", sessionID: ready.sessionID, trackID: ready.trackID,
            staleDate: deadline, now: now)
        require(compact == presentation, "compact return preserves original source sample")
        for invalidDeadline in [nil, now, now.addingTimeInterval(-1), Date(timeIntervalSinceReferenceDate: .nan)] {
            require(presentation.changingLyricMode(to: true, requestedActivityID: "card-1",
                activityID: "card-1", sessionID: ready.sessionID, trackID: ready.trackID,
                staleDate: invalidDeadline, now: now) == nil, "stale or absent deadline cannot revive card")
        }
        require(presentation.changingLyricMode(to: true, requestedActivityID: "old-card",
            activityID: "card-1", sessionID: ready.sessionID, trackID: ready.trackID,
            staleDate: deadline, now: now) == nil, "wrong activity rejected")
        require(presentation.changingLyricMode(to: true, requestedActivityID: "card-1",
            activityID: "card-1", sessionID: "old-session", trackID: ready.trackID,
            staleDate: deadline, now: now) == nil, "old session rejected")
        require(presentation.changingLyricMode(to: true, requestedActivityID: "card-1",
            activityID: "card-1", sessionID: ready.sessionID, trackID: "old-track",
            staleDate: deadline, now: now) == nil, "old track rejected")
        require(presentation.changingLyricMode(to: true, requestedActivityID: "card-1",
            activityID: "card-1", sessionID: ready.sessionID, trackID: ready.trackID,
            staleDate: deadline, now: Date(timeIntervalSinceReferenceDate: .nan)) == nil,
            "invalid interaction clock rejected")
        require(try JSONEncoder().encode(toggled!).count < 3_100,
                "display preference retains payload headroom")
        var publicationGate = MobileActivityPublicationGate()
        require(publicationGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: false) == nil,
                "unowned background source cannot publish")
        let foregroundEpoch = publicationGate.authorize(isForeground: true, allowsOwnedBackgroundPlayback: false)!
        require(publicationGate.accepts(foregroundEpoch), "verified foreground source can publish")
        require(publicationGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true) == foregroundEpoch,
                "real owned audio may continue current source publication")
        publicationGate.suspend()
        require(!publicationGate.accepts(foregroundEpoch), "connection stop invalidates queued prior source work")
        require(publicationGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true) == nil,
                "captured background permission cannot revive stopped connection")
        require(publicationGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: false) == nil,
                "external source remains blocked after connection stop")
        let resumedEpoch = publicationGate.authorize(isForeground: true, allowsOwnedBackgroundPlayback: false)!
        require(resumedEpoch != foregroundEpoch && publicationGate.accepts(resumedEpoch),
                "new verified foreground source resumes in a new epoch")
        require(!publicationGate.accepts(foregroundEpoch), "foreground resume never reauthorizes old queued work")
        require(publicationGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true) == resumedEpoch,
                "resumed real owned audio may subsequently continue background updates")
        publicationGate.suspend(); publicationGate.suspend()
        require(!publicationGate.accepts(resumedEpoch), "multiple stops keep prior work invalidated")
        var ownedResumeGate = MobileActivityPublicationGate()
        let beforePause = ownedResumeGate.authorize(isForeground: true,
            allowsOwnedBackgroundPlayback: false, sourceObservationUptime: 99.5, nowUptime: 99.6)!
        ownedResumeGate.suspend(atUptime: 100)
        require(ownedResumeGate.stoppedAtUptime == 100 && !ownedResumeGate.accepts(beforePause),
                "pause records receiver monotonic threshold and invalidates old epoch")
        require(ownedResumeGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true,
            sourceObservationUptime: 99.5, nowUptime: 100.2) == nil,
                "prepause captured observation cannot resume owned audio publication")
        require(ownedResumeGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true,
            sourceObservationUptime: 100, nowUptime: 100.2) == nil,
                "observation equal to pause threshold is not newer evidence")
        require(ownedResumeGate.authorize(isForeground: true, allowsOwnedBackgroundPlayback: false,
            sourceObservationUptime: 99.5, nowUptime: 100.2) == nil,
                "foreground supplied proof must also be newer than stop")
        require(ownedResumeGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: false,
            sourceObservationUptime: 100.1, nowUptime: 100.2) == nil,
                "fresh proof cannot authorize Spotify or another unowned background source")
        for invalidObservation in [Double.nan, Double.infinity, -1, 100.3, 96.1] {
            require(ownedResumeGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true,
                sourceObservationUptime: invalidObservation, nowUptime: 100.2) == nil,
                    "invalid future or expired receiver proof cannot resume background source")
        }
        require(ownedResumeGate.isSuspended, "rejected resume proofs never clear suspension")
        let ownedResumeEpoch = ownedResumeGate.authorize(isForeground: false,
            allowsOwnedBackgroundPlayback: true, sourceObservationUptime: 100.1, nowUptime: 100.2)!
        require(ownedResumeGate.accepts(ownedResumeEpoch) && !ownedResumeGate.isSuspended,
                "new real owned audio observation resumes while locked")
        require(ownedResumeGate.accepts(ownedResumeEpoch, sourceObservationUptime: 100.1, nowUptime: 100.2),
                "queued publisher accepts still fresh receiver observation")
        require(!ownedResumeGate.accepts(ownedResumeEpoch, sourceObservationUptime: 100.1, nowUptime: 104.1),
                "source proof expiring in publication queue cannot renew card")
        require(!ownedResumeGate.accepts(ownedResumeEpoch, sourceObservationUptime: 99.5, nowUptime: 100.2),
                "queued publisher cannot replay proof from before stop")
        require(!ownedResumeGate.accepts(beforePause), "owned locked resume never reauthorizes prepause queued work")
        require(ownedResumeGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true,
            sourceObservationUptime: 99.5, nowUptime: 100.3) == nil,
                "prepause proof remains rejected after genuine owned resume")
        ownedResumeGate.suspend(atUptime: 110)
        require(ownedResumeGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true) == nil,
                "captured background flag still requires observation after second stop")
        require(ownedResumeGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true,
            sourceObservationUptime: 110.1, nowUptime: 114.1) == nil,
                "exactly four second old receiver proof is expired")
        for invalidNow in [Double.nan, Double.infinity, -1] {
            require(ownedResumeGate.authorize(isForeground: true, allowsOwnedBackgroundPlayback: false,
                sourceObservationUptime: 110.1, nowUptime: invalidNow) == nil,
                    "invalid receiver clock fails closed")
        }
        require(ownedResumeGate.authorize(isForeground: true, allowsOwnedBackgroundPlayback: false,
            sourceObservationUptime: 110.1, nowUptime: 110.2) != nil,
                "new foreground observation resumes stopped source")
        var malformedStopGate = MobileActivityPublicationGate()
        malformedStopGate.suspend(atUptime: .nan)
        require(malformedStopGate.authorize(isForeground: false, allowsOwnedBackgroundPlayback: true,
            sourceObservationUptime: 120, nowUptime: 120.1) == nil,
                "invalid stop time never grants background resume")
        let output: [String: Any] = ["checks": checks, "result": "passed",
            "scope": "Foundation payload/update/deep-link behavior; no iOS ActivityKit compile or device test"]
        let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    }
}

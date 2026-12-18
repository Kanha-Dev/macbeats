import AppKit

/// Actual isolated canonical-pattern defaults, stale-data retirement and
/// per-display compatibility. Value enums are extracted verbatim by the wrapper.
@main @MainActor enum DesignSettingsTests {
    static var checks=0
    static let patterns:[(mode:AmbientAnimationMode,version:LightMotionVersion,title:String)] = [
        (.wavePerimeter,.one,"Surge"),(.cometTrail,.two,"Meteor Rush"),(.plasmaStorm,.one,"Arc"),(.emberWake,.two,"Flare")]
    static var families:[AmbientAnimationMode]{patterns.map{$0.mode}}
    static func check(_ value:@autoclosure()->Bool,_ message:String){checks += 1;precondition(value(),message)}
    static func main() throws {
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let output=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/design-settings")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let suite="MacBeatsDesignSettings.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        let settings=AppSettings(defaults:defaults)
        check(BlueLockDesign.allCases == [.egoStrike],"Ego Strike is the only retained Blue Lock design")
        check(LightMotionVersion.allCases == [.one,.two,.three,.four],"Raw legacy values remain decodable without becoming choices")
        check(AmbientAnimationMode.allCases == [.perimeter,.wavePerimeter,.cometTrail,.plasmaStorm,.emberWake,.musicSync,.standard],"Seven modes exclude retired Aurora/Pulse")
        check(settings.blueLockDesign == .egoStrike && settings.ambientMode == .perimeter && settings.lyricModeWallpaper == .blackPaint,"Fresh Ego/Orbit/Black paint defaults remain unchanged")
        check(settings.appearance(forLocked:false).blueLockDesign == .egoStrike && settings.appearance(forLocked:true).blueLockDesign == .egoStrike,"Both ordinary appearances retain Ego Strike")
        for mode in AmbientAnimationMode.allCases{
            let expected=patterns.first{$0.mode==mode}?.version
            check(!mode.hasVersions,"No mode exposes a version selector")
            check(mode.fixedVersion == expected,"\(mode.rawValue) has its one canonical pattern or no pattern")
            check(mode.availableVersions == [expected ?? .four],"\(mode.rawValue) exposes only its retained metadata")
            check(settings.motionVersion(for:mode) == (expected ?? .four),"\(mode.rawValue) resolves its canonical/default value")
        }
        check(families.allSatisfy(\.reactsToAudio),"All four fixed effects remain audio reactive")
        check(families.flatMap(\.availableVersions).count == 4,"Exactly four affected light profiles remain")
        for pattern in patterns{
            check(Set(LightMotionVersion.allCases.map{$0.title(for:pattern.mode)}) == [pattern.title],"Legacy raw values cannot reveal old \(pattern.mode.rawValue) names")
            check(Set(LightMotionVersion.allCases.map{$0.detail(for:pattern.mode)}).count == 1 && !pattern.version.detail(for:pattern.mode).isEmpty,"\(pattern.mode.rawValue) retains one readable explanation")
            for raw in [1,2,3,4,99]{
                defaults.set([pattern.mode.rawValue:raw,"Future light":17],forKey:"lightMotionVersions")
                let revision=settings.presentationRevision
                check(settings.motionVersion(for:pattern.mode) == pattern.version,"Stale raw \(raw) cannot select an old \(pattern.mode.rawValue) variant")
                check(settings.presentationRevision == revision,"Canonical pattern reads never trigger presentation work")
            }
        }
        defaults.set("malformed",forKey:"lightMotionVersions")
        check(patterns.allSatisfy{settings.motionVersion(for:$0.mode)==$0.version},"Malformed obsolete storage cannot change canonical patterns")
        var notifications=0;settings.changed={notifications += 1}
        for pattern in patterns{settings.ambientMode=pattern.mode;check(AppSettings(defaults:defaults).ambientMode == pattern.mode && settings.motionVersion(for:pattern.mode) == pattern.version,"Selecting \(pattern.mode.rawValue) persists only the mode and its canonical effect")}
        check(notifications == 4,"Only four actual mode writes notify the coordinator")
        for raw in ["Aurora Ribbon","Pulse Contour"]{defaults.set(raw,forKey:"ambientMode");check(settings.ambientMode == .perimeter,"Removed \(raw) falls back to Orbit")}
        for raw in ["Clean Strike","Kinetic Type","Ego Focus","Metavision","future design"]{defaults.set(raw,forKey:"blueLockDesign");check(settings.blueLockDesign == .egoStrike,"Retired \(raw) resolves to Ego Strike")}
        try testLegacyWaveRetirement();try testPreferenceCleanup();try testProfiles(defaults:defaults,settings:settings)
        check(NSApp.windows.allSatisfy{!$0.isVisible},"Settings fixture opens no windows")
        let report:[String:Any]=["passed":true,"checks":checks,"scope":"Actual isolated settings, four canonical profiles, stale raw data, obsolete-key retirement and profile compatibility; no renderer, music or network","profiles":patterns.map{["mode":$0.mode.rawValue,"version":$0.version.rawValue,"pattern":$0.title] as [String:Any]}]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("PASS \(checks) canonical settings checks: four fixed effects, ignored stale inputs, scoped obsolete-key retirement, legacy Blue/mode data, independent/shared profiles")
    }
    static func testLegacyWaveRetirement() throws {
        for raw in ["Ripple","Surge","Crest","Undertow","Overflow"]{
            let suite="MacBeatsWaveRetirement.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
            defer{defaults.removePersistentDomain(forName:suite)}
            defaults.set(raw,forKey:"wavePerimeterDesign");defaults.set("untouched",forKey:"fixtureUnrelated")
            let settings=AppSettings(defaults:defaults)
            check(settings.motionVersion(for:.wavePerimeter) == .one,"Legacy \(raw) always becomes retained Surge1")
            check(defaults.object(forKey:"wavePerimeterDesign") == nil && defaults.object(forKey:"lightMotionVersions") == nil,"Legacy Wave preference is retired without creating a replacement study")
            check(settings.presentationRevision == 0 && defaults.string(forKey:"fixtureUnrelated") == "untouched","Wave retirement is quiet and scoped")
            check(AppSettings(defaults:defaults).motionVersion(for:.wavePerimeter) == .one,"Wave retirement is idempotent")
        }
    }
    static func testPreferenceCleanup() throws {
        let suite="MacBeatsCanonicalLightMigration.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        var stale:[String:Any]=Dictionary(uniqueKeysWithValues:patterns.map{($0.mode.rawValue,4 as Any)})
        stale["Future light"]=17;defaults.set(stale,forKey:"lightMotionVersions");defaults.set("untouched",forKey:"fixtureUnrelated")
        let settings=AppSettings(defaults:defaults)
        check(patterns.allSatisfy{settings.motionVersion(for:$0.mode)==$0.version},"All old selected versions resolve to retained patterns")
        let store=defaults.dictionary(forKey:"lightMotionVersions")!
        check(families.allSatisfy{store[$0.rawValue] == nil},"Initializer removes all four known version keys")
        check(store.count == 1 && store["Future light"] as? Int == 17,"Unknown future data remains intact")
        check(settings.presentationRevision == 0 && defaults.string(forKey:"fixtureUnrelated") == "untouched","Retirement is quiet and preserves unrelated settings")
        _=AppSettings(defaults:defaults);check(NSDictionary(dictionary:defaults.dictionary(forKey:"lightMotionVersions")!).isEqual(to:store),"Known-key retirement is idempotent")
        defaults.set(Dictionary(uniqueKeysWithValues:patterns.map{($0.mode.rawValue,4)}),forKey:"lightMotionVersions")
        _=AppSettings(defaults:defaults)
        check(defaults.object(forKey:"lightMotionVersions") == nil,"A dictionary containing only retired keys is removed entirely")
    }
    static func testProfiles(defaults:UserDefaults,settings:AppSettings) throws {
        let a=DisplayDescriptor(id:"uuid:design-a",legacyID:"1",name:"Retina",frame:.init(x:0,y:0,width:1728,height:1117),scale:2,isPrimary:true)
        let b=DisplayDescriptor(id:"uuid:design-b",legacyID:"2",name:"Studio",frame:.init(x:-1920,y:0,width:1920,height:1080),scale:1)
        var first=settings.displayLyricModeProfile(for:a),second=settings.displayLyricModeProfile(for:b)
        first.style = .blueLock;first.blueLockDesign = .egoStrike;first.fontScale=0.9;first.clockStyle = .minimal
        second.style = .blueLock;second.blueLockDesign = .egoStrike;second.fontScale=1.3;second.clockStyle = .digital
        settings.setDisplayLyricModeProfile(first,for:a.id);settings.setDisplayLyricModeProfile(second,for:b.id)
        let independent=settings.displayLyricModeProfiles
        check(AppSettings(defaults:defaults).displayLyricModeProfiles == independent,"Current independent profiles round-trip")
        var legacy=try JSONSerialization.jsonObject(with:JSONEncoder().encode(first)) as! [String:Any]
        for raw in ["Clean Strike","Kinetic Type","Ego Focus","Metavision","Ego Strike","future design"] {
            legacy["blueLockDesign"]=raw
            let decoded=try JSONDecoder().decode(DisplayLyricModeProfile.self,from:JSONSerialization.data(withJSONObject:legacy))
            check(decoded == first,"Retired \(raw) display design maps to Ego Strike and preserves every other profile field")
            let map:[String:Any]=[a.id:legacy,b.id:try JSONSerialization.jsonObject(with:JSONEncoder().encode(second))]
            defaults.set(try JSONSerialization.data(withJSONObject:map),forKey:"displayLyricModeProfiles")
            check(settings.displayLyricModeProfiles[a.id] == first && settings.displayLyricModeProfiles[b.id] == second,"Retired \(raw) does not discard neighboring saved display records")
        }
        legacy.removeValue(forKey:"blueLockDesign")
        let decoded=try JSONDecoder().decode(DisplayLyricModeProfile.self,from:JSONSerialization.data(withJSONObject:legacy))
        check(decoded.blueLockDesign == nil && decoded.fontScale == first.fontScale && decoded.clockStyle == first.clockStyle,"Older absent optional design preserves the existing profile and inherits Ego Strike")
        let revision=settings.presentationRevision;settings.setDisplayLyricModeProfile(first,for:a.id)
        check(settings.presentationRevision == revision,"Unchanged profile selection remains quiet")
        settings.setDisplaySettingsLinked(true,from:b)
        check(settings.displayLyricModeProfile(for:a).fontScale == second.fontScale && settings.displayLyricModeProfile(for:a).blueLockDesign == .egoStrike,"Shared scene keeps the chosen display appearance with Ego Strike")
        var shared=settings.displayLyricModeProfile(for:a);shared.fontScale=1.5
        settings.setDisplayLyricModeProfile(shared,for:a.id)
        check(settings.displayLyricModeProfile(for:b).fontScale == 1.5 && settings.effectiveDisplayLyricModeProfile(forSavedID:b.id)?.fontScale == 1.5,"Shared edits reach other and disconnected display settings")
        check(settings.displayLyricModeProfiles == independent,"Shared edits preserve independent appearance data")
        settings.setDisplaySettingsLinked(false)
        check(settings.displayLyricModeProfile(for:a) == first && settings.displayLyricModeProfile(for:b) == second,"Unlink restores each independent appearance without retired Blue choices")
    }
}

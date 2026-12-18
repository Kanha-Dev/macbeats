import AppKit

@MainActor private final class FixtureTopology {
    var value: DisplayTopology
    init(_ value:DisplayTopology) { self.value = value }
}
@MainActor private final class FailedLockSpace: LockScreenSpaceManaging {
    var available = false
    var attachCalls = 0
    var detachCalls = 0
    func attach(_ panel:NSWindow)->Bool { attachCalls += 1; return attachCalls == 1 }
    func detach(_ panel:NSWindow) { detachCalls += 1 }
    func reset() {}
}

@main enum DisplayTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/display-tests")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let a = DisplayDescriptor(id:"uuid:a",legacyID:"1",name:"Retina fixture",frame:NSRect(x:0,y:0,width:960,height:620),scale:2,isPrimary:true,isBuiltIn:true,safeAreaTop:32,notchWidth:120)
        let b = DisplayDescriptor(id:"uuid:b",legacyID:"2",name:"Left fixture",frame:NSRect(x:-800,y:100,width:800,height:600),scale:1)
        let c = DisplayDescriptor(id:"uuid:c",legacyID:"3",name:"Portrait fixture",frame:NSRect(x:960,y:620,width:600,height:900),scale:1.5)
        let mirror = DisplayDescriptor(id:"uuid:mirror",legacyID:"4",name:"Mirror fixture",frame:a.frame,scale:2,mirrorSourceID:a.id)
        let mixed = DisplayTopology(displays:[a,b,c,mirror])
        precondition(mixed.renderDisplays.count == 3)
        precondition(mixed.resolve(.init()).ids == [a.id,b.id,c.id])
        precondition(mixed.resolve(.init(mode:.primary)).ids == [a.id])
        precondition(mixed.resolve(.init(mode:.selected,selectedIDs:[mirror.id])).ids == [a.id], "mirrors must use one canonical canvas")
        precondition(mixed.resolve(.init(excludedIDs:["2"])).ids == [a.id,c.id], "legacy numeric exclusions must resolve")
        precondition(mixed.resolve(.init(mode:.selected,selectedIDs:[],fallbackToPrimary:false)).ids.isEmpty)
        let absent = DisplaySelection(mode:.selected,selectedIDs:["uuid:disconnected"])
        precondition(mixed.resolve(absent) == .init(ids:[a.id],missingIDs:["uuid:disconnected"],usedFallback:true))
        var noFallback = absent; noFallback.fallbackToPrimary = false
        precondition(mixed.resolve(noFallback).ids.isEmpty && absent.selectedIDs == ["uuid:disconnected"])
        let partial = mixed.resolve(.init(mode:.selected,selectedIDs:[b.id,"uuid:disconnected"]))
        precondition(partial.ids == [b.id] && !partial.usedFallback && partial.missingIDs == ["uuid:disconnected"])
        let invalid = DisplayDescriptor(id:"invalid",legacyID:"5",name:"Invalid",frame:.zero,scale:CGFloat.nan)
        precondition(DisplayTopology(displays:[a,a,invalid]).displays == [a])
        let invalidFirst = DisplayDescriptor(id:a.id,legacyID:"1",name:"Invalid transient",frame:.zero,scale:2)
        precondition(DisplayTopology(displays:[invalidFirst,a]).displays == [a], "invalid transient geometry must not hide a later valid descriptor")
        let cycleA = DisplayDescriptor(id:"cycle:a",legacyID:"11",name:"A",frame:a.frame,scale:1,mirrorSourceID:"cycle:b")
        let cycleB = DisplayDescriptor(id:"cycle:b",legacyID:"12",name:"B",frame:a.frame,scale:1,mirrorSourceID:"cycle:a")
        precondition(DisplayTopology(displays:[cycleA,cycleB]).renderDisplays.count == 1)

        let suite = "MacBeatsDisplayTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let settings = AppSettings(defaults:defaults)
        precondition(settings.lyricSourcePolicy == .bestAutomatic)
        settings.lyricSourcePolicy = .netEaseWords
        precondition(AppSettings(defaults:defaults).lyricSourcePolicy == .netEaseWords)
        defaults.set("unknown-future-policy",forKey:"lyricSourcePolicy")
        precondition(settings.lyricSourcePolicy == .bestAutomatic)
        settings.disabledDisplays = ["2","offline-legacy"]
        precondition(settings.desktopDisplaySelection.excludedIDs == ["2","offline-legacy"])
        settings.migrateLegacyDisplayIDs(mixed.legacyToStableIDs)
        precondition(settings.desktopDisplaySelection.excludedIDs == [b.id,"offline-legacy"])
        precondition(settings.lockDisplaySelection.excludedIDs == [b.id,"offline-legacy"] && settings.disabledDisplays == ["2","offline-legacy"])
        settings.desktopDisplaySelection = .init(mode:.selected,selectedIDs:[b.id,"uuid:offline"],fallbackToPrimary:false)
        settings.lockDisplaySelection = .init(mode:.primary)
        settings.lightsDisplaySelection = .init(mode:.selected,selectedIDs:[c.id])
        let persisted = AppSettings(defaults:defaults).displayRouting
        precondition(persisted.desktop.selectedIDs == [b.id,"uuid:offline"] && !persisted.desktop.fallbackToPrimary)
        precondition(persisted.lockScreen.mode == .primary && persisted.lights.selectedIDs == [c.id])
        settings.apply(.pinkFisheye); settings.restoreLockScreenSetup()
        precondition(settings.displayRouting == persisted, "lyric presets and wallpaper restore must not change display routing")
        print("PASS display model: UUID/legacy aliases, mixed scales/negative origins, mirror dedupe/cycles, primary/selected/all, retained disconnected IDs/fallback, independent persistence and preset isolation")

        guard let nativeScreen = NSScreen.screens.first else { fatalError("native AppKit fixture requires one connected screen") }
        var current = DisplayTopology(displays:[a,b,mirror])
        var topologyChanges = 0, providerCalls = 0
        let overlays = OverlayController(topologyProvider:{providerCalls += 1; return current},screenProvider:{_ in nativeScreen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false)
        overlays.topologyChanged = { _ in topologyChanges += 1 }
        let routing = DisplayRouting(desktop:.init(mode:.selected,selectedIDs:[b.id]),lockScreen:.init(mode:.selected,selectedIDs:[a.id]),lights:.init(mode:.selected,selectedIDs:[a.id]))
        let words = [RenderedWord(text:"Original"),RenderedWord(text:"display"),RenderedWord(text:"fixture")]
        let state = LyricRenderState(words:words,activeIndex:1,style:.simple,primary:.white,highlight:.systemOrange,secondary:.gray,playing:false)
        let theme = LockControlsTheme(style:.simple,primary:.white,accent:.systemOrange,secondary:.gray)
        let controls = LockControlsPresentation(model:LumnDashboardModel(title:"Own fixture",artist:"Mac Beats",paused:true),theme:theme,collapsed:false)
        func update() {
            overlays.update(state,visible:true,preview:false,disabled:[],ambient:AmbientRenderState(primary:.orange,secondary:.red,mode:.perimeter),ambientVisible:true,
                lockControls:controls,lyricMode:overlays.isLocked,displayRouting:routing)
        }
        func reports()->[String:[String:Any]] { Dictionary(uniqueKeysWithValues:overlays.qualityDiagnostics.map{($0["displayID"] as! String,$0)}) }
        func window(_ report:[String:Any])->NSWindow { NSApp.windows.first{$0.windowNumber == report["windowNumber"] as? Int}! }
        update()
        let initialProviderCalls = providerCalls
        for _ in 0..<100 { update() }
        precondition(providerCalls == initialProviderCalls, "playback updates must not enumerate screen topology")
        var report = reports()
        precondition(report.count == 2 && report[b.id]!["lyricsTarget"] as? Bool == true && report[a.id]!["lyricsTarget"] as? Bool == false)
        precondition(report[a.id]!["lightsTarget"] as? Bool == true && report[b.id]!["lightsTarget"] as? Bool == false)
        let firstA = window(report[a.id]!), firstB = window(report[b.id]!)
        precondition(firstA.frame == a.frame && firstB.frame == b.frame, "native borderless windows must retain global negative coordinates")
        precondition(firstA.ignoresMouseEvents && firstB.ignoresMouseEvents && !firstA.isVisible && !firstB.isVisible)
        for descriptor in [a,b] {
            let panel = window(report[descriptor.id]!), views = descendants(panel.contentView!)
            let renderer = views.compactMap{$0 as? LyricRendererView}.first!
            renderer.update(state)
            let image = renderer.renderDisplaySnapshot(background:.black)!
            precondition(image.width == Int(descriptor.frame.width*descriptor.scale) && image.height == Int(descriptor.frame.height*descriptor.scale), "native raster must follow each display scale")
            try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent("\(descriptor.name.replacingOccurrences(of:" ",with:"-"))\(Int(descriptor.scale))x.png"))
        }
        for _ in 0..<30 { overlays.refreshDisplays() }
        precondition(topologyChanges == 0 && window(reports()[a.id]!) === firstA, "unchanged screen notifications must not churn windows/renderers")
        current = DisplayTopology(displays:[a]); overlays.refreshDisplays(); update()
        precondition(reports().count == 1 && window(reports()[a.id]!) === firstA && !firstB.isVisible)
        precondition(current.resolve(routing.desktop).usedFallback, "unplugged selected display must use explicit fallback")
        var movedA = a; movedA = .init(id:a.id,legacyID:"101",name:a.name,frame:NSRect(x:-960,y:-620,width:960,height:620),scale:1,isPrimary:false,isBuiltIn:true)
        let reconnectedB = DisplayDescriptor(id:b.id,legacyID:"202",name:b.name,frame:NSRect(x:0,y:0,width:800,height:600),scale:2,isPrimary:true)
        current = DisplayTopology(displays:[reconnectedB,movedA,c]); overlays.refreshDisplays(); update()
        report = reports()
        precondition(report.count == 3 && window(report[a.id]!) === firstA && firstA.frame == movedA.frame)
        precondition(window(report[b.id]!) !== firstB && window(report[b.id]!).frame == reconnectedB.frame)
        precondition(report[a.id]!["backingScale"] as? Double == 1 && report[b.id]!["backingScale"] as? Double == 2)
        for descriptor in [movedA,reconnectedB,c] {
            precondition(report[descriptor.id]!["targetRasterWidth"] as? Int == Int(descriptor.frame.width*descriptor.scale))
            let light = report[descriptor.id]!["ambient"] as! [String:Any]
            precondition(light["drawableWidth"] as? Int == Int(descriptor.frame.width*descriptor.scale), "light drawable must resize with its own display")
        }
        precondition(current.resolve(.init(mode:.primary)).ids == [b.id] && current.resolve(routing.desktop).ids == [b.id])
        overlays.transition(toLocked:true); update(); report = reports()
        precondition(report[a.id]!["lyricMode"] as? Bool == true && report[b.id]!["lyricMode"] as? Bool == false)
        precondition(report[a.id]!["lyricsTarget"] as? Bool == true && report[b.id]!["lyricsTarget"] as? Bool == false)
        let controlFrame = report[a.id]!["lockControlsFrame"] as! [String:CGFloat]
        precondition(movedA.frame.contains(NSRect(x:controlFrame["x"]!,y:controlFrame["y"]!,width:controlFrame["width"]!,height:controlFrame["height"]!)), "lock controls must remain inside selected negative-origin display")
        overlays.transition(toLocked:false); update()
        precondition(overlays.qualityDiagnostics.allSatisfy{$0["lyricMode"] as? Bool == false})
        overlays.hide(); current = DisplayTopology(displays:[]); overlays.refreshDisplays()
        precondition(overlays.qualityDiagnostics.isEmpty)
        let burstTopology = FixtureTopology(DisplayTopology(displays:[a]))
        var burstChanges = 0
        let burst = OverlayController(topologyProvider:{burstTopology.value},screenProvider:{_ in nativeScreen},observeDisplays:true,presentsWindows:false,usesLockIntegration:false)
        burst.topologyChanged = { _ in burstChanges += 1 }
        burstTopology.value = DisplayTopology(displays:[a,b])
        for _ in 0..<30 { NotificationCenter.default.post(name:NSApplication.didChangeScreenParametersNotification,object:nil) }
        RunLoop.main.run(until:Date().addingTimeInterval(0.06))
        precondition(burstChanges == 0, "hotplug notifications must debounce")
        RunLoop.main.run(until:Date().addingTimeInterval(0.16))
        precondition(burstChanges == 1 && burst.qualityDiagnostics.count == 2, "one notification burst must produce one final topology reconcile")
        burstTopology.value = DisplayTopology(displays:[]); burst.refreshDisplays()
        let failureTopology = FixtureTopology(DisplayTopology(displays:[a]))
        let failedSpace = FailedLockSpace()
        let failed = OverlayController(topologyProvider:{failureTopology.value},screenProvider:{_ in nativeScreen},observeDisplays:false,presentsWindows:false,lockSpace:failedSpace)
        failed.transition(toLocked:true)
        failed.update(state,visible:true,preview:false,disabled:[],lockControls:controls,lyricMode:true)
        precondition(failedSpace.attachCalls == 2 && failedSpace.detachCalls >= 2)
        precondition(failed.qualityDiagnostics[0]["lockSpaceAttached"] as? Bool == false && failed.qualityDiagnostics[0]["lyricMode"] as? Bool == false,
            "partial lock-space attachment must detach both panels and suppress the entire failed lock surface")
        let failedPanel = window(failed.qualityDiagnostics[0])
        precondition(descendants(failedPanel.contentView!).compactMap{$0 as? LyricRendererView}.first!.isHidden)
        failureTopology.value = DisplayTopology(displays:[]); failed.refreshDisplays()
        print("PASS native fixture:2 independent scale rasters, global window frames, independent targets, unchanged topology reuse, unplug/reattach+new numericIDs, move/scale reuse, primary switch, lock/unlock/full-mode/control placement and cleanup; no windows presented or private lock APIs invoked")

        let physical = DisplayTopology.current()
        precondition(!physical.renderDisplays.isEmpty)
        for display in physical.renderDisplays {
            guard let screen = DisplayTopology.screen(for:display.id) else { fatalError("missing actual NSScreen mapping") }
            precondition(OverlayController.displayID(screen) == display.id && display.frame == screen.frame && display.scale == screen.backingScaleFactor)
        }
        let observations:[String:Any] = ["connectedDisplayCount":physical.displays.count,"renderDisplayCount":physical.renderDisplays.count,
            "displays":physical.displays.map{["id":$0.id,"name":$0.name,"scale":$0.scale,"primary":$0.isPrimary,"builtIn":$0.isBuiltIn,"persistentIdentity":$0.identityIsPersistent,"x":$0.frame.minX,"y":$0.frame.minY,"width":$0.frame.width,"height":$0.frame.height]},
            "physicalSecondMonitorTested":false,"note":"Topology queried read-only. Hotplug, mixed DPI and mirror tests are synthetic native fixtures, not physical second-monitor observations."]
        try JSONSerialization.data(withJSONObject:observations,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("physical-display-observation.json"))
        print("PASS read-only physical observation:\(physical.displays.count) connected/\(physical.renderDisplays.count) render display(s); UUID/frame/scale match NSScreen. A real second monitor is not verified.")
    }
    @MainActor static func descendants(_ view:NSView)->[NSView] { view.subviews.flatMap{[$0]+descendants($0)} }
}

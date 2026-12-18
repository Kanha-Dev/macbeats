import AppKit
import ImageIO

@MainActor private final class LockLayeringClock { var time: TimeInterval = 100 }
@MainActor private final class LockLayeringProbe: NSView {
    override func draw(_ dirtyRect: NSRect) { NSColor.magenta.setFill(); bounds.fill() }
}

@main @MainActor enum LockLayeringTests {
    static var checks=0, failures:[String]=[]
    static func check(_ value:Bool,_ detail:String){checks += 1;if !value{failures.append(detail);print("FAIL: "+detail)}}
    static func descendants(_ root:NSView)->[NSView]{[root]+root.subviews.flatMap(descendants)}
    static func save(_ image:CGImage,_ url:URL){let writer=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(writer,image,nil);precondition(CGImageDestinationFinalize(writer))}
    static func capture(_ view:NSView,_ rect:NSRect?=nil)->CGImage?{view.layoutSubtreeIfNeeded();let bounds=rect ?? view.bounds;guard let bitmap=view.bitmapImageRepForCachingDisplay(in:bounds) else{return nil};view.cacheDisplay(in:bounds,to:bitmap);return bitmap.cgImage}
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let expected=try JSONSerialization.jsonObject(with:Data(contentsOf:output.appendingPathComponent("settings-icons.json"))) as! [String:String]
        for style in LyricVisualStyle.allCases {
            let symbol=MacBeatsLockControlsView.styleSymbol(style)
            check(symbol==expected[style.rawValue],"\(style.rawValue): lock icon matches actual Settings gallery")
            check(NSImage(systemSymbolName:symbol,accessibilityDescription:nil) != nil,"\(style.rawValue): native symbol resolves")
        }
        check(LyricModeClockStyle.automatic.rawValue=="Match style","Automatic clock uses the simplified visible label")
        let decoder=JSONDecoder(),encoder=JSONEncoder()
        let legacy=try decoder.decode(LyricModeClockStyle.self,from:Data("\"Match lyrics\"".utf8))
        check(legacy == .automatic,"Legacy clock enum label decodes")
        check(String(data:try encoder.encode(legacy),encoding:.utf8)=="\"Match style\"","Legacy automatic clock encodes the new label")
        var profile=DisplayLyricModeProfile();profile.style = .haikyuu;profile.clockX=0.73;profile.clockY=0.82;profile.wallpaper = .bluePaint
        let oldProfile=String(data:try encoder.encode(profile),encoding:.utf8)!.replacingOccurrences(of:"Match style",with:"Match lyrics")
        let restored=try decoder.decode(DisplayLyricModeProfile.self,from:Data(oldProfile.utf8))
        check(restored==profile,"Saved per-display profile survives old clock label without resetting its other preferences")
        let suite="MacBeatsLockLayeringTests.\(UUID())"
        let defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        defaults.set("Match lyrics",forKey:"lyricModeClockStyle");let settings=AppSettings(defaults:defaults)
        check(settings.lyricModeClockStyle == .automatic,"Existing global clock preference resolves automatic")
        settings.lyricModeClockStyle = .automatic;check(defaults.string(forKey:"lyricModeClockStyle")=="Match style","New global preference stores canonical label")
        // The Settings preview uses a standalone, non-external mode update.
        // Reparenting must preserve its same foreground and retirement policy.
        let standaloneHost=NSView(frame:NSRect(x:0,y:0,width:960,height:620))
        let standaloneMode=MacBeatsLyricModeView(frame:standaloneHost.bounds),standaloneArt=NSView(frame:standaloneHost.bounds)
        standaloneHost.addSubview(standaloneMode);standaloneHost.addSubview(standaloneArt)
        standaloneMode.installClockForeground(in:standaloneHost,above:standaloneArt)
        let standaloneTheme=LockControlsTheme(style:.simple,primary:.white,accent:.systemOrange,secondary:.systemBlue)
        for _ in 0..<3 {
            standaloneMode.update(active:true,theme:standaloneTheme,artwork:nil,displayScale:2,presentation:.init(wallpaper:.charcoal),animated:false)
            standaloneMode.layoutSubtreeIfNeeded()
            check(!standaloneMode.clockForegroundView.isHidden && standaloneMode.clockTickRunning,"Standalone foreground becomes visible with the native preview clock")
            check(standaloneHost.subviews.last===standaloneMode.clockForegroundView,"Standalone preview clock remains above artwork")
            standaloneMode.update(active:false,theme:standaloneTheme,artwork:nil,displayScale:2,presentation:.init(wallpaper:.charcoal),animated:false)
            check(standaloneMode.clockForegroundView.isHidden && !standaloneMode.clockTickRunning,"Standalone preview hide retires sibling clock and timer")
        }
        guard let screen=NSScreen.screens.first else{preconditionFailure("A native screen is required")}
        let clock=LockLayeringClock()
        let descriptor=DisplayDescriptor(id:"fixture:lock-layer",legacyID:"156",name:"Layering fixture",frame:NSRect(x:-1280,y:-800,width:1280,height:800),scale:2,isPrimary:true,isBuiltIn:true,safeAreaTop:24,notchWidth:100)
        let overlay=OverlayController(topologyProvider:{DisplayTopology(displays:[descriptor])},screenProvider:{_ in screen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false,animationClock:{clock.time},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
        overlay.transition(toLocked:true)
        let words=[RenderedWord(text:"Clock",lineID:0),RenderedWord(text:"above",lineID:0),RenderedWord(text:"artwork",lineID:0)]
        let model=LumnDashboardModel(title:"Layering fixture",artist:"Mac Beats",position:30,duration:200,paused:false,isConnected:true)
        var rows:[[String:Any]]=[]
        for style in LyricVisualStyle.allCases {
            let state=LyricRenderState(words:words,activeIndex:1,progress:0.4,style:style,primary:.white,highlight:.systemOrange,secondary:.systemBlue)
            let theme=LockControlsTheme(style:style,primary:.white,accent:.systemOrange,secondary:.systemBlue)
            let controls=LockControlsPresentation(model:model,theme:theme,collapsed:false,lyricModePresentation:.init(clockStyle:.automatic,clockPosition:.init(x:0.3,y:0.8),wallpaper:.charcoal))
            for context in ["lock","mode","manual"] {
                overlay.transition(toLocked:context != "manual")
                let manual=context=="manual" ? [descriptor.id:DisplayLyricModeSurface(state:state,controls:controls,ambient:nil,lyricsVisible:true,lightsVisible:false)]:[:]
                overlay.update(state,visible:true,preview:false,disabled:[],lockControls:controls,lyricMode:context=="mode",playbackActive:true,displayLyricModes:manual)
                clock.time += 2;overlay.sampleTransitions(at:clock.time)
                let q=overlay.qualityDiagnostics[0]
                let panel=NSApp.windows.first{$0.windowNumber==q["windowNumber"] as? Int}!
                let controlPanel=NSApp.windows.first{$0.windowNumber==q["controlsWindowNumber"] as? Int}!
                let host=panel.contentView!,mode=descendants(host).compactMap{$0 as? MacBeatsLyricModeView}.first!
                let renderer=descendants(host).compactMap{$0 as? LyricRendererView}.first!,art=renderer.superview!
                let foreground=mode.clockForegroundView
                check(controlPanel.level.rawValue==panel.level.rawValue+1,"\(style)/\(context): controls WindowServer level remains directly above canvas")
                check(q["clockAboveLyricArtwork"] as? Bool==true,"\(style)/\(context): clock is a foreground sibling above complete lyric/art subtree")
                check(foreground.superview===art.superview && host.subviews.last===foreground,"\(style)/\(context): renderer-local zPositions cannot outrank clock")
                check(foreground.hitTest(NSPoint(x:foreground.bounds.midX,y:foreground.bounds.midY))==nil,"\(style)/\(context): foreground remains click-through")
                check(foreground.isHidden == (context=="lock"),"\(style)/\(context): app clock only appears in Lyric Mode")
                if context != "lock" {
                    check(mode.transitionClockOpacity==1 && mode.clockFrame==mode.targetClockFrame,"\(style)/\(context): native clock retains settled layout and finite phase")
                    if style == .simple {
                        let probe=LockLayeringProbe(frame:art.bounds);probe.autoresizingMask=[.width,.height];art.addSubview(probe)
                        host.layoutSubtreeIfNeeded()
                        if let image=capture(host,mode.clockFrame),let reference=capture(foreground) {
                            save(image,output.appendingPathComponent(context+"-clock-over-art.png"));save(reference,output.appendingPathComponent(context+"-clock-reference.png"))
                            // Actual AppKit compositing over an opaque probe must
                            // retain a substantial area of the clock's ink.
                            let rgba=NSBitmapImageRep(cgImage:image),ref=NSBitmapImageRep(cgImage:reference)
                            var glyph=0,preserved=0
                            if rgba.pixelsWide==ref.pixelsWide && rgba.pixelsHigh==ref.pixelsHigh {
                                for y in 0..<ref.pixelsHigh {for x in 0..<ref.pixelsWide {if let c=ref.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),c.alphaComponent>0.98,c.greenComponent>0.6 {glyph += 1;if let p=rgba.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),p.greenComponent>0.6{preserved += 1}}}}
                            }
                            check(glyph>20 && Double(preserved)/Double(max(1,glyph))>0.98,"\(context): actual opaque lyric probe cannot cover native clock ink (\(preserved)/\(glyph))")
                        } else{check(false,"\(context): clock capture succeeds")}
                        probe.removeFromSuperview()
                    }
                }
                rows.append(["style":style.rawValue,"context":context,"canvasLevel":panel.level.rawValue,"controlsLevel":controlPanel.level.rawValue,"clockHidden":foreground.isHidden,"clockFrame":NSStringFromRect(mode.clockFrame)])
            }
        }
        overlay.hide();check(NSApp.windows.allSatisfy{!$0.isVisible},"Fixture never presents windows or installs secure Spaces")
        check(overlay.qualityDiagnostics[0]["lyricModeClockRunning"] as? Bool==false,"Hide retires clock timer")
        let report:[String:Any]=["checks":checks,"passed":failures.isEmpty,"failures":failures,"rows":rows,"scope":"Native view hierarchy, exact app-owned window level relation, real AppKit clock-over-opaque-art composition,17 Settings icon mappings, and global/per-display clock label compatibility. Private secure-Space ordering and OS-owned normal lock clock are not physically verified by this nonpresenting fixture."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("\(failures.isEmpty ? "PASS":"FAIL") \(checks) lock-layering checks; failures \(failures.count)")
        precondition(failures.isEmpty,failures.prefix(3).joined(separator:"\n"))
    }
}

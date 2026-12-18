import AppKit
import CryptoKit

@MainActor private final class SceneLifecycleWindow:NSWindow {
    var fixtureVisible=false
    override var isVisible:Bool {fixtureVisible}
}
@main @MainActor enum SceneWallpaperProof {
    static var checks=0
    static let size=CGSize(width:960,height:600),scale:CGFloat=2
    static let date=Date(timeIntervalSince1970:1_794_059_130)
    static func expect(_ value:Bool,_ message:String)throws {
        checks+=1;if !value {throw NSError(domain:"SceneWallpaperProof",code:1,userInfo:[NSLocalizedDescriptionKey:message])}
    }
    static func hash(_ data:Data)->String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
    static func capture(_ view:NSView,to url:URL)throws->NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(view.bounds.width*scale),pixelsHigh:Int(view.bounds.height*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        b.size=view.bounds.size;b.bitmapData!.initialize(repeating:0,count:b.bytesPerRow*b.pixelsHigh)
        view.cacheDisplay(in:view.bounds,to:b)
        try b.representation(using:.png,properties:[:])!.write(to:url);return b
    }
    static func descendants(_ view:NSView)->[NSView] {view.subviews.flatMap{[$0]+descendants($0)}}
    static func render(_ view:MacBeatsLyricModeView,wallpaper:LyricModeWallpaper,theme:LockControlsTheme,art:NSImage?,resourceRoot:URL) {
        view.clockDateOverride=date
        view.update(active:true,theme:theme,artwork:art,displayScale:scale,
            presentation:.init(clockStyle:.automatic,clockPosition:.init(x:0.18,y:0.82),wallpaper:wallpaper,
                wallpaperURL:wallpaper.resourceName.map{resourceRoot.appendingPathComponent($0+".png")}),animated:false,externallyDriven:true)
        view.renderTransition(progress:1,transitioning:false,reduceMotion:true);view.layoutSubtreeIfNeeded()
    }
    static func stop(_ view:MacBeatsLyricModeView) {view.suspendTransition()}
    static func sheet(_ items:[(NSBitmapImageRep,String)],to url:URL,columns:Int=4)throws {
        let cell=CGSize(width:320,height:224),rows=(items.count+columns-1)/columns
        let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:columns*320,pixelsHigh:rows*224,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:b)
        NSColor(calibratedWhite:0.055,alpha:1).setFill();CGRect(x:0,y:0,width:b.pixelsWide,height:b.pixelsHigh).fill()
        for (i,item) in items.enumerated() {
            let x=CGFloat(i%columns)*cell.width,y=CGFloat(rows-1-i/columns)*cell.height,image=NSImage(size:item.0.size);image.addRepresentation(item.0)
            image.draw(in:.init(x:x,y:y+24,width:320,height:200))
            (item.1 as NSString).draw(in:.init(x:x+8,y:y+5,width:304,height:18),withAttributes:[.font:NSFont.systemFont(ofSize:11,weight:.semibold),.foregroundColor:NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState();try b.representation(using:.png,properties:[:])!.write(to:url)
    }
    static func legacyCases()->[LyricModeWallpaper] {
        LyricModeWallpaper.allCases.filter{!$0.isStyleScene}
    }
    static func main()throws {
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited);NSApp.appearance=NSAppearance(named:.darkAqua)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath),resources=root.appendingPathComponent("Resources")
        let window=SceneLifecycleWindow(contentRect:.init(x:-18000,y:-18000,width:size.width,height:size.height),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;defer{window.contentView=nil;window.close()}
        let art=NSImage(size:.init(width:200,height:200),flipped:false){rect in
            NSGradient(colors:[.systemBlue,.systemOrange,.systemPurple])!.draw(in:rect,angle:27);return true
        }
        var report:[String:Any]=["passed":false,"windowsPresented":false,"productionPreferencesChanged":false],legacyRows=[[String:Any]]()
        do {
            for wallpaper in legacyCases() {
                let view=MacBeatsLyricModeView(frame:.init(origin:.zero,size:size));window.contentView=view
                view.clockDateOverride=date
                let url=wallpaper.resourceName.map{resources.appendingPathComponent($0+".png")}
                view.update(active:true,theme:.init(style:.simple,primary:.white,accent:.systemPink,secondary:.systemBlue),artwork:art,displayScale:scale,
                    presentation:.init(clockStyle:.minimal,clockPosition:.init(x:0.18,y:0.82),wallpaper:wallpaper,wallpaperURL:url),animated:false,externallyDriven:true)
                view.renderTransition(progress:1,transitioning:false,reduceMotion:true)
                let file="legacy-"+String(legacyRows.count)+"-2x.png",bitmap=try capture(view,to:out.appendingPathComponent(file))
                let data=Data(bytes:bitmap.bitmapData!,count:bitmap.bytesPerRow*bitmap.pixelsHigh)
                legacyRows.append(["wallpaper":wallpaper.rawValue,"rgbaSHA256":hash(data),"file":file]);stop(view)
                try expect(!view.clockTickRunning && !view.animationRunning,"Suspended legacy scene releases clocks/animations")
            }
            report["legacyWallpapers"]=legacyRows
            #if !MACBEATS_SCENE_LEGACY
            // Exact before/after proof for normal matched scenes and all
            // explicitly selected faces, independent of the mismatch fix.
            var semanticPixels=[[String:Any]]()
            let semantic=MacBeatsLyricModeView(frame:.init(origin:.zero,size:size));window.contentView=semantic
            for style in LyricModeWallpaper.allCases.compactMap(\.sceneStyle) {
                let palette=LyricSceneWallpaper.palette(for:style)
                render(semantic,wallpaper:.matchLyrics,theme:.init(style:style,primary:.white,accent:palette.accent,secondary:palette.counter),art:nil,resourceRoot:resources)
                let file="matched-lyrics-\(style.rendererIndex)-2x.png",bitmap=try capture(semantic,to:out.appendingPathComponent(file))
                semanticPixels.append(["case":"matched lyrics","style":style.rawValue,"file":file,"rgbaSHA256":hash(Data(bytes:bitmap.bitmapData!,count:bitmap.bytesPerRow*bitmap.pixelsHigh))])
            }
            for face in LyricModeClockStyle.allCases where face != .automatic {
                semantic.update(active:true,theme:.init(style:.punkRocker,primary:.white,accent:.systemRed,secondary:.systemBlue),artwork:nil,displayScale:scale,presentation:.init(clockStyle:face,wallpaper:.sceneBlueLock),animated:false,externallyDriven:true)
                semantic.renderTransition(progress:1,transitioning:false,reduceMotion:true)
                let file="explicit-clock-\(semanticPixels.count)-2x.png",bitmap=try capture(semantic,to:out.appendingPathComponent(file))
                try expect(semantic.resolvedClockStyle==face,"An explicit face ignores the wallpaper/lyric mismatch")
                semanticPixels.append(["case":"explicit clock","clock":face.rawValue,"file":file,"rgbaSHA256":hash(Data(bytes:bitmap.bitmapData!,count:bitmap.bytesPerRow*bitmap.pixelsHigh))])
            }
            stop(semantic);report["clockSemanticPixelProof"]=semanticPixels
            if ProcessInfo.processInfo.environment["MACBEATS_CLOCK_MATCH_ONLY"]=="1" {
                report["passed"]=true;report["checks"]=checks;report["scope"]="Bounded clock semantics before/after actual native pixel proof; matched scenes and all explicit faces."
                try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS clock semantic baseline: \(semanticPixels.count) captures");return
            }
            let wallpapers=LyricModeWallpaper.allCases.filter{$0.sceneStyle != nil}
            try expect(wallpapers.count==17,"There is one built-in scene for each visible lyric style")
            var rows=[[String:Any]](),finals=[(NSBitmapImageRep,String)](),all=[(NSBitmapImageRep,String)](),finalHashes=Set<String>()
            for wallpaper in wallpapers {
                let style=wallpaper.sceneStyle!,palette=LyricSceneWallpaper.palette(for:style),name=String(style.rendererIndex)
                let dir=out.appendingPathComponent("scene-"+name);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                var hashes=Set<String>(),comparisons=[(NSBitmapImageRep,String)]()
                for iteration in 1...3 {
                    let view=MacBeatsLyricModeView(frame:.init(origin:.zero,size:size));window.contentView=view;view.wallpaperDesignIteration=iteration
                    render(view,wallpaper:wallpaper,theme:.init(style:style,primary:.white,accent:.systemPink,secondary:.systemBlue),art:nil,resourceRoot:resources)
                    let child=descendants(view).compactMap{$0 as? LyricSceneWallpaperView}.first!
                    try expect(child.frame==view.bounds && !child.isHidden,"Scene wallpaper fills the initially-sized production view")
                    try expect(view.resolvedClockStyle==LyricSceneWallpaper.clock(for:style),"Automatic clock follows the actual lyric style in a matching scene")
                    try expect(view.hitTest(.init(x:400,y:300))==nil && child.hitTest(.init(x:200,y:200))==nil,"Scene canvas remains click-through")
                    let file="iteration-\(iteration)-2x.png",bitmap=try capture(view,to:dir.appendingPathComponent(file))
                    let digest=hash(Data(bytes:bitmap.bitmapData!,count:bitmap.bytesPerRow*bitmap.pixelsHigh));hashes.insert(digest)
                    comparisons.append((bitmap,"\(style.rawValue) · \(iteration)"));all.append((bitmap,"\(style.rawValue) · \(iteration)"))
                    if iteration==3 {finals.append((bitmap,style.rawValue));finalHashes.insert(digest)}
                    stop(view);try expect(!view.clockTickRunning && !view.animationRunning && !child.motionRunning,"Suspending each scene stops native clock and drift")
                }
                try expect(hashes.count==3,"Three refinements produce different actual native scene/clock rasters")
                try sheet(comparisons,to:dir.appendingPathComponent("three-refinements.png"),columns:3)
                guard let image=LyricSceneWallpaper.thumbnail(style:style,size:size,refinement:3) else {throw NSError(domain:"MissingNativeWallpaper",code:1)}
                let bitmap=NSBitmapImageRep(cgImage:image),bytes=bitmap.bitmapData!,first=bitmap.bitmapFormat.contains(.alphaFirst)
                var center=[Double]()
                for y in stride(from:180,to:420,by:5) {for x in stride(from:280,to:680,by:5) {
                    let i=y*bitmap.bytesPerRow+x*4,r=Double(bytes[i+(first ? 1:0)])/255,g=Double(bytes[i+(first ? 2:1)])/255,b=Double(bytes[i+(first ? 3:2)])/255
                    func linear(_ q:Double)->Double {q<=0.04045 ? q/12.92:pow((q+0.055)/1.055,2.4)}
                    center.append(0.2126*linear(r)+0.7152*linear(g)+0.0722*linear(b))
                }}
                let p95=center.sorted()[Int(Double(center.count)*0.95)]
                try expect(p95<0.10,"The central lyric field retains at least7:1white-text contrast at95percentofsamplepoints")
                rows.append(["style":style.rawValue,"wallpaper":wallpaper.rawValue,"clock":LyricSceneWallpaper.clock(for:style).rawValue,
                    "threeNativeHashes":hashes.count,"centralLuminanceP95":p95,"matchingClock":true,"selectedRefinement":3])
                // Runtime resizing uses the real initially-sized child, including a narrow display.
                let view=MacBeatsLyricModeView(frame:.init(origin:.zero,size:size));window.contentView=view
                render(view,wallpaper:wallpaper,theme:.init(style:style,primary:.white,accent:palette.accent,secondary:palette.counter),art:nil,resourceRoot:resources)
                for bounds in [CGSize(width:640,height:480),CGSize(width:1728,height:1117)] {
                    view.setFrameSize(bounds);view.layoutSubtreeIfNeeded()
                    let child=descendants(view).compactMap{$0 as? LyricSceneWallpaperView}.first!
                    try expect(child.frame==view.bounds && view.bounds.contains(view.clockFrame),"Resized wallpaper and matching clock stay within each display")
                }
                stop(view)
            }
            try expect(finalHashes.count==17,"All17selected scenes have distinct native scene/clock rasters")
            try sheet(finals,to:out.appendingPathComponent("seventeen-scenes-final.png"),columns:4)
            try sheet(all,to:out.appendingPathComponent("all-three-refinements.png"),columns:6)
            report["scenes"]=rows;report["nativeSceneCaptures"]=51;report["selectedRefinement"]=3
            let mismatch=MacBeatsLyricModeView(frame:.init(origin:.zero,size:size));window.contentView=mismatch
            render(mismatch,wallpaper:.sceneBlueLock,theme:.init(style:.punkRocker,primary:.white,accent:.systemRed,secondary:.systemBlue),art:nil,resourceRoot:resources)
            try expect(mismatch.resolvedClockStyle == .stencil,"Match lyrics chooses Punk clock with a fixed Blue Lock wallpaper")
            let decoration=Mirror(reflecting:mismatch).children.first{$0.label=="clockDecoration"}!.value
            let decoratedStyle=Mirror(reflecting:decoration).children.first{$0.label=="lyricStyle"}!.value as! String
            try expect(decoratedStyle==LyricVisualStyle.punkRocker.rawValue,"Automatic clock decorations follow actual lyrics, not the fixed wallpaper")
            _ = try capture(mismatch,to:out.appendingPathComponent("mismatched-punk-lyrics-blue-wallpaper-2x.png"))
            mismatch.update(active:true,theme:nil,artwork:nil,displayScale:scale,presentation:.init(clockStyle:.automatic,wallpaper:.sceneBlueLock),animated:false,externallyDriven:true)
            try expect(mismatch.resolvedClockStyle == .condensed,"A missing lyric theme falls back to the fixed scene")
            stop(mismatch)
            // Deterministic matching and partial fade consume the same production layer.
            let sample=MacBeatsLyricModeView(frame:.init(origin:.zero,size:size));window.contentView=sample
            render(sample,wallpaper:.matchLyrics,theme:.init(style:.alchemy,primary:.white,accent:.systemRed,secondary:.yellow),art:nil,resourceRoot:resources)
            try expect(sample.resolvedClockStyle == .alchemy,"Match lyrics resolves its dynamic wallpaper and automatic clock from current typography")
            let stableClockTarget=sample.targetClockFrame
            try expect(stableClockTarget==sample.clockFrame,"Settled clock target matches its visible frame")
            sample.renderTransition(progress:0.42,transitioning:true,reduceMotion:false)
            try expect(sample.targetClockFrame==stableClockTarget,"Clock target ignores transient fade offset")
            try expect(abs(sample.transitionBackgroundOpacity-0.42)<0.00001 && sample.transitionClockOpacity<1,"Wallpaper participates in the same continuous background/clock phase")
            stop(sample)
            let outer=NSView(frame:.init(origin:.zero,size:size)),moving=LyricSceneWallpaperView(frame:.init(origin:.zero,size:size))
            outer.addSubview(moving);window.contentView=outer;window.fixtureVisible=true
            moving.configure(style:.haikyuu,active:true,scale:2);moving.layoutSubtreeIfNeeded()
            let permitsMotion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            try expect(moving.motionRunning == permitsMotion,"Visible active scene uses only its native finite configuration and respectsReduceMotion")
            moving.isHidden=true
            try expect(!moving.motionRunning,"Hidden scene releases allCoreAnimation drift")
            moving.isHidden=false;moving.configure(style:.haikyuu,active:false,scale:2)
            try expect(!moving.motionRunning,"Paused scene releases drift without anotherCPUclock")
            moving.configure(style:.haikyuu,active:true,scale:2);moving.removeFromSuperview()
            try expect(!moving.motionRunning,"Detached scene releases drift")
            window.fixtureVisible=false
            try expect(LyricSceneWallpaper.thumbnail(style:.simple,size:.init(width:CGFloat.infinity,height:200))==nil,"Invalid thumbnail geometry cannot allocate a raster")
            try expect(LyricSceneWallpaper.detailMask(size:.init(width:CGFloat.infinity,height:200),regions:[])==nil,"Invalid mask geometry cannot allocate a raster")
            #endif
            report["passed"]=true;report["checks"]=checks
            report["scope"]="Actual native production wallpaper/clock view and shared vector artwork, offscreen2xcacheDisplay. Three real refinements for17styles. No installed compositorFPS, physicalmonitor or authentication claim. Legacywallpaper exactcomparisons are an external before/after report."
            try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
            print("PASS scene wallpapers: \(checks)checks; \(legacyRows.count)legacy; \(out.path)")
        } catch {
            report["checks"]=checks;report["error"]=String(describing:error)
            try? JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));throw error
        }
    }
}

import AppKit
import ImageIO

@main @MainActor enum RestTransitionTests {
    static var checks=0,failures:[String]=[]
    static func check(_ value:Bool,_ message:String){checks+=1;if !value{failures.append(message);print("FAIL: "+message)}}
    static let words=[RenderedWord(text:"Every",lineID:0),RenderedWord(text:"little",lineID:0),RenderedWord(text:"voice",lineID:0),RenderedWord(text:"shines",lineID:1)]
    static func state(_ style:LyricVisualStyle,_ position:Double,_ intensity:Double=1)->LyricRenderState {
        let template=LyricRenderState(words:words,activeIndex:2,style:style,primary:.white,highlight:.systemOrange,secondary:.systemBlue,playbackTime:position,animationIntensity:intensity)
        return position>=9.2 ? template.presentingTimedLyrics(at:position,anchor:3,start:9.2,end:10.2)
            :template.presentingTimedLyrics(at:position,anchor:2,start:6,end:7)
    }
    static func renderer(_ custom:Bool=false)->LyricRendererView {
        let view=LyricRendererView(frame:CGRect(x:0,y:0,width:960,height:620));view.setDisplayScale(2);view.setExternalFrameDriving(true);view.setRenderingEnabled(true)
        if custom{view.setPresentationViewport(CGRect(x:110,y:82,width:730,height:430),expandedContext:true)}
        return view
    }
    static func save(_ image:CGImage,_ url:URL){let writer=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(writer,image,nil);precondition(CGImageDestinationFinalize(writer))}
    static func visible(_ image:CGImage)->Int {let d=image.dataProvider!.data! as Data;return stride(from:3,to:d.count,by:4).reduce(0){$0+(d[$1]>16 ? 1:0)}}
    static func opaqueAgreement(_ original:CGImage,_ composed:CGImage)->Double {
        let a=original.dataProvider!.data! as Data,b=composed.dataProvider!.data! as Data
        guard a.count==b.count else{return 0};var same=0,total=0
        for i in stride(from:0,to:a.count,by:4) where a[i+3]==255 {total+=1;if (0..<4).allSatisfy({abs(Int(a[i+$0])-Int(b[i+$0]))<=2}){same+=1}}
        return total>=20 ? Double(same)/Double(total):0
    }
    static func opaqueSupport(_ original:CGImage,_ composed:CGImage)->Double {
        let a=original.dataProvider!.data! as Data,b=composed.dataProvider!.data! as Data
        guard a.count==b.count else{return 0};var same=0,total=0
        for i in stride(from:3,to:a.count,by:4) where a[i]>250 {total+=1;if b[i]>240{same+=1}}
        return total>0 ? Double(same)/Double(total):1
    }
    static func inkAgreement(_ reference:CGImage,_ image:CGImage,mask:CGImage)->Double {
        let a=reference.dataProvider!.data! as Data,b=image.dataProvider!.data! as Data,m=mask.dataProvider!.data! as Data
        guard a.count==b.count,a.count==m.count else{return 0};var total=0,same=0
        for i in stride(from:0,to:a.count,by:4) where m[i+3]>16 {total+=1;if(0..<4).allSatisfy({abs(Int(a[i+$0])-Int(b[i+$0]))<=2}){same+=1}}
        return total>=20 ? Double(same)/Double(total):0
    }
    static func composite(_ foreground:CGImage,over background:CGImage)->CGImage {
        let c=CGContext(data:nil,width:foreground.width,height:foreground.height,bitsPerComponent:8,bytesPerRow:foreground.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rect=CGRect(x:0,y:0,width:foreground.width,height:foreground.height);c.draw(background,in:rect);c.draw(foreground,in:rect);return c.makeImage()!
    }
    static func foregroundContribution(_ expected:CGImage,_ actual:CGImage,glyph:CGImage)->Double {
        let a=expected.dataProvider!.data! as Data,b=actual.dataProvider!.data! as Data,g=glyph.dataProvider!.data! as Data
        let maximum=stride(from:3,to:g.count,by:4).map{g[$0]}.max() ?? 0;guard maximum>32 else{return 0}
        var total=0,same=0
        for i in stride(from:0,to:a.count,by:4) where Double(g[i+3])>=Double(maximum)*0.95 {
            total+=1;let limit=255-Int(g[i+3])+2
            if (0..<4).allSatisfy({abs(Int(a[i+$0])-Int(b[i+$0]))<=limit}){same+=1}
        }
        return total>=20 ? Double(same)/Double(total):0
    }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        var rows:[[String:Any]]=[],recipes=Set<String>()
        for (index,style) in LyricVisualStyle.allCases.enumerated() {
            let view=renderer(index%2==1)
            view.update(state(style,6.9));_ = view.renderDisplaySnapshot()
            view.update(state(style,8.999));let endpoint=view.renderDisplaySnapshot()!
            let currentTypography=view.currentTypographySnapshotFixture()!
            check(view.qualityDiagnostics["restCaptures"] as? Int==0,"\(style): ordinary words and hold entry do not start a transition")
            let expectedFocus=view.composedActiveCenterFixture
            view.update(state(style,9))
            var q=view.qualityDiagnostics;let duration=q["restDuration"] as! Double,recipe=q["restRecipe"] as! String
            let departureMs=q["restCaptureMs"] as! Double,departureLayers=q["restRetainedLayers"] as! Int
            recipes.insert(recipe)
            check(q["restHandoffActive"] as? Bool==true,"\(style): actual two-second boundary starts a finite handoff")
            check(duration>=0.4 && duration<=0.65,"\(style): authored handoff has a bounded moderate duration")
            check(q["presentedCueIndex"] as? Int == -1 && q["cueEndHold"] as? Bool==false,"\(style): animation never extends actual lyric timing")
            check((q[style.usesNativeScene ? "restNativeCaptures":"restBitmapCaptures"] as? Int)==1,"\(style): one outgoing bank uses its correct vector/raster path")
            if !style.usesNativeScene,let expectedFocus{check(hypot(expectedFocus.x-view.restHandoffFocusFixture.x,expectedFocus.y-view.restHandoffFocusFixture.y)<0.01,"\(style): motif anchors to the actual active word, not future/context text")}
            let prefix=String(format:"%02d",index)+"-"+recipe
            view.sampleRestHandoffFixture(elapsed:0)
            let atZero=view.renderTransitionSnapshot()!
            let captured=view.restOutgoingTypographySnapshotFixture()!
            save(currentTypography,output.appendingPathComponent(prefix+"-source.png"));save(captured,output.appendingPathComponent(prefix+"-captured.png"))
            // Compare the same-time typography presentation through the same
            // CA color-space path, not a settled full frame with live backdrop.
            let sourceAgreement=min(inkAgreement(captured,currentTypography,mask:captured),inkAgreement(currentTypography,captured,mask:currentTypography))
            let expectedZero=composite(currentTypography,over:view.renderTransitionSnapshot(includeHandoff:false)!)
            let departureAgreement=inkAgreement(expectedZero,atZero,mask:currentTypography)
            check(sourceAgreement>0.985,"\(style): symmetric same-time capture preserves glyph coordinates, color, opacity and clip (\(sourceAgreement))")
            check(departureAgreement>0.985,"\(style): departure t0 preserves the existing opaque glyph pixels (\(departureAgreement))")
            let rasterCount=q["recentRasterCount"] as! Int,captures=q["restCaptures"] as! Int
            for (phase,fraction) in [0.0,0.25,0.55,0.85].enumerated() {
                view.sampleRestHandoffFixture(elapsed:duration*fraction)
                let image=view.renderTransitionSnapshot()!;check(visible(image)>20,"\(style): composed phase\(phase) has actual content, no empty frame")
                save(image,output.appendingPathComponent(prefix+"-enter-\(phase).png"))
            }
            check(view.qualityDiagnostics["recentRasterCount"] as? Int==rasterCount && view.qualityDiagnostics["restCaptures"] as? Int==captures,"\(style): stepping compositor animation does not recapture/reraster glyphs")
            // Return before the outgoing word has retired: its bank must be
            // discarded rather than carried into the newly source-active cue.
            view.update(state(style,9.21));q=view.qualityDiagnostics
            check(q["restIncomingAlpha"] as? Double==1 && q["presentedCueIndex"] as? Int==3,"\(style): returning source word is fully visible immediately")
            check(q["restOutgoingIsMusic"] as? Bool==true && q["restToMusic"] as? Bool==false,"\(style): early return retains only notes, no old word ghost")
            check((q["restDuration"] as! Double)<=0.35,"\(style): notes retire promptly below returning text")
            let returnTarget=view.renderTransitionSnapshot(includeHandoff:false)!
            let returnGlyphs=view.currentTypographySnapshotFixture()!
            var agreement:[Double]=[]
            for (phase,elapsed) in [0.0,0.1,0.2].enumerated() {
                view.sampleRestHandoffFixture(elapsed:elapsed);let image=view.renderTransitionSnapshot()!
                let match=foregroundContribution(returnTarget,image,glyph:returnGlyphs);agreement.append(match)
                check(match>0.985,"\(style): returning foreground contribution is unobscured at\(elapsed)s (\(match))")
                save(image,output.appendingPathComponent(prefix+"-return-\(phase).png"))
            }
            view.sampleRestHandoffFixture(elapsed:0.36)
            check(view.qualityDiagnostics["restRetainedLayers"] as? Int==0 && view.qualityDiagnostics["restIncomingAlpha"] as? Double==1,"\(style): deadline releases retained banks/motifs and restores typography")
            rows.append(["style":style.rawValue,"recipe":recipe,"duration":duration,"native":style.usesNativeScene,"sourceAgreement":sourceAgreement,"oldFullFrameAgreement":opaqueAgreement(captured,endpoint),"departureAgreement":departureAgreement,"returnAgreement":agreement,"departureCaptureMs":departureMs,"returnCaptureMs":q["restCaptureMs"]!,"maxCaptureMs":q["restMaxCaptureMs"]!,"departureLayers":departureLayers,"returnLayers":q["restRetainedLayers"]!,"nativeBanks":q["restNativeCaptures"]!,"classicBanks":q["restBitmapCaptures"]!])
            view.setRenderingEnabled(false)
        }
        check(recipes.count==17,"All17 styles have distinct authored recipe IDs")
        // Lifecycle/appearance changes have priority over retained snapshots.
        for event in ["resize","viewport","hide","appearance","reduce","pause"] {
            let view=renderer();view.update(state(.spiderVerse,8.999));_ = view.renderDisplaySnapshot();view.update(state(.spiderVerse,9));view.sampleRestHandoffFixture(elapsed:0.1)
            switch event {
            case "resize": view.frame.size.width=800;view.layoutSubtreeIfNeeded()
            case "viewport": view.setPresentationViewport(CGRect(x:100,y:70,width:700,height:450))
            case "hide": view.setRenderingEnabled(false)
            case "appearance": var next=state(.spiderVerse,9.05);next.lightBackground=true;next.primary = .black;view.update(next)
            case "reduce": var next=state(.spiderVerse,9.05);next.animationIntensity=0;view.update(next)
            default: var next=state(.spiderVerse,9.05);next.playing=false;view.update(next)
            }
            check(view.qualityDiagnostics["restRetainedLayers"] as? Int==0,"\(event): finite rest scope releases retained layers")
            check(view.qualityDiagnostics["restIncomingAlpha"] as? Double==1,"\(event): typography opacity restores to1")
            view.setRenderingEnabled(false)
        }
        let reduced=renderer();reduced.update(state(.simple,8.999,0));_ = reduced.renderDisplaySnapshot();reduced.update(state(.simple,9,0))
        check(reduced.qualityDiagnostics["restReducedMotion"] as? Bool==true && (reduced.qualityDiagnostics["restDuration"] as! Double)<0.2,"Reduced Motion uses a short quiet dissolve")
        reduced.sampleRestHandoffFixture(elapsed:0.2);check(reduced.qualityDiagnostics["restRetainedLayers"] as? Int==0,"Reduced handoff finishes without a permanent clock");reduced.setRenderingEnabled(false)
        let reuse=renderer();reuse.update(state(.constellation,8.999));_ = reuse.renderDisplaySnapshot();reuse.update(state(.constellation,9));reuse.sampleRestHandoffFixture(elapsed:0.25)
        reuse.update(state(.visual,9.21));check(CATransform3DIsIdentity(reuse.restHandoffInkTransformFixture) && CATransform3DIsIdentity(reuse.restHandoffInkSublayerTransformFixture),"StarScatter retirement resets ornament transforms before another style reuses the helper");reuse.setRenderingEnabled(false)
        // At2× player rate the decorative wall-time phase differs from song
        // position. Symbol replacement must not jump it back to source time.
        let rate=renderer();rate.update(state(.constellation,6.01));_ = rate.renderDisplaySnapshot()
        let clock=ProcessInfo.processInfo.systemUptime
        for frame in 1...29 {rate.update(state(.constellation,6.01+Double(frame)*0.1));rate.sampleNativeMotionFixture(at:clock+Double(frame)*0.05)}
        rate.update(state(.constellation,8.999));let phase=rate.nativeMotionPhaseFixture
        rate.update(state(.constellation,9));check(abs(rate.nativeMotionPhaseFixture-phase)<0.025,"2× departure preserves the continuous decorative phase instead of jumping to song position")
        let beforeReturn=rate.nativeMotionPhaseFixture;rate.update(state(.constellation,9.21))
        check(abs(rate.nativeMotionPhaseFixture-beforeReturn)<0.025,"2× return preserves native background phase while the actual cue wins")
        rate.setRenderingEnabled(false)
        let report:[String:Any]=["passed":failures.isEmpty,"checks":checks,"failures":failures,"rows":rows,"scope":"Actual retained vector/Metal composed transitions; stepped finite compositor time, no physical FPS claim. Exact t0 uses symmetric ink masks (>16alpha), same-time CA presentation references, and matching-art compositing with2LSB RGB tolerance. Return checks actual glyph foreground contribution: at alpha A, any background can change premultiplied RGB by at most255-A, plus2LSB quantization. No opacity or agreement threshold is loosened to hide missing ink."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("\(failures.isEmpty ? "PASS":"FAIL") \(checks) rest handoff checks across17 styles; failures\(failures.count)");fflush(nil)
        precondition(failures.isEmpty,failures.prefix(3).joined(separator:"\n"))
    }
}

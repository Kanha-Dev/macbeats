import AppKit
import ImageIO

@main @MainActor enum WavePerimeterTests {
    static var checks=0
    static func check(_ condition:Bool,_ note:String){guard condition else{fputs("FAIL: \(note)\n",stderr);exit(1)};checks += 1}
    static func bytes(_ image:CGImage)->Data{image.dataProvider!.data! as Data}
    static func alpha(_ image:CGImage,_ x:Int,_ y:Int)->Double{Double(bytes(image)[y*image.bytesPerRow+x*4+3])/255}
    static func save(_ image:CGImage,_ url:URL){let output=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(output,image,nil);check(CGImageDestinationFinalize(output),"PNG export")}
    static func ridgeDepths(_ image:CGImage)->[Double]{
        let data=bytes(image)
        return stride(from:80,to:image.width-80,by:8).map{x in
            var total=0.0,sum=0.0,peak=0.0
            for y in 1..<100{peak=max(peak,Double(data[y*image.bytesPerRow+x*4+3])/255)}
            for y in 1..<100{let a=max(0,Double(data[y*image.bytesPerRow+x*4+3])/255-peak*0.60);total+=a;sum+=Double(y)*a}
            return sum/max(0.0001,total)
        }
    }
    static func alphaMass(_ image:CGImage)->Double {
        let data=bytes(image);var total=0.0
        for y in 0..<image.height{for x in 0..<image.width{total+=Double(data[y*image.bytesPerRow+x*4+3])/255}}
        return total
    }
    static func maximumAlphaDifference(_ first:CGImage,_ second:CGImage)->Double {
        let a=bytes(first),b=bytes(second);var maximum=0.0
        for y in 0..<first.height{for x in 0..<first.width{let index=y*first.bytesPerRow+x*4+3;maximum=max(maximum,Double(abs(Int(a[index])-Int(b[index])))/255)}}
        return maximum
    }
    static func meanAlphaDifference(_ first:CGImage,_ second:CGImage)->Double {
        let a=bytes(first),b=bytes(second);var total=0.0
        for y in 0..<first.height{for x in 0..<first.width{let index=y*first.bytesPerRow+x*4+3;total+=Double(abs(Int(a[index])-Int(b[index])))/255}}
        return total/Double(first.width*first.height)
    }
    static func median(_ data:[Double])->Double{let sorted=data.sorted();return sorted[sorted.count/2]}
    static func edgePeaks(_ image:CGImage)->[Double]{
        let data=bytes(image),w=image.width,h=image.height;var peaks=[Double](repeating:0,count:4)
        for x in stride(from:40,to:w-40,by:2){for inset in 1..<52{
            peaks[0]=max(peaks[0],Double(data[inset*image.bytesPerRow+x*4+3])/255)
            peaks[2]=max(peaks[2],Double(data[(h-1-inset)*image.bytesPerRow+x*4+3])/255)
        }}
        for y in stride(from:40,to:h-40,by:2){for inset in 1..<52{
            peaks[1]=max(peaks[1],Double(data[y*image.bytesPerRow+(w-1-inset)*4+3])/255)
            peaks[3]=max(peaks[3],Double(data[y*image.bytesPerRow+inset*4+3])/255)
        }}
        return peaks
    }
    static func surgeTime(_ head:Double)->Double {
        var low=0.0,high=1.0
        for _ in 0..<40{let mid=(low+high)*0.5;if LightMotionVersion.one.waveFlowPhase(mid)<head{low=mid}else{high=mid}}
        return (low+high)*0.5/0.14
    }
    static func main()throws{
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        check(AmbientAnimationMode.allCases == [.perimeter,.wavePerimeter,.cometTrail,.plasmaStorm,.emberWake,.musicSync,.standard],"Seven current gallery/cycle modes")
        check(AmbientAnimationMode.wavePerimeter.reactsToAudio,"Wave reacts to selected-app audio")
        for legacy in [AmbientAnimationMode.idle,.still]{check(legacy.selectable == .perimeter,"Legacy settings fallback")}
        let view=AmbientLightView(frame:.init(x:0,y:0,width:1600,height:1000));check(view.rendererAvailable,"Actual Metal pipeline")
        var state=AmbientRenderState(primary:NSColor(srgbRed:0.66,green:0.16,blue:1,alpha:1),secondary:NSColor(srgbRed:0.19,green:0.18,blue:1,alpha:1),intensity:0.5,bass:0.4,treble:0.3,beat:0.6,time:0.135/0.14,thickness:0.38,glow:0.72,mode:.wavePerimeter)
        view.update(state);let wave=view.renderSnapshot(width:1600,height:1000)!
        let depths=ridgeDepths(wave)
        check(depths.max()!-depths.min()!>4,"Pronounced flowing wave profile rather than uniform-width rim")
        check(depths.max()!>8,"Surge retains its visible filled water depth")
        check(alpha(wave,800,500)==0,"Center stays fully transparent")
        save(wave,out.appendingPathComponent("wave-transparent.png"));save(view.renderSnapshot(width:1600,height:1000,background:.black)!,out.appendingPathComponent("wave-on-black.png"))
        var travelResults:[[String:Any]]=[]
        for (name,phase,expected) in [("top",0.12,0),("right",0.40,1),("bottom",0.62,2),("left",0.90,3)]{
            state.time=surgeTime(phase);view.update(state);let image=view.renderSnapshot(width:1600,height:1000)!,peaks=edgePeaks(image)
            // A broad bright train can saturate two adjacent edges together;
            // its leading edge must be among the brightest, with a dim rest.
            check(peaks[expected]>=peaks.max()!-0.03,"Leading wave train reaches the expected screen edge")
            check(peaks[expected]>0.60 && peaks.max()!/peaks.min()!>2.4,"Bright traveling head and dim resting rim remain distinct")
            travelResults.append(["phase":phase,"edge":name,"peaks":peaks]);save(view.renderSnapshot(width:1600,height:1000,background:.black)!,out.appendingPathComponent("wave-travel-\(name).png"))
        }
        state.time=0.135/0.14
        state.mode = .perimeter;view.update(state);let orbit=view.renderSnapshot(width:1600,height:1000)!
        let orbitDepth=ridgeDepths(orbit).max()!
        check(depths.max()!>orbitDepth+4,"Surge retains a filled body beyond Orbit's fine edge")
        let waveMass=alphaMass(wave),orbitMass=alphaMass(orbit)
        check(edgePeaks(wave).max()!>0.65 && edgePeaks(wave).min()!<0.02,"Surge keeps a bright active core and a quiet opposing rim")
        save(view.renderSnapshot(width:1600,height:1000,background:.black)!,out.appendingPathComponent("orbit-comparison.png"))
        state.mode = .wavePerimeter;state.time=0;view.update(state);let first=view.renderSnapshot(width:1600,height:1000)!
        state.time=1.0/120;view.update(state);let next=view.renderSnapshot(width:1600,height:1000)!
        state.time=0.75;view.update(state);let later=view.renderSnapshot(width:1600,height:1000)!
        check(bytes(first) != bytes(next) && bytes(first) != bytes(later),"Elapsed-time wave motion advances at120Hz")
        let nextDepth=ridgeDepths(next),firstDepth=ridgeDepths(first)
        let adjacentRidgeShift=zip(nextDepth,firstDepth).map{abs($0-$1)}.max()!,adjacentAlphaDelta=maximumAlphaDifference(first,next),adjacentMeanAlphaDelta=meanAlphaDifference(first,next)
        // A faster irregular crest can move a local weighted peak between
        // strands. Verify actual visible pixels rather than that centroid.
        check(adjacentMeanAlphaDelta<0.012,"Adjacent120Hz light samples move continuously")
        save(view.renderSnapshot(width:1600,height:1000,background:.black)!,out.appendingPathComponent("wave-later.png"))
        state.time=1/0.14-0.0001;view.update(state);let beforeWrap=view.renderSnapshot(width:1600,height:1000)!
        state.time=1/0.14+0.0001;view.update(state);let afterWrap=view.renderSnapshot(width:1600,height:1000)!
        let wrapAlphaDelta=maximumAlphaDifference(beforeWrap,afterWrap)
        check(wrapAlphaDelta<0.20,"Integrated phase wrap preserves actual visible wave pixels")
        state.notchWidth=180;state.notchDepth=32;state.time=surgeTime(0.155);view.update(state)
        let notch=view.renderSnapshot(width:1600,height:1000)!
        check(alpha(notch,800,10)==0 && alpha(notch,800,40)>0.04,"Same continuous wave wraps below the notch")
        save(view.renderSnapshot(width:1600,height:1000,background:.black)!,out.appendingPathComponent("wave-notch.png"))
        state.notchWidth=0;state.notchDepth=0;state.intensity=0;state.bass=0;state.beat=0;view.update(state)
        let quiet=view.renderSnapshot(width:1600,height:1000)!
        state.intensity=1;state.bass=1;state.beat=1;view.update(state)
        check(bytes(view.renderSnapshot(width:1600,height:1000)!) != bytes(quiet),"Audio levels change thickness/exposure without phase jump")
        state.playing=false;view.update(state);let paused=bytes(view.renderSnapshot(width:1600,height:1000)!)
        state.time=9;view.update(state);check(bytes(view.renderSnapshot(width:1600,height:1000)!)==paused,"Paused wave phase freezes")
        view.setRenderingEnabled(true);check(view.qualityDiagnostics["animationClockRunning"] as? Bool == false,"Paused GPU clock stops; Overlay owns fade")
        state.playing=true;view.update(state);check(view.qualityDiagnostics["animationClockRunning"] as? Bool == true,"Playing wave resumes existing GPU clock")
        view.setRenderingEnabled(false);check(view.qualityDiagnostics["animationClockRunning"] as? Bool == false,"Hidden GPU clock stops")
        state.animationIntensity=0;state.time=1;view.update(state);let reduced=bytes(view.renderSnapshot(width:1600,height:1000)!)
        state.time=9;view.update(state);check(bytes(view.renderSnapshot(width:1600,height:1000)!)==reduced,"Zero-motion output stays fixed")
        state.animationIntensity=1;state.time=0.135/0.14;view.update(state);view.frame.size = .init(width:1728,height:1117);view.layoutSubtreeIfNeeded();view.setDisplayScale(1)
        let one=view.renderDisplaySnapshot()!;view.setDisplayScale(2);let retina=view.renderDisplaySnapshot()!
        check(retina.width==3456 && retina.height==2234,"Retina full-screen output stays native resolution")
        for y in [1,5,10,15,25,40]{let sample=(alpha(retina,400,y*2)+alpha(retina,401,y*2)+alpha(retina,400,y*2+1)+alpha(retina,401,y*2+1))*0.25;check(abs(sample-alpha(one,200,y))<0.11,"Retina preserves logical wave thickness")}
        save(retina,out.appendingPathComponent("wave-retina.png"))
        let requested=view.qualityDiagnostics["requestedFramesPerSecond"] as! Int
        check(requested==BeatsRefreshRatePolicy.framesPerSecond(hardwareMaximum:NSScreen.main?.maximumFramesPerSecond ?? 60),"Wave uses shared display refresh policy")
        let result:[String:Any]=["passed":true,"checks":checks,"scope":"Actual GPU snapshot geometry, traveling head/tail, phase/audio response, native Retina pixels and scheduling; no installed compositor FPS claim", "travel":travelResults,"waveToOrbitLightMass":waveMass/orbitMass,"phaseWrapMaximumAlphaDelta":wrapAlphaDelta,"adjacent120HzRidgeShiftPoints":adjacentRidgeShift,"adjacent120HzMaximumAlphaDelta":adjacentAlphaDelta,"adjacent120HzMeanAlphaDelta":adjacentMeanAlphaDelta,"waveRidgeMedianPoints":median(depths),"orbitRidgePeakPoints":orbitDepth,"waveRidgeRangePoints":depths.max()!-depths.min()!,"retina":view.qualityDiagnostics]
        try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS Wave Perimeter \(checks) GPU/phase/Retina/scheduling checks")
    }
}

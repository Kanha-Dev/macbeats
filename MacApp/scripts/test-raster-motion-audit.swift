import AppKit
import QuartzCore

@MainActor enum RasterAuditTiming {
    static var didFrame: ((NSView,Double,Double)->Void)?
}

@main @MainActor enum RasterMotionAudit {
    struct Pose:Equatable {
        var index:Int;var center:CGPoint;var font:CGFloat;var alpha:CGFloat;var expiry:Double?
    }
    static var checks=0
    static var currentCase=""
    static func check(_ value:Bool,_ note:String){
        if !value {FileHandle.standardError.write(Data("FAIL [\(currentCase)] \(note)\n".utf8))}
        precondition(value,note);checks += 1
    }
    static func field(_ object:Any,_ name:String)->Any?{Mirror(reflecting:object).children.first{$0.label==name}?.value}
    static func value(_ object:Any,_ name:String)->Any?{guard let raw=field(object,name) else{return nil};let m=Mirror(reflecting:raw);return m.displayStyle == .optional ? m.children.first?.value:raw}
    static func poses(_ object:Any,_ name:String="lastComposedLayouts")->[Pose]{
        guard let source=value(object,name) else{return []}
        return Mirror(reflecting:source).children.map { child in
            let word=child.value
            return Pose(index:field(word,"index") as! Int,center:field(word,"center") as! CGPoint,font:field(word,"fontSize") as! CGFloat,alpha:field(word,"alpha") as! CGFloat,expiry:value(word,"expiresAt") as? Double)
        }
    }
    static let styles:[LyricVisualStyle]=[.ship,.fisheyeVisual,.visual]
    static let text="we carry your heart through every silver night and find a place to shine together again"
    static func words()->[RenderedWord]{text.split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}}
    static func configure(_ renderer:LyricRendererView,expanded:Bool){
        renderer.setDisplayScale(2)
        let canvas=renderer.bounds
        if expanded {
            let safe=CGRect(x:24,y:24,width:canvas.width-48,height:canvas.height*0.63)
            renderer.setPresentationViewport(safe,expandedContext:true,focusReference:.init(canvas:canvas,ordinary:canvas,preferred:canvas,safe:safe,progress:1))
        } else {renderer.setPresentationViewport(nil,expandedContext:false)}
        renderer.setRenderingEnabled(true)
    }
    static func functional(style:LyricVisualStyle,expanded:Bool,stage:Int)throws->[String:Any]{
        currentCase="\(style.rawValue), expanded=\(expanded), stage=\(stage)"
        let renderer=LyricRendererView(frame:.init(x:0,y:0,width:1728,height:1117));renderer.setExternalFrameDriving(true);configure(renderer,expanded:expanded)
        defer{renderer.setRenderingEnabled(false)}
        var state=LyricRenderState(words:words(),activeIndex:stage==2 ? 1:3,progress:0.35,style:style,playing:true,typographyReferenceSize:renderer.bounds.size,expandedContext:expanded)
        renderer.update(state)
        let readbackBegan=ProcessInfo.processInfo.systemUptime
        check(renderer.renderDisplaySnapshot() != nil,"Full-resolution initial raster")
        let readbackMilliseconds=(ProcessInfo.processInfo.systemUptime-readbackBegan)*1000
        let before=poses(renderer)
        check(!before.isEmpty,"Actual composed word layout exists")
        state.activeIndex += 1
        let firstPaintBegan=ProcessInfo.processInfo.systemUptime
        renderer.update(state)
        let firstPaintMilliseconds=(ProcessInfo.processInfo.systemUptime-firstPaintBegan)*1000
        let captured=poses(renderer,"transitionSourceLayouts")
        check(captured==before,"Retarget captures the exact currently composed pose at t0")
        // External update already composes the actual display raster. Read its
        // endpoint now: an additional GPU readback advances the animation again
        // and changes the time being measured. Snapshot only before/after the
        // retarget sequence, keeping the intended 35ms source cadence intact.
        let after=poses(renderer)
        var maxPosition=0.0,maxAlpha=0.0
        for old in before {
            guard let new=after.first(where:{$0.index==old.index}) else {continue}
            maxPosition=max(maxPosition,Double(hypot(new.center.x-old.center.x,new.center.y-old.center.y)/max(1,old.font)))
            maxAlpha=max(maxAlpha,Double(abs(new.alpha-old.alpha)))
        }
        check(maxPosition<0.14 && maxAlpha<0.20,"First actual raster stays close to the captured endpoint: position=\(maxPosition)font, alpha=\(maxAlpha)")
        var deadlines:[Int:Double]=[:],reusedDeadlines=0,maximumRetained=after.count
        var retargetIntervals:[Double]=[],previousRetarget=firstPaintBegan
        for _ in 0..<6 {
            Thread.sleep(forTimeInterval:0.035)
            let retargetUptime=ProcessInfo.processInfo.systemUptime
            retargetIntervals.append((retargetUptime-previousRetarget)*1000);previousRetarget=retargetUptime
            state.activeIndex += 1;renderer.update(state)
            let current=poses(renderer);maximumRetained=max(maximumRetained,current.count)
            for item in current {
                guard let expiry=item.expiry else{continue}
                if let previous=deadlines[item.index]{check(abs(previous-expiry)<1e-8,"Interrupted outgoing word retains its original expiry");reusedDeadlines += 1}
                else{deadlines[item.index]=expiry}
            }
        }
        check(reusedDeadlines>0,"Rapid words exercise preserved outgoing deadlines: reused=\(reusedDeadlines), maximumRetained=\(maximumRetained)")
        Thread.sleep(forTimeInterval:0.28)
        check(renderer.renderDisplaySnapshot() != nil,"Actual final Retina raster exists")
        check(value(renderer,"priorState")==nil && value(renderer,"transitionSourceLayouts")==nil,"Completed transition retires outgoing state")
        let settled=poses(renderer)
        check(settled.allSatisfy{$0.expiry==nil} && settled.count<=3,"Retired outgoing words leave only the current composition")
        let q=renderer.qualityDiagnostics
        check(q["rasterWidth"] as? Int == q["targetSourceWidth"] as? Int && q["drawableWidth"] as? Int == 3456,"Retina/oversampling target remains intact")
        return["style":style.rawValue,"expanded":expanded,"stage":stage,"sourceCaptureExactlyEqual":captured==before,"firstRasterMaximumPositionDeltaInFontSizes":maxPosition,"firstRasterMaximumAlphaDelta":maxAlpha,"reusedOutgoingDeadlineChecks":reusedDeadlines,"maximumRetainedWords":maximumRetained,"settledRetainedWords":settled.count,"initialSnapshotReadbackMs":readbackMilliseconds,"firstPaintMs":firstPaintMilliseconds,"retargetIntervalsMs":retargetIntervals]
    }
    static func percentile(_ samples:[Double],_ p:Double)->Double{let sorted=samples.sorted();return sorted.isEmpty ? 0:sorted[min(sorted.count-1,Int(Double(sorted.count)*p))]}
    static func timing(style:LyricVisualStyle,expanded:Bool)->[[String:Any]]{
        let renderer=LyricRendererView(frame:.init(x:0,y:0,width:1728,height:1117));configure(renderer,expanded:expanded)
        if let screen=NSScreen.main{renderer.setRenderingScreen(screen)}
        let cueDuration=0.14,started=ProcessInfo.processInfo.systemUptime
        var state=LyricRenderState(words:words(),activeIndex:0,progress:0,style:style,playing:true,typographyReferenceSize:renderer.bounds.size,expandedContext:expanded)
        state.visualStarts=state.words.indices.map{Double($0)*cueDuration};state.visualEnds=state.words.indices.map{Double($0+1)*cueDuration}
        state.visualSampledUptime=started;state.visualPosition=0
        renderer.update(state)
        RunLoop.main.run(until:Date().addingTimeInterval(0.32))
        var all:[Double]=[],word:[Double]=[],line:[Double]=[]
        var previous = renderer.frozenPresentedState.activeIndex
        RasterAuditTiming.didFrame={view,cost,uptime in
            guard view === renderer else{return}
            all.append(cost)
            let index=renderer.frozenPresentedState.activeIndex
            guard index>=0 else{return}
            if index != previous {
                if index/4 != previous/4{line.append(cost)}else{word.append(cost)}
            }
            previous=index
        }
        RunLoop.main.run(until:Date().addingTimeInterval(1.60))
        RasterAuditTiming.didFrame=nil
        let q=renderer.qualityDiagnostics,clock=q["frameClock"] as! [String:Any]
        check(all.count>20 && !word.isEmpty && !line.isEmpty,"Actual display callbacks cross word and line boundaries")
        check((q["visualCueAdvances"] as? Int ?? 0)>4,"The renderer advances its actual immutable cue timeline")
        renderer.setRenderingEnabled(false)
        check((renderer.qualityDiagnostics["frameClock"] as! [String:Any])["running"] as? Bool == false,"Hidden renderer retires its display callback")
        return [(2,word),(3,line)].map{stage,events in
            ["style":style.rawValue,"expanded":expanded,"stage":stage,"observedBoundaryCallbacks":events.count,"boundaryCallbackP95Ms":percentile(events,0.95),"boundaryCallbackMaxMs":events.max() ?? 0,"allFrameCallbackCount":all.count,"allFrameCallbackP95Ms":percentile(all,0.95),"allFrameCallbackMaxMs":all.max() ?? 0,"nativeClock":clock,"rasterWidth":q["rasterWidth"]!,"rasterHeight":q["rasterHeight"]!,"sourcePollingUpdates":1,"CPUOnly":true]
        }
    }
    static func main()throws{
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let onlyTiming=CommandLine.arguments.contains("--timing-only"),onlyFunctional=CommandLine.arguments.contains("--functional-only")
        var functionalRows:[[String:Any]]=[],timingRows:[[String:Any]]=[]
        for style in styles{for expanded in [false,true]{
            if !onlyTiming{for stage in [2,3]{functionalRows.append(try functional(style:style,expanded:expanded,stage:stage))}}
            if !onlyFunctional{timingRows += timing(style:style,expanded:expanded)}
        }}
        let report:[String:Any]=["passed":true,"checks":checks,"functionalRows":functionalRows,"timingRows":timingRows,"scope":"Three actual raster controls, normal and expanded viewport; exact source endpoint capture, actual initial raster geometry/alpha, original outgoing deadlines and retirement. Timing uses real NSScreen callbacks, CPU callback cost before fixture observer, one immutable source anchor. Full Retina/oversampling retained; no visible windows, user settings or compositor FPS claim."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
        print("PASS raster motion audit: \(checks) checks, \(functionalRows.count) continuity rows, \(timingRows.count) actual-clock stage rows")
    }
}

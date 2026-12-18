import AppKit

@main @MainActor enum NarutoLineMotionTests {
 static var checks=0
 static func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
 static let canvas=NSRect(x:0,y:0,width:1728,height:1117)
 static let ordinary=NSRect(x:172.8,y:154.95600993377485,width:1382.4,height:944.4637230960266)
 static let safe=NSRect(x:24,y:24,width:1680,height:703)
 static func view(_ mode:Bool)->ConstellationRendererView {
  let view=ConstellationRendererView(frame:canvas);view.setDisplayScale(2);view.setRenderingEnabled(true)
  view.setPresentationViewport(mode ? safe:ordinary,focusReference:mode ? LyricFocusReference(canvas:canvas,ordinary:ordinary,preferred:ordinary,safe:safe,progress:1):nil);return view
 }
 static func main() throws {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
  let lines=["Under the electric skyline we keep running through the rain until the morning remembers our names", "Every heartbeat carries another story over mountains and oceans while the city is slowly waking", "When everything around us changes we keep the promises that brought us here together tonight"]
  var words:[RenderedWord]=[];for (line,text) in lines.enumerated(){words += text.split(separator:" ").map{RenderedWord(text:String($0),lineID:line)}}
  let next=lines[0].split(separator:" ").count,last=next-1
  var reports:[[String:Any]]=[]
  for mode in [false,true] {var settling:[Double]=[]
   for rate in [60,120] {
    let scene=view(mode),reference=view(mode)
    var state=LyricRenderState(words:words,activeIndex:last,progress:0.9,style:.shinobi,playing:true,typographyReferenceSize:canvas.size,expandedContext:mode)
    scene.update(state);scene.sampleFixtureFrame(delta:0,settled:true,time:0)
    let start=scene.nodePresentation[next]!.position
    state.activeIndex=next;state.progress=0.05;scene.update(state)
    check(scene.nodePresentation[next]!.position==start,"Next line preserves retained position before its first frame")
    reference.update(state);reference.sampleFixtureFrame(delta:0,settled:true,time:0);let target=reference.nodePresentation[next]!.position
    var elapsed95=0.0,lastPoint=start,maxTravel=0.0,samples:[[String:Double]]=[]
    for frame in 1...(rate*2) {
     scene.sampleFixtureFrame(delta:1/Double(rate),settled:false,time:Double(frame)/Double(rate));let point=scene.nodePresentation[next]!.position
     check(point.x.isFinite && point.y.isFinite,"Retained spring coordinates remain finite")
     let remaining=abs(point.y-target.y)/max(1,abs(start.y-target.y));if elapsed95==0 && remaining<=0.05{elapsed95=Double(frame)/Double(rate)}
     maxTravel=max(maxTravel,hypot(point.x-lastPoint.x,point.y-lastPoint.y));lastPoint=point
     samples.append(["seconds":Double(frame)/Double(rate),"x":point.x,"y":point.y,"remainingFraction":remaining])
    }
    check(elapsed95>0 && elapsed95<0.35,"Naruto next-line travel settles within350ms")
    check(maxTravel<canvas.height*0.04,"No discontinuous large frame displacement during line travel")
    settling.append(elapsed95)
    // Reversal updates retain position, and the integrator retains its velocity.
    scene.update(state);scene.sampleFixtureFrame(delta:0,settled:true,time:0)
    state.activeIndex=last;scene.update(state)
    for frame in 1...(rate/8){scene.sampleFixtureFrame(delta:1/Double(rate),settled:false,time:Double(frame)/Double(rate))}
    let before=scene.nodePresentation[next]!.position
    state.activeIndex=next;scene.update(state)
    check(scene.nodePresentation[next]!.position==before,"Mid-flight line reversal cannot jump retained coordinates")
    scene.sampleFixtureFrame(delta:1/Double(rate),settled:false,time:0.15)
    let after=scene.nodePresentation[next]!.position
    check(hypot(after.x-before.x,after.y-before.y)<canvas.height*0.04,"Reversal continues through a bounded physical frame")
    // Tiny timestamp gaps should reuse shaped glyphs while changing only rest targets.
    state.isLyricRest=true;scene.update(state);scene.sampleFixtureFrame(delta:0,settled:true,time:0.2)
    state.isLyricRest=false;scene.update(state);scene.sampleFixtureFrame(delta:0,settled:true,time:0.3)
    let initialBuilds=scene.sceneDiagnostics["glyphPathBuilds"] as! Int
    for tick in 0..<20 {state.isLyricRest=tick%2==0;scene.update(state);scene.sampleFixtureFrame(delta:1/Double(rate),settled:false,time:0.4+Double(tick)/Double(rate))}
    check(scene.sceneDiagnostics["glyphPathBuilds"] as! Int==initialBuilds,"Short rest/resume toggles reuse existing exact glyph shapes")
    reports.append(["mode":mode,"rate":rate,"settle95Seconds":elapsed95,"maximumFrameTravelPoints":maxTravel,"samples":samples]);scene.setRenderingEnabled(false);reference.setRenderingEnabled(false)
   }
   check(abs(settling[0]-settling[1])<=1/60.0,"Naruto line motion has equivalent elapsed-time behavior at60and120Hz")
  }
  let report:[String:Any]=["passed":true,"checks":checks,"rows":reports,"windowsPresented":false,"productionPreferencesChanged":false,"scope":"Actual deterministic native retained-layer integration; no compositor FPS claim."]
  try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"));print("PASS Naruto next-line motion: \(checks) checks")
 }
}

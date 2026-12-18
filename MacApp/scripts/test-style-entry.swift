import AppKit
import QuartzCore

/// The outgoing scene supplies the dissolve. Incoming typography must already
/// have a coherent pose rather than running a second origin-to-layout entrance.
@main @MainActor enum StyleEntryTests {
 static var checks=0
 static func check(_ condition:Bool,_ message:String){checks+=1;precondition(condition,message)}
 static func main() throws {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
  let canvas=CGRect(x:0,y:0,width:1728,height:1117),ordinary=CGRect(x:172.8,y:154.956,width:1382.4,height:944.464)
  let words="When the lights are burning brighter every little moment keeps on moving through the quiet city We can find another rhythm let the evening turn to gold".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/7)}
  var reports:[[String:Any]]=[]
  for mode in [false,true] {
   let safe=mode ? CGRect(x:24,y:24,width:1680,height:703):ordinary
   for style in LyricVisualStyle.allCases {
    let renderer=LyricRendererView(frame:canvas);renderer.setExternalFrameDriving(true);renderer.setDisplayScale(2);renderer.setRenderingEnabled(true)
    renderer.setPresentationViewport(safe,expandedContext:mode,focusReference:mode ? LyricFocusReference(canvas:canvas,ordinary:ordinary,preferred:ordinary,safe:safe,progress:1):nil)
    var state=LyricRenderState(words:words,activeIndex:10,progress:0.45,style:style == .constellation ? .simple:.constellation,playing:true,typographyReferenceSize:canvas.size,expandedContext:mode)
    renderer.update(state);state.style=style;renderer.update(state)
    let quality=renderer.qualityDiagnostics
    check(quality["styleHandoffActive"] as? Bool == true,"Every style retains the outgoing scene during entry")
    check((quality["styleIncomingAlpha"] as! Double)<0.03 && (quality["styleOutgoingAlpha"] as! Double)>0.97,"Every style starts behind the existing scene without an opacity pop")
    var maximumSettleDistance=0.0
    if style.usesNativeScene {
     let native=renderer.subviews.compactMap{$0 as? ConstellationRendererView}.first!
     let before=native.nodePresentation
     let phase=Mirror(reflecting:native).children.first{$0.label=="phase"}!.value as! Double
     native.sampleFixtureFrame(delta:0,settled:true,time:phase)
     let after=native.nodePresentation
     check(!before.isEmpty,"Incoming native typography exists at the beginning of its dissolve")
     for (index,pose) in before {
      if let final=after[index] {maximumSettleDistance=max(maximumSettleDistance,hypot(pose.position.x-final.position.x,pose.position.y-final.position.y))}
     }
     check(maximumSettleDistance<0.01,"Incoming style begins at its coherent live pose rather than springing from a creation origin")
     check(native.sceneDiagnostics["ownedClockRunning"] as? Bool == false,"Incoming typography cannot launch a second independent display clock")
    } else {
     let scale:CGFloat=style == .fisheyeVisual ? 2.7:style == .ship ? 2.24:2
     let size=LyricRenderQuality.pixelSize(bounds:canvas.size,scale:scale)
     check(quality["rasterWidth"] as? Int == Int(size.width) && quality["rasterHeight"] as? Int == Int(size.height),"Classic incoming styles preserve their full native-resolution source")
    }
    reports.append(["style":style.rawValue,"mode":mode,"maximumIncomingSettleDistancePoints":maximumSettleDistance,"quality":quality])
    renderer.setRenderingEnabled(false)
   }
  }
  let report:[String:Any]=["passed":true,"checks":checks,"styles":17,"surfaces":2,"rows":reports,"windowsPresented":false,"preferencesChanged":false,"scope":"Actual incoming retained-layer positions and start opacity, with full-resolution raster controls. Handoff continuity regression, not compositor FPS."]
  try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"));print("PASS style entry: \(checks) checks across all17styles and both surfaces")
 }
}

import AppKit

@main @MainActor enum NativeWordMotionTests {
 static var checks=0
 static func check(_ value:Bool,_ message:String){checks+=1;if !value {fputs("FAIL: \(message)\n",stderr);fflush(stderr);exit(1)}}
 static let canvas=NSRect(x:0,y:0,width:1728,height:1117),ordinary=NSRect(x:172.8,y:154.95600993377485,width:1382.4,height:944.4637230960266),safe=NSRect(x:24,y:24,width:1680,height:703)
 static func view(_ mode:Bool)->ConstellationRendererView{
  let scene=ConstellationRendererView(frame:canvas);scene.setDisplayScale(2);scene.setRenderingEnabled(true)
  scene.setPresentationViewport(mode ? safe:ordinary,focusReference:mode ? LyricFocusReference(canvas:canvas,ordinary:ordinary,preferred:ordinary,safe:safe,progress:1):nil);return scene
 }
 static func ink(_ scene:ConstellationRendererView,index:Int)->[Double]{
  let layers=scene.fixtureGlyphLayers()[index]!.sublayers ?? []
  let shape=layers.compactMap{$0 as? CAShapeLayer}.first{$0.fillColor != nil && $0.path != nil}!
  let color=NSColor(cgColor:shape.fillColor!)!.usingColorSpace(.sRGB)!
  return [Double(color.redComponent),Double(color.greenComponent),Double(color.blueComponent)]
 }
 static func distance(_ a:[Double],_ b:[Double])->Double{sqrt(zip(a,b).reduce(0){$0+pow($1.0-$1.1,2)})}
 static func main() throws {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
  let words=["everything","remember","morning","unforgettable","together","tonight"].map{RenderedWord(text:$0,lineID:0)}
  var rows:[[String:Any]]=[]
  for style in LyricVisualStyle.allCases.filter(\.usesNativeScene){for mode in [false,true]{
   print("CHECK \(style.rawValue) \(mode)");fflush(stdout)
   let scene=view(mode)
   var state=LyricRenderState(words:words,activeIndex:0,progress:0.99,style:style,primary:NSColor(srgbRed:0.35,green:0.15,blue:0.05,alpha:1),highlight:NSColor(srgbRed:0.95,green:0.4,blue:0.08,alpha:1),playing:true,typographyReferenceSize:canvas.size,expandedContext:mode)
   scene.update(state);scene.sampleFixtureFrame(delta:0,settled:true,time:0)
   let before=scene.fixtureGlyphLayers()[0]?.sublayers?.map{$0.position} ?? []
   state.activeIndex=1;state.progress=0;scene.update(state)
   // A new Spotlight node exists before the next native paint. It must not
   // flash with default layer opacity1 at its unintegrated origin.
   if style == .spotlight{check(scene.fixtureGlyphLayers()[1]!.opacity==0,"New Spotlight glyph starts hidden until its first integrated frame")}
   scene.sampleFixtureFrame(delta:1/120,settled:false,time:1/120)
   let beforeLayout=scene.nodePresentation.mapValues{$0.position}
   scene.layout()
   let afterLayout=scene.nodePresentation.mapValues{$0.position}
   check(beforeLayout==afterLayout,"Unchanged AppKit layout cannot settle or snap active native motion")
   let after=scene.fixtureGlyphLayers()[0]?.sublayers?.map{$0.position} ?? []
   let outgoingJump=zip(before,after).map{hypot($0.x-$1.x,$0.y-$1.y)}.max() ?? 0
   if style == .punkRocker{check(outgoingJump<0.05,"Outgoing punk letters cannot restart from the new word's progress")}
   if [.punkRocker,.divideInk].contains(style){check(scene.sceneDiagnostics["glyphPathBuilds"] as! Int==0,"Letter scenes must not construct hidden compound word outlines")}
   var ink90=0.0,paint90=0.0
   if style == .shinobi || style == .divideInk {
    state.activeIndex=0;state.progress=0.99;scene.update(state);scene.sampleFixtureFrame(delta:0,settled:true,time:0)
    let start=style == .shinobi ? ink(scene,index:1):[]
    let reference=view(mode);state.activeIndex=1;state.progress=0.01;reference.update(state);reference.sampleFixtureFrame(delta:0,settled:true,time:0)
    let target=style == .shinobi ? ink(reference,index:1):[]
    scene.update(state)
    for frame in 1...60 {
     scene.sampleFixtureFrame(delta:1/120,settled:false,time:Double(frame)/120)
     if style == .shinobi && ink90==0 && distance(ink(scene,index:1),target)<=distance(start,target)*0.1 {ink90=Double(frame)/120}
     if style == .divideInk && paint90==0 {let word=(scene.sceneDiagnostics["wordLayers"] as! [[String:Any]]).first{$0["index"] as! Int==1}!;if (word["paintOpacity"] as! NSNumber).doubleValue>=0.9{paint90=Double(frame)/120}}
    }
    if style == .shinobi{check(ink90>0 && ink90<0.15,"Naruto active ink responds within the cue rather than following slow layout smoothing")}
    if style == .divideInk{check(paint90>0 && paint90<=0.105,"Visible paint follows the fast cue envelope")}
    reference.setRenderingEnabled(false)
   }
   if [.blueLock,.alchemy].contains(style){
    state.activeIndex=0;state.progress=0.12;scene.update(state);scene.sampleFixtureFrame(delta:0,settled:true,time:0)
    let old=(scene.sceneDiagnostics["blueHeroSlots"] as! [[String:Any]]).first{$0["role"] as! String=="current"}!["scale"] as! NSNumber
    state.activeIndex=1;state.progress=0;scene.update(state);scene.sampleFixtureFrame(delta:1/120,settled:false,time:1/120)
    let outgoing=(scene.sceneDiagnostics["blueHeroSlots"] as! [[String:Any]]).first{$0["role"] as! String=="outgoing"}!["scale"] as! NSNumber
    check(abs(old.doubleValue-outgoing.doubleValue)<0.00001,"Outgoing hero keeps its own effect phase during crossfade")
   }
   // Same/reversed timestamps must not invent1msphysics steps or rewind time.
   scene.setExternalFrameDriving(true);let t=ProcessInfo.processInfo.systemUptime+0.01;scene.sampleExternalFrame(at:t)
   let count=scene.sceneDiagnostics["externalFrames"] as! Int
   scene.sampleExternalFrame(at:t);scene.sampleExternalFrame(at:t-0.001)
   check(scene.sceneDiagnostics["externalFrames"] as! Int==count,"Duplicate and reversed external timestamps do not advance physics")
   state.activeIndex=2;state.progress=0.2;scene.update(state);scene.sampleExternalFrame(at:t+0.00025)
   check(abs((scene.sceneDiagnostics["lastFrameDelta"] as! Double)-0.00025)<0.000002,"Submillisecond external elapsed time is preserved across a cue update")
   check(!(scene.sceneDiagnostics["ownedClockRunning"] as! Bool),"Externally driven native scene owns no active second link")
   rows.append(["style":style.rawValue,"mode":mode,"outgoingGlyphLocalJumpPoints":outgoingJump,"ink90Seconds":ink90,"paint90Seconds":paint90]);scene.setRenderingEnabled(false)
  }}
  let result:[String:Any]=["passed":true,"checks":checks,"rows":rows,"windowsPresented":false,"productionPreferencesChanged":false]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"));print("PASS native word continuity and cue response: \(checks) checks")
 }
}

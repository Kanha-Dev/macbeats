import AppKit
import ImageIO

@main @MainActor enum NativeLyricRestTests {
 static var checks=0
 static func check(_ value:Bool,_ message:String){checks+=1;if !value {print("FAIL: "+message);fflush(nil);fatalError(message)}}
 static let canvas=NSRect(x:0,y:0,width:1728,height:1117)
 static let ordinary=NSRect(x:172.8,y:154.95600993377485,width:1382.4,height:944.4637230960266)
 static let safe=NSRect(x:24,y:24,width:1680,height:703)
 static func renderer(_ mode:Bool)->ConstellationRendererView {
  let view=ConstellationRendererView(frame:canvas);view.setDisplayScale(2);view.setRenderingEnabled(true)
  view.setPresentationViewport(mode ? safe:ordinary,focusReference:mode ? LyricFocusReference(canvas:canvas,ordinary:ordinary,preferred:ordinary,safe:safe,progress:1):nil)
  return view
 }
 static func settle(_ view:ConstellationRendererView,_ state:LyricRenderState){view.update(state);view.sampleFixtureFrame(delta:0,settled:true,time:0)}
 static func glyphCoverage(_ view:ConstellationRendererView)->[Int:Int] {
  view.fixtureGlyphLayers().mapValues { glyph in
   let context=CGContext(data:nil,width:512,height:256,bitsPerComponent:8,bytesPerRow:512*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
   context.translateBy(x:256,y:128);glyph.render(in:context)
   let bytes=context.data!.assumingMemoryBound(to:UInt8.self)
   return stride(from:3,to:512*256*4,by:4).reduce(0){$0+(bytes[$1]>8 ? 1:0)}
  }
 }
 static func main() throws {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
  let lines=["Every little memory keeps the morning bright while we travel together", "Another open road is waiting for the rhythm of tomorrow"]
  var words:[RenderedWord]=[];for (line,text)in lines.enumerated(){words += text.split(separator:" ").map{RenderedWord(text:String($0),lineID:line)}}
  let anchor=lines[0].split(separator:" ").count-1
  var report:[[String:Any]]=[]
  for style in LyricVisualStyle.allCases.filter(\.usesNativeScene) {for mode in [false,true] {
   let view=renderer(mode)
   let template=LyricRenderState(words:words,activeIndex:anchor,style:style,playing:true,typographyReferenceSize:canvas.size,expandedContext:mode)
   let endpoint=template.presentingTimedLyrics(at:6.999999,anchor:anchor,start:6,end:7)
   settle(view,endpoint)
   let before=view.nodePresentation.mapValues{ $0.position },beforeCoverage=glyphCoverage(view)
   let beforeDiagnostic=view.sceneDiagnostics,expected=beforeDiagnostic["selectedIndexes"] as! [Int]
   let held=template.presentingTimedLyrics(at:7.5,anchor:anchor,start:6,end:7)
   check(held.isCueEndHold && held.hasPresentedCue && !held.hasActiveCue && !held.isLyricRest && held.progress==1,"\(style): end hold keeps presentation while source cue is finished")
   view.update(held)
   let after=view.nodePresentation.mapValues{ $0.position }
   for (i,p) in before where after[i] != nil {check(after[i]!.x==p.x && after[i]!.y==p.y,"\(style): entering hold cannot jump the retained word positions")}
   view.sampleFixtureFrame(delta:0,settled:true,time:0)
   let diagnostic=view.sceneDiagnostics,coverage=glyphCoverage(view),heldPositions=view.nodePresentation
   check((diagnostic["selectedIndexes"] as! [Int])==expected,"\(style): hold keeps exactly the active layout selection without sentence repacking")
   for (i,p) in before where heldPositions[i] != nil {check(hypot(heldPositions[i]!.position.x-p.x,heldPositions[i]!.position.y-p.y)<0.05,"\(style): endpoint geometry stays unchanged after settling the hold")}
   check(coverage.keys.sorted()==beforeCoverage.keys.sorted(),"\(style): exact existing glyph layers remain retained")
   for (i,pixels) in beforeCoverage where pixels>2 {check((coverage[i] ?? 0)>2,"\(style): existing visible glyph retains actual ink pixels")}
   check(coverage.values.contains{$0>2},"\(style): held composition contains actual glyph ink")
   check(!(diagnostic["hasActiveCue"] as! Bool) && diagnostic["hasPresentedCue"] as? Bool == true && diagnostic["isCueEndHold"] as? Bool == true,"\(style): source and presented-cue diagnostics remain distinct")
   check((diagnostic["activeEmphasisMax"] as! Double)>0.99,"\(style): last word keeps its active emphasis")
   check((diagnostic["rootOpacity"] as! Float)>0.9,"\(style): held scene stays visible")
   if let progress=diagnostic["sourceProgress"] as? Double{check(progress==1,"\(style): hold progress stays at the exact cue endpoint")}
   if let guide=diagnostic["activeGuideVisible"] as? Bool{check(guide == (beforeDiagnostic["activeGuideVisible"] as? Bool),"\(style): end hold preserves the existing guide visibility")}
   if let layers=diagnostic["wordLayers"] as? [[String:Any]] {
    check(layers.filter{$0["current"] as! Bool}.map{$0["index"] as! Int}==[anchor],"\(style): exactly the completed word keeps visual emphasis")
   }
   if let heroes=diagnostic["blueHeroSlots"] as? [[String:Any]],style == .blueLock {check(heroes.contains{($0["role"] as? String)=="current" && $0["active"] as? Bool == true && ($0["opacity"] as! NSNumber).doubleValue>0.9},"Blue Lock retains its exact current hero")}
   check(view.maximumTextContentsScale>=2,"\(style): native Retina density stays intact")
   if mode {
    let image=view.renderSnapshot(width:3456,height:2234,background:.clear)!
    let writer=CGImageDestinationCreateWithURL(output.appendingPathComponent(style.rawValue+"-hold.png") as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(writer,image,nil);check(CGImageDestinationFinalize(writer),"Save actual native held scene")
   }
   for frame in 1...60{view.sampleFixtureFrame(delta:1/120,settled:false,time:Double(frame)/120)}
   check(view.sceneDiagnostics["hasPresentedCue"] as? Bool == true && view.sceneDiagnostics["hasActiveCue"] as? Bool == false,"\(style): background frame motion does not clear the held cue or invent source timing")
   let resumed=template.presentingTimedLyrics(at:8.01,anchor:anchor+1,start:8,end:9)
   settle(view,resumed)
   check(view.sceneDiagnostics["hasActiveCue"] as! Bool && view.sceneDiagnostics["isCueEndHold"] as? Bool == false,"\(style): next real cue immediately replaces an unexpired hold")
   let symbols=template.presentingTimedLyrics(at:9,anchor:anchor,start:6,end:7)
   settle(view,symbols)
   check(!symbols.isCueEndHold && symbols.isLyricRest && !symbols.hasPresentedCue,"\(style): exactly two seconds retires the held word to symbols")
   check(glyphCoverage(view).values.allSatisfy{$0>2},"\(style): music notes paint actual glyph pixels")
   check((view.sceneDiagnostics["selectedIndexes"] as! [Int])==[0,1],"\(style): both music notes remain readable")
   report.append(["style":style.rawValue,"mode":mode,"glyphCoverage":coverage.map{["index":$0.key,"pixels":$0.value]},"hold":diagnostic]);view.setRenderingEnabled(false)
  }}
  // Actual retained Naruto line motion, with no device clock or GPU claim.
  var state=LyricRenderState(words:words,activeIndex:anchor,progress:0.9,style:.shinobi,playing:true,typographyReferenceSize:canvas.size,expandedContext:true)
  let moving=renderer(true);settle(moving,state);let start=moving.nodePresentation[anchor+1]!.position
  state.activeIndex=anchor+1;state.progress=0.1;moving.update(state)
  check(moving.nodePresentation[anchor+1]!.position==start,"Naruto line entry cannot jump position before first frame")
  let reference=renderer(true);settle(reference,state);let target=reference.nodePresentation[anchor+1]!.position
  var remaining=1.0,elapsed95=0.0
  for frame in 1...120 {moving.sampleFixtureFrame(delta:1/120,settled:false,time:Double(frame)/120);let point=moving.nodePresentation[anchor+1]!.position;remaining=abs(point.y-target.y)/max(1,abs(start.y-target.y));if elapsed95==0 && remaining<=0.05{elapsed95=Double(frame)/120}}
  check(elapsed95>0 && elapsed95<0.35,"Naruto line handoff settles promptly instead of cascading two filters")
  moving.setRenderingEnabled(false);reference.setRenderingEnabled(false)
  let summary:[String:Any]=["passed":true,"checks":checks,"styles":LyricVisualStyle.allCases.filter(\.usesNativeScene).map(\.rawValue),"rows":report,"narutoLine95Seconds":elapsed95,"windowsPresented":false,"productionPreferencesChanged":false]
  try JSONSerialization.data(withJSONObject:summary,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"));print("PASS native cue-end holds and Naruto line motion: \(checks) checks")
 }
}

import AppKit
import ImageIO
import CryptoKit

@MainActor private final class EntryClock { var now = 100.0 }
/// Actual production Overlay → transition → native typography/Metal path.
/// Default runs keep JSON evidence; ENTRY_EXPORT_PNGS=1 adds review PNGs.
@main @MainActor enum LyricModeEntryClippingTests {
 static func field(_ value:Any,_ name:String)->Any? {Mirror(reflecting:value).children.first{$0.label==name}?.value}
 static func unwrap(_ value:Any?)->Any? {guard let value else{return nil};let m=Mirror(reflecting:value);return m.displayStyle == .optional ? m.children.first?.value:value}
 static func descendants(_ v:NSView)->[NSView] {v.subviews.flatMap{[$0]+descendants($0)}}
 static func rect(_ d:[String:CGFloat])->CGRect {.init(x:d["x"]!,y:d["y"]!,width:d["width"]!,height:d["height"]!)}
 static func dictionary(_ value:Any)->[(Int,Any)] {Mirror(reflecting:value).children.compactMap{e in let p=Array(Mirror(reflecting:e.value).children);guard p.count==2,let i=p[0].value as? Int else{return nil};return(i,p[1].value)}}
 static func selectedTree(_ source:CALayer,leaves:Set<ObjectIdentifier>)->CALayer? {
  if leaves.contains(ObjectIdentifier(source)){return ConstellationRendererView.copyPresentation(source)}
  let children=(source.sublayers ?? []).compactMap{selectedTree($0,leaves:leaves)}
  guard !children.isEmpty else{return nil}
  let copy=ConstellationRendererView.copyPresentation(source);copy.sublayers=nil;children.forEach{copy.addSublayer($0)};return copy
 }
 static func context(_ size:CGSize)->CGContext {CGContext(data:nil,width:Int(size.width*2),height:Int(size.height*2),bitsPerComponent:8,bytesPerRow:Int(size.width*2)*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!}
 static func image(_ tree:CALayer,size:CGSize,unclipped:Bool)->CGContext {
  let c=context(size),canvas=CALayer();canvas.frame=CGRect(origin:.zero,size:size)
  let tree=ConstellationRendererView.copyPresentation(tree);if unclipped{tree.masksToBounds=false};canvas.addSublayer(tree)
  c.scaleBy(x:2,y:2);canvas.render(in:c);return c
 }
 static func export(_ image:CGImage,_ url:URL) {let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);precondition(CGImageDestinationFinalize(d))}
 static func glyphs(_ node:Any)->[CALayer] {
  var result=[CALayer]()
  for name in ["text","fill","outline"] {if let layer=field(node,name) as? CALayer,!layer.isHidden,layer.opacity>0.01 {result.append(layer)}}
  if let letters=field(node,"letters") {for letter in Mirror(reflecting:letters).children {if let text=field(letter.value,"text") as? CALayer,!text.isHidden {result.append(text)}}}
  return result
 }
 static func effectiveAlpha(_ layer:CALayer,root:CALayer)->Double {
  var alpha=Double(layer.opacity),p=layer.superlayer
  while let parent=p {if parent.isHidden{return 0};alpha*=Double(parent.opacity);if parent === root {break};p=parent.superlayer};return layer.isHidden ? 0:alpha
 }
 static func glyphBox(_ layers:[CALayer],root:CALayer)->CGRect {
  var result=CGRect.null
  for layer in layers where effectiveAlpha(layer,root:root)>0.015 {
   let local=(layer as? CAShapeLayer)?.path?.boundingBoxOfPath ?? layer.bounds
   result=result.union(layer.convert(local,to:root.superlayer))
  };return result
 }
 static func cachedGlyphBox(_ node:Any,root:CALayer)->CGRect? {
  guard let textInk=field(node,"textInk") as? CGRect else{return nil}
  var result=CGRect.null
  func add(_ layer:CALayer?,_ local:CGRect) {guard let layer,!local.isNull,!local.isEmpty,effectiveAlpha(layer,root:root)>0.015 else{return};result=result.union(layer.convert(local,to:root.superlayer))}
  add(field(node,"text") as? CALayer,textInk);add(field(node,"fill") as? CALayer,textInk)
  if let outline=field(node,"outline") as? CAShapeLayer,let local=field(node,"outlineInk") as? CGRect,!local.isNull {add(outline,local.insetBy(dx:-outline.lineWidth*0.5,dy:-outline.lineWidth*0.5))}
  if let letters=field(node,"letters") {for letter in Mirror(reflecting:letters).children {if let local=field(letter.value,"textInk") as? CGRect {add(field(letter.value,"text") as? CALayer,local)}}}
  return result
 }
 static func alphaStats(_ c:CGContext,size:CGSize,viewport:CGRect)->[String:Int] {
  let b=c.data!.assumingMemoryBound(to:UInt8.self);var total=0,outside=0,top=0
  for y in 0..<c.height {for x in 0..<c.width where b[y*c.bytesPerRow+x*4+3]>8 {total+=1;let p=CGPoint(x:(CGFloat(x)+0.5)/2,y:size.height-(CGFloat(y)+0.5)/2);if !viewport.contains(p){outside+=1};if p.y>viewport.maxY{top+=1}}}
  return["pixels":total,"outsideViewport":outside,"aboveViewport":top]
 }
 static func main()throws {
  _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
  let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
  let exportsEnabled=ProcessInfo.processInfo.environment["ENTRY_EXPORT_PNGS"]=="1"
  let size=CGSize(width:1728,height:1117),screen=NSScreen.screens.first!,full=CGRect(origin:.zero,size:size)
  let phrases=(ProcessInfo.processInfo.environment["ENTRY_MIXED"]=="1" ? ["夜明けの sky shines","Before あの morning sun","Every 瞬間 feels alive","We find 次の place","All the 星 return","Let the 川 shine","Stay with 私 tonight","The world is ours"]:["We had a dream","Before the morning sun","Every moment feels alive","We find another place","All the stars return","Let the river shine","Stay with me tonight","The world is ours"])
  let words=phrases.enumerated().flatMap{row,phrase in phrase.split(separator:" ").map{RenderedWord(text:String($0),lineID:row)}}
  let auditRow=Int(ProcessInfo.processInfo.environment["ENTRY_ROW"] ?? "4")!
  let active=words.firstIndex{$0.lineID==auditRow}!+1
  let custom=CGRect(x:0.1,y:0.13872516556,width:0.8,height:0.84553600993)
  var rows=[[String:Any]](),exports=[[String:Any]](),costs=[[String:Any]]()
  let requested=ProcessInfo.processInfo.environment["ENTRY_STYLE"]
  for style in LyricVisualStyle.allCases where requested == nil || requested == style.rawValue {
   let clock=EntryClock(),display=DisplayDescriptor(id:"fixture:entry",legacyID:"846",name:"Entry audit",frame:.init(x:-1828,y:-1217,width:size.width,height:size.height),scale:2,isPrimary:true)
   var topology=DisplayTopology(displays:[display])
   let overlay=OverlayController(topologyProvider:{topology},screenProvider:{_ in screen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false,animationClock:{clock.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
   overlay.transition(toLocked:true)
   var selected=false
   func update() {
    let state=LyricRenderState(words:words,activeIndex:active,progress:0.48,style:style,primary:.white,highlight:.systemOrange,secondary:.systemCyan,fontScale:1,playbackTime:17.25,animationIntensity:1,playing:true)
    overlay.update(state,visible:true,preview:false,disabled:[],lockControls:.init(model:.init(title:"Every moment",artist:"Entry audit",position:92,duration:210,paused:false),theme:.init(style:style,primary:.white,accent:.systemOrange,secondary:.systemCyan),collapsed:false,lyricMode:selected,lyricModePresentation:.init(clockPosition:.init(x:0.18,y:Double(ProcessInfo.processInfo.environment["ENTRY_CLOCKY"] ?? "0.94")!),reservesAuthenticationArea:false)),lyricMode:selected,lyricRegion:custom,playbackActive:true)
   }
   let beforeInk=(ProcessInfo.processInfo.systemUptime)
   update();clock.now+=2;overlay.sampleTransitions(at:clock.now)
   let initialUpdateMs=(ProcessInfo.processInfo.systemUptime-beforeInk)*1000
   func report()->[String:Any]{overlay.qualityDiagnostics.first!}
   let panel=NSApp.windows.first{$0.windowNumber==report()["windowNumber"] as? Int}!,renderer=descendants(panel.contentView!).compactMap{$0 as? LyricRendererView}.first!
   renderer.setExternalFrameDriving(true)
   let native=renderer.subviews.compactMap{$0 as? ConstellationRendererView}.first!,mode=descendants(panel.contentView!).compactMap{$0 as? MacBeatsLyricModeView}.first!
   native.sampleFixtureFrame(delta:0,settled:true,time:17.25)
   selected=true;update();let start=clock.now
   for frame in 0...120 {
    clock.now=start+Double(frame)/120;overlay.sampleTransitions(at:clock.now)
    if style.usesNativeScene {native.sampleFixtureFrame(delta:frame==0 ? 0:1/120,settled:false,time:17.25+Double(frame)/120)}
    let viewport=rect(report()["lyricRegion"] as! [String:CGFloat]),transition=report()["lyricModeTransition"] as! [String:Any],p=transition["progress"] as! Double
    var boxes=[[String:Any]](),partial=[[String:Any]]()
    var typographyTree:CALayer?
    if style.usesNativeScene {
     let owner=style.usesEditorialScene ? field(native,"editorial")!:native
     let root=field(owner,style.usesEditorialScene ? "root":"scene") as! CALayer
     let type=field(owner,style.usesEditorialScene ? "typography":"labels") as! CALayer
     var glyphLeaves=Set<ObjectIdentifier>()
     var nodes=dictionary(field(owner,"nodes")!)
     if let hero=unwrap(field(owner,"blueHero")),let i=field(owner,"blueHeroIndex") as? Int {nodes.append((i,hero))}
     for(index,node)in nodes {
      let layer=field(node,"root") as! CALayer,opacity=effectiveAlpha(layer,root:root)
      glyphLeaves.formUnion(glyphs(node).map{ObjectIdentifier($0)})
      guard opacity>0.015 else{continue}
      let box=cachedGlyphBox(node,root:root) ?? glyphBox(glyphs(node),root:root);guard !box.isNull && !box.isEmpty else{continue}
      let detail:[String:Any]=["index":index,"text":words[index].text,"line":words[index].lineID,"opacity":opacity,"box":NSStringFromRect(box),"active":index==active]
      boxes.append(detail)
      if box.minY<viewport.maxY && box.maxY>viewport.maxY && box.maxX>viewport.minX && box.minX<viewport.maxX {partial.append(detail)}
     }
     if let captions=field(native,"spotlightCaptions") as? [CATextLayer] {
      for (i,caption) in captions.enumerated() where !caption.isHidden && caption.opacity>0.015 {
       glyphLeaves.insert(ObjectIdentifier(caption))
       let local=(field(native,"spotlightCaptionInk") as? [CGRect])?[i]
       let box=local.flatMap{$0.isNull ? nil:caption.convert($0,to:root.superlayer)} ?? glyphBox([caption],root:root)
       let detail:[String:Any]=["index":-1-i,"text":String(describing:caption.string),"line":words[active].lineID+i,"opacity":caption.opacity,"box":NSStringFromRect(box),"active":false,"caption":true]
       boxes.append(detail)
       if box.minY<viewport.maxY && box.maxY>viewport.maxY {partial.append(detail)}
      }
     }
     typographyTree=selectedTree(root,leaves:glyphLeaves)
     _=type
    } else {
     if let layouts=field(renderer,"lastComposedLayouts"),let pixelSize=field(renderer,"lastRasterPixels") as? CGSize {
      for value in Mirror(reflecting:layouts).children {
       let v=value.value,index=field(v,"index") as! Int,center=field(v,"center") as! CGPoint,font=field(v,"fontSize") as! CGFloat,alpha=field(v,"alpha") as! CGFloat,scale=field(v,"glyphScale") as! CGSize
       let box=CGRect(x:(center.x-font*2)/pixelSize.width*size.width,y:(center.y-font*scale.height*0.5)/pixelSize.height*size.height,width:font*4/pixelSize.width*size.width,height:font*scale.height/pixelSize.height*size.height)
       let detail:[String:Any]=["index":index,"text":words[index].text,"line":words[index].lineID,"opacity":alpha,"box":NSStringFromRect(box),"active":index==active,"boundKind":"conservative source font box; GPU warp separately exported"]
       boxes.append(detail);if box.minY<viewport.maxY && box.maxY>viewport.maxY{partial.append(detail)}
      }
     }
    }
    rows.append(["style":style.rawValue,"frame":frame,"progress":p,"viewport":NSStringFromRect(viewport),"visibleGlyphBoxes":boxes,"partialTopWords":partial])
    if (exportsEnabled ? [0,10,20,30,60,120]:[0,30,120]).contains(frame) {
     let filename="\(style.rendererIndex)-frame-\(frame)"
     var detail:[String:Any]=["style":style.rawValue,"frame":frame,"progress":p,"partialTopWords":partial]
     if exportsEnabled || !style.usesNativeScene {
      let composed=renderer.renderTransitionSnapshot(includeHandoff:false)!
      if !style.usesNativeScene {
       let pixels=context(size);pixels.draw(composed,in:CGRect(x:0,y:0,width:pixels.width,height:pixels.height))
       detail["actualGPUControlPixels"]=alphaStats(pixels,size:size,viewport:viewport)["pixels"]!
      }
      if exportsEnabled {
       let c=context(size);c.setFillColor(NSColor(white:0.035,alpha:1).cgColor);c.fill(CGRect(x:0,y:0,width:c.width,height:c.height));c.draw(composed,in:CGRect(x:0,y:0,width:c.width,height:c.height));c.scaleBy(x:2,y:2);c.setStrokeColor(NSColor.magenta.withAlphaComponent(0.8).cgColor);c.setLineWidth(1);c.stroke(viewport);c.setStrokeColor(NSColor.systemBlue.withAlphaComponent(0.7).cgColor);c.stroke(mode.targetClockFrame)
       export(c.makeImage()!,output.appendingPathComponent(filename+"-actual.png"));detail["actual"]=filename+"-actual.png"
      }
     }
     if let tree=typographyTree {
      let actual=image(tree,size:size,unclipped:false),raw=image(tree,size:size,unclipped:true)
      if exportsEnabled {export(actual.makeImage()!,output.appendingPathComponent(filename+"-glyphs-clipped.png"));export(raw.makeImage()!,output.appendingPathComponent(filename+"-glyphs-raw.png"))}
      detail["clippedStats"]=alphaStats(actual,size:size,viewport:viewport);detail["rawStats"]=alphaStats(raw,size:size,viewport:viewport)
     }
     exports.append(detail)
    }
   }
   costs.append(["style":style.rawValue,"initialUpdateMs":initialUpdateMs,"contextInkMetrics":native.fixtureContextInkMetrics])
   precondition(!panel.isVisible);topology = .init(displays:[]);overlay.refreshDisplays()
   print("Finished",style.rawValue,"partial top samples",rows.filter{$0["style"] as? String==style.rawValue && !($0["partialTopWords"] as! [[String:Any]]).isEmpty}.count)
  }
  let partial=rows.filter{!($0["partialTopWords"] as! [[String:Any]]).isEmpty}
  let pixelLoss=exports.filter{(($0["rawStats"] as? [String:Int])?["aboveViewport"] ?? 0) > 0}
  let emptyNative=exports.filter{($0["clippedStats"] as? [String:Int])?["pixels"] == 0}
  let emptyGPU=exports.filter{($0["actualGPUControlPixels"] as? Int) == 0}
  let passed=partial.isEmpty && pixelLoss.isEmpty && emptyNative.isEmpty && emptyGPU.isEmpty
  let result:[String:Any]=["passed":passed,"frames":rows.count,"styleCount":Set(rows.compactMap{$0["style"] as? String}).count,"exports":exports,"costs":costs,"frameRate":120,"partialTopGlyphSamples":partial,"topGlyphPixelLoss":pixelLoss,"emptyNativeSamples":emptyNative,"emptyGPUControls":emptyGPU,"PNGExportEnabled":exportsEnabled,"scope":"Actual production Overlay and complete native glyph ancestor masks; full Retina canvas, saved custom region, fixed current cue. All entry frames use cached real ink bounds; before/mid/after native pixels are compared with parent clipping disabled. Three raster controls use actual GPU pixels plus conservative glyph bounds. No source font/layout changes, preferences, presented windows, audio or private lock API. Existing horizontal Ribbon trail clipping is recorded separately, not treated as a top-entry defect. Compositor FPS and authentication remain outside this fixture."]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
  precondition(passed,"Lyric Mode entry cropped a meaningful top glyph; inspect verification.json")
  print("PASS \(rows.count) entry frames; actual native ink masks and GPU controls; no PNG files unless explicitly requested")
  _=full
 }
}

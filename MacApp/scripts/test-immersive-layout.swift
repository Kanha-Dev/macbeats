import AppKit
import CryptoKit
import ImageIO
@MainActor private final class ImmersiveLayoutTime{var now=100.0}
@main @MainActor enum ImmersiveLayoutTests{
 static var checks=0
 static func check(_ b:Bool,_ text:String){checks+=1;precondition(b,text)}
 static func descendants(_ v:NSView)->[NSView]{v.subviews.flatMap{[$0]+descendants($0)}}
 static func rect(_ d:[String:CGFloat])->NSRect{.init(x:d["x"]!,y:d["y"]!,width:d["width"]!,height:d["height"]!)}
 static func distance(_ a:NSRect,_ b:NSRect)->CGFloat{max(abs(a.minX-b.minX),abs(a.minY-b.minY),abs(a.width-b.width),abs(a.height-b.height))}
 static func field(_ object:Any,_ name:String)->Any?{Mirror(reflecting:object).children.first{$0.label==name}?.value}
 static func unwrapped(_ value:Any?)->Any?{guard let value else{return nil};let mirror=Mirror(reflecting:value);return mirror.displayStyle == .optional ? mirror.children.first?.value:value}
 static func dictionaryValue(_ dictionary:Any,index:Int)->Any?{for entry in Mirror(reflecting:dictionary).children{let pair=Array(Mirror(reflecting:entry.value).children);if pair.count==2,pair[0].value as? Int==index{return pair[1].value}};return nil}
 // Select actual retained leaves while keeping their complete ancestor chain,
 // including the production scene frame, opacity, transforms and parent clip.
 static func selectedTree(_ source:CALayer,leaves:Set<ObjectIdentifier>)->CALayer?{
  if leaves.contains(ObjectIdentifier(source)){return ConstellationRendererView.copyPresentation(source)}
  let children=(source.sublayers ?? []).compactMap{selectedTree($0,leaves:leaves)}
  guard !children.isEmpty else{return nil}
  let result=ConstellationRendererView.copyPresentation(source);result.sublayers=nil;children.forEach{result.addSublayer($0)};return result
 }
 static func nativeLayers(_ scene:ConstellationRendererView,style:LyricVisualStyle,index:Int)->(root:CALayer,typography:CALayer,glyphs:Set<ObjectIdentifier>){
  let owner=style.usesEditorialScene ? field(scene,"editorial")!:scene
  let root=field(owner,style.usesEditorialScene ? "root":"scene") as! CALayer
  let typography=field(owner,style.usesEditorialScene ? "typography":"labels") as! CALayer
  let node:Any
  if style.usesEditorialScene,field(owner,"blueHeroIndex") as? Int==index,let hero=unwrapped(field(owner,"blueHero")){node=hero}
  else{node=dictionaryValue(field(owner,"nodes")!,index:index)!}
  var glyphs=Set<ObjectIdentifier>()
  for name in ["text","fill","outline"]{if let layer=field(node,name) as? CALayer{glyphs.insert(ObjectIdentifier(layer))}}
  if let letters=field(node,"letters"){for letter in Mirror(reflecting:letters).children{if let layer=field(letter.value,"text") as? CALayer{glyphs.insert(ObjectIdentifier(layer))}}}
  return(root,typography,glyphs)
 }
 static func nativeMask(_ source:CALayer,leaves:Set<ObjectIdentifier>,size:CGSize,clipped:Bool)->CGContext{
  let width=Int(size.width*2),height=Int(size.height*2)
  let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  let canvas=CALayer();canvas.frame=CGRect(origin:.zero,size:size)
  let region=selectedTree(source,leaves:leaves)!;if !clipped{region.masksToBounds=false};canvas.addSublayer(region)
  context.scaleBy(x:2,y:2);canvas.render(in:context);return context
 }
 static func pixels(_ context:CGContext,size:CGSize,viewport:NSRect,player:NSRect,clock:NSRect)->(total:Int,covered:Int,outside:Int,bounds:NSRect){
  let width=context.width,height=context.height,bytes=context.data!.assumingMemoryBound(to:UInt8.self)
  var total=0,covered=0,outside=0,box=NSRect.null
  for y in 0..<height{for x in 0..<width where bytes[y*context.bytesPerRow+x*4+3]>64{
   total+=1;let point=CGPoint(x:(CGFloat(x)+0.5)/2,y:size.height-(CGFloat(y)+0.5)/2)
   if player.contains(point)||clock.contains(point){covered+=1};if !viewport.contains(point){outside+=1}
   box=box.union(NSRect(x:point.x-0.25,y:point.y-0.25,width:0.5,height:0.5))
  }}
  return(total,covered,outside,box)
 }
 static func main()throws{
  _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
  let native=NSScreen.screens.first!,out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words=["Every","moment","feels","alive","We","find","a","place","to","shine","Here","together"].enumerated().map{RenderedWord(text:$0.element,lineID:$0.offset/4)}
  var rows:[[String:Any]]=[],violations:[[String:Any]]=[],activeClipping:[[String:Any]]=[]
  for size in [CGSize(width:800,height:600),CGSize(width:960,height:620),CGSize(width:1280,height:800),CGSize(width:1728,height:1117)]{
   let clock=ImmersiveLayoutTime(),display=DisplayDescriptor(id:"fixture:immersive-layout",legacyID:"840",name:"Immersive native scene",frame:.init(x:-size.width-200,y:-size.height-100,width:size.width,height:size.height),scale:2,isPrimary:true)
   var topology=DisplayTopology(displays:[display])
   let overlay=OverlayController(topologyProvider:{topology},screenProvider:{_ in native},observeDisplays:false,presentsWindows:false,usesLockIntegration:false,animationClock:{clock.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
   overlay.transition(toLocked:true)
   var collapsed=false,hidden=false,active=true,clockPosition=NSPoint(x:0.18,y:0.84),selected=false
   var style=LyricVisualStyle.simple
   func update(){let state=LyricRenderState(words:words,activeIndex:5,progress:0.48,style:style,primary:.white,highlight:.systemOrange,secondary:.systemCyan,fontScale:1,playbackTime:17.25,animationIntensity:0,playing:active)
    overlay.update(state,visible:active,preview:false,disabled:[],lockControls:.init(model:.init(title:"Every moment",artist:"Mac Beats",position:92,duration:210,paused:!active),theme:.init(style:style,primary:.white,accent:.systemOrange,secondary:.systemCyan),collapsed:collapsed,hidden:hidden,lyricMode:selected,lyricModePresentation:.init(clockPosition:clockPosition,reservesAuthenticationArea:false)),lyricMode:selected,lyricRegion:.init(x:0.12,y:0.25,width:0.76,height:0.35),playbackActive:active)
   }
   update();selected=true;update();clock.now+=2;overlay.sampleTransitions(at:clock.now)
   func report()->[String:Any]{overlay.qualityDiagnostics.first!}
   let panel=NSApp.windows.first{$0.windowNumber==report()["windowNumber"] as? Int}!,renderer=descendants(panel.contentView!).compactMap{$0 as? LyricRendererView}.first!,mode=descendants(panel.contentView!).compactMap{$0 as? MacBeatsLyricModeView}.first!
   let controlsPanel=NSApp.windows.first{$0.windowNumber==report()["controlsWindowNumber"] as? Int} as! MacBeatsControlsPanel,host=controlsPanel.contentView as! MacBeatsControlsHostingView
   let bounds=NSRect(origin:.zero,size:size),canvasIdentity=ObjectIdentifier(renderer)
   for s in LyricVisualStyle.allCases{style=s
    for(c,h)in[(false,false),(true,false),(false,true),(false,false)]{
     let before=rect(report()["lyricRegion"] as! [String:CGFloat]);collapsed=c;hidden=h;update()
     check(distance(before,rect(report()["lyricRegion"] as! [String:CGFloat]))<0.0001,"Retarget must preserve viewport position")
     clock.now+=2;overlay.sampleTransitions(at:clock.now)
     let viewport=rect(report()["lyricRegion"] as! [String:CGFloat]),player=host.globalCardFrame.offsetBy(dx:-display.frame.minX,dy:-display.frame.minY)
     check(!viewport.intersects(player) && !viewport.intersects(mode.targetClockFrame),"Immersive free viewport intersects UI")
     let displayImage=renderer.renderDisplaySnapshot()!,transitionImage=renderer.renderTransitionSnapshot(includeHandoff:false)!
     let da=displayImage.dataProvider!.data! as Data,ta=transitionImage.dataProvider!.data! as Data
     check(da==ta,"Nonzero viewport snapshot must equal the settled transition composition: \(style.rawValue)")
     var context:CGContext,extra:[String:Any]=[:]
     if style.usesNativeScene{
      let n=renderer.subviews.compactMap{$0 as? ConstellationRendererView}.first!,layers=nativeLayers(n,style:style,index:5)
      check(layers.root.masksToBounds && distance(layers.root.frame,viewport)<0.0001,"Native production parent must supply the exact scene clip")
      context=nativeMask(layers.root,leaves:[ObjectIdentifier(layers.typography)],size:size,clipped:true)
      let raw=pixels(nativeMask(layers.root,leaves:[ObjectIdentifier(layers.typography)],size:size,clipped:false),size:size,viewport:viewport,player:player,clock:mode.targetClockFrame)
      let active=pixels(nativeMask(layers.root,leaves:layers.glyphs,size:size,clipped:false),size:size,viewport:viewport,player:player,clock:mode.targetClockFrame)
      check(active.total>0,"The isolated active glyph must remain visible: \(style.rawValue)")
      if active.outside>0{activeClipping.append(["style":style.rawValue,"size":NSStringFromSize(size),"collapsed":c,"hidden":h,"activeGlyphPixels":active.total,"activeGlyphPixelsOutsideViewport":active.outside,"activeGlyphBounds":NSStringFromRect(active.bounds),"viewport":NSStringFromRect(viewport)])}
      extra=["unclippedTypographyPixels":raw.total,"unclippedTypographyPixelsOutsideViewport":raw.outside,"unclippedTypographyPixelsInsideUI":raw.covered,"activeGlyphPixels":active.total,"activeGlyphPixelsOutsideViewport":active.outside,"activeGlyphBounds":NSStringFromRect(active.bounds),"activeGlyphCheck":"isolated retained active text/outline/letter layers before parent clipping"]
     }else{
      let w=Int(size.width*2),pixelHeight=Int(size.height*2),metal=renderer.subviews.compactMap{$0 as? RuntimeMetalView}.first!
      context=CGContext(data:nil,width:w,height:pixelHeight,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
      context.draw(metal.renderSnapshot(width:w,height:pixelHeight,background:.clear)!,in:.init(x:0,y:0,width:w,height:pixelHeight))
      extra["activeGlyphCheck"]="actual composed GPU texture remains visible; includes procedural symbols/art"
     }
     let actual=pixels(context,size:size,viewport:viewport,player:player,clock:mode.targetClockFrame)
     check(actual.total>0,"Actual lyric glyphs must remain visible")
     if actual.covered>0{violations.append(["style":style.rawValue,"size":NSStringFromSize(size),"collapsed":c,"hidden":h,"coveredPixels":actual.covered,"outsideViewport":actual.outside])}
     var row:[String:Any]=["style":style.rawValue,"size":NSStringFromSize(size),"collapsed":c,"hidden":h,"viewport":NSStringFromRect(viewport),"clock":NSStringFromRect(mode.targetClockFrame),"player":NSStringFromRect(player),"glyphPixels":actual.total,"glyphPixelsInsideUI":actual.covered,"glyphPixelsOutsideViewport":actual.outside,"mask":style.usesNativeScene ? "actual native typography with production ancestor mask":"actual GPU texture incl symbols/art"]
     row.merge(extra){_,new in new};rows.append(row)
     if style == .blueLock && !c && !h{let image=renderer.renderTransitionSnapshot(includeHandoff:false)!,d=CGImageDestinationCreateWithURL(out.appendingPathComponent("blue-\(Int(size.width))-layout.png") as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);check(CGImageDestinationFinalize(d),"Native sample export")}
    }
   }
   print("Actual glyph masks completed at \(Int(size.width))×\(Int(size.height)); violations \(violations.count)")
   // A clock drag in selected mode must retarget its viewport continuously.
   let beforeDrag=rect(report()["lyricRegion"] as! [String:CGFloat]);clockPosition = .init(x:0.70,y:0.30);update();check(distance(beforeDrag,rect(report()["lyricRegion"] as! [String:CGFloat]))<0.0001,"Clock drag snapped viewport")
   clock.now+=0.05;overlay.sampleTransitions(at:clock.now);let during=rect(report()["lyricRegion"] as! [String:CGFloat]);clock.now+=2;overlay.sampleTransitions(at:clock.now);check(ObjectIdentifier(renderer)==canvasIdentity && renderer.frame==bounds,"Reflow must retain full-resolution renderer")
   let pausedFrame=rect(report()["lyricRegion"] as! [String:CGFloat]);active=false;update();clock.now+=0.10;overlay.sampleTransitions(at:clock.now);let pauseProgress=(report()["lyricModeTransition"] as! [String:Any])["progress"] as! Double;let ordinary=LockLyricLayout.region(in:bounds,normalized:.init(x:0.12,y:0.25,width:0.76,height:0.35),lyricMode:false);check(distance(LockModeTransitionMath.frame(from:ordinary,to:pausedFrame,progress:pauseProgress),rect(report()["lyricRegion"] as! [String:CGFloat]))<0.0001,"Pause must retain outgoing target during its existing mode fade")
   active=true;update();clock.now+=2;overlay.sampleTransitions(at:clock.now);selected=false;update();clock.now+=0.05;overlay.sampleTransitions(at:clock.now);let reverse=rect(report()["lyricRegion"] as! [String:CGFloat]);selected=true;update();check(distance(reverse,rect(report()["lyricRegion"] as! [String:CGFloat]))<0.0001,"Mode reversal snapped viewport");clock.now+=2;overlay.sampleTransitions(at:clock.now)
   check(!panel.isVisible && !controlsPanel.isVisible,"No fixture may present a window")
   _=during
   let resizedSize=CGSize(width:size.width-40,height:size.height+40),resizedBounds=NSRect(origin:.zero,size:resizedSize)
   topology=DisplayTopology(displays:[DisplayDescriptor(id:display.id,legacyID:display.legacyID,name:display.name,frame:.init(x:display.frame.minX,y:display.frame.minY,width:resizedSize.width,height:resizedSize.height),scale:2,isPrimary:true)])
   overlay.refreshDisplays();check(renderer.bounds.size==resizedSize,"Actual native canvas resizes directly")
   let resizedViewport=rect(report()["lyricRegion"] as! [String:CGFloat]);check(resizedBounds.contains(resizedViewport),"Resized compact viewport remains bounded")
   check(!resizedViewport.intersects(mode.targetClockFrame),"Resized immersive viewport clears actual clock")
   let surfaces=Mirror(reflecting:overlay).children.first{$0.label=="surfaces"}!.value
   let surface=Mirror(reflecting:surfaces).children.first!.value
   let transition=Mirror(reflecting:surface).children.first{$0.label=="modeTransition"}!.value as! LockModeSurfaceTransition
   let reducedTarget=resizedBounds.insetBy(dx:32,dy:32)
   transition.prepare(active:true,ordinaryFrame:resizedBounds,fullFrame:reducedTarget,lyricsVisible:true,displayScale:2,animated:true,animatesViewportChanges:true,reduceMotion:true,at:clock.now)
   transition.configureControls(ordinary:host.globalCardFrame,immersive:host.globalCardFrame,collapsed:collapsed,hidden:hidden,modeSelected:true,at:clock.now)
   transition.present(at:clock.now);check(transition.visualFrame==reducedTarget && !transition.running,"Explicit Reduce Motion route snaps viewport safely with no clock")
   print("Checked \(Int(size.width))×\(Int(size.height)): 17 actual styles / 4 player states; glyph violations so far \(violations.count)")
   topology=DisplayTopology(displays:[]);overlay.refreshDisplays();check(!mode.animationRunning && !host.controls.progressAnimationRunning,"Teardown releases clocks")
  }
  let result:[String:Any]=["passed":violations.isEmpty && activeClipping.isEmpty,"checks":checks,"compositions":rows.count,"lyricUIViolations":violations,"activeGlyphClipping":activeClipping,"rows":rows,"scope":"Actual production OverlayController path, native typography with exact retained ancestor masks/GPU texture pixels, negative-origin descriptors, no windows presented. Unclipped typography is reported separately. Isolated native active glyphs must remain wholly inside the safe viewport before clipping; context outside it may be clipped. Full-size backing canvas retained; no font/style functions edited."]
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));check(violations.isEmpty,"Actual immersive glyphs crossed clock/player: \(violations)");check(activeClipping.isEmpty,"Active immersive glyphs were clipped: \(activeClipping)");print("PASS immersive layout \(rows.count) native masks and \(checks) checks")
 }
}

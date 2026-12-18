import AppKit
import Vision
import CoreImage
import CryptoKit
@main enum Trace {
 static func main() throws {
  let url=URL(fileURLWithPath:CommandLine.arguments[1]);let image=NSImage(contentsOf:url)!
  var box=CGRect(origin:.zero,size:image.size);let cg=image.cgImage(forProposedRect:&box,context:nil,hints:nil)!
  let mode=CommandLine.arguments.count>3 ? CommandLine.arguments[3] : "coarse"
  let base:CIImage
  if mode == "skin" {
   base=CIImage(cgImage:cg).applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:1,y:0,z:-1,w:0),"inputGVector":CIVector(x:1,y:0,z:-1,w:0),"inputBVector":CIVector(x:1,y:0,z:-1,w:0)])
  } else {
   base=CIImage(cgImage:cg).applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:0,kCIInputContrastKey:mode == "coarse" ? 1.3:1.0])
  }
  let threshold:Double=mode == "dark" ? 0.20:mode == "middle" ? 0.48:mode == "skin" ? 0.08:-1
  let ci=threshold>=0 ? base.applyingFilter("CIColorThreshold",parameters:["inputThreshold":threshold]):base
  let input=CIContext(options:[.useSoftwareRenderer:false]).createCGImage(ci,from:ci.extent)!
  let request=VNDetectContoursRequest();request.detectsDarkOnLight=mode != "skin";request.contrastAdjustment=mode == "coarse" ? 1.2:1.0;request.maximumImageDimension=1024
  try VNImageRequestHandler(cgImage:input).perform([request]);let observation=request.results!.first!
  var records=[[String:Any]](),paths=[CGPath]()
  func add(_ c:VNContour,depth:Int)throws {
   let simplified=try c.polygonApproximation(epsilon:mode == "coarse" ? 0.0013:0.00065)
   let points=simplified.normalizedPoints.map{CGPoint(x:Double($0.x),y:1-Double($0.y))}
   if points.count>=3 {
    let p=CGMutablePath();p.addLines(between:points);p.closeSubpath()
    let b=p.boundingBoxOfPath
    if b.width*b.height>0.000015 && b.width+b.height>0.012 {
      paths.append(p);records.append(["points":points.map{[Double($0.x),Double($0.y)]},"depth":depth,"bounds":[b.minX,b.minY,b.width,b.height]])
    }
   }
   for child in c.childContours {try add(child,depth:depth+1)}
  }
  for c in observation.topLevelContours {try add(c,depth:0)}
  let output=URL(fileURLWithPath:CommandLine.arguments[2]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
  let metadata:[String:Any]=["sourceSHA256":SHA256.hash(data:try Data(contentsOf:url)).map{String(format:"%02x",$0)}.joined(),"width":cg.width,"height":cg.height,"contours":records]
  try JSONSerialization.data(withJSONObject:metadata,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("trace.json"))
  let w=1192,h=670,b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!,c=NSGraphicsContext(bitmapImageRep:b)!.cgContext
  c.setFillColor(NSColor(srgbRed:0.015,green:0.035,blue:0.07,alpha:1).cgColor);c.fill(.init(x:0,y:0,width:w,height:h))
  c.translateBy(x:0,y:CGFloat(h));c.scaleBy(x:CGFloat(w),y:-CGFloat(h));c.setLineWidth(0.0012);c.setLineCap(.round);c.setLineJoin(.round)
  for p in paths {c.addPath(p);c.setStrokeColor(NSColor(srgbRed:0.45,green:0.82,blue:1,alpha:0.85).cgColor);c.strokePath()}
  try b.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent("early-trace.png"))
  var svg="<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 596 335\"><rect width=\"596\" height=\"335\" fill=\"#040a12\"/><g fill=\"none\" stroke=\"#74c9ff\" stroke-width=\"0.7\" stroke-linejoin=\"round\">"
  for r in records {let ps=r["points"] as! [[Double]];svg+="<path d=\""+ps.enumerated().map{($0.offset==0 ? "M":"L")+String(format:"%.3f %.3f",$0.element[0]*596,$0.element[1]*335)}.joined(separator:" ")+"Z\"/>"}
  svg+="</g></svg>";try svg.write(to:output.appendingPathComponent("early-trace.svg"),atomically:true,encoding:.utf8)
  print("Contours \(records.count), points \(records.reduce(0){$0+($1["points"] as! [[Double]]).count}) SHA \(metadata["sourceSHA256"]!)")
 }
}

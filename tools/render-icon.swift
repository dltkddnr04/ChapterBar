// Render the deliberately rect-only canonical SVG into a macOS iconset.
import Foundation
import Darwin
import CoreGraphics
import ImageIO

struct Shape {
    let rect: CGRect
    let radius: CGFloat
    let color: CGColor
}
final class IconParser: NSObject, XMLParserDelegate {
    var shapes: [Shape] = []
    var invalid = false
    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        if elementName == "svg" {
            if attributes["viewBox"] != "0 0 1024 1024" { invalid = true }
            return
        }
        guard elementName == "rect",
              let x = Double(attributes["x"] ?? ""),
              let y = Double(attributes["y"] ?? ""),
              let w = Double(attributes["width"] ?? ""),
              let h = Double(attributes["height"] ?? ""),
              let radius = Double(attributes["rx"] ?? ""),
              let fill = attributes["fill"], fill.count == 7, fill.hasPrefix("#"),
              let rgb = UInt32(fill.dropFirst(), radix: 16),
              [x,y,w,h,radius].allSatisfy({ $0.isFinite }),
              x >= 0, y >= 0, w > 0, h > 0, radius >= 0,
              x+w <= 1024, y+h <= 1024, radius <= min(w,h)/2 else {
            invalid = true
            return
        }
        let color = CGColor(red: CGFloat((rgb >> 16) & 255)/255,
                            green: CGFloat((rgb >> 8) & 255)/255,
                            blue: CGFloat(rgb & 255)/255, alpha: 1)
        shapes.append(Shape(rect: CGRect(x: x, y: y, width: w, height: h),
                            radius: CGFloat(radius), color: color))
    }
}
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
guard CommandLine.arguments.count == 3 else { fail("Usage: render-icon.swift SVG ICONSET") }
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
guard let parser = XMLParser(contentsOf: source) else { fail("Cannot load SVG") }
let delegate = IconParser()
parser.delegate = delegate
guard parser.parse(), !delegate.invalid, !delegate.shapes.isEmpty else { fail("Invalid icon SVG") }
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = size * scale
        guard let context = CGContext(data: nil, width: pixels, height: pixels,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fail("Cannot create bitmap")
        }
        context.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        let factor = CGFloat(pixels)/1024
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: factor, y: -factor)
        for shape in delegate.shapes {
            context.setFillColor(shape.color)
            context.addPath(CGPath(roundedRect: shape.rect, cornerWidth: shape.radius,
                                   cornerHeight: shape.radius, transform: nil))
            context.fillPath()
        }
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        guard let image = context.makeImage(),
              let dest = CGImageDestinationCreateWithURL(output.appendingPathComponent(name) as CFURL,
                                                         "public.png" as CFString, 1, nil) else {
            fail("Cannot encode " + name)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { fail("Cannot write " + name) }
    }
}

// Render the canonical SVG's supported geometry into a macOS iconset.
// Supported elements: rect, circle and absolute M/C/L/Z paths.
import Foundation
import Darwin
import CoreGraphics
import ImageIO

struct Shape {
    let path: CGPath
    let color: CGColor
}
final class IconParser: NSObject, XMLParserDelegate {
    var shapes: [Shape] = []
    var invalid = false
    private func number(_ value: String?) -> CGFloat? {
        guard let value = value, let n = Double(value), n.isFinite,
              n >= 0, n <= 100 else { return nil }
        return CGFloat(n)
    }
    private func svgPath(_ source: String) -> CGPath? {
        let tokens = source.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let path = CGMutablePath()
        var i = 0
        var started = false
        var closed = false
        func point() -> CGPoint? {
            guard i+1 < tokens.count, let x = number(tokens[i]),
                  let y = number(tokens[i+1]) else { return nil }
            i += 2
            return CGPoint(x: x, y: y)
        }
        while i < tokens.count {
            let command = tokens[i]
            i += 1
            if closed { return nil }
            switch command {
            case "M":
                guard !started, let p = point() else { return nil }
                path.move(to: p); started = true
            case "C":
                guard started, let a = point(), let b = point(),
                      let p = point() else { return nil }
                path.addCurve(to: p, control1: a, control2: b)
            case "L":
                guard started, let p = point() else { return nil }
                path.addLine(to: p)
            case "Z":
                guard started else { return nil }
                path.closeSubpath(); closed = true
            default: return nil
            }
        }
        return closed ? path : nil
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        if elementName == "svg" {
            if attributes["viewBox"] != "0 0 100 100" { invalid = true }
            return
        }
        guard let fill = attributes["fill"], fill.count == 7, fill.hasPrefix("#"),
              let rgb = UInt32(fill.dropFirst(), radix: 16) else {
            invalid = true; return
        }
        let path: CGPath
        switch elementName {
        case "rect":
            guard let x = number(attributes["x"]), let y = number(attributes["y"]),
                  let w = number(attributes["width"]), let h = number(attributes["height"]),
                  let r = number(attributes["rx"]), w > 0, h > 0,
                  x+w <= 100, y+h <= 100, r <= min(w,h)/2 else {
                invalid = true; return
            }
            let rect = CGRect(x: x, y: y, width: w, height: h)
            path = r == 0 ? CGPath(rect: rect, transform: nil) :
                CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        case "circle":
            guard let x = number(attributes["cx"]), let y = number(attributes["cy"]),
                  let r = number(attributes["r"]), r > 0,
                  x-r >= 0, y-r >= 0, x+r <= 100, y+r <= 100 else {
                invalid = true; return
            }
            path = CGPath(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r), transform: nil)
        case "path":
            guard let d = attributes["d"], let parsed = svgPath(d) else {
                invalid = true; return
            }
            path = parsed
        default:
            invalid = true; return
        }
        let color = CGColor(red: CGFloat((rgb >> 16) & 255)/255,
                            green: CGFloat((rgb >> 8) & 255)/255,
                            blue: CGFloat(rgb & 255)/255, alpha: 1)
        shapes.append(Shape(path: path, color: color))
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
        let factor = CGFloat(pixels)/100
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: factor, y: -factor)
        for shape in delegate.shapes {
            context.setFillColor(shape.color)
            context.addPath(shape.path)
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

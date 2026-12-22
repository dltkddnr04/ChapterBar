import Foundation
import AppKit
import SwiftUI
import QuartzCore

@main struct ClockWaveTests {
    @MainActor static func main() {
        let base = ClockWave.Frame().next("12:59", seconds: 779, remaining: false, animate: true)
        precondition(base.delays.isEmpty)
        let next = base.next("13:00", seconds: 780, remaining: false, animate: true)
        precondition(next.delays == [4: 0, 3: 0.04, 1: 0.08])
        precondition(next.next("13:01", seconds: 781, remaining: false, animate: true).delays == [4: 0])
        let remaining = base.next("−10:00", seconds: 780, remaining: true, animate: true)
        precondition(remaining.delays == [4:0,3:0.04,1:0.08] && remaining.signDelay == 0.08)
        let back = remaining.next("12:59", seconds: 780, remaining: false, animate: true)
        precondition(back.delays == remaining.delays && back.signDelay == 0.08)
        let midpoint = base.next("−12:59", seconds: 779, remaining: true, animate: true)
        precondition(midpoint.delays.isEmpty && midpoint.signDelay == 0)
        let direct = base.next("−10:00", seconds: 779, remaining: true, animate: false)
        precondition(direct.signDelay == nil && direct.delays.isEmpty)
        precondition(remaining.next("−09:59", seconds: 781, remaining: true, animate: true).delays == [4:0,3:0.04,1:0.08,0:0.12])
        for second in [0, 778, 779, 781, 900] {
            precondition(base.next("13:00", seconds: second, remaining: false, animate: true).delays.isEmpty)
        }
        precondition(base.next("13:00", seconds: 780, remaining: false, animate: false).delays.isEmpty)
        let hour = ClockWave.delays(from: "09:59:59", to: "10:00:00")
        precondition(hour.count == 6 && hour.values.max()! + ClockWave.duration <= 0.320001)
        for scale in [1.0, 2.0] {
            for i in 0...120 {
                let distance = ClockWave.height * Double(i) / 120
                let y = ClockWave.offset(distance, scale: scale)
                precondition(y * scale == (y * scale).rounded())
                precondition(ClockWave.offset(-distance, scale: scale) == -y)
            }
            precondition(ClockWave.offset(0, scale: scale) == 0)
        }
        if #available(macOS 14.0, *) {
            _ = NSApplication.shared
            let view = ClockView(frame: NSRect(x: 0, y: 0, width: 78, height: 30))
            precondition(NSClassFromString("CBClockView") == ClockView.self)
            precondition(view.responds(to: NSSelectorFromString("updateReading:elapsed:remaining:animate:")))
            precondition(view.hitTest(.zero) == nil)
            view.update("12:59", elapsed: 779, remaining: false, animate: false)
            view.layoutSubtreeIfNeeded()
            view.update("13:00", elapsed: 780, remaining: false, animate: true)
            let host = view.subviews.first!
            let bounds = host.frame
            for text in ["13:00", "13:01", "13:02", "−01:11", "−01:10"] {
                for moving in [false, true, false] {
                    view.update(text, elapsed: 780, remaining: text.hasPrefix("−"), animate: moving)
                    view.layoutSubtreeIfNeeded()
                    precondition(view.subviews.first === host && host.frame == bounds)
                }
            }
            view.resetReading()

            // Inspect the actual animation installed by the default renderer.
            // Sample the final discrete step, then remove it and compare against
            // both the model layer and a freshly rendered static clock.
            for scale: CGFloat in [1, 2] {
                let size = CGSize(width: 95.25, height: 30)
                let strip = ClockStrip()
                let still = ClockStrip()
                strip.root.frame = CGRect(origin: .zero, size: size)
                still.root.frame = strip.root.frame
                @MainActor func pixels(_ root: CALayer) -> Data {
                    let w = Int(ceil(size.width * scale)), h = Int(size.height * scale)
                    var data = Data(count: w * h * 4)
                    data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                        let ctx = CGContext(data: bytes.baseAddress, width: w, height: h,
                            bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                        ctx.scaleBy(x: scale, y: scale)
                        root.render(in: ctx)
                    }
                    precondition(data.contains { $0 != 0 })
                    return data
                }
                var prior = base
                strip.display(prior, size: size, scale: scale, animate: false)
                let toggled = next.next("−10:00", seconds: 780, remaining: true, animate: true)
                let restored = toggled.next("12:59", seconds: 779, remaining: false, animate: true)
                var cases = [next, toggled, restored]
                var tick = restored
                for n in 780...790 {
                    tick = tick.next(String(format: "13:%02d", n-780), seconds: n, remaining: false, animate: true)
                    cases.append(tick)
                }
                for target in cases {
                    let before = strip.root.sublayers!
                    strip.display(target, size: size, scale: scale, animate: true)
                    still.display(target, size: size, scale: scale, animate: false)
                    let cells = strip.root.sublayers!
                    for (i, cell) in cells.enumerated() {
                        precondition(before[i] === cell)
                        let changed = i == 0 ? prior.remaining != target.remaining :
                            Array(prior.digits)[i-1] != Array(target.digits)[i-1]
                        for item in cell.sublayers! {
                            let animation = item.animation(forKey: "roll") as? CAKeyframeAnimation
                            precondition((animation != nil) == changed)
                            if let move = animation {
                                precondition(move.keyPath == "position.y" && move.calculationMode == .discrete)
                                let samples = move.values as! [NSNumber]
                                precondition(samples.count > 2)
                                for sample in samples {
                                    let p = sample.doubleValue * scale
                                    precondition(p == p.rounded())
                                }
                                precondition(samples.first!.doubleValue != item.position.y)
                                precondition(samples.suffix(2).allSatisfy { $0.doubleValue == item.position.y })
                            }
                        }
                    }
                    let endpoint = pixels(strip.root)
                    for cell in cells { cell.sublayers!.forEach { $0.removeAllAnimations() } }
                    precondition(endpoint == pixels(strip.root))
                    precondition(endpoint == pixels(still.root))
                    prior = target
                }
                strip.display(base, size: size, scale: scale, animate: false)
                precondition(strip.root.sublayers!.allSatisfy { cell in
                    cell.sublayers!.allSatisfy { $0.animationKeys()?.isEmpty ?? true }
                })
                strip.clear()
                precondition(strip.root.sublayers?.isEmpty ?? true)
            }
            print("PASS: fixed bitmap roll keyframes and removal at 1x/2x")

            // Compare the resting pixels, independently of animation frames.
            let model = ClockModel()
            @MainActor func raster(_ state: ClockWave.Frame, native: Bool, scale: CGFloat) -> Data {
                model.frame = state
                let content = ClockDigits(model: model, native: native)
                    .frame(width: 96, height: 30)
                    .environment(\.displayScale, scale)
                let renderer = ImageRenderer(content: content)
                renderer.scale = scale
                let width = Int(96 * scale), height = Int(30 * scale)
                var bytes = Data(count: width * height * 4)
                renderer.render(rasterizationScale: scale) { size, draw in
                    precondition(size == CGSize(width: 96, height: 30))
                    bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                        let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                        context.scaleBy(x: scale, y: scale)
                        draw(context)
                    }
                }
                precondition(bytes.contains { $0 != 0 })
                return bytes
            }
            for scale: CGFloat in [1, 2] {
                for state in [next, remaining, back, midpoint] {
                    let still = state.next(state.text, seconds: state.seconds, remaining: state.remaining, animate: false)
                    let expected = raster(still, native: true, scale: scale)
                    precondition(raster(state, native: true, scale: scale) == expected)
                    precondition(raster(still, native: false, scale: scale) == expected)
                }
            }
            print("PASS: 1x and 2x clock endpoint pixel parity")
        }
        print("PASS: clock wave direction, timing, rollover, discontinuities and motion suppression")
    }
}

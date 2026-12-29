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
        precondition(next.screenTravel == ClockWave.height && back.screenTravel == next.screenTravel)
        precondition(remaining.screenTravel == -next.screenTravel)
        let midpoint = base.next("−12:59", seconds: 779, remaining: true, animate: true)
        precondition(midpoint.delays.isEmpty && midpoint.signDelay == 0)
        precondition(midpoint.screenTravel == remaining.screenTravel)
        let direct = base.next("−10:00", seconds: 779, remaining: true, animate: false)
        precondition(direct.signDelay == nil && direct.delays.isEmpty)
        let stop = remaining.next("−10:00", seconds: 780, remaining: true, animate: false)
        precondition(stop.generation != remaining.generation)
        var scrub = stop
        for i in 0..<120 {
            scrub = scrub.next(String(format: "−00:%02d", i % 60), seconds: i, remaining: true, animate: false)
            precondition(scrub.generation == stop.generation && scrub.delays.isEmpty && scrub.signDelay == nil)
        }
        let resumed = scrub.next("−00:58", seconds: 120, remaining: true, animate: true)
        precondition(resumed.delays == [4:0] && resumed.generation == scrub.generation)
        precondition(ClockWave.readingWidth(for: "5:00") == 39)
        precondition(ClockWave.readingWidth(for: "10:00") == 48)
        precondition(ClockWave.readingWidth(for: "1:00:00") == 61)
        precondition(ClockWave.readingWidth(for: "99:59:59") == 70)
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
            precondition(view.responds(to: NSSelectorFromString("readingWidthForTotal:")))
            precondition(view.responds(to: NSSelectorFromString("signTransitionDuration")))
            precondition(view.hitTest(.zero) == nil)
            view.update("12:59", elapsed: 779, remaining: false, animate: false)
            view.layoutSubtreeIfNeeded()
            view.update("13:00", elapsed: 780, remaining: false, animate: true)
            let host = view.subviews.first!
            if CommandLine.arguments.contains("--bitmap-clock") {
                precondition(!(host is NSHostingView<ClockDigits>))
            } else {
                let swiftHost = host as! NSHostingView<ClockDigits>
                precondition(swiftHost.rootView.native == !CommandLine.arguments.contains("--custom-clock"))
                precondition(swiftHost.sizingOptions.isEmpty && swiftHost.appearance?.name == .darkAqua)
                precondition(view.isFlipped == swiftHost.isFlipped)
                precondition(view.readingWidth(for: "59:59") == 48)
                let liveModel = swiftHost.rootView.model
                for second in 0..<60 {
                    view.update(String(format: "00:%02d", second), elapsed: second, remaining: false, animate: false)
                    precondition(swiftHost.isHidden && liveModel.frame.text == "13:00")
                }
                // Releasing on the same sample must restore the host without
                // rolling across the seek. Resume rolling at the next tick.
                view.update("00:59", elapsed: 59, remaining: false, animate: true)
                precondition(!swiftHost.isHidden && liveModel.frame.text == "00:59" && liveModel.frame.delays.isEmpty)
                view.update("01:00", elapsed: 60, remaining: false, animate: true)
                precondition(liveModel.frame.delays == [4:0, 3:0.04, 1:0.08])
                view.update("01:00", elapsed: 60, remaining: false, animate: false)
                precondition(swiftHost.isHidden)
                view.resetReading()
                precondition(!swiftHost.isHidden && liveModel.frame.seconds == -1)
            }
            for (nextText, duration) in [("06:45", 0.20), ("08:15", 0.24), ("19:23", 0.32)] {
                view.resetReading()
                view.update("−06:45", elapsed: 495, remaining: true, animate: false)
                view.update(nextText, elapsed: 495, remaining: false, animate: true)
                precondition(abs(view.signTransitionDuration - duration) < 1e-8)
            }
            view.resetReading()
            let bounds = host.frame
            for text in ["13:00", "13:01", "13:02", "−01:11", "−01:10"] {
                for moving in [false, true, false] {
                    view.update(text, elapsed: 780, remaining: text.hasPrefix("−"), animate: moving)
                    view.layoutSubtreeIfNeeded()
                    precondition(view.subviews.first === host && host.frame == bounds)
                }
            }
            view.resetReading()

            // Inspect the actual animation installed by the bitmap fallback.
            // Sample the final discrete step, then remove it and compare against
            // both the model layer and a freshly rendered static clock.
            for scale: CGFloat in [1, 2] {
                let size = CGSize(width: 95.25, height: 30)
                let strip = ClockStrip()
                let still = ClockStrip()
                for total in ["5:00", "99:59:59", "277777777:46:40"] {
                    let width = strip.readingWidth(for: total, scale: scale)
                    let frame = ClockWave.Frame(text: "−" + total, seconds: 0, remaining: true)
                    strip.display(frame, size: CGSize(width: width, height: 30), scale: scale, animate: false)
                    precondition(strip.root.sublayers!.first!.frame.minX == 0)
                    precondition(strip.root.sublayers!.last!.frame.maxX == width)
                }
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
                let countdown = toggled.next("−09:59", seconds: 781, remaining: true, animate: true)
                let restored = countdown.next("12:59", seconds: 779, remaining: false, animate: true)
                let signOut = midpoint.next("12:59", seconds: 779, remaining: false, animate: true)
                var cases = [next, toggled, countdown, restored, midpoint, signOut]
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
                                // Core Animation's unflipped +Y is screen up.
                                let travel = -target.screenTravel
                                precondition(item.position.y - samples.first!.doubleValue == travel)
                                for (a, b) in zip(samples, samples.dropFirst()) {
                                    precondition((b.doubleValue - a.doubleValue) * travel >= 0)
                                }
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
            @MainActor func bitmap(scale: CGFloat, flipped: Bool, paint: (CGContext) -> Void) -> Data {
                let w = Int(96 * scale), h = Int(30 * scale)
                var bytes = Data(count: w * h * 4)
                bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                    let context = CGContext(data: buffer.baseAddress, width: w, height: h,
                        bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    if flipped { context.translateBy(x: 0, y: CGFloat(h)) }
                    context.scaleBy(x: scale, y: flipped ? -scale : scale)
                    paint(context)
                }
                precondition(bytes.contains { $0 != 0 })
                return bytes
            }
            @MainActor func raster(_ state: ClockWave.Frame, native: Bool, scale: CGFloat, flipped: Bool = false) -> Data {
                model.frame = state
                let content = ClockDigits(model: model, native: native)
                    .frame(width: 96, height: 30)
                    .environment(\.displayScale, scale)
                let renderer = ImageRenderer(content: content)
                renderer.scale = scale
                var bytes = Data()
                renderer.render(rasterizationScale: scale) { size, draw in
                    precondition(size == CGSize(width: 96, height: 30))
                    bytes = bitmap(scale: scale, flipped: flipped, paint: draw)
                }
                precondition(!bytes.isEmpty)
                return bytes
            }
            view.setFrameSize(CGSize(width: 96, height: 30))
            view.update("00:00", elapsed: 0, remaining: false, animate: false)
            for scale: CGFloat in [1, 2] {
                let atlas = ClockAtlas(scale: scale)!
                for label in ["1:23", "−01:45", "06:07", "−09:58", "−10:00:00", "99:59:59"] {
                    let state = ClockWave.Frame(text: label, seconds: 0, remaining: label.hasPrefix("−"))
                    // Reference the same flipped presentation coordinates as NSHostingView.
                    let expected = raster(state, native: true, scale: scale, flipped: true)
                    let preview = bitmap(scale: scale, flipped: false) { context in
                        atlas.draw(label, in: CGRect(x: 0, y: 0, width: 96, height: 30), context: context)
                    }
                    precondition(preview == expected)
                    // A detached ClockView uses its 2x fallback. Exercise NSView.draw
                    // with AppKit's flipped CTM and compare rows in display order.
                    if scale == 2 && host is NSHostingView<ClockDigits> {
                        view.update(label, elapsed: 0, remaining: state.remaining, animate: false)
                        let actual = bitmap(scale: scale, flipped: view.isFlipped) { context in
                            NSGraphicsContext.saveGraphicsState()
                            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: view.isFlipped)
                            view.draw(view.bounds)
                            NSGraphicsContext.restoreGraphicsState()
                        }
                        let row = Int(96 * scale) * 4
                        for y in stride(from: 0, to: actual.count, by: row) {
                            let source = expected.count - y - row
                            precondition(actual[y..<(y+row)] == expected[source..<(source+row)])
                        }
                    }
                }
                for state in [next, remaining, back, midpoint] {
                    let still = state.next(state.text, seconds: state.seconds, remaining: state.remaining, animate: false)
                    let expected = raster(still, native: true, scale: scale)
                    precondition(raster(state, native: true, scale: scale) == expected)
                    precondition(raster(still, native: false, scale: scale) == expected)
                }
                // Only the reserved sign cell changes for equal readings.
                for label in ["9:59", "10:00", "9:59:59", "10:00:00"] {
                    let elapsed = ClockWave.Frame(text: label, seconds: 0)
                    let negative = ClockWave.Frame(text: "−" + label, seconds: 0, remaining: true)
                    let digits = raster(elapsed, native: true, scale: scale)
                    let signed = raster(negative, native: true, scale: scale)
                    let left = Int((96 - ClockWave.readingWidth(for: label)) * scale)
                    let right = left + Int(ClockWave.signWidth * scale)
                    let stride = Int(96 * scale)
                    var changed = 0
                    for i in digits.indices where digits[i] != signed[i] {
                        let x = (i / 4) % stride
                        precondition(x >= left && x < right)
                        changed += 1
                    }
                    precondition(changed > 0)
                }
            }
            print("PASS: 1x and 2x clock endpoint pixel parity")
        }
        print("PASS: clock wave direction, timing, rollover, discontinuities and motion suppression")
    }
}

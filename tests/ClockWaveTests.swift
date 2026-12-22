import Foundation
import AppKit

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
        }
        print("PASS: clock wave direction, timing, rollover, discontinuities and motion suppression")
    }
}

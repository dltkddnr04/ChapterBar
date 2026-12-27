import Foundation

// Position is the stable identity of a glyph. Separators never consume a beat.
struct ClockWave {
    static let height = 20.0
    // Integral cells keep the same origin at 1x and 2x. The sign slot stays
    // reserved when showing elapsed time, including across hour rollovers.
    static let digitWidth = 9.0
    static let separatorWidth = 4.0
    static let signWidth = 8.0
    static func width(of character: Character) -> Double {
        switch character {
        case "−", " ": return signWidth
        case ":": return separatorWidth
        default: return digitWidth
        }
    }
    static func readingWidth(for total: String) -> Double {
        total.reduce(signWidth) { $0 + width(of: $1) }
    }
    // A rigid translation on the physical pixel grid. The resting transform is zero.
    static func offset(_ distance: Double, scale: Double) -> Double {
        (distance * scale).rounded() / scale
    }

    static let duration = 0.20
    // numericText uses its own settling spring. Speed up the motion, not
    // the delay between digits, so it settles well before the next tick.
    static let numericSpeed = 2.5
    static func delays(from old: String, to new: String) -> [Int: Double] {
        let a = Array(old), b = Array(new)
        guard a.count == b.count else { return [:] }
        let indices = b.indices.reversed().filter { a[$0] != b[$0] && b[$0].isNumber }
        let beat = min(0.04, 0.12 / Double(max(1, indices.count - 1)))
        return Dictionary(uniqueKeysWithValues: indices.enumerated().map { ($0.element, Double($0.offset) * beat) })
    }

    struct Frame {
        var text = ""
        var seconds = -1
        var remaining = false
        var delays: [Int: Double] = [:]
        var generation = 0

        // Reserve a sign cell independently of the time field so toggling never
        // changes the identity of digits or separators.
        var digits: String { remaining ? String(text.dropFirst()) : text }
        var signDelay: Double? = nil

        // Positive is down on screen. Match the outgoing glyph of Apple's
        // numericText, including carries and changes of the time display.
        var screenTravel: Double { remaining ? -ClockWave.height : ClockWave.height }

        func next(_ value: String, seconds: Int, remaining: Bool, animate: Bool) -> Frame {
            // Interrupt a running transition once. Subsequent scrub samples
            // update the existing cells instead of rebuilding the SwiftUI tree.
            let interrupted = !delays.isEmpty || signDelay != nil
            var next = Frame(text: value, seconds: seconds, remaining: remaining,
                             generation: interrupted ? generation + 1 : generation)
            let toggle = self.remaining != remaining
            guard animate, self.seconds >= 0, digits.count == next.digits.count,
                  toggle || seconds == self.seconds + 1 else { return next }
            next.generation = generation
            next.delays = ClockWave.delays(from: digits, to: next.digits)
            if toggle { next.signDelay = next.delays.values.max() ?? 0 }
            return next
        }
    }
}

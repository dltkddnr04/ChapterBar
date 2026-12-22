import Foundation

// Position is the stable identity of a glyph. Separators never consume a beat.
struct ClockWave {
    static let height = 20.0
    // A rigid translation on the physical pixel grid. The resting transform is zero.
    static func offset(_ distance: Double, scale: Double) -> Double {
        (distance * scale).rounded() / scale
    }

    static let duration = 0.20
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

        func next(_ value: String, seconds: Int, remaining: Bool, animate: Bool) -> Frame {
            let roll = animate && self.seconds >= 0 && seconds == self.seconds + 1 &&
                self.remaining == remaining && text.count == value.count
            return Frame(text: value, seconds: seconds, remaining: remaining,
                         delays: roll ? ClockWave.delays(from: text, to: value) : [:],
                         generation: roll ? generation : generation + 1)
        }
    }
}

import AppKit
import SwiftUI

@available(macOS 14.0, *)
final class ClockModel: ObservableObject {
    @Published var frame = ClockWave.Frame()
}

@available(macOS 14.0, *)
private struct VerticalShift: AnimatableModifier {
    @Environment(\.displayScale) private var scale
    var animatableData: Double

    init(_ distance: Double) { animatableData = distance }

    func body(content: Content) -> some View {
        content.offset(y: ClockWave.offset(animatableData, scale: scale))
    }
}

@available(macOS 14.0, *)
private struct DigitCell: View {
    let character: Character
    let remaining: Bool
    let delay: Double?
    let width: CGFloat
    var native = false

    var body: some View {
        let travel = remaining ? -ClockWave.height : ClockWave.height
        Color.clear
            .frame(width: width, height: ClockWave.height)
            .overlay {
                if native && character.isNumber {
                    // Keep the same Text identity and geometry at rest and in motion.
                    Text(verbatim: String(character))
                        .fixedSize()
                        .contentTransition(.numericText(countsDown: remaining))
                } else {
                    // The sign is not a number. Slide it in its own reserved cell.
                    Text(verbatim: String(character))
                        .fixedSize()
                        .id(character)
                        .transition(.asymmetric(
                            insertion: .modifier(active: VerticalShift(travel), identity: VerticalShift(0)),
                            removal: .modifier(active: VerticalShift(-travel), identity: VerticalShift(0))
                        ))
                }
            }
            .clipped()
            .animation(delay.map { Animation.easeOut(duration: ClockWave.duration).delay($0) },
                       value: character)
    }
}

@available(macOS 14.0, *)
struct ClockDigits: View {
    @ObservedObject var model: ClockModel
    let native: Bool
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)
    private static let digitWidth = ("0" as NSString).size(withAttributes: [.font: font]).width

    var body: some View {
        let snapshot = model.frame
        let characters = Array(snapshot.digits)
        HStack(spacing: 0) {
            DigitCell(character: snapshot.remaining ? "−" : " ", remaining: snapshot.remaining,
                      delay: snapshot.signDelay, width: ("−" as NSString).size(withAttributes: [.font: Self.font]).width)
            ForEach(characters.indices, id: \.self) { index in
                let character = characters[index]
                if character.isNumber {
                    DigitCell(character: character, remaining: snapshot.remaining,
                              delay: snapshot.delays[index], width: Self.digitWidth, native: native)
                } else {
                    Text(verbatim: String(character))
                }
            }
        }
        .font(Font(Self.font))
        .foregroundColor(.white)
        .fixedSize()
        .id(snapshot.generation)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .clipped()
        .allowsHitTesting(false)
    }
}

// The host is display-only. AppKit retains gesture ownership and clock layout.
@available(macOS 14.0, *)
@objc(CBClockView) final class ClockView: NSView {
    private let model = ClockModel()
    private var rolling = false
    override init(frame: NSRect) {
        super.init(frame: frame)
        let native = !ProcessInfo.processInfo.arguments.contains("--custom-clock")
        let host = NSHostingView(rootView: ClockDigits(model: model, native: native))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    @objc(updateReading:elapsed:remaining:animate:)
    func update(_ text: String, elapsed: Int, remaining: Bool, animate: Bool) {
        let old = model.frame
        let stop = rolling && !animate
        rolling = animate
        guard stop || old.text != text || old.remaining != remaining || old.seconds != elapsed else { return }
        model.frame = old.next(text, seconds: elapsed, remaining: remaining, animate: animate)
    }

    @objc func resetReading() {
        rolling = false
        if model.frame.seconds >= 0 { model.frame = ClockWave.Frame(generation: model.frame.generation + 1) }
    }
}

import AppKit
import SwiftUI

@available(macOS 14.0, *)
private final class ClockModel: ObservableObject {
    @Published var frame = ClockWave.Frame()
}

@available(macOS 14.0, *)
private struct ClockDigits: View {
    @ObservedObject var model: ClockModel
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)
    private static let digitWidth = ("0" as NSString).size(withAttributes: [.font: font]).width

    var body: some View {
        let snapshot = model.frame
        let characters = Array(snapshot.text)
        HStack(spacing: 0) {
            ForEach(characters.indices, id: \.self) { index in
                let character = characters[index]
                if character.isNumber {
                    Text(verbatim: String(character))
                        .contentTransition(.numericText(countsDown: snapshot.remaining))
                        .animation(snapshot.delays[index].map {
                            Animation.easeOut(duration: ClockWave.duration).delay($0)
                        }, value: character)
                        .frame(width: Self.digitWidth)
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
    override init(frame: NSRect) {
        super.init(frame: frame)
        let host = NSHostingView(rootView: ClockDigits(model: model))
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
        guard old.text != text || old.remaining != remaining || old.seconds != elapsed else { return }
        model.frame = old.next(text, seconds: elapsed, remaining: remaining, animate: animate)
    }

    @objc func resetReading() {
        if model.frame.seconds >= 0 { model.frame = ClockWave.Frame(generation: model.frame.generation + 1) }
    }
}

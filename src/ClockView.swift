import AppKit
import SwiftUI
import QuartzCore
import CoreText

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

// A digit keeps the exact same bitmap and layer when the animation is removed.
// The outgoing layer rests outside its clip. There is no completion redraw.
@available(macOS 14.0, *)
@MainActor final class ClockStrip {
    let root = CALayer()
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)
    private var scale: CGFloat = 0
    private var images: [Character: CGImage] = [:]
    private var characters: [Character] = []
    private var cells: [CALayer] = []
    private var generation = -1

    init() { root.masksToBounds = true }

    private func bitmap(_ c: Character) -> CGImage {
        if let image = images[c] { return image }
        let text = NSAttributedString(string: String(c), attributes: [.font: font, .foregroundColor: NSColor.white])
        let line = CTLineCreateWithAttributedString(text)
        let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
        let width = Int(ceil(advance * scale))
        let height = Int(ClockWave.height * scale)
        let context = CGContext(data: nil, width: max(1, width), height: height,
                                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: scale, y: scale)
        context.setShouldSmoothFonts(false)
        let baseline = (ClockWave.height - font.ascender - font.descender) / 2
        context.textPosition = CGPoint(x: (CGFloat(width) / scale - advance) / 2,
                                       y: ClockWave.offset(baseline, scale: scale))
        CTLineDraw(line, context)
        let image = context.makeImage()!
        images[c] = image
        return image
    }

    private func layer(in parent: CALayer) -> CALayer {
        let item = CALayer()
        item.anchorPoint = .zero
        item.contentsScale = scale
        item.minificationFilter = .nearest
        item.magnificationFilter = .nearest
        parent.addSublayer(item)
        return item
    }

    private func slide(_ item: CALayer, from: CGFloat, to: CGFloat, begin: CFTimeInterval) {
        let move = CAKeyframeAnimation(keyPath: "position.y")
        // Snap every sample, including the endpoint, to the backing grid.
        let steps = 24
        move.values = (0...steps).map { i -> NSNumber in
            let u = 1 - Double(i) / Double(steps)
            return NSNumber(value: ClockWave.offset(to + (from - to) * u * u * u, scale: scale))
        }
        move.calculationMode = .discrete
        move.beginTime = begin
        move.duration = ClockWave.duration
        move.fillMode = .backwards
        item.add(move, forKey: "roll")
    }

    func display(_ state: ClockWave.Frame, size: CGSize, scale requested: CGFloat, animate: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let text: [Character] = [state.remaining ? "−" : " "] + Array(state.digits)
        let rebuild = scale != requested || cells.count != text.count
        if rebuild {
            scale = requested
            images.removeAll()
            root.contentsScale = scale
            root.sublayers = nil
            cells = text.map { _ in
                let cell = layer(in: root)
                cell.masksToBounds = true
                _ = layer(in: cell)
                _ = layer(in: cell)
                return cell
            }
        }
        let snap = rebuild || !animate || generation != state.generation
        let start = root.convertTime(CACurrentMediaTime(), from: nil)
        var right = ClockWave.offset(size.width, scale: scale)
        let y = ClockWave.offset((size.height - ClockWave.height) / 2, scale: scale)
        for i in text.indices.reversed() {
            let cell = cells[i]
            let glyph = bitmap(i == 0 ? "−" : text[i])
            let width = CGFloat(glyph.width) / scale
            right -= width
            cell.frame = CGRect(x: right, y: y, width: width, height: ClockWave.height)
            if !snap && characters[i] == text[i] { continue }
            let old = cell.sublayers![0], current = cell.sublayers![1]
            old.removeAllAnimations()
            current.removeAllAnimations()
            old.bounds = cell.bounds
            current.bounds = cell.bounds
            let travel = state.remaining ? -ClockWave.height : ClockWave.height
            old.position = CGPoint(x: 0, y: travel)
            current.position = .zero
            let delay = i == 0 ? state.signDelay : state.delays[i - 1]
            if !snap, let delay = delay {
                old.contents = current.contents
                slide(old, from: 0, to: travel, begin: start + delay)
                slide(current, from: -travel, to: 0, begin: start + delay)
            } else {
                old.contents = nil
            }
            if text[i] == " " { current.contents = nil } else { current.contents = glyph }
        }
        generation = state.generation
        characters = text
    }

    func clear() {
        root.sublayers = nil
        cells.removeAll()
        characters.removeAll()
    }
}

// The host is display-only. AppKit retains gesture ownership and clock layout.
@available(macOS 14.0, *)
@objc(CBClockView) final class ClockView: NSView {
    private let model = ClockModel()
    private var rolling = false
    private var strip: ClockStrip?
    private var backing: CGFloat { window?.backingScaleFactor ?? 2 }
    override init(frame: NSRect) {
        super.init(frame: frame)
        let args = ProcessInfo.processInfo.arguments
        let host: NSView
        if args.contains("--native-clock") || args.contains("--custom-clock") {
            let swiftHost = NSHostingView(rootView: ClockDigits(model: model, native: !args.contains("--custom-clock")))
            swiftHost.sizingOptions = []
            host = swiftHost
        } else {
            let pixels = ClockStrip()
            strip = pixels
            host = NSView(frame: bounds)
            host.layer = pixels.root
            host.wantsLayer = true
        }
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    override func layout() {
        super.layout()
        if model.frame.seconds >= 0 {
            strip?.display(model.frame, size: bounds.size, scale: backing, animate: true)
        }
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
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
        strip?.display(model.frame, size: bounds.size, scale: backing, animate: animate)
    }

    @objc func resetReading() {
        rolling = false
        strip?.clear()
        if model.frame.seconds >= 0 { model.frame = ClockWave.Frame(generation: model.frame.generation + 1) }
    }
}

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
    let model: ClockModel
    var animatableData: Double

    func body(content: Content) -> some View {
        // SwiftUI retains the removal transition of the *old* cell. Look up
        // the destination here so both cells travel in the same direction.
        let distance = animatableData * model.frame.screenTravel
        content.offset(y: ClockWave.offset(distance, scale: scale))
    }
}

@available(macOS 14.0, *)
private struct DigitCell: View {
    let character: Character
    let model: ClockModel
    let delay: Double?
    let width: CGFloat
    var native = false

    var body: some View {
        Color.clear
            .frame(width: width, height: ClockWave.height)
            .overlay {
                if native && character.isNumber {
                    // Keep the same Text identity and geometry at rest and in motion.
                    Text(verbatim: String(character))
                        .fixedSize()
                        .contentTransition(.numericText(countsDown: model.frame.remaining))
                } else {
                    // The sign and custom digits share the same screen motion.
                    Text(verbatim: String(character))
                        .fixedSize()
                        .id(character)
                        .transition(.asymmetric(
                            insertion: .modifier(active: VerticalShift(model: model, animatableData: -1),
                                                 identity: VerticalShift(model: model, animatableData: 0)),
                            removal: .modifier(active: VerticalShift(model: model, animatableData: 1),
                                               identity: VerticalShift(model: model, animatableData: 0))
                        ))
                }
            }
            .clipped()
            .animation(delay.map {
                Animation.easeOut(duration: ClockWave.duration)
                    .speed(native ? ClockWave.numericSpeed : 1).delay($0)
            }, value: character)
    }
}

@available(macOS 14.0, *)
struct ClockDigits: View {
    @ObservedObject var model: ClockModel
    let native: Bool
    fileprivate static let font = NSFont.monospacedDigitSystemFont(ofSize: 14.5, weight: .regular)

    var body: some View {
        let snapshot = model.frame
        let characters = Array(snapshot.digits)
        HStack(spacing: 0) {
            DigitCell(character: snapshot.remaining ? "−" : " ", model: model,
                      delay: snapshot.signDelay, width: ClockWave.signWidth)
            ForEach(characters.indices, id: \.self) { index in
                let character = characters[index]
                if character.isNumber {
                    DigitCell(character: character, model: model,
                              delay: snapshot.delays[index], width: ClockWave.digitWidth, native: native)
                } else {
                    Text(verbatim: String(character))
                        .fixedSize()
                        .frame(width: ClockWave.separatorWidth)
                }
            }
        }
        .font(Font(Self.font))
        .foregroundColor(.white)
        .fixedSize()
        .id(snapshot.generation)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .clipped()
        // Composite just the changing reading, never the track or duration.
        .drawingGroup()
        .allowsHitTesting(false)
    }
}

// A digit keeps the exact same bitmap and layer when the animation is removed.
// The outgoing layer rests outside its clip. There is no completion redraw.
@available(macOS 14.0, *)
@MainActor final class ClockStrip {
    let root = CALayer()
    fileprivate let font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .regular)
    private var scale: CGFloat = 0
    private var images: [Character: CGImage] = [:]
    private var characters: [Character] = []
    private var cells: [CALayer] = []
    private var generation = -1

    init() { root.masksToBounds = true }

    private func line(for character: Character) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: String(character),
            attributes: [.font: font, .foregroundColor: NSColor.white]))
    }

    func readingWidth(for total: String, scale: CGFloat) -> CGFloat {
        // Each glyph has its own pixel-rounded backing, including the sign.
        func width(_ c: Character) -> CGFloat {
            ceil(CTLineGetTypographicBounds(line(for: c), nil, nil, nil) * scale) / scale
        }
        let digit = width("0"), separator = width(":")
        return total.reduce(width("−")) { $0 + ($1 == ":" ? separator : digit) }
    }

    private func bitmap(_ c: Character) -> CGImage {
        if let image = images[c] { return image }
        let line = line(for: c)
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
            // The bitmap host is an unflipped NSView. Its layer's +Y is up.
            let travel = -state.screenTravel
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

// During a scrub, draw the same resting glyphs without publishing each
// intermediate position to SwiftUI. Cache one small strip per backing scale.
@available(macOS 14.0, *)
@MainActor struct ClockAtlas {
    let scale: CGFloat
    private let pixels: [Character: CGImage]

    init?(scale: CGFloat) {
        let glyphs = "−:0123456789"
        let model = ClockModel()
        model.frame = ClockWave.Frame(text: glyphs, seconds: 0, remaining: true)
        let content = ClockDigits(model: model, native: true)
            .frame(width: ClockWave.readingWidth(for: model.frame.digits), height: ClockWave.height)
            .environment(\.displayScale, scale)
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        // NSHostingView rasterizes with a flipped transform. Using the default
        // cgImage and flipping only the finished pixels shifts the baseline.
        var bitmap: CGImage?
        renderer.render(rasterizationScale: scale) { size, draw in
            let w = Int(size.width * scale), h = Int(size.height * scale)
            guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.translateBy(x: 0, y: CGFloat(h))
            context.scaleBy(x: scale, y: -scale)
            draw(context)
            bitmap = context.makeImage()
        }
        guard let image = bitmap else { return nil }
        var x: CGFloat = 0
        var cells = [Character: CGImage]()
        for ch in glyphs {
            let width = CGFloat(ClockWave.width(of: ch)) * scale
            let rect = CGRect(x: x, y: 0, width: width, height: CGFloat(image.height))
            guard let cell = image.cropping(to: rect) else { return nil }
            cells[ch] = cell
            x += width
        }
        self.scale = scale
        pixels = cells
    }

    func draw(_ text: String, in bounds: CGRect, context: CGContext) {
        var x = bounds.maxX
        let y = ClockWave.offset(bounds.midY - ClockWave.height / 2, scale: scale)
        for ch in text.reversed() {
            guard let image = pixels[ch] else { continue }
            let width = CGFloat(image.width) / scale
            x -= width
            context.draw(image, in: CGRect(x: x, y: y, width: width, height: ClockWave.height))
        }
    }
}

// The host is display-only. AppKit retains gesture ownership and clock layout.
@available(macOS 14.0, *)
@objc(CBClockView) final class ClockView: NSView {
    // Match NSHostingView's coordinate system at the composition boundary.
    override var isFlipped: Bool { true }
    private let model = ClockModel()
    private var live: NSHostingView<ClockDigits>?
    private var atlas: ClockAtlas?
    private var preview: ClockWave.Frame?
    private var rolling = false
    private var strip: ClockStrip?
    private var backing: CGFloat { window?.backingScaleFactor ?? 2 }
    override init(frame: NSRect) {
        super.init(frame: frame)
        let args = ProcessInfo.processInfo.arguments
        let host: NSView
        if !args.contains("--bitmap-clock") {
            let swiftHost = NSHostingView(rootView: ClockDigits(model: model, native: !args.contains("--custom-clock")))
            swiftHost.sizingOptions = []
            // The Touch Bar appearance substitutes different system font
            // metrics at rest than numericText uses during the transition.
            swiftHost.appearance = NSAppearance(named: .darkAqua)
            live = swiftHost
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
        if let preview, atlas?.scale != backing {
            model.frame = preview
            clearPreview()
        }
        needsLayout = true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        guard let preview else { return }
        atlas?.draw(preview.text, in: bounds, context: context)
    }
    private func clearPreview() {
        guard preview != nil else { return }
        preview = nil
        live?.isHidden = false
        needsDisplay = true
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    @objc(readingWidthForTotal:)
    func readingWidth(for total: String) -> CGFloat {
        strip?.readingWidth(for: total, scale: backing) ?? CGFloat(ClockWave.readingWidth(for: total))
    }

    // The sign follows only the digits that changed in this particular wave.
    @objc var signTransitionDuration: Double {
        ClockWave.duration + (model.frame.signDelay ?? 0)
    }

    // Count the empty sign cell and the first glyph's side bearing as
    // whitespace. Measure a representative zero once per format so the
    // gutter doesn't breathe when the leading digit rolls over.
    @objc(readingInsetForRemaining:)
    func readingInset(remaining: Bool) -> CGFloat {
        let character: Character = remaining ? "−" : "0"
        let font = strip?.font ?? ClockDigits.font
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(character),
                                                                      attributes: [.font: font]))
        let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
        let width = strip == nil ? ClockWave.width(of: character) : ceil(advance * backing) / backing
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).minX
        let bearing = max(0, (width - advance) / 2 + ink)
        // The leading vertical edge of the minus covers its first pixel.
        if remaining { return floor(bearing * backing) / backing }
        let sign = strip?.readingWidth(for: "", scale: backing) ?? CGFloat(ClockWave.signWidth)
        return sign + CGFloat(ClockWave.offset(bearing, scale: backing))
    }

    @objc(updateReading:elapsed:remaining:animate:)
    func update(_ text: String, elapsed: Int, remaining: Bool, animate: Bool) {
        let old = preview ?? model.frame
        let stop = rolling && !animate
        rolling = animate
        guard stop || (animate && preview != nil) || old.text != text ||
              old.remaining != remaining || old.seconds != elapsed else { return }
        // On release, seed the native view with the final seek position.
        // Only the next ordinary tick should animate.
        let frame = old.next(text, seconds: elapsed, remaining: remaining, animate: animate && preview == nil)
        if let live, !animate, old.seconds >= 0 {
            if atlas?.scale != backing { atlas = ClockAtlas(scale: backing) }
            if atlas != nil {
                preview = frame
                if !live.isHidden { live.isHidden = true }
                needsDisplay = true
                return
            }
        }
        model.frame = frame
        clearPreview()
        strip?.display(model.frame, size: bounds.size, scale: backing, animate: animate)
    }

    @objc func resetReading() {
        rolling = false
        clearPreview()
        strip?.clear()
        if model.frame.seconds >= 0 { model.frame = ClockWave.Frame(generation: model.frame.generation + 1) }
    }
}

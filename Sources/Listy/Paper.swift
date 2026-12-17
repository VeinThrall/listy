import SwiftUI
import AppKit

// Real paper: sticky notes that curl and catch the light, kitchen tickets printed on thermal paper,
// handwriting, a red pen, rubber stamps. Drawn with plain shapes and one small grain picture (no Canvas:
// it crashed on Intel Macs before).

// MARK: - Ink and type

enum Ink {
    /// Felt-tip pen on a sticky note.
    static let pen = Color(hex: 0x23262E)
    /// Red pen: due dates, ticks and stamps.
    static let red = Color(hex: 0xC0392B)
    /// Blue ballpoint: your own notes on a ticket.
    static let blue = Color(hex: 0x23479B)
    /// A ticket printer's ink.
    static let print = Color(hex: 0x2D2B28)
    /// Rust orange: due soon.
    static let soon = Color(hex: 0xB0521C)
    /// Violet: no due date.
    static let violet = Color(hex: 0x5A3E97)
}

extension Font {
    /// Handwriting (Noteworthy, which comes with every Mac).
    static func hand(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Noteworthy-Bold" : "Noteworthy-Light", size: size)
    }

    /// What a kitchen ticket printer prints.
    static func receipt(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Lighter and darker shades of a paper color.
enum PaperTone {
    static func mix(_ c: UInt32, toward t: UInt32, _ f: Double) -> UInt32 {
        func part(_ v: UInt32, _ shift: UInt32) -> Double { Double((v >> shift) & 0xFF) }
        func blend(_ shift: UInt32) -> UInt32 {
            let a = part(c, shift), b = part(t, shift)
            return UInt32(max(0, min(255, (a + (b - a) * f).rounded())))
        }
        return (blend(16) << 16) | (blend(8) << 8) | blend(0)
    }

    static func lighter(_ c: UInt32, _ f: Double) -> UInt32 { mix(c, toward: 0xFFFFFF, f) }
    static func darker(_ c: UInt32, _ f: Double) -> UInt32 { mix(c, toward: 0x000000, f) }

    /// The same number every time for the same task, so its ticket number and torn edge never change.
    static func seed(_ text: String) -> Int {
        var h: UInt32 = 2_166_136_261
        for b in text.utf8 {
            h ^= UInt32(b)
            h = h &* 16_777_619
        }
        return Int(h & 0x7FFF_FFFF)
    }
}

// MARK: - Paper grain

enum Grain {
    /// A small tile of paper fibres, made once.
    static let tile: CGImage? = make(size: 192, seed: 0x5EED_1234)

    static func make(size: Int, seed: UInt32) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: size * size)
        var s = seed
        func next() -> UInt32 {
            s = s &* 1_664_525 &+ 1_013_904_223
            return s
        }
        for i in bytes.indices {
            bytes[i] = UInt8(216 + Int(next() >> 24) % 40)
        }
        // A few longer fibres.
        for _ in 0..<90 {
            let x0 = Int(next() >> 16) % size
            let y0 = Int(next() >> 16) % size
            let length = 5 + Int(next() >> 27)
            let slope = Int(next() >> 30)
            for k in 0..<length {
                let x = (x0 + k) % size
                let y = (y0 + (slope == 0 ? 0 : k / (slope + 2))) % size
                bytes[y * size + x] = 204
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Paper fibres over a surface.
struct GrainOverlay: View {
    var strength: Double = 0.45

    var body: some View {
        if let tile = Grain.tile {
            Image(decorative: tile, scale: 2)
                .resizable(resizingMode: .tile)
                .blendMode(.multiply)
                .opacity(strength)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Sticky note paper

/// A sticky note's outline: square, with the bottom edge lifted a hair where the paper curls.
struct PostItShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 0.6, y: r.maxY - 2))
        p.addQuadCurve(to: CGPoint(x: r.minX + 0.6, y: r.maxY - 1.2), control: CGPoint(x: r.midX, y: r.maxY + 1.4))
        p.closeSubpath()
        return p
    }
}

/// Sticky note paper: flat where the glue holds it, curling a little at the bottom, with a shadow that's
/// deepest under the two lifted corners.
struct PostItPaper: View {
    let color: UInt32
    var lifted: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            let cornerShade: Double = lifted ? 0.3 : 0.2
            let cornerHeight: CGFloat = lifted ? 24 : 12
            ZStack {
                HStack(spacing: 0) {
                    Ellipse().fill(Color.black.opacity(cornerShade))
                        .frame(width: w * 0.46, height: cornerHeight)
                        .rotationEffect(.degrees(-6))
                    Spacer(minLength: 0)
                    Ellipse().fill(Color.black.opacity(cornerShade))
                        .frame(width: w * 0.46, height: cornerHeight)
                        .rotationEffect(.degrees(6))
                }
                .frame(width: w - 8)
                .blur(radius: lifted ? 10 : 4.5)
                .offset(y: h / 2 - (lifted ? -4 : 6))
                PostItShape()
                    .fill(LinearGradient(colors: [Color(hex: PaperTone.lighter(color, 0.22)), Color(hex: color), Color(hex: PaperTone.darker(color, 0.05))],
                                         startPoint: .top, endPoint: .bottom))
                GrainOverlay(strength: 0.5)
                    .clipShape(PostItShape())
                // Where the glue strip ends and the paper starts to lift.
                Rectangle()
                    .fill(Color.black.opacity(0.04))
                    .frame(width: w, height: 1)
                    .offset(y: -h / 2 + h * 0.19)
                // Light catching the curl along the bottom.
                PostItShape()
                    .fill(LinearGradient(colors: [Color.clear, Color.white.opacity(0.2)], startPoint: UnitPoint(x: 0.5, y: 0.8), endPoint: .bottom))
            }
            .frame(width: w, height: h)
        }
        .accessibilityHidden(true)
    }
}

/// Classic sticky-note colors, a little muted, like real paper under room light.
enum PostIt {
    static let canary: UInt32 = 0xFCF0A0
    static let pink: UInt32 = 0xF8D3DC
    static let blue: UInt32 = 0xCFE3F4
    static let green: UInt32 = 0xD5ECC7
    static let orange: UInt32 = 0xFAD8B6
    static let lilac: UInt32 = 0xE3DAF3
    static let all: [UInt32] = [canary, pink, blue, green, orange, lilac]

    /// A station's color as a real sticky-note color: the classic pad color nearest its hue, so a pale pink
    /// station is a pink sticky note and a blue one is blue. White or grey stations get canary yellow.
    static func paper(for station: UInt32) -> UInt32 {
        let (hue, saturation) = hueAndSaturation(station)
        if saturation < 0.045 { return canary }
        let pads: [(color: UInt32, hue: Double)] = [(canary, 52), (orange, 30), (pink, 345), (lilac, 262), (blue, 207), (green, 97)]
        func apart(_ a: Double, _ b: Double) -> Double {
            let d = abs(a - b).truncatingRemainder(dividingBy: 360)
            return min(d, 360 - d)
        }
        return pads.min { apart($0.hue, hue) < apart($1.hue, hue) }?.color ?? canary
    }

    /// Hue in degrees (0–360) and saturation (0–1) of an 0xRRGGBB color.
    static func hueAndSaturation(_ c: UInt32) -> (Double, Double) {
        let r = Double((c >> 16) & 0xFF) / 255, g = Double((c >> 8) & 0xFF) / 255, b = Double(c & 0xFF) / 255
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        let saturation = hi == 0 ? 0 : d / hi
        guard d > 0 else { return (0, saturation) }
        var hue: Double
        if hi == r {
            hue = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6)
        } else if hi == g {
            hue = 60 * ((b - r) / d + 2)
        } else {
            hue = 60 * ((r - g) / d + 4)
        }
        if hue < 0 { hue += 360 }
        return (hue, saturation)
    }
}

// MARK: - Ticket paper

/// A kitchen ticket: cut straight at the top, torn unevenly at the bottom.
struct ReceiptShape: Shape {
    var seed: Int = 0
    var tooth: CGFloat = 4

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        let bottom = r.maxY - tooth * 1.4
        p.addLine(to: CGPoint(x: r.maxX, y: bottom))
        let n = max(3, Int(r.width / 7))
        let step = r.width / CGFloat(n)
        var s = UInt32(truncatingIfNeeded: seed) &* 2_654_435_761
        var x = r.maxX
        for i in 0..<n {
            s = s &* 1_664_525 &+ 1_013_904_223
            let depth: CGFloat = tooth * (0.5 + CGFloat(s >> 24) / 255 * 0.9)
            let lean: CGFloat = 0.3 + CGFloat((s >> 16) & 0xFF) / 255 * 0.4
            p.addLine(to: CGPoint(x: x - step * lean, y: min(r.maxY, bottom + depth)))
            x -= step
            p.addLine(to: CGPoint(x: max(r.minX, x), y: bottom + (i % 3 == 0 ? 0.8 : 0)))
        }
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Thermal ticket paper, the same as the receipt printer's: warm white, faint grain, the slight curl it keeps from
/// the roll, hanging a few millimetres off the wall.
struct ReceiptPaper: View {
    var seed: Int = 0
    @Environment(\.colorScheme) private var scheme

    /// The paper's warm white, top and bottom (a touch dimmer in Dark Mode).
    static func tones(dark: Bool) -> (top: UInt32, bottom: UInt32) {
        dark ? (0xEFEBE2, 0xE3DED2) : (0xFFFDF6, 0xF4F0E4)
    }

    var body: some View {
        let tone = Self.tones(dark: scheme == .dark)
        let shape = ReceiptShape(seed: seed)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: tone.top), Color(hex: tone.bottom)], startPoint: .top, endPoint: .bottom))
            GrainOverlay(strength: 0.32)
                .clipShape(shape)
            // The roll's curl: a little shade at both edges.
            shape.fill(LinearGradient(colors: [Color.black.opacity(0.05), .clear, .clear, Color.black.opacity(0.035)],
                                      startPoint: .leading, endPoint: .trailing))
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.13), radius: 0.6, y: 0.6)
        .shadow(color: Color.black.opacity(0.13), radius: 9, x: 2, y: 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Pen marks

/// A box drawn by hand: no two sides quite straight.
struct HandBox: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 1.2, y: r.minY + 1.8))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 0.6, y: r.minY + 0.8), control: CGPoint(x: r.midX, y: r.minY - 0.6))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 1.4, y: r.maxY - 0.6), control: CGPoint(x: r.maxX + 0.9, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.minX + 0.4, y: r.maxY - 1.4), control: CGPoint(x: r.midX, y: r.maxY + 0.7))
        p.addQuadCurve(to: CGPoint(x: r.minX + 1.6, y: r.minY + 0.4), control: CGPoint(x: r.minX - 0.7, y: r.midY))
        return p
    }
}

/// A quick tick, the kind a teacher makes in red pen.
struct HandTick: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.1, y: r.minY + r.height * 0.5))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.42, y: r.maxY - r.height * 0.06),
                       control: CGPoint(x: r.minX + r.width * 0.28, y: r.minY + r.height * 0.72))
        p.addQuadCurve(to: CGPoint(x: r.maxX + r.width * 0.16, y: r.minY - r.height * 0.22),
                       control: CGPoint(x: r.minX + r.width * 0.56, y: r.minY + r.height * 0.28))
        return p
    }
}

/// A wavy pen underline.
struct Squiggle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + 1))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.midY - 0.5),
                   control1: CGPoint(x: r.minX + r.width * 0.3, y: r.minY - 1),
                   control2: CGPoint(x: r.minX + r.width * 0.66, y: r.maxY + 1))
        return p
    }
}

/// A highlighter swipe behind a word: a little wider at one end, not quite straight.
struct HighlighterShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 1, y: r.minY + 2))
        p.addLine(to: CGPoint(x: r.maxX - 0.5, y: r.minY + 0.5))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 1.5, y: r.maxY - 0.5), control: CGPoint(x: r.maxX + 1.5, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + 0.5, y: r.maxY - 1.2))
        p.addQuadCurve(to: CGPoint(x: r.minX + 1, y: r.minY + 2), control: CGPoint(x: r.minX - 1.2, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// A dashed line, the way a ticket printer separates sections.
struct DashedRule: View {
    var color: Color = Ink.print

    var body: some View {
        Line()
            .stroke(color.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [3, 2.6]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A rubber stamp: RUSH, LATE, DONE.
struct RubberStamp: View {
    let text: String
    var color: Color = Ink.red
    var angle: Double = -9
    var size: CGFloat = 10

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .black, design: .rounded))
            .tracking(1.4)
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(color, lineWidth: 1.5))
            .opacity(0.78)
            .rotationEffect(.degrees(angle))
            .accessibilityHidden(true)
    }
}

/// A box you tick with a pen. Ticking draws the mark, then does the action.
struct HandCheckButton: View {
    var ink: Color = Ink.pen
    var tickInk: Color = Ink.red
    var size: CGFloat = 20
    var label: String? = nil
    var labelFont: Font = .receipt(12, weight: .bold)
    let help: String
    let action: () -> Void
    @State private var ticked = false
    @State private var hovering = false

    var body: some View {
        Button {
            guard !ticked else { return }
            withAnimation(.easeOut(duration: 0.22)) { ticked = true }
            runAfter(0.28) { action() }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    HandBox()
                        .stroke(ink.opacity(hovering ? 0.95 : 0.6), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    HandTick()
                        .trim(from: 0, to: ticked ? 1 : 0)
                        .stroke(tickInk, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                }
                .frame(width: size, height: size)
                if let label {
                    Text(label)
                        .font(labelFont)
                        .foregroundStyle(ink)
                        .tracking(0.6)
                }
            }
            .padding(4)
            .background(
                HighlighterShape()
                    .fill(Color(hex: 0xFFE45C).opacity(hovering && label != nil ? 0.55 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .help(help)
        .accessibilityLabel(label ?? "Done")
    }
}

/// The steel ball that holds a ticket in the rail's groove.
struct RailBall: View {
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(hex: 0xFBFCFD), Color(hex: 0xA9B0B7), Color(hex: 0x5B6269)],
                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0.5, endRadius: 8))
            .frame(width: 12, height: 12)
            .shadow(color: Color.black.opacity(0.32), radius: 1, y: 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Paper coming out of a printer

/// A window onto a view that opens across (as a print head lays down a line) or down (as paper feeds out).
/// Fully open, it covers well past the view's edges, so shadows aren't cut.
struct RevealShape: Shape {
    var progress: CGFloat
    var across: Bool = true

    func path(in r: CGRect) -> Path {
        let out: CGFloat = 80
        if progress >= 1 { return Path(r.insetBy(dx: -out, dy: -out)) }
        let p = max(0, progress)
        if across {
            return Path(CGRect(x: r.minX - out, y: r.minY - out, width: out + r.width * p, height: r.height + out * 2))
        }
        return Path(CGRect(x: r.minX - out, y: r.minY - out, width: r.width + out * 2, height: out + r.height * p))
    }
}

/// A line printing: the ink goes down left to right and darkens as the thermal paper develops.
struct PrintReveal: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(0.45 + 0.55 * Double(max(0, min(1, progress))))
            .mask(RevealShape(progress: progress, across: true))
    }
}

/// A ticket feeding out of the printer: it slides down from the top as it's revealed.
struct FeedIn: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .mask(RevealShape(progress: progress, across: false))
            .offset(y: (min(1, progress) - 1) * 14)
    }
}

extension AnyTransition {
    /// A new ticket prints onto the rail; one that leaves fades.
    static var feedIn: AnyTransition {
        .asymmetric(insertion: .modifier(active: FeedIn(progress: 0), identity: FeedIn(progress: 1)), removal: .opacity)
    }
}

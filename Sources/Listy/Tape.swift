import SwiftUI

// The strip of clear tape that holds a sticky note up.
// Pick the note up and the tape peels from one end, folding back over itself; put the note down and it rolls flat
// again and is pressed on. Done peels it right off. Drawn with plain shapes, like the rest of the paper.

// MARK: - Its shape

/// Where the tape is folded for each stage of the peel: 0 is stuck down, 1 is off. No views, so it can be tested.
struct TapePeel: Equatable {
    static let size = CGSize(width: 78, height: 24)
    /// The fold doesn't run quite straight across: tape comes away at a slight angle.
    static let slant: CGFloat = 3.2
    static let teeth = 9
    static let tooth: CGFloat = 1.9

    var amount: CGFloat

    var p: CGFloat { min(1, max(0, amount)) }
    /// How far along the tape the fold is.
    var fold: CGFloat { Self.size.width * p }
    /// How long the folded-back part looks. It stands up off the paper a little, so it looks shorter than it is.
    var flap: CGFloat { fold * (0.60 + 0.22 * p) }
    /// The loose end is nearer to you, so it looks a little bigger, and it lifts.
    var grow: CGFloat { 1 + 0.10 * p }
    var lift: CGFloat { -3.5 * CGFloat(sin(Double(min(1, p * 1.2)) * .pi / 2)) }

    /// The fold's x at the top (y 0) and at the bottom.
    var foldTop: CGFloat { fold + Self.slant }
    var foldBottom: CGFloat { fold - Self.slant }
    var isFlat: Bool { p <= 0.001 }
    var isOff: Bool { p >= 0.999 }
}

/// The part that's still stuck down.
struct TapeFlat: Shape {
    var amount: CGFloat

    func path(in r: CGRect) -> Path {
        let peel = TapePeel(amount: amount)
        var path = Path()
        guard !peel.isOff else { return path }
        let w = r.width, h = r.height
        let n = TapePeel.teeth, tooth = TapePeel.tooth
        if peel.isFlat {
            // Both ends are cut by the dispenser's teeth.
            path.move(to: CGPoint(x: r.minX, y: r.maxY))
            for i in 0..<n {
                let mid = r.maxY - h * (CGFloat(i) + 0.5) / CGFloat(n)
                let end = r.maxY - h * CGFloat(i + 1) / CGFloat(n)
                path.addLine(to: CGPoint(x: r.minX - tooth, y: mid))
                path.addLine(to: CGPoint(x: r.minX, y: end))
            }
        } else {
            path.move(to: CGPoint(x: r.minX + min(w, max(0, peel.foldBottom)), y: r.maxY))
            path.addLine(to: CGPoint(x: r.minX + min(w, max(0, peel.foldTop)), y: r.minY))
        }
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        for i in 0..<n {
            let mid = r.minY + h * (CGFloat(i) + 0.5) / CGFloat(n)
            let end = r.minY + h * CGFloat(i + 1) / CGFloat(n)
            path.addLine(to: CGPoint(x: r.maxX + tooth, y: mid))
            path.addLine(to: CGPoint(x: r.maxX, y: end))
        }
        path.closeSubpath()
        return path
    }
}

/// The part that has come away, folded back over the rest.
struct TapeFlap: Shape {
    var amount: CGFloat

    func path(in r: CGRect) -> Path {
        let peel = TapePeel(amount: amount)
        var path = Path()
        guard !peel.isFlat else { return path }
        let length = peel.flap
        let half = r.height / 2 * peel.grow
        let top0 = CGPoint(x: r.minX + peel.foldTop, y: r.minY)
        let bottom0 = CGPoint(x: r.minX + peel.foldBottom, y: r.maxY)
        let top1 = CGPoint(x: top0.x + length - 1.5, y: r.midY - half + peel.lift)
        let bottom1 = CGPoint(x: bottom0.x + length + 1.5, y: r.midY + half + peel.lift)
        path.move(to: top0)
        path.addCurve(to: top1, control1: CGPoint(x: top0.x + length * 0.35, y: top0.y - 1.2),
                      control2: CGPoint(x: top1.x - length * 0.3, y: top1.y - 0.8))
        let n = TapePeel.teeth
        for i in 0..<n {
            let a = (CGFloat(i) + 0.5) / CGFloat(n), b = CGFloat(i + 1) / CGFloat(n)
            path.addLine(to: CGPoint(x: top1.x + (bottom1.x - top1.x) * a + TapePeel.tooth * peel.grow, y: top1.y + (bottom1.y - top1.y) * a))
            path.addLine(to: CGPoint(x: top1.x + (bottom1.x - top1.x) * b, y: top1.y + (bottom1.y - top1.y) * b))
        }
        path.addCurve(to: bottom0, control1: CGPoint(x: bottom1.x - length * 0.3, y: bottom1.y - 0.8),
                      control2: CGPoint(x: bottom0.x + length * 0.35, y: bottom0.y - 0.6))
        path.closeSubpath()
        return path
    }
}

/// The faint streaks in clear tape, different on each strip.
struct TapeStreaks: Shape {
    let seed: Int

    func path(in r: CGRect) -> Path {
        var path = Path()
        var s = UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 41
        func next() -> CGFloat {
            s = s &* 1_664_525 &+ 1_013_904_223
            return CGFloat(s >> 16) / 65_535
        }
        for _ in 0..<14 {
            let x = r.minX + r.width * next()
            let y = r.minY + 1.5 + (r.height - 3) * next()
            let length = 6 + 15 * next()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: min(r.maxX, x + length), y: y))
        }
        return path
    }
}

/// The slanted light on the tape: from `a` to `b` along its top edge, a little further left at the bottom.
struct TapeGleam: Shape {
    let a: CGFloat
    let b: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * a, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * b, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * (b - 0.16), y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + r.width * (a - 0.16), y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Tiny air bubbles where it isn't quite pressed down, different on each strip.
struct TapeBubbles: Shape {
    let seed: Int

    func path(in r: CGRect) -> Path {
        var path = Path()
        var dice = Grain.Dice(state: UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 97)
        for _ in 0..<6 {
            let x = r.minX + 5 + (r.width - 12) * CGFloat(dice.unit())
            let y = r.minY + 3 + (r.height - 6) * CGFloat(dice.unit())
            let q = 0.6 + 1.0 * CGFloat(dice.unit())
            path.addEllipse(in: CGRect(x: x - q * 1.5, y: y - q, width: q * 3, height: q * 2))
        }
        return path
    }
}

// MARK: - The strip

/// Clear tape: what's behind it shows through. `amount` can be animated from 0 (stuck) to 1 (off, and it flutters away).
struct TapeStrip: View, Animatable {
    var amount: CGFloat
    /// The loose end lifting and falling as the note swings. (Not part of the animation, so it never interrupts it.)
    var flutter: CGFloat = 0
    var seed: Int = 0
    /// Where the edge of the paper under it runs, from the tape's top (nil: nothing under it), and how much that edge
    /// leans against the tape.
    var over: CGFloat? = nil
    var overTurn: Double = 0

    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    var body: some View {
        let peel = TapePeel(amount: amount > 0.05 && amount < 0.95 ? min(0.95, max(0.05, amount + flutter)) : amount)
        // The last tenth of the peel: it comes free and drifts off.
        let gone: Double = Double(max(0, min(1, (peel.p - 0.9) / 0.1)))
        ZStack {
            stuck(peel)
            if !peel.isFlat { loose(peel) }
        }
        .frame(width: TapePeel.size.width, height: TapePeel.size.height)
        .rotationEffect(.degrees(gone * 22))
        .offset(x: 10 * CGFloat(gone), y: -12 * CGFloat(gone))
        .opacity(1 - gone)
        // Half the strips peel from the left, half from the right.
        .scaleEffect(x: seed % 2 == 0 ? 1 : -1, y: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func stuck(_ peel: TapePeel) -> some View {
        let shape = TapeFlat(amount: peel.p)
        return ZStack {
            // Where it presses on the paper. (Two soft edges instead of a blur: a page can have dozens of these.)
            shape.fill(Color.black.opacity(0.07)).offset(x: 0.3, y: 0.9)
            shape.fill(Color.black.opacity(0.05)).offset(x: 0.5, y: 1.9)
            shape.fill(Color(hex: 0xFFF9E6).opacity(0.45))
            ZStack {
                // Light along its top edge, a broad soft gleam across it and a thin hard one.
                Rectangle().fill(LinearGradient(stops: [
                    .init(color: Color.white.opacity(0.55), location: 0),
                    .init(color: Color.white.opacity(0.12), location: 0.10),
                    .init(color: Color.white.opacity(0.02), location: 0.45),
                    .init(color: Color.black.opacity(0.03), location: 0.9),
                    .init(color: Color.black.opacity(0.12), location: 1)
                ], startPoint: .top, endPoint: .bottom))
                TapeGleam(a: 0.18, b: 0.40).fill(LinearGradient(stops: [
                    .init(color: Color.white.opacity(0), location: 0),
                    .init(color: Color.white.opacity(0.34), location: 0.5),
                    .init(color: Color.white.opacity(0), location: 1)
                ], startPoint: UnitPoint(x: 0.08, y: 0), endPoint: UnitPoint(x: 0.34, y: 0.25)))
                TapeGleam(a: 0.66, b: 0.70).fill(Color.white.opacity(0.22))
                TapeStreaks(seed: seed).stroke(Color.white.opacity(0.22), lineWidth: 0.45)
                TapeBubbles(seed: seed).stroke(Color.black.opacity(0.13), lineWidth: 0.4).offset(y: 0.35)
                TapeBubbles(seed: seed).fill(Color.white.opacity(0.17))
                if let over { step(at: over) }
            }
            .clipShape(shape)
            shape.stroke(LinearGradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0.15), Color.black.opacity(0.16)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: 0.55)
        }
    }

    /// Where the tape goes over the paper's edge: a thin shadow in the gap, and light on the step.
    private func step(at y: CGFloat) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.17)], startPoint: .top, endPoint: .bottom))
                .frame(height: 1.7)
            Rectangle().fill(LinearGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(height: 1.8)
        }
        .frame(width: TapePeel.size.width + 12)
        .rotationEffect(.degrees(seed % 2 == 0 ? overTurn : -overTurn))
        .offset(y: y - TapePeel.size.height / 2)
    }

    private func loose(_ peel: TapePeel) -> some View {
        let shape = TapeFlap(amount: peel.p)
        let width = TapePeel.size.width
        let from = UnitPoint(x: (peel.fold - TapePeel.slant) / width, y: 0.5)
        let to = UnitPoint(x: (peel.fold + max(peel.flap, 1)) / width, y: 0.5)
        // The roll of the fold: about 9 points wide, however long the flap is.
        let roll = min(0.45, 9 / max(peel.flap, 1))
        return ZStack {
            shape.fill(Color.black.opacity(0.24)).blur(radius: 2.6).offset(x: 2 + 2 * peel.p, y: 4 + 3 * peel.p)
            // The sticky side is milkier.
            shape.fill(Color(hex: 0xFFFCF3).opacity(0.8))
            shape.fill(LinearGradient(stops: [
                .init(color: Color.black.opacity(0.2), location: 0),
                .init(color: Color.white.opacity(0.85), location: roll * 0.35),
                .init(color: Color.white.opacity(0.1), location: roll),
                .init(color: Color.black.opacity(0.05), location: min(0.98, roll + 0.25)),
                .init(color: Color.white.opacity(0.3), location: 1)
            ], startPoint: from, endPoint: to))
            shape.stroke(Color.black.opacity(0.09), lineWidth: 0.5)
        }
    }
}

// MARK: - On a note

/// How a note's tape sits: a little off the middle and never quite level, the same way each time for the same note.
enum TapeSpot {
    /// How far the tape is peeled while a note is in your hand.
    static let held: CGFloat = 0.74

    static func turn(_ seed: Int) -> Double { Double((seed / 7) % 9) - 4 }
    static func shift(_ seed: Int) -> CGFloat { CGFloat((seed / 11) % 9 - 4) * 3 }
}

/// The tape at the top of a note, half on the note and half on whatever it's stuck to. While the note is carried
/// the loose end flutters with it.
struct NoteTape: View {
    let seed: Int
    var amount: CGFloat
    var flutter: CGFloat = 0
    var scale: CGFloat = 1
    /// How far the tape's middle is below the note's top edge.
    var drop: CGFloat = 1

    var body: some View {
        TapeStrip(amount: amount, flutter: flutter, seed: seed,
                  over: TapePeel.size.height / 2 - drop / max(scale, 0.1), overTurn: -TapeSpot.turn(seed))
            .scaleEffect(scale)
            .rotationEffect(.degrees(TapeSpot.turn(seed)))
            // (It rides on the note when the note bends.)
            .ridesOnSheet()
            .offset(x: TapeSpot.shift(seed) * scale, y: -TapePeel.size.height / 2 + drop)
    }
}

/// A note's tape while it's carried: its loose end lifts and falls as the note swings.
struct FlutteringTape: View {
    @ObservedObject var carrier: PaperCarrier
    let seed: Int
    let amount: CGFloat
    var scale: CGFloat = 1
    var drop: CGFloat = 1

    var body: some View {
        let flutter: CGFloat = carrier.held ? CGFloat(max(-0.09, min(0.09, carrier.bend.lean * 0.014))) : 0
        NoteTape(seed: seed, amount: amount, flutter: flutter, scale: scale, drop: drop)
    }
}

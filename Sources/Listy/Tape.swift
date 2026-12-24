import SwiftUI

// The strip of clear tape that holds a sticky note up: half of it on the note, half on the wall.
// Pick the note up and the paper and its tape lift off together, as one piece. If you'd rather peel the tape, one of its
// ends comes up first while the other clings for a moment; then it lets go and comes along, its loose half curling and
// fluttering above the paper while you carry it. Put the note down and it's pressed flat again. Drawn with plain shapes,
// like the rest of the paper.

// MARK: - How it comes off

/// What happens to the tape when you pick up a note. (What's saved is these words, so they can never change.)
enum TapeWay: String, Codable, CaseIterable, Identifiable {
    /// The paper and its tape lift off as one piece.
    case together
    /// The tape is peeled off the wall from one of its ends.
    case right, left

    var id: String { rawValue }

    var title: String {
        switch self {
        case .together: return "With the paper"
        case .right: return "From the right"
        case .left: return "From the left"
        }
    }

    var peels: Bool { self != .together }
    /// How much the paper springs as the wall lets go. (Peeled tape snaps.)
    var jolt: Double { peels ? PaperCarrier.glue : PaperCarrier.glue * 0.6 }
    /// How far its end lifts under your pointer: only if that's how you take it off.
    var hover: CGFloat { peels ? TapeSpot.hover : 0 }
}

// MARK: - Its shape

/// Where every point of the tape is. No views, so it can be tested.
struct TapeSheet: Equatable {
    static let size = CGSize(width: 78, height: 24)
    static let teeth = 9
    static let tooth: CGFloat = 1.9
    /// How far the loose half curls toward you once it's off the wall, from the paper's edge to its end.
    static let curl: Double = 78

    /// 0: pressed onto the wall. 1: off it, and held by the note alone. (It overshoots a little as it springs free.)
    var lift: CGFloat = 0
    /// How far the wall is still holding its end back, while you pull the note away.
    var pull: CGSize = .zero
    /// Where the paper's edge runs under it, from the tape's top.
    var edge: CGFloat = 11
    var way: TapeWay = .together
    /// The loose half lagging behind as the note swings.
    var flutter: CGFloat = 0
    /// How far behind the first end the last one comes up.
    static let lag: CGFloat = 1.3

    /// Lying as straight as it was stuck on. (Lifted together with its paper, it always is.)
    var isFlat: Bool { !way.peels || (abs(lift) < 0.004 && abs(pull.width) < 0.05 && abs(pull.height) < 0.05) }
    /// How tight it's stretched, from 0 to 1.
    var strain: CGFloat { min(1, hypot(pull.width, pull.height) / TapeSpot.reach) }

    /// How far it's off the wall at `u` along the tape (0 to 1): the end you peel from first, the other one last.
    func off(at u: CGFloat) -> CGFloat {
        guard way.peels else { return 0 }
        // The harder you pull, the further it's peeled.
        let peeled = lift + max(0, 1 - lift) * 0.55 * strain
        let behind = way == .right ? 1 - u : u
        let here = peeled <= 0 ? peeled : min(max(1, peeled), max(0, peeled * (1 + Self.lag) - behind * Self.lag))
        return here + flutter * min(1, max(0, here))
    }

    /// How much the loose half is curled at `u` along the tape (0 to 1), in radians.
    func curl(at u: CGFloat) -> Double {
        guard way.peels else { return 0 }
        let across = Double(2 * u - 1), side: Double = way == .right ? 1 : -1
        let most = Double(min(1.45, max(-0.5, off(at: u)))) * Self.curl * .pi / 180
        // The corners come up more than the middle, and the one you peeled from the most.
        return most * (0.86 + 0.14 * across * across + 0.2 * side * across)
    }

    /// Where a point of the flat tape is now: `u` along it (0 to 1), `y` down it (0 to its height).
    func point(u: CGFloat, y: CGFloat) -> CGPoint {
        let w = Self.size.width
        guard way.peels, y < edge, edge > 0.1 else { return CGPoint(x: w * u, y: y) }
        let s = Double((edge - y) / edge)
        let a = curl(at: u)
        // Bent into an arc that starts flat at the paper's edge: how far up it still reaches, and how far it stands out.
        let up = abs(a) < 1e-4 ? s : sin(a * s) / a
        let out = abs(a) < 1e-4 ? 0 : (1 - cos(a * s)) / a
        // Nearer to you, so a little wider; stretched, so a little narrower in the middle.
        let near = 1 + 0.06 * CGFloat(out) - 0.05 * strain * CGFloat(sin(s * .pi))
        // Only what's still on the wall is held back by it.
        let stuck = CGFloat(s) * (1 - min(1, max(0, off(at: u))))
        return CGPoint(x: w / 2 + w * (u - 0.5) * near + pull.width * stuck,
                       y: edge - edge * CGFloat(up) + pull.height * stuck)
    }

    /// The highest point of the loose half.
    var top: CGFloat { min(point(u: 0, y: 0).y, point(u: 0.5, y: 0).y, point(u: 1, y: 0).y) }
}

/// The tape's outline, or only its loose half. Both ends are cut by the dispenser's teeth.
struct TapeOutline: Shape {
    var sheet: TapeSheet
    var looseOnly = false

    func path(in r: CGRect) -> Path {
        let h = TapeSheet.size.height, n = TapeSheet.teeth * 2
        let bottom = looseOnly ? sheet.edge : h
        func at(_ u: CGFloat, _ y: CGFloat, out: CGFloat = 0) -> CGPoint {
            let p = sheet.point(u: u, y: y)
            return CGPoint(x: r.minX + p.x + out, y: r.minY + p.y)
        }
        var path = Path()
        path.move(to: at(0, bottom))
        for k in stride(from: n, through: 0, by: -1) {
            let y = h * CGFloat(k) / CGFloat(n)
            if y < bottom { path.addLine(to: at(0, y, out: k % 2 == 1 ? -TapeSheet.tooth : 0)) }
        }
        for i in 1...12 { path.addLine(to: at(CGFloat(i) / 12, 0)) }
        for k in 0...n {
            let y = h * CGFloat(k) / CGFloat(n)
            if y < bottom { path.addLine(to: at(1, y, out: k % 2 == 1 ? TapeSheet.tooth : 0)) }
        }
        path.addLine(to: at(1, bottom))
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

// MARK: - The strip

/// Clear tape: what's behind it shows through. How far it's come off the wall, and how hard the wall is still pulling,
/// can be animated.
struct TapeStrip: View, Animatable {
    var lift: CGFloat
    var pull: CGSize = .zero
    var way: TapeWay = .together
    /// The loose end lagging behind as the note swings. (Not part of the animation, so it never interrupts it.)
    var flutter: CGFloat = 0
    var seed: Int = 0
    /// Where the edge of the paper under it runs, from the tape's top, and how much that edge leans against the tape.
    var over: CGFloat = 11
    var overTurn: Double = 0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(lift, AnimatablePair(pull.width, pull.height)) }
        set {
            lift = newValue.first
            pull = CGSize(width: newValue.second.first, height: newValue.second.second)
        }
    }

    var body: some View {
        let sheet = TapeSheet(lift: lift, pull: pull, edge: over, way: way, flutter: flutter)
        let whole = TapeOutline(sheet: sheet)
        let loose = TapeOutline(sheet: sheet, looseOnly: true)
        // How far up it is, at its highest.
        let up = Double(min(1, max(0, max(sheet.off(at: 0), sheet.off(at: 1)))))
        ZStack {
            if up > 0.02 {
                // Off the wall, it throws a softer shadow further down, onto the top of the note.
                loose.fill(along(sheet, .black, 0.24)).blur(radius: 2.2).offset(x: 1.4 * up, y: 1.5 + 4.5 * up)
            }
            // Where it presses on the paper. (Two soft edges instead of a blur: a page can have dozens of these.)
            whole.fill(Color.black.opacity(0.07)).offset(x: 0.3, y: 0.9)
            whole.fill(Color.black.opacity(0.05)).offset(x: 0.5, y: 1.9)
            whole.fill(Color.white.opacity(0.42))
            light(whole)
            if up > 0.02 { curled(loose, sheet) }
            if sheet.strain > 0.02 { tight(loose, Double(sheet.strain)) }
            whole.stroke(LinearGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.18), Color.black.opacity(0.16)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: 0.55)
        }
        .frame(width: TapeSheet.size.width, height: TapeSheet.size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Light along its top edge, a broad soft gleam across it and a thin hard one.
    private func light(_ shape: TapeOutline) -> some View {
        let along = CGFloat(seed % 5) * 0.05
        return ZStack {
            Rectangle().fill(LinearGradient(stops: [
                .init(color: Color.white.opacity(0.6), location: 0),
                .init(color: Color.white.opacity(0.14), location: 0.10),
                .init(color: Color.white.opacity(0.04), location: 0.45),
                .init(color: Color.black.opacity(0.012), location: 0.9),
                .init(color: Color.black.opacity(0.07), location: 1)
            ], startPoint: .top, endPoint: .bottom))
            TapeGleam(a: 0.18 + along, b: 0.40 + along).fill(Color.white.opacity(0.2))
            TapeGleam(a: 0.66 + along, b: 0.70 + along).fill(Color.white.opacity(0.22))
            TapeStreaks(seed: seed).stroke(Color.white.opacity(0.2), lineWidth: 0.45)
            step
        }
        .clipShape(shape)
    }

    /// Where the tape goes over the paper's edge: a thin shadow in the gap, and light on the step.
    private var step: some View {
        VStack(spacing: 0) {
            Rectangle().fill(LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.17)], startPoint: .top, endPoint: .bottom))
                .frame(height: 1.7)
            Rectangle().fill(LinearGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(height: 1.8)
        }
        .frame(width: TapeSheet.size.width + 12)
        .rotationEffect(.degrees(overTurn))
        .offset(y: over - TapeSheet.size.height / 2)
    }

    /// A color along the tape, as strong as the tape is off the wall there.
    private func along(_ sheet: TapeSheet, _ color: Color, _ most: Double) -> LinearGradient {
        let stops: [Gradient.Stop] = (0...8).map { i in
            let u = CGFloat(i) / 8
            let off = Double(min(1, max(0, sheet.off(at: u))))
            return Gradient.Stop(color: color.opacity(most * off), location: u)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    /// The loose half: milkier (its sticky side isn't pressed on anything), bright along the bend, darker toward its end.
    private func curled(_ shape: TapeOutline, _ sheet: TapeSheet) -> some View {
        let h = TapeSheet.size.height
        let from = UnitPoint(x: 0.5, y: sheet.edge / h), to = UnitPoint(x: 0.5, y: min(sheet.edge - 0.5, sheet.top) / h)
        return ZStack {
            shape.fill(Color.white.opacity(0.36))
            shape.fill(LinearGradient(stops: [
                .init(color: Color.black.opacity(0.17), location: 0),
                .init(color: Color.white.opacity(0.8), location: 0.24),
                .init(color: Color.white.opacity(0.1), location: 0.52),
                .init(color: Color.black.opacity(0.13), location: 0.93),
                .init(color: Color.white.opacity(0.45), location: 1)
            ], startPoint: from, endPoint: to))
        }
        // Only where it's off the wall.
        .mask(Rectangle().fill(along(sheet, .black, 1)).padding(-12))
    }

    /// Pulled tight: it goes pale along the pull, the way tape does just before it gives.
    private func tight(_ shape: TapeOutline, _ strain: Double) -> some View {
        shape.fill(LinearGradient(colors: [Color.white.opacity(0.1 * strain), Color.white.opacity(0.5 * strain), Color.white.opacity(0.1 * strain)],
                                  startPoint: .leading, endPoint: .trailing))
    }
}

// MARK: - On a note

/// How a note's tape sits: a little off the middle and never quite level, the same way each time for the same note.
enum TapeSpot {
    /// The end you peel from lifts a little under your pointer, and it's all the way off the wall in your hand.
    static let hover: CGFloat = 0.36
    static let held: CGFloat = 1
    /// How far you pull before the wall lets go.
    static let reach: CGFloat = 12

    static func turn(_ seed: Int) -> Double { Double((seed / 7) % 9) - 4 }
    static func shift(_ seed: Int) -> CGFloat { CGFloat((seed / 11) % 9 - 4) * 3 }

    /// It springs up as it comes off the wall, and wobbles.
    static let free: Animation = .spring(response: 0.3, dampingFraction: 0.42)
}

/// The tape at the top of a note, half on the note and half on whatever it's stuck to.
struct NoteTape: View {
    let seed: Int
    /// 0: pressed on. 1: off the wall, with the note.
    var lift: CGFloat = 0
    var way: TapeWay = .together
    var pull: CGSize = .zero
    var flutter: CGFloat = 0
    var scale: CGFloat = 1
    /// How far the tape's middle is below the note's top edge.
    var drop: CGFloat = 1

    var body: some View {
        TapeStrip(lift: lift, pull: pull, way: way, flutter: flutter, seed: seed,
                  over: TapeSheet.size.height / 2 - drop / max(scale, 0.1), overTurn: -TapeSpot.turn(seed))
            .scaleEffect(scale)
            .rotationEffect(.degrees(TapeSpot.turn(seed)))
            // (It rides on the note when the note bends.)
            .ridesOnSheet()
            .offset(x: TapeSpot.shift(seed) * scale, y: -TapeSheet.size.height / 2 + drop)
    }
}

/// A note's tape on paper you can pick up. Peeled, it clings while you start to pull, and flutters while you carry it.
struct CarriedTape: View {
    @ObservedObject var carrier: PaperCarrier
    let seed: Int
    let lift: CGFloat
    let way: TapeWay
    var scale: CGFloat = 1
    var drop: CGFloat = 1

    var body: some View {
        let flutter: CGFloat = carrier.held ? CGFloat(max(-0.34, min(0.34, carrier.bend.lean * 0.034 + carrier.bend.curl * 0.012))) : 0
        // The end that's still on the wall stays where it was, while the note moves away under it.
        NoteTape(seed: seed, lift: lift, way: way, pull: CGSize(width: -carrier.cling.dx / scale, height: -carrier.cling.dy / scale),
                 flutter: flutter, scale: scale, drop: drop)
    }
}

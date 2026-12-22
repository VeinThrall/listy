import SwiftUI
import AppKit

// What happens to paper when it's finished with.
// Scrunched up: creases run across it, its edges pull in unevenly, and the little ball that's left drops away.
// Or onto the spike: it flies there by itself, swinging as it goes, tips flat and is pushed down onto the pile.

// MARK: - Scrunched up

/// A sheet of paper being scrunched into a ball: a net of points that start on the flat sheet and end on the ball,
/// each in its own time. 0 is flat and 1 is the ball. No views in it, so it can be tested.
struct CrumpleMesh {
    static let around = 20
    /// Around the edge, clockwise from the top-left corner.
    private(set) var outer: [CGPoint] = []
    /// A ring halfway in.
    private(set) var inner: [CGPoint] = []
    private(set) var middle: CGPoint

    init(size: CGSize, progress: CGFloat, seed: Int) {
        let p = min(1, max(0, progress))
        let w = size.width, h = size.height
        let center = CGPoint(x: w / 2, y: h / 2)
        let ball = min(w, h) * 0.13
        var dice = Grain.Dice(state: UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 1_009)

        func eased(late: CGFloat) -> CGFloat {
            let t = min(1, max(0, (p - 0.08 - 0.14 * late) / 0.72))
            return t * t * (3 - 2 * t)
        }
        func between(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }

        for i in 0..<Self.around {
            let u = CGFloat(i) / CGFloat(Self.around) * 4
            let f = u - u.rounded(.down)
            let flat: CGPoint
            switch Int(u) {
            case 0: flat = CGPoint(x: w * f, y: 0)
            case 1: flat = CGPoint(x: w, y: h * f)
            case 2: flat = CGPoint(x: w * (1 - f), y: h)
            default: flat = CGPoint(x: 0, y: h * (1 - f))
            }
            let a = CGFloat(dice.unit()), b = CGFloat(dice.unit())
            let angle = atan2(flat.y - center.y, flat.x - center.x)
            let reach = ball * (0.84 + 0.34 * a)
            let end = CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach)
            let t = eased(late: b)
            // The first creases tug the edge in here and there before it goes.
            let tug = sin(.pi * min(1, p / 0.6)) * 0.07 * a * (1 - t)
            outer.append(between(between(flat, end, t), center, tug))
        }
        for j in 0..<(Self.around / 2) {
            let a = CGFloat(dice.unit()), b = CGFloat(dice.unit())
            let angle = -CGFloat.pi * 0.75 + CGFloat(j) / CGFloat(Self.around / 2) * 2 * .pi
            let wide = 0.27 * (0.8 + 0.4 * a)
            let flat = CGPoint(x: center.x + cos(angle) * w * wide, y: center.y + sin(angle) * h * wide)
            let end = CGPoint(x: center.x + cos(angle) * ball * (0.36 + 0.24 * b), y: center.y + sin(angle) * ball * (0.36 + 0.24 * b))
            inner.append(between(flat, end, eased(late: b)))
        }
        let a = CGFloat(dice.unit()) - 0.5, b = CGFloat(dice.unit()) - 0.5
        middle = CGPoint(x: center.x + a * w * 0.14 * (1 - p), y: center.y + b * h * 0.14 * (1 - p))
    }

    /// The flat faces between the creases, three points each.
    var faces: [[CGPoint]] {
        var out: [[CGPoint]] = []
        let n = inner.count
        for j in 0..<n {
            let next = (j + 1) % n
            out.append([outer[2 * j], outer[2 * j + 1], inner[j]])
            out.append([outer[2 * j + 1], outer[(2 * j + 2) % outer.count], inner[next]])
            out.append([outer[2 * j + 1], inner[next], inner[j]])
            out.append([inner[j], inner[next], middle])
        }
        return out
    }

    /// Which way each face is turned: 0 bright, 1 light, 2 shaded, 3 dark, and nil when it faces you.
    static func shade(face: Int, seed: Int) -> Int? {
        let v = PaperTone.seed("\(seed)/\(face)") % 100
        if v < 16 { return 0 }
        if v < 42 { return 1 }
        if v < 68 { return 2 }
        return v < 86 ? 3 : nil
    }
}

struct CrumpleOutline: Shape {
    var progress: CGFloat
    let seed: Int

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines(CrumpleMesh(size: r.size, progress: progress, seed: seed).outer.map { CGPoint(x: r.minX + $0.x, y: r.minY + $0.y) })
        p.closeSubpath()
        return p
    }
}

/// All the faces turned one way.
struct CrumpleFaces: Shape {
    var progress: CGFloat
    let seed: Int
    let shade: Int

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        for (i, face) in CrumpleMesh(size: r.size, progress: progress, seed: seed).faces.enumerated()
        where CrumpleMesh.shade(face: i, seed: seed) == shade {
            p.addLines(face.map { CGPoint(x: r.minX + $0.x, y: r.minY + $0.y) })
            p.closeSubpath()
        }
        return p
    }
}

/// Scrunches up whatever paper it's on. Animate `progress` from 0 to 1 over about half a second.
struct Crumpled: ViewModifier, Animatable {
    var progress: CGFloat
    let paper: Color
    let seed: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let seconds: Double = 0.56

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        // Most of the time goes on the scrunching; then the ball drops.
        let squeeze: CGFloat = reduceMotion ? 0 : min(1, progress / 0.76)
        let fall: CGFloat = reduceMotion ? 0 : max(0, (progress - 0.76) / 0.24)
        let gone: Double = reduceMotion ? Double(progress) : Double(fall * fall)
        let small: CGFloat = squeeze * squeeze * (3 - 2 * squeeze)
        return content
            .scaleEffect(1 - 0.7 * small)
            .opacity(Double(max(0, 1 - squeeze * 2.6)))
            .overlay { if squeeze > 0.001 { ball(squeeze) } }
            .rotationEffect(.degrees(Double(small) * 18 + Double(fall) * 46))
            .offset(y: fall * fall * 54)
            .scaleEffect(1 - 0.2 * fall)
            .opacity(1 - gone)
    }

    private func ball(_ p: CGFloat) -> some View {
        let creased: Double = Double(min(1, p * 3))
        return ZStack {
            CrumpleOutline(progress: p, seed: seed).fill(paper)
            CrumpleFaces(progress: p, seed: seed, shade: 0).fill(Color.white.opacity(0.42 * creased))
            CrumpleFaces(progress: p, seed: seed, shade: 1).fill(Color.white.opacity(0.18 * creased))
            CrumpleFaces(progress: p, seed: seed, shade: 2).fill(Color.black.opacity(0.09 * creased))
            CrumpleFaces(progress: p, seed: seed, shade: 3).fill(Color.black.opacity(0.2 * creased))
            CrumpleOutline(progress: p, seed: seed).stroke(Color.black.opacity(0.2 * creased), lineWidth: 0.6)
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.26), radius: 4, x: 1, y: 3)
        .opacity(Double(min(1, p * 5)))
        .allowsHitTesting(false)
    }
}

// MARK: - Onto the spike

/// The spike on the desktop, for paper that's on its way to it.
@MainActor
enum SpikeTrip {
    /// Whether there's a spike on the desktop to go to.
    static var open: Bool { DeskWindows.spikeWindow?.isVisible == true }

    /// Whether paper let go at this point on the screen lands on the spike.
    static func catches(_ mouse: NSPoint) -> Bool {
        guard let s = DeskWindows.spikeWindow, s.isVisible else { return false }
        return s.frame.insetBy(dx: -36, dy: -24).contains(mouse)
    }

    /// Where a window goes so the top of the paper in it (`room` in from the window's edge) is on the spike's point.
    static func landing(for size: NSSize, room: CGSize) -> NSPoint? {
        guard let s = DeskWindows.spikeWindow, s.isVisible else { return nil }
        let tip = NSPoint(x: s.frame.minX + DeskWindows.spikeMargin + SpikeView.rodX, y: s.frame.maxY - DeskWindows.spikeMargin - 40)
        return NSPoint(x: tip.x - size.width / 2, y: tip.y - size.height + room.height + 10)
    }

    /// How long the trip takes, and how high it arcs: a quick drop from nearby, a longer flight from across the screen.
    nonisolated static func flight(_ distance: CGFloat) -> (seconds: Double, arc: CGFloat) {
        let seconds = min(0.62, max(0.3, Double(distance) / 1700))
        return (seconds, distance < 260 ? 0 : min(90, distance * 0.09))
    }
}

/// The spike notices paper held over it.
@MainActor
final class SpikeAim: ObservableObject {
    static let shared = SpikeAim()
    @Published private(set) var on = false

    func look(at mouse: NSPoint) {
        let now = SpikeTrip.catches(mouse)
        guard now != on else { return }
        on = now
        if now { Haptics.tick() }
    }

    func clear() { if on { on = false } }
}

/// Light catching the spike's point, while there's paper above it.
struct SpikeGlint: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0)], center: .center, startRadius: 0, endRadius: 11))
                .frame(width: 22, height: 22)
            GlintStar().fill(Color.white).frame(width: 26, height: 26)
        }
        .scaleEffect(on ? 1 : 0.1)
        .rotationEffect(.degrees(on ? 0 : -50))
        .opacity(on ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Four thin points of light.
struct GlintStar: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let reach = min(r.width, r.height) / 2
        for i in 0..<8 {
            let far = i % 2 == 0
            let angle = CGFloat(i) * .pi / 4 - .pi / 2
            // The points up and down are longer than the ones to the sides.
            let length = far ? (i % 4 == 0 ? reach : reach * 0.62) : reach * 0.1
            let q = CGPoint(x: c.x + cos(angle) * length, y: c.y + sin(angle) * length)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
}

/// Paper going down onto the spike: it tips flat and shrinks away as it's pushed onto the pile.
struct Skewered: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(on ? 74 : 0), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.55)
            .scaleEffect(on ? 0.62 : 1, anchor: .top)
            .opacity(on ? 0 : 1)
    }

    /// How long it takes to go down.
    static let seconds: Double = 0.34
}

/// The tap you feel under your finger on a trackpad, when something catches.
@MainActor
enum Haptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

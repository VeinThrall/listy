import SwiftUI
import AppKit

// What happens to paper when it's finished with.
// Scrunched up: creases run across it, its edges pull in unevenly, and the little ball that's left drops away.
// Or onto the spike: it flies there by itself, swinging as it goes, tips flat and is pushed down onto the pile.

// MARK: - Scrunched up

/// A sheet of paper being scrunched into a ball: rings of folds that start on the flat sheet and end on the ball, each
/// in its own time, some rising towards you and some sinking away. 0 is flat and 1 is the ball. No views in it, so it
/// can be tested.
struct CrumpleMesh {
    /// How many folds there are around the sheet's edge, around a ring inside it, and around a smaller one.
    static let rings = [28, 14, 7]

    /// A point on the paper, with its height off the desk.
    struct Fold: Equatable {
        var x: CGFloat
        var y: CGFloat
        var z: CGFloat
        var point: CGPoint { CGPoint(x: x, y: y) }
    }

    private(set) var rings: [[Fold]] = []
    private(set) var middle: Fold

    init(size: CGSize, progress: CGFloat, seed: Int) {
        let p = min(1, max(0, progress))
        let w = size.width, h = size.height
        let cx = w / 2, cy = h / 2
        let small = min(w, h), ball = small * 0.135
        var dice = Grain.Dice(state: UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 1_009)
        func eased(late: CGFloat) -> CGFloat {
            let t = min(1, max(0, (p - 0.04 - 0.16 * late) / 0.74))
            return t * t * (3 - 2 * t)
        }
        func between(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        let rise0 = min(1, p / 0.3), rise = rise0 * rise0 * (3 - 2 * rise0)
        let tugging = sin(.pi * min(1, p / 0.62))

        // Where each point is on the flat sheet; the rings inside follow every other point of the one around them.
        var flat = Self.edge(w, h)
        for (k, count) in Self.rings.enumerated() {
            if k > 0 {
                let f: CGFloat = k == 1 ? 0.64 : 0.52
                let around = flat
                flat = (0..<count).map { CGPoint(x: cx + (around[2 * $0].x - cx) * f, y: cy + (around[2 * $0].y - cy) * f) }
            }
            let share: CGFloat = [1, 0.66, 0.34][k]
            let height: CGFloat = [0, 0.55, 0.9][k]
            var ring: [Fold] = []
            for q in flat {
                let a = CGFloat(dice.unit()), b = CGFloat(dice.unit()), c = CGFloat(dice.unit()), d = CGFloat(dice.unit())
                let from = k == 0 ? q : CGPoint(x: q.x + (a - 0.5) * w * 0.13, y: q.y + (b - 0.5) * h * 0.13)
                let angle = atan2(q.y - cy, q.x - cx)
                let reach = ball * share * (0.82 + 0.4 * a)
                let t = eased(late: d)
                // The first creases tug the sheet in here and there before it goes.
                let tug = tugging * (k == 0 ? 0.09 : 0.05) * b * (1 - t)
                let x = between(from.x, cx + cos(angle) * reach, t), y = between(from.y, cy + sin(angle) * reach, t)
                let z = (c - 0.5) * 2 * between(small * 0.115, ball * 0.62, t) * rise + t * ball * height
                ring.append(Fold(x: between(x, cx, tug), y: between(y, cy, tug), z: z))
            }
            rings.append(ring)
        }
        let a = CGFloat(dice.unit()), b = CGFloat(dice.unit()), c = CGFloat(dice.unit())
        let t = eased(late: b)
        middle = Fold(x: cx + (a - 0.5) * w * 0.1 * (1 - p), y: cy + (c - 0.5) * h * 0.1 * (1 - p),
                      z: (c - 0.5) * 2 * between(small * 0.115, ball * 0.62, t) * rise + t * ball)
    }

    /// Points evenly around a flat sheet, clockwise from the top left, with one on each corner.
    static func edge(_ w: CGFloat, _ h: CGFloat) -> [CGPoint] {
        let n = rings[0]
        var out: [CGPoint] = (0..<n).map { i in
            let s = 2 * (w + h) * CGFloat(i) / CGFloat(n)
            if s < w { return CGPoint(x: s, y: 0) }
            if s < w + h { return CGPoint(x: w, y: s - w) }
            if s < 2 * w + h { return CGPoint(x: w - (s - w - h), y: h) }
            return CGPoint(x: 0, y: h - (s - 2 * w - h))
        }
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)] {
            if let near = out.indices.min(by: { hypot(out[$0].x - corner.x, out[$0].y - corner.y) < hypot(out[$1].x - corner.x, out[$1].y - corner.y) }) {
                out[near] = corner
            }
        }
        return out
    }

    /// The paper's outline now.
    var outline: [CGPoint] { rings[0].map(\.point) }

    /// The flat faces between the folds, three points each.
    var faces: [[Fold]] {
        var out: [[Fold]] = []
        for k in 0..<(rings.count - 1) {
            let o = rings[k], i = rings[k + 1]
            for j in i.indices {
                let next = (j + 1) % i.count
                out.append([o[2 * j], o[2 * j + 1], i[j]])
                out.append([o[2 * j + 1], o[(2 * j + 2) % o.count], i[next]])
                out.append([o[2 * j + 1], i[next], i[j]])
            }
        }
        if let last = rings.last {
            for j in last.indices { out.append([last[j], last[(j + 1) % last.count], middle]) }
        }
        return out
    }

    /// How much light a face catches from the lamp at the top left: 0 is flat paper, more is brighter, less is darker.
    static func light(on f: [Fold]) -> CGFloat {
        let ux = f[1].x - f[0].x, uy = f[1].y - f[0].y, uz = f[1].z - f[0].z
        let vx = f[2].x - f[0].x, vy = f[2].y - f[0].y, vz = f[2].z - f[0].z
        var nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx
        let length = sqrt(nx * nx + ny * ny + nz * nz)
        guard length > 0.0001 else { return 0 }
        if nz < 0 { nx = -nx; ny = -ny; nz = -nz }
        return (nx * lamp.x + ny * lamp.y + nz * lamp.z) / length - lamp.z
    }

    private static let lamp: (x: CGFloat, y: CGFloat, z: CGFloat) = (-0.4192, -0.5650, 0.7108)

    /// The shades faces are drawn in, from the darkest to the brightest. Flat paper (0) isn't drawn.
    static let shades: [Int] = [-7, -6, -5, -4, -3, -2, -1, 1, 2, 3]
    static func shade(_ face: [Fold]) -> Int { max(-7, min(3, Int((light(on: face) / 0.09).rounded()))) }

    static func ink(_ shade: Int) -> Color {
        let v = Double(shade) * 0.09
        return shade > 0 ? Color.white.opacity(min(0.8, v * 1.7)) : Color(hex: 0x2A1C0A).opacity(min(0.33, -v * 0.52))
    }
}

/// The whole sheet as it's scrunched. (Its faces are in it too: now and then a fold sticks out past the edge.)
struct CrumpleSheet: Shape {
    var progress: CGFloat
    let seed: Int

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        let mesh = CrumpleMesh(size: r.size, progress: progress, seed: seed)
        var p = Path()
        p.addPolygon(mesh.outline, in: r)
        for f in mesh.faces { p.addPolygon(f.map(\.point), in: r) }
        return p
    }
}

/// The faces in one shade, or (nil) every face, for the creases between them.
struct CrumpleFaces: Shape {
    var progress: CGFloat
    let seed: Int
    var shade: Int?

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        for f in CrumpleMesh(size: r.size, progress: progress, seed: seed).faces where shade == nil || CrumpleMesh.shade(f) == shade {
            p.addPolygon(f.map(\.point), in: r)
        }
        return p
    }
}

private extension Path {
    /// Closed, and always the same way round, so shapes that overlap never cut holes in each other.
    mutating func addPolygon(_ points: [CGPoint], in r: CGRect) {
        guard points.count > 2 else { return }
        var turn: CGFloat = 0
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % points.count]
            turn += a.x * b.y - b.x * a.y
        }
        addLines((turn < 0 ? points.reversed() : points).map { CGPoint(x: r.minX + $0.x, y: r.minY + $0.y) })
        closeSubpath()
    }
}

private struct ScrunchedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The sheet these words are on is being scrunched up, so its flat paper isn't drawn any more.
    var sheetScrunched: Bool {
        get { self[ScrunchedKey.self] }
        set { self[ScrunchedKey.self] = newValue }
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
        let scrunched: Bool = squeeze > 0.001
        return content
            // What's written on it shrinks with the sheet and is lost in the folds.
            .environment(\.sheetScrunched, scrunched)
            .scaleEffect(1 - 0.7 * small)
            .opacity(Double(max(0, 1 - squeeze * 2.4)))
            .background { if scrunched { sheet(squeeze).transition(.identity) } }
            .overlay { if scrunched { folds(squeeze).transition(.identity) } }
            .rotationEffect(.degrees(Double(small) * 18 + Double(fall) * 46))
            .offset(y: fall * fall * 54)
            .scaleEffect(1 - 0.2 * fall)
            .opacity(1 - gone)
    }

    private func sheet(_ p: CGFloat) -> some View {
        let shape = CrumpleSheet(progress: p, seed: seed)
        return ZStack {
            shape.fill(paper)
            Fibres(shape: shape, strength: 0.8)
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.28), radius: 4, x: 1, y: 3)
        .allowsHitTesting(false)
    }

    private func folds(_ p: CGFloat) -> some View {
        let creased: Double = Double(min(1, p * 4))
        return ZStack {
            ForEach(CrumpleMesh.shades, id: \.self) { s in
                CrumpleFaces(progress: p, seed: seed, shade: s).fill(CrumpleMesh.ink(s))
            }
            CrumpleFaces(progress: p, seed: seed).stroke(Color.white.opacity(0.2 * creased), lineWidth: 0.55)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
        let seconds = min(0.64, max(Skewered.seconds, Double(distance) / 1700))
        return (seconds, distance < 260 ? 0 : min(90, distance * 0.09))
    }
}

/// The spike notices paper held over it, or on its way to it.
@MainActor
final class SpikeAim: ObservableObject {
    static let shared = SpikeAim()
    @Published private(set) var on = false

    /// Where the paper in your hand is now. You feel a tap when it's over the spike.
    func look(at mouse: NSPoint) {
        let now = SpikeTrip.catches(mouse)
        if now && !on { Haptics.tick() }
        set(now)
    }

    func set(_ now: Bool) { if on != now { on = now } }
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

/// Paper going down onto the spike: it tips flat over the point, is pushed down the rod, and only then is gone (its slip
/// is on the pile by now).
struct Skewered: ViewModifier, Animatable {
    /// 0 in the air, 1 down on the pile.
    var progress: CGFloat

    init(on: Bool) { progress = on ? 1 : 0 }

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(1, max(0, progress))
        // Tipping comes first, then the push.
        let tip = min(1, p / 0.8), push = max(0, (p - 0.45) / 0.55)
        return content
            .rotation3DEffect(.degrees(Double(tip) * 74), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.55)
            .scaleEffect(1 - 0.38 * p, anchor: .top)
            .offset(y: push * push * 52)
            .opacity(Double(1 - max(0, (p - 0.74) / 0.26)))
    }

    /// How long it takes to go down.
    nonisolated static let seconds: Double = 0.36
}

/// The tap you feel under your finger on a trackpad, when something catches.
@MainActor
enum Haptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

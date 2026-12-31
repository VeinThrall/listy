import SwiftUI

// Burning paper, the way it really goes: a ragged line of fire climbs from the bottom, a thin glowing rim eats into
// the paper, a band of black char follows it, the paper just ahead of it browns, and what has burnt is simply gone.
// Flames lick along the edge, smoke and sparks rise, and flakes of ash drop away.
// Made from plain shapes and views only (no Canvas: it crashed on Intel Macs before).

// MARK: - Noise

/// Smooth random wiggles, the same every time for the same seed.
enum BurnNoise {
    /// -1...1 for a grid point.
    static func lattice(_ x: Int, _ y: Int, _ seed: Int) -> CGFloat {
        var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263 &+ seed &* 1_274_126_177)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return CGFloat(h & 0xFFFF) / 32_767.5 - 1
    }

    /// Value noise: smooth between grid points.
    static func smooth(_ x: CGFloat, _ y: CGFloat, seed: Int) -> CGFloat {
        let fx: CGFloat = floor(x)
        let fy: CGFloat = floor(y)
        let xi = Int(fx)
        let yi = Int(fy)
        let u: CGFloat = x - fx
        let v: CGFloat = y - fy
        let su: CGFloat = u * u * (3 - 2 * u)
        let sv: CGFloat = v * v * (3 - 2 * v)
        let a = lattice(xi, yi, seed)
        let b = lattice(xi + 1, yi, seed)
        let c = lattice(xi, yi + 1, seed)
        let d = lattice(xi + 1, yi + 1, seed)
        let top: CGFloat = a + (b - a) * su
        let bottom: CGFloat = c + (d - c) * su
        return top + (bottom - top) * sv
    }

    /// The burning edge's wiggle at `t` (0...1 across the paper), in -1...1. `z` moves on as the fire climbs, so the
    /// edge keeps changing shape instead of sliding up unchanged. Big lobes plus small teeth, like torn char.
    static func edge(_ t: CGFloat, _ z: CGFloat, seed: Int) -> CGFloat {
        var total: CGFloat = 0
        var amp: CGFloat = 1
        var freq: CGFloat = 2.6
        var norm: CGFloat = 0
        for octave in 0..<4 {
            total += amp * smooth(t * freq, z * (1 + CGFloat(octave) * 0.7), seed: seed &+ octave &* 7919)
            norm += amp
            amp *= 0.6
            freq *= 2.4
        }
        return max(-1, min(1, total / norm * 1.6))
    }

    /// 0...1, for scattering flames, sparks and flakes.
    static func unit(_ k: Int, _ seed: Int) -> CGFloat { (lattice(k, 17, seed) + 1) / 2 }

    /// 0.55...1.45 along the edge: the char and the rim are thicker in some places than others.
    static func thickness(_ t: CGFloat, seed: Int) -> CGFloat { 0.55 + 0.9 * (smooth(t * 5.5, 3.3, seed: seed &+ 99) + 1) / 2 }
}

// MARK: - Where the edge is

/// The burning edge across a piece of paper.
struct BurnGeometry {
    let progress: CGFloat
    let seed: Int
    /// -1...1: the side the fire climbs faster on (+ is the right, where the spike's lighter is).
    let slant: CGFloat
    let rect: CGRect

    /// How far the edge wanders up and down.
    var wander: CGFloat { min(22, max(5, rect.height * 0.14)) }

    /// The edge's height at `t` (0...1 across), `lift` points higher. At 0 it's all below the paper, at 1 all above.
    func y(_ t: CGFloat, lift: CGFloat = 0) -> CGFloat {
        let a: CGFloat = wander
        let travel: CGFloat = rect.height + a * 3.6
        let base: CGFloat = rect.maxY + a * 1.8 - progress * travel
        let tilt: CGFloat = -slant * a * 0.8 * (t - 0.5) * 2
        let wiggle: CGFloat = a * BurnNoise.edge(t, progress * 3, seed: seed)
        let band: CGFloat = lift == 0 ? 0 : lift * BurnNoise.thickness(t, seed: seed)
        return base + wiggle + tilt - band
    }

    var steps: Int { max(14, Int(rect.width / 4)) }

    /// Points along the edge, left to right, reaching `spill` points past each side (so shadows beside the paper stay).
    func line(lift: CGFloat = 0, spill: CGFloat = 0) -> [CGPoint] {
        let n = steps
        var out: [CGPoint] = []
        out.reserveCapacity(n + 3)
        if spill > 0 { out.append(CGPoint(x: rect.minX - spill, y: y(0, lift: lift))) }
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n)
            out.append(CGPoint(x: rect.minX + t * rect.width, y: y(t, lift: lift)))
        }
        if spill > 0 { out.append(CGPoint(x: rect.maxX + spill, y: y(1, lift: lift))) }
        return out
    }
}

// MARK: - Shapes cut along the edge

/// What's left of the paper: everything above the burning edge (and its shadow beside it).
struct BurnFront: Shape {
    var progress: CGFloat
    var seed: Int
    var slant: CGFloat = 0
    var lift: CGFloat = 0

    func path(in r: CGRect) -> Path {
        var p = Path()
        guard progress < 0.999 else { return p }
        let g = BurnGeometry(progress: progress, seed: seed, slant: slant, rect: r)
        let spill: CGFloat = 40
        let top: CGFloat = r.minY - 80
        let pts = g.line(lift: lift, spill: spill)
        p.move(to: CGPoint(x: r.minX - spill, y: top))
        p.addLine(to: CGPoint(x: r.maxX + spill, y: top))
        for pt in pts.reversed() {
            p.addLine(to: CGPoint(x: pt.x, y: max(top, pt.y)))
        }
        p.closeSubpath()
        return p
    }
}

/// The strip between the edge moved up by `from` points and by `to` points: the glowing rim, the char.
struct BurnBand: Shape {
    var progress: CGFloat
    var seed: Int
    var slant: CGFloat = 0
    var from: CGFloat = 0
    var to: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        guard progress < 0.999, to > from else { return p }
        let g = BurnGeometry(progress: progress, seed: seed, slant: slant, rect: r)
        let lower = g.line(lift: from, spill: 2)
        let upper = g.line(lift: to, spill: 2)
        guard let first = lower.first else { return p }
        p.move(to: first)
        for pt in lower.dropFirst() { p.addLine(to: pt) }
        for pt in upper.reversed() { p.addLine(to: pt) }
        p.closeSubpath()
        return p
    }
}

/// The burning edge as a line, for its glow.
struct BurnEdge: Shape {
    var progress: CGFloat
    var seed: Int
    var slant: CGFloat = 0
    var lift: CGFloat = 0

    func path(in r: CGRect) -> Path {
        var p = Path()
        guard progress < 0.999 else { return p }
        let pts = BurnGeometry(progress: progress, seed: seed, slant: slant, rect: r).line(lift: lift, spill: 2)
        guard let first = pts.first else { return p }
        p.move(to: first)
        for pt in pts.dropFirst() { p.addLine(to: pt) }
        return p
    }
}

// MARK: - Burning a view

private struct OnFireKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// This paper is burning. (It's drawn afresh when it catches, so what was ticked on it has to be told.)
    var onFire: Bool {
        get { self[OnFireKey.self] }
        set { self[OnFireKey.self] = newValue }
    }
}

/// A done sticky note: the lighter clicks, catches, and the paper burns from the bottom up.
enum NoteFire {
    static let catches: Double = 0.3
    static let seconds: Double = 1.7 * Demo.slow
    /// Until there's nothing left of it.
    static let all: Double = catches + seconds + 0.1
}

/// An animation that moves on a number of times a second, however fast the screen is.
struct InSteps: CustomAnimation {
    let of: Animation
    var perSecond: Double = 30

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        of.animate(value: value, time: (time * perSecond).rounded(.down) / perSecond, context: &context)
    }
}

extension Animation {
    /// How fire climbs: slowly at first. Thirty steps a second are plenty for fire, and a quarter of the work on a fast screen.
    static func fire(_ seconds: Double) -> Animation { Animation(InSteps(of: .easeIn(duration: seconds))) }
}

/// Burns a view away from the bottom up. `progress` goes from 0 (whole) to 1 (gone); it's best moved on with `.fire`.
/// `seed` gives each paper its own edge, and `slant` makes one side catch first. With Reduce Motion it fades instead.
struct BurnAway: ViewModifier, Animatable {
    var progress: CGFloat
    /// Smoke, sparks and ash. (Flames are always there.)
    var embers: Bool = true
    var seed: Int = 0
    var slant: CGFloat = 0
    /// How many papers lie on each other: a pile burns as one, with a brighter light behind it.
    var sheets = 1
    /// What's around the paper in this view, if there's anything.
    var around = EdgeInsets()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if progress <= 0.0005 {
            content
        } else if reduceMotion {
            content.environment(\.onFire, true).opacity(1 - Double(min(1, progress)))
        } else {
            burning(content)
        }
    }

    func burning(_ content: Content) -> some View {
        let p: CGFloat = min(1, progress)
        // The bands open up as the fire takes hold, so the first moment doesn't jump.
        let ramp: CGFloat = min(1, p * 14)
        let rim: CGFloat = 2.6 * ramp
        let char: CGFloat = 10 * ramp
        let scorch: CGFloat = 17 * ramp
        // The paper curls back a little as it goes. (A pile doesn't.)
        let curl: Double = sheets > 1 ? 0 : Double(p) * 9
        // (Its flames flicker in the same steps as the fire climbs.)
        let now = (Date().timeIntervalSinceReferenceDate * 30).rounded(.down) / 30
        let fire = BurnFire(progress: p, seed: seed, slant: slant, particles: embers, sheets: sheets, time: now)
        return content
            .environment(\.onFire, true)
            .overlay {
                ZStack {
                    // The paper browns just ahead of the fire.
                    BurnEdge(progress: p, seed: seed, slant: slant, lift: scorch)
                        .stroke(Color(hex: 0x8A5A2B).opacity(0.5), lineWidth: 26)
                        .blur(radius: 11)
                    BurnBand(progress: p, seed: seed, slant: slant, from: 0, to: scorch)
                        .fill(LinearGradient(colors: [Color(hex: 0x5E3A1D).opacity(0.9), Color(hex: 0xA77740).opacity(0.45)],
                                             startPoint: .bottom, endPoint: .top))
                        .blur(radius: 1.6)
                    // Black char behind the rim.
                    BurnBand(progress: p, seed: seed, slant: slant, from: 0, to: char)
                        .fill(Color(hex: 0x1B120C))
                        .blur(radius: 0.7)
                    // The glowing rim where it's burning.
                    BurnBand(progress: p, seed: seed, slant: slant, from: 0, to: rim)
                        .fill(LinearGradient(colors: [Color(hex: 0xFFE7A3), Color(hex: 0xFF8A24), Color(hex: 0xC8380E)],
                                             startPoint: .bottom, endPoint: .top))
                    BurnEdge(progress: p, seed: seed, slant: slant)
                        .stroke(Color(hex: 0xFFA347).opacity(0.85), lineWidth: 3)
                        .blur(radius: 2.4)
                }
                .padding(around)
                .compositingGroup()
                .blendMode(.sourceAtop)
                .allowsHitTesting(false)
            }
            .compositingGroup()
            .mask(BurnFront(progress: p, seed: seed, slant: slant).padding(around))
            .background { if sheets > 1, p < 0.985 { fire.behind.padding(around) } }
            .overlay { if p < 0.985 { fire.padding(around) } }
            .scaleEffect(x: 1, y: Tipped.height(curl), anchor: .top)
    }
}

// MARK: - Fire, smoke, sparks and ash

/// What a fire is made of, drawn once: after that it's only moved, stretched and faded.
enum FirePicture {
    private enum Name: Hashable {
        case flame(CGFloat, CGFloat)
        case glow(CGFloat, sheets: Int)
        case smoke
        case spark(hot: Bool, CGFloat)
    }

    /// How tall the flames are that are kept. One in between is the nearest of them, stretched a little.
    static let flames: [CGFloat] = [12, 21, 37]
    /// Around a flame, a spark, the light and the smoke, for how far they glow.
    static let flameAir: CGFloat = 15, sparkAir: CGFloat = 7, glowAir: CGFloat = 40, smokeAir: CGFloat = 34
    static let spark: CGFloat = 2.2, glowTall: CGFloat = 34
    /// How big a puff of smoke is before it's blurred, and how much.
    static let smoke: (size: CGFloat, blur: CGFloat) = (34, 11.5)

    static func size(for tall: CGFloat) -> CGFloat { tall < 16 ? flames[0] : tall < 28 ? flames[1] : flames[2] }

    /// An orange outer tongue with a pale hot core, and the light around it. `tall` is one of `flames`.
    static func flame(_ tall: CGFloat, _ scale: CGFloat) -> CGImage? {
        Kept.shared.picture(Name.flame(tall, scale)) {
            let wide = tall * 0.52, core = CGRect(x: wide * 0.26, y: tall * 0.4, width: wide * 0.48, height: tall * 0.56)
            return Easel.picture(CGSize(width: wide, height: tall), air: air(flameAir), scale: scale) { e in
                e.casting(0.7, radius: 5, y: 0, color: 0xFF7A1A) {
                    tongue(CGRect(x: 0, y: 0, width: wide, height: tall), [(0, 0xFF3D0D, 0), (0.5, 0xFF5A14, 0.92), (1, 0xFFA234, 1)], e)
                    tongue(core, [(0, 0xFFD66B, 1), (1, 0xFFF6DA, 1)], e)
                }
            }
        }
    }

    private static func tongue(_ r: CGRect, _ stops: [Easel.Stop], _ e: Easel) {
        e.apart {
            e.on.addPath(Flame().path(in: r).cgPath)
            e.on.clip()
            e.gradient(stops, from: CGPoint(x: 0, y: r.minY), to: CGPoint(x: 0, y: r.maxY))
        }
    }

    /// Warm light around a fire this wide. (Behind a pile, that of all its sheets together.)
    static func glow(_ wide: CGFloat, sheets: Int) -> CGImage? {
        Kept.shared.picture(Name.glow(wide, sheets: sheets)) {
            Easel.picture(CGSize(width: wide, height: glowTall), air: air(glowAir), scale: 1) { e in
                let lamp = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: wide, height: glowTall), transform: nil)
                for _ in 0..<sheets { e.shadow(lamp, 0xFF8A2A, 0.3, radius: 14) }
            }
        }
    }

    static var smokePuff: CGImage? {
        Kept.shared.picture(Name.smoke) {
            Easel.picture(CGSize(width: smoke.size, height: smoke.size), air: air(smokeAir), scale: 1) { e in
                e.shadow(Easel.circle(smoke.size, at: CGPoint(x: smoke.size / 2, y: smoke.size / 2)), 0xA9A6A2, 1, radius: smoke.blur)
            }
        }
    }

    static func spark(hot: Bool, _ scale: CGFloat) -> CGImage? {
        Kept.shared.picture(Name.spark(hot: hot, scale)) {
            Easel.picture(CGSize(width: spark, height: spark), air: air(sparkAir), scale: scale) { e in
                e.casting(0.9, radius: 2, y: 0, color: 0xFF7A1A) {
                    e.fill(Easel.circle(spark, at: CGPoint(x: spark / 2, y: spark / 2)), hot ? 0xFFD27A : 0xFF6A1F)
                }
            }
        }
    }

    private static func air(_ a: CGFloat) -> EdgeInsets { EdgeInsets(top: a, leading: a, bottom: a, trailing: a) }
}

/// Flames along the burning edge, with smoke and sparks rising and ash falling away, as they are at one moment.
struct BurnFire: View {
    let progress: CGFloat
    let seed: Int
    let slant: CGFloat
    /// Smoke, sparks and ash (flames are always there).
    let particles: Bool
    var sheets = 1
    let time: Double
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in scene(size: geo.size, time: time) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The light of all the other sheets in a pile. Their paper is in front of it.
    var behind: some View {
        GeometryReader { geo in glow(geo.size, sheets: sheets - 1) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func edge(_ size: CGSize) -> BurnGeometry {
        BurnGeometry(progress: progress, seed: seed, slant: slant, rect: CGRect(origin: .zero, size: size))
    }

    /// Flames grow as it catches and die down at the end.
    private var strength: CGFloat { min(1, progress * 9) * min(1, (1 - progress) * 7) }

    private func scene(size: CGSize, time t: Double) -> some View {
        let g = edge(size)
        let strong = strength
        let count: Int = max(3, Int(size.width / (sheets > 1 ? 15 : 24)))
        let tall: CGFloat = min(36, max(12, size.width * 0.13))
        return ZStack(alignment: .topLeading) {
            if particles {
                ForEach(0..<7, id: \.self) { k in
                    smoke(k, g: g, size: size, t: t, strength: strong)
                }
            }
            glow(size, sheets: 1)
            ForEach(0..<count, id: \.self) { k in
                flame(k, count: count, g: g, size: size, t: t, tall: tall, strength: strong)
            }
            if particles {
                ForEach(0..<12, id: \.self) { k in
                    spark(k, g: g, size: size, t: t, strength: strong)
                }
                ForEach(0..<9, id: \.self) { k in
                    ash(k, g: g, size: size, t: t, strength: strong)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Warm light thrown around the fire.
    @ViewBuilder private func glow(_ size: CGSize, sheets: Int) -> some View {
        let wide = (size.width * 1.05).rounded(), air = FirePicture.glowAir * 2
        if let p = FirePicture.glow(wide, sheets: sheets) {
            Image(decorative: p, scale: 1)
                .resizable()
                .frame(width: wide + air, height: FirePicture.glowTall + air)
                .opacity(Double(strength))
                .position(x: size.width / 2, y: edge(size).y(0.5))
        }
    }

    private func flame(_ k: Int, count: Int, g: BurnGeometry, size: CGSize, t: Double, tall: CGFloat, strength: CGFloat) -> some View {
        let jitter: CGFloat = (BurnNoise.unit(k, seed) - 0.5) * 0.6
        let u: CGFloat = max(0.02, min(0.98, (CGFloat(k) + 0.5 + jitter) / CGFloat(count)))
        let edge: CGFloat = g.y(u)
        let phase: Double = Double(k) * 2.1
        let flicker: Double = 0.72 + 0.2 * sin(t * 11 + phase) + 0.12 * sin(t * 23.7 + Double(k) * 0.7)
        let size2: CGFloat = 0.75 + BurnNoise.unit(k + 50, seed) * 0.5
        let h: CGFloat = max(0, tall * CGFloat(flicker) * size2 * strength)
        let lean: CGFloat = CGFloat(sin(t * 7 + Double(k))) * 0.13
        let onPaper: Bool = edge > -h * 0.5 && edge < size.height + 6 && h > 1
        return FlameSprite(width: h * 0.52, height: h, lean: lean)
            .position(x: u * size.width, y: edge - h / 2 + 3)
            .opacity(onPaper ? 1 : 0)
    }

    @ViewBuilder private func smoke(_ k: Int, g: BurnGeometry, size: CGSize, t: Double, strength: CGFloat) -> some View {
        let phase: CGFloat = CGFloat((t * 0.32 + Double(k) / 7).truncatingRemainder(dividingBy: 1))
        let u: CGFloat = 0.15 + BurnNoise.unit(k, seed &+ 3) * 0.7
        let y: CGFloat = g.y(u) - 8 - phase * (size.height * 0.45 + 70)
        let drift: CGFloat = phase * 30 * (BurnNoise.unit(k, seed &+ 9) - 0.5) * 2
        let x: CGFloat = u * size.width + CGFloat(sin(t * 0.8 + Double(k) * 1.3)) * 8 + drift
        // It gets wider as it rises, and more blurred, so there's less of it in the middle.
        let d: CGFloat = 14 + phase * 40, blur: CGFloat = 7 + phase * 9
        let puff = FirePicture.smoke
        let wide: CGFloat = (d + blur * 2) / (puff.size + puff.blur * 2) * (puff.size + FirePicture.smokeAir * 2)
        let thick: CGFloat = Self.middle(d, blur) / Self.middle(puff.size, puff.blur)
        // Light smoke, and over the paper only a haze, so it never looks like a stain. It shows once it's past the top.
        let clear: CGFloat = min(1, max(0.3, (24 - y) / 48))
        let shown: CGFloat = 0.22 * sin(CGFloat.pi * phase) * strength * clear * thick
        if let p = FirePicture.smokePuff {
            Image(decorative: p, scale: 1)
                .resizable()
                .frame(width: wide, height: wide)
                .opacity(Double(shown))
                .position(x: x, y: y)
        }
    }

    /// How much color is left in the middle of a disc once it's blurred.
    private static func middle(_ size: CGFloat, _ blur: CGFloat) -> CGFloat { 1 - exp(-size * size / (8 * blur * blur)) }

    @ViewBuilder private func spark(_ k: Int, g: BurnGeometry, size: CGSize, t: Double, strength: CGFloat) -> some View {
        let phase: CGFloat = CGFloat((t * 0.85 + Double(k) * 0.0833).truncatingRemainder(dividingBy: 1))
        let u: CGFloat = BurnNoise.unit(k, seed &+ 11)
        let wander: CGFloat = phase * 26 * (BurnNoise.unit(k, seed &+ 13) - 0.5) * 2
        let x: CGFloat = u * size.width + CGFloat(sin(t * 3 + Double(k))) * 4 + wander
        let y: CGFloat = g.y(u) - 4 - phase * (60 + 50 * BurnNoise.unit(k, seed &+ 17))
        let d: CGFloat = 1.4 + 1.6 * BurnNoise.unit(k, seed &+ 19)
        if let p = FirePicture.spark(hot: phase < 0.45, scale) {
            let wide = d / FirePicture.spark * (FirePicture.spark + FirePicture.sparkAir * 2)
            Image(decorative: p, scale: scale)
                .resizable()
                .frame(width: wide, height: wide)
                .opacity(Double((1 - phase) * strength))
                .position(x: x, y: y)
        }
    }

    private func ash(_ k: Int, g: BurnGeometry, size: CGSize, t: Double, strength: CGFloat) -> some View {
        let phase: CGFloat = CGFloat((t * 0.55 + Double(k) * 0.111).truncatingRemainder(dividingBy: 1))
        let u: CGFloat = BurnNoise.unit(k, seed &+ 23)
        let x: CGFloat = u * size.width + CGFloat(sin(t * 2.2 + Double(k) * 1.7)) * 9 * phase
        let y: CGFloat = g.y(u) + 2 + phase * 40 + phase * phase * 55
        let d: CGFloat = 2.5 + 3 * BurnNoise.unit(k, seed &+ 29)
        let spin: Double = Double(phase) * 300 * (k % 2 == 0 ? 1 : -1)
        let grey: Bool = k % 3 == 0
        return RoundedRectangle(cornerRadius: 0.6)
            .fill(Color(hex: grey ? 0x8C857E : 0x231C17))
            .frame(width: d, height: d * 0.7)
            .rotationEffect(.degrees(spin))
            .opacity(Double((1 - phase) * 0.9 * strength))
            .position(x: x, y: y)
    }
}

/// One flame, leaning a little as it flickers. Around it is the light it throws.
struct FlameSprite: View {
    let width: CGFloat
    let height: CGFloat
    var lean: CGFloat = 0
    @Environment(\.displayScale) private var scale

    var body: some View {
        let tall = FirePicture.size(for: height), air = FirePicture.flameAir * 2
        Color.clear
            .frame(width: width, height: height)
            .overlay {
                if let p = FirePicture.flame(tall, scale) {
                    Image(decorative: p, scale: scale)
                        .resizable()
                        .frame(width: width * (1 + air / (tall * 0.52)), height: height * (1 + air / tall))
                }
            }
            .rotationEffect(.radians(Double(lean)), anchor: .bottom)
    }
}

/// A burst of sparks from the flint wheel as the lighter catches.
struct IgnitionSparks: View {
    @State private var fly = false

    var body: some View {
        ZStack {
            ForEach(0..<10, id: \.self) { k in
                let angle: Double = -Double.pi * (0.15 + 0.7 * Double(k) / 9)
                let reach: CGFloat = 10 + CGFloat((k * 7) % 5) * 3
                Circle()
                    .fill(Color(hex: k % 2 == 0 ? 0xFFE39A : 0xFF8A2A))
                    .frame(width: 2.2, height: 2.2)
                    .shadow(color: Color(hex: 0xFF8A2A), radius: 2)
                    .offset(x: fly ? CGFloat(cos(angle)) * reach : 0, y: fly ? CGFloat(sin(angle)) * reach : 0)
                    .opacity(fly ? 0 : 1)
            }
        }
        .frame(width: 2, height: 2)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 0.38)) { fly = true }
        }
    }
}

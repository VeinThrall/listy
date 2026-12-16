import SwiftUI

/// The order spike on the kitchen counter. Done tickets are pushed down onto it; when it holds
/// `CompletionStore.spikeHolds` (7), a lighter slides in from the side and burns them.
/// No Canvas here (it crashed on Intel Macs before): only shapes and plain views.
struct SpikeView: View {
    /// Oldest first.
    let slips: [SpikeSlip]
    /// The paper, ink and text colors of a slip's station.
    let look: (SpikeSlip) -> (paper: Color, ink: Color, text: Color)
    /// Called once the flames are out, so the store can clear the spike.
    let onBurned: () -> Void

    @State private var landed: Set<String> = []
    @State private var ready = false
    @State private var burning = false
    @State private var lighterIn = false
    @State private var lit = false
    @State private var burn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 150, height: 236)
    private let rodX: CGFloat = 75
    private let baseY: CGFloat = 220
    private let tipY: CGFloat = 18

    var body: some View {
        let shownSlips = Array(slips.suffix(CompletionStore.spikeHolds))
        ZStack(alignment: .topLeading) {
            rod
            ForEach(Array(shownSlips.enumerated()), id: \.element.id) { i, slip in
                slipView(slip, index: i)
            }
            base
            if burning { Embers(active: burn > 0.05 && burn < 0.95).offset(x: rodX - 40, y: baseY - 150) }
            lighter
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        // It sits in front of the rail but never blocks a ticket's buttons.
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Order spike, \(slips.count) of \(CompletionStore.spikeHolds) done tickets")
        .onAppear {
            // What's already there when the page opens just sits on the spike.
            landed = Set(slips.map(\.id))
            ready = true
            burnIfFull()
        }
        .onChange(of: slips.map(\.id)) { _, ids in
            guard ready else { return }
            let fresh = ids.filter { !landed.contains($0) }
            landed.formIntersection(ids)
            for (n, id) in fresh.enumerated() {
                let delay = 0.12 + Double(n) * 0.18
                let drop: Animation = reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.62)
                runAfter(delay) {
                    withAnimation(drop) { _ = landed.insert(id) }
                }
                runAfter(delay + 0.22) { Sounds.play(.spike, force: false) }
            }
            if ids.count >= CompletionStore.spikeHolds {
                runAfter(0.2 + Double(fresh.count) * 0.18) { burnIfFull() }
            }
        }
    }

    // MARK: The spike

    var rod: some View {
        ZStack(alignment: .top) {
            // The steel rod, lit from the left.
            Rectangle()
                .fill(LinearGradient(colors: [Color(hex: 0x9AA2AA), Color(hex: 0xF2F4F6), Color(hex: 0x7C848C)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 3.2, height: baseY - tipY - 8)
                .offset(y: 8)
            // The sharp point.
            SpikeTip()
                .fill(LinearGradient(colors: [Color(hex: 0xB8BEC4), Color(hex: 0xF5F6F8), Color(hex: 0x8A9198)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 3.2, height: 10)
        }
        .shadow(color: .black.opacity(0.18), radius: 0.8, x: 1, y: 0)
        .position(x: rodX, y: (baseY + tipY) / 2)
    }

    var base: some View {
        ZStack {
            Ellipse()
                .fill(Color.black.opacity(0.18))
                .frame(width: 84, height: 14)
                .blur(radius: 3)
                .offset(y: 5)
            Ellipse()
                .fill(LinearGradient(colors: [Color(hex: 0x5B636B), Color(hex: 0x2C3237)], startPoint: .top, endPoint: .bottom))
                .frame(width: 72, height: 18)
            Ellipse()
                .fill(LinearGradient(colors: [Color(hex: 0xE9ECEF), Color(hex: 0x9CA4AC)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 70, height: 13)
                .offset(y: -2.5)
        }
        .position(x: rodX, y: baseY)
    }

    // MARK: Slips

    /// Where slip `i` (0 = the oldest, at the bottom) rests on the rod.
    func restY(_ i: Int) -> CGFloat { baseY - 16 - CGFloat(i) * 9 }

    func slipView(_ slip: SpikeSlip, index i: Int) -> some View {
        let c = look(slip)
        let isDown = landed.contains(slip.id)
        // Each slip catches a moment after the one below it.
        let local: CGFloat = max(0, min(1, burn * 1.5 - CGFloat(i) * 0.07))
        let char: CGFloat = 48 * local
        let squashX: CGFloat = 1 - local * 0.15
        let squashY: CGFloat = 1 - local * 0.55
        let fade: Double = Double(1 - max(0, local - 0.55) / 0.45)
        let y: CGFloat = isDown ? restY(i) - 4 : tipY - 60
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(c.paper)
            Rectangle().fill(c.ink).frame(height: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(slip.title)
                    .font(.system(size: 8.5, weight: .semibold))
                    .lineLimit(2)
                if let course = slip.course {
                    Text(course).font(.system(size: 7.5)).opacity(0.6).lineLimit(1)
                }
            }
            .foregroundStyle(c.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 6)
            // The hole the spike went through.
            Circle()
                .fill(Color.black.opacity(0.45))
                .frame(width: 4.5, height: 4.5)
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.5).offset(y: 0.6))
                .offset(y: 21.5)
            // Burning: char creeps up from the bottom edge with a glowing rim.
            if burning {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(colors: [Color(hex: 0xFFB347).opacity(0.95), Color(hex: 0x3A2A20), Color.black.opacity(0.95)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: char)
                }
            }
        }
        .frame(width: 96, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1)
        .rotationEffect(.degrees(slip.angle), anchor: .center)
        .scaleEffect(x: squashX, y: squashY, anchor: .bottom)
        .opacity(fade)
        .position(x: rodX, y: y)
        .opacity(isDown ? 1 : 0)
    }

    // MARK: The lighter

    var lighter: some View {
        LighterShape(lit: lit)
            .rotationEffect(.degrees(-28), anchor: .bottom)
            .position(x: rodX + 58, y: baseY - 52)
            .offset(x: lighterIn ? 0 : 520)
            .opacity(lighterIn ? 1 : 0)
            .allowsHitTesting(false)
    }

    func burnIfFull() {
        guard !burning, slips.count >= CompletionStore.spikeHolds else { return }
        burning = true
        let slide: Animation = reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.82)
        runAfter(0.5) { withAnimation(slide) { lighterIn = true } }
        runAfter(1.05) {
            Sounds.play(.lighter, force: false)
            withAnimation(.easeOut(duration: 0.18)) { lit = true }
        }
        runAfter(1.35) {
            Sounds.play(.burn, force: false)
            withAnimation(.easeIn(duration: 2.4)) { burn = 1 }
        }
        runAfter(3.9) {
            withAnimation(.easeOut(duration: 0.2)) { lit = false }
            withAnimation(slide.delay(0.25)) { lighterIn = false }
        }
        runAfter(4.6) {
            onBurned()
            burning = false
            burn = 0
            landed = []
        }
    }
}

/// The point of the spike.
struct SpikeTip: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// A plain disposable lighter with a little flame.
struct LighterShape: View {
    let lit: Bool
    @State private var flicker = false

    var flameX: CGFloat { flicker ? 0.9 : 1.06 }
    var flameY: CGFloat { flicker ? 1.1 : 0.92 }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                if lit {
                    Flame()
                        .fill(RadialGradient(colors: [Color(hex: 0xFFF4C2), Color(hex: 0xFFB13B), Color(hex: 0xFF5E1A).opacity(0.85)],
                                             center: UnitPoint(x: 0.5, y: 0.78), startRadius: 1, endRadius: 22))
                        .frame(width: 18, height: 34)
                        .scaleEffect(x: flameX, y: flameY, anchor: .bottom)
                        .shadow(color: Color(hex: 0xFF8A2A).opacity(0.7), radius: 8)
                        .transition(.scale(scale: 0.2, anchor: .bottom).combined(with: .opacity))
                        .onAppear {
                            withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true)) { flicker = true }
                        }
                }
            }
            .frame(width: 26, height: 36)
            // Steel hood with its wheel.
            ZStack {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xE8EBEE), Color(hex: 0x9097A0)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 22, height: 14)
                Capsule()
                    .fill(Color(hex: 0x50575E))
                    .frame(width: 12, height: 6)
                    .offset(x: 3, y: -2)
            }
            // The body, in your school color.
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [Theme.accent.opacity(0.85), Theme.accent, Theme.ink], startPoint: .leading, endPoint: .trailing))
                .frame(width: 26, height: 66)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.35), .clear], startPoint: .leading, endPoint: .center))
                        .frame(width: 26, height: 66)
                )
                .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
        }
    }
}

/// A teardrop flame.
struct Flame: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   control1: CGPoint(x: r.maxX + r.width * 0.15, y: r.minY + r.height * 0.55),
                   control2: CGPoint(x: r.maxX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                   control1: CGPoint(x: r.minX, y: r.maxY),
                   control2: CGPoint(x: r.minX - r.width * 0.15, y: r.minY + r.height * 0.55))
        p.closeSubpath()
        return p
    }
}

/// Sparks drifting up while the tickets burn.
struct Embers: View {
    let active: Bool
    @State private var rise = false

    struct Seed {
        let x: CGFloat
        let drift: CGFloat
        let delay: Double
        let size: CGFloat
        let color: UInt32
    }

    static let seeds: [Seed] = makeSeeds()

    static func makeSeeds() -> [Seed] {
        var out: [Seed] = []
        for i in 0..<14 {
            let x = CGFloat((i * 37) % 80)
            let drift = CGFloat((i % 5) - 2) * 6
            let delay = Double(i % 7) * 0.12
            let size = CGFloat(2 + i % 3)
            let color: UInt32 = i % 2 == 0 ? 0xFFB347 : 0xFF6A2B
            out.append(Seed(x: x, drift: drift, delay: delay, size: size, color: color))
        }
        return out
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ForEach(0..<Self.seeds.count, id: \.self) { i in
                ember(Self.seeds[i])
            }
        }
        .frame(width: 80, height: 140, alignment: .bottomLeading)
        .onAppear { rise = true }
        .allowsHitTesting(false)
    }

    func ember(_ s: Seed) -> some View {
        let dx: CGFloat = rise ? s.drift : 0
        let dy: CGFloat = rise ? -130 : 0
        let shown: Double = rise ? 0 : (active ? 0.95 : 0)
        let motion: Animation = .easeOut(duration: 1.1).repeatForever(autoreverses: false).delay(s.delay)
        return Circle()
            .fill(Color(hex: s.color))
            .frame(width: s.size, height: s.size)
            .offset(x: s.x + dx, y: dy)
            .opacity(shown)
            .animation(motion, value: rise)
    }
}

/// Runs `work` on the main thread after a moment (used for the spike's little animations).
@MainActor
func runAfter(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
    Task { @MainActor in
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        work()
    }
}

/// The kitchen pass behind the order rail: a brushed-steel shelf warmed by heat lamps.
struct KitchenPass: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let shelf: [Color] = dark ? [Color(hex: 0x2A2E33), Color(hex: 0x1E2125)] : [Color(hex: 0xF3F4F6), Color(hex: 0xE3E6E9)]
        let sheen: Color = Color.white.opacity(dark ? 0.06 : 0.5)
        let lamp: Color = Color(hex: 0xFFB45C).opacity(dark ? 0.16 : 0.13)
        ZStack(alignment: .top) {
            // Steel shelf.
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: shelf, startPoint: .top, endPoint: .bottom))
                .opacity(dark ? 0.75 : 0.6)
            // A soft sheen along the top edge, like brushed metal catching the light.
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [sheen, Color.clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.18)))
            // Three heat lamps keeping the orders warm.
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in
                        Ellipse()
                            .fill(RadialGradient(colors: [lamp, Color.clear],
                                                 center: .center, startRadius: 4, endRadius: geo.size.width / 6))
                            .frame(width: geo.size.width / 3, height: min(260, geo.size.height * 0.6))
                    }
                }
                .offset(y: -40)
            }
            .allowsHitTesting(false)
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.hairline))
        .padding(.horizontal, Space.l)
        .accessibilityHidden(true)
    }
}

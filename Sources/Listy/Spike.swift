import SwiftUI

/// The order spike on the kitchen counter. Done tickets are pushed down onto it; when it holds
/// `CompletionStore.spikeHolds` (7), a lighter slides in from the side and burns them. You can also
/// light it yourself with the small Burn button.
/// No Canvas here (it crashed on Intel Macs before): only shapes and plain views.
struct SpikeView: View {
    /// Oldest first.
    let slips: [SpikeSlip]
    /// The ink (stripe) color of a slip's station.
    let stripe: (SpikeSlip) -> Color
    /// Called once the flames are out, so the store can clear the spike.
    let onBurned: () -> Void

    @State private var landed: Set<String> = []
    @State private var ready = false
    @State private var burning = false
    @State private var lighterIn = false
    @State private var lit = false
    @State private var burn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 176, height: 258)
    /// When a spike last started burning (there can be two: on the Tasks page and on the desktop).
    static var lastBurn: Date?
    /// When each slip last made its click landing on a spike.
    static var dropSounds: [String: Date] = [:]
    static let slip = CGSize(width: 122, height: 66)
    /// Where the spike pierces each slip, from its top edge.
    static let holeY: CGFloat = 15
    private let rodX: CGFloat = 88
    private let baseY: CGFloat = 238
    private let tipY: CGFloat = 12

    var body: some View {
        let shown: [SpikeSlip] = Array(slips.suffix(CompletionStore.spikeHolds))
        let full: Bool = slips.count >= CompletionStore.spikeHolds
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                rod
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, slip in
                    slipView(slip, index: i, depth: shown.count - 1 - i)
                }
                rodThrough(top: shown.last.map { landed.contains($0.id) } ?? false, count: shown.count)
                base
                countTag
                lighter
            }
            // It sits in front of the rail but never blocks a ticket's buttons; only the Burn button takes clicks.
            .allowsHitTesting(false)
            burnButton
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Order spike, \(slips.count) of \(CompletionStore.spikeHolds) done tickets")
        .onAppear {
            // What's already on the spike when the page opens just sits there.
            landed = Set(slips.map(\.id))
            ready = true
        }
        .onChange(of: slips.map(\.id)) { _, ids in
            guard ready else { return }
            dropNew(ids)
        }
        // The burn follows the data: whenever the spike is full (when the page opens, after a Done here,
        // or after Dones on Today, the desktop, Siri or the widget), the lighter comes. It never reads an
        // old copy of the list.
        .task(id: full) {
            guard full else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            startBurn()
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyBurnSpike)) { _ in startBurn() }
    }

    func dropNew(_ ids: [String]) {
        let fresh = ids.filter { !landed.contains($0) }
        landed.formIntersection(ids)
        let drop: Animation = reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.62)
        for (n, id) in fresh.enumerated() {
            let delay = 0.08 + Double(n) * 0.16
            runAfter(delay) {
                withAnimation(drop) { _ = landed.insert(id) }
            }
            runAfter(delay + 0.2) {
                // With the spike on the Tasks page and on the desktop, each slip clicks on once.
                let now = Date()
                if let t = SpikeView.dropSounds[id], now.timeIntervalSince(t) < 3 { return }
                SpikeView.dropSounds = SpikeView.dropSounds.filter { now.timeIntervalSince($0.value) < 30 }
                SpikeView.dropSounds[id] = now
                Sounds.play(.spike, force: false)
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
                .frame(width: 3.4, height: baseY - tipY - 8)
                .offset(y: 8)
            SpikeTip()
                .fill(LinearGradient(colors: [Color(hex: 0xB8BEC4), Color(hex: 0xF5F6F8), Color(hex: 0x8A9198)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 3.4, height: 10)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 0.8, x: 1, y: 0)
        .position(x: rodX, y: (baseY + tipY) / 2)
    }

    /// The part of the rod above the top slip, drawn in front of it, so the slips look pierced.
    @ViewBuilder func rodThrough(top landedTop: Bool, count: Int) -> some View {
        if count > 0 && landedTop && !burning {
            let holeY: CGFloat = restY(count - 1)
            let length: CGFloat = max(0, holeY - tipY)
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(LinearGradient(colors: [Color(hex: 0x9AA2AA), Color(hex: 0xF2F4F6), Color(hex: 0x7C848C)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 3.4, height: max(0, length - 8))
                    .offset(y: 8)
                SpikeTip()
                    .fill(LinearGradient(colors: [Color(hex: 0xB8BEC4), Color(hex: 0xF5F6F8), Color(hex: 0x8A9198)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 3.4, height: 10)
            }
            .frame(height: length, alignment: .top)
            .shadow(color: Color.black.opacity(0.25), radius: 1, x: 1, y: 0)
            .position(x: rodX, y: tipY + length / 2)
            // The torn rim of the hole around the rod.
            Ellipse()
                .stroke(Color.black.opacity(0.28), lineWidth: 1)
                .frame(width: 7, height: 3.5)
                .position(x: rodX, y: holeY)
        }
    }

    var base: some View {
        ZStack {
            Ellipse()
                .fill(Color.black.opacity(0.2))
                .frame(width: 96, height: 16)
                .blur(radius: 3)
                .offset(y: 6)
            Ellipse()
                .fill(LinearGradient(colors: [Color(hex: 0x5B636B), Color(hex: 0x2C3237)], startPoint: .top, endPoint: .bottom))
                .frame(width: 82, height: 20)
            Ellipse()
                .fill(LinearGradient(colors: [Color(hex: 0xE9ECEF), Color(hex: 0x9CA4AC)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 80, height: 14)
                .offset(y: -3)
        }
        .position(x: rodX, y: baseY)
    }

    /// "4/7": how close the stack is to burning.
    @ViewBuilder var countTag: some View {
        if !slips.isEmpty && !burning {
            Text("\(min(slips.count, CompletionStore.spikeHolds))/\(CompletionStore.spikeHolds)")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white)
                .padding(.horizontal, 6)
                .frame(height: 15)
                .background(Color(hex: 0x2C3237), in: Capsule())
                .position(x: rodX, y: baseY + 12)
                .accessibilityHidden(true)
        }
    }

    /// Light it now, without waiting for seven.
    @ViewBuilder var burnButton: some View {
        if !slips.isEmpty && !burning {
            Button(action: startBurn) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xFF7A2B))
                    .frame(width: 22, height: 22)
                    .background(Color(hex: 0x2C3237).opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Burn the done tickets now")
            .accessibilityLabel("Burn the done tickets now")
            .position(x: rodX + 54, y: baseY + 4)
        }
    }

    // MARK: Slips

    /// Where slip `i`'s hole sits on the rod (0 = the oldest, at the bottom).
    func restY(_ i: Int) -> CGFloat { baseY - 60 - CGFloat(i) * 8 }

    func slipView(_ slip: SpikeSlip, index i: Int, depth: Int) -> some View {
        let isDown: Bool = landed.contains(slip.id)
        // Each slip catches a moment after the one below it.
        let local: CGFloat = max(0, min(1, burn * 1.6 - CGFloat(i) * 0.08))
        let holeY: CGFloat = isDown ? restY(i) : tipY - 70
        // A slip pivots on the rod, so it's placed by its hole.
        let centerY: CGFloat = holeY + Self.slip.height / 2 - Self.holeY
        let shade: Double = min(0.22, Double(depth) * 0.035)
        let pivot = UnitPoint(x: 0.5, y: Self.holeY / Self.slip.height)
        return SpikeSlipFace(slip: slip, stripe: stripe(slip), stamped: depth == 0)
            .frame(width: Self.slip.width, height: Self.slip.height)
            // Older slips sit lower in the stack and look a little worn.
            .overlay(ReceiptShape(seed: PaperTone.seed(slip.id), tooth: 3).fill(Color.black.opacity(shade)))
            .modifier(BurnAway(progress: local, embers: i == 0))
            .shadow(color: Color.black.opacity(0.16), radius: 1.6, y: 1.2)
            .rotationEffect(.degrees(slip.angle * 0.8), anchor: pivot)
            .position(x: rodX, y: centerY)
            .opacity(isDown ? 1 : 0)
    }

    // MARK: The lighter

    var lighter: some View {
        LighterShape(lit: lit)
            .rotationEffect(.degrees(-32), anchor: .bottom)
            .position(x: rodX + 58, y: baseY - 72)
            .offset(x: lighterIn ? 0 : 560)
            .opacity(lighterIn ? 1 : 0)
            .allowsHitTesting(false)
    }

    /// The lighter slides in, clicks, and the stack burns from the bottom up.
    func startBurn() {
        guard !burning, !slips.isEmpty else { return }
        burning = true
        landed = Set(slips.map(\.id))
        // The spike on the desktop and the one on the Tasks page burn together: one set of sounds.
        let loud = SpikeView.lastBurn.map { Date().timeIntervalSince($0) > 5 } ?? true
        SpikeView.lastBurn = Date()
        let slide: Animation = reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.82)
        withAnimation(slide) { lighterIn = true }
        runAfter(0.55) {
            if loud { Sounds.play(.lighter, force: false) }
            withAnimation(.easeOut(duration: 0.18)) { lit = true }
        }
        runAfter(0.85) {
            if loud { Sounds.play(.burn, force: false) }
            withAnimation(.easeIn(duration: 2.4)) { burn = 1 }
        }
        runAfter(3.4) {
            withAnimation(.easeOut(duration: 0.2)) { lit = false }
            withAnimation(slide.delay(0.25)) { lighterIn = false }
        }
        runAfter(4.1) {
            onBurned()
            burning = false
            burn = 0
            landed = []
        }
    }
}

/// One done ticket on the spike: thermal paper, the station's highlighter mark, a torn edge, a DONE stamp.
struct SpikeSlipFace: View {
    let slip: SpikeSlip
    let stripe: Color
    let stamped: Bool

    var doneAt: String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: slip.at)
    }

    var body: some View {
        let seed = PaperTone.seed(slip.id)
        ZStack(alignment: .topLeading) {
            ReceiptShape(seed: seed, tooth: 3).fill(Color(hex: 0xFCF9F1))
            GrainOverlay(strength: 0.35).clipShape(ReceiptShape(seed: seed, tooth: 3))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text((slip.course ?? slip.kind).uppercased())
                        .font(.receipt(7, weight: .bold))
                        .padding(.horizontal, 2)
                        .background(HighlighterShape().fill(stripe.opacity(0.35)))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(doneAt.uppercased())
                        .font(.receipt(7, weight: .semibold))
                        .opacity(0.5)
                }
                .padding(.trailing, 4)
                Line()
                    .stroke(Ink.print.opacity(0.3), style: StrokeStyle(lineWidth: 0.8, dash: [2, 2]))
                    .frame(height: 1)
                Text(slip.title)
                    .font(.receipt(9, weight: .semibold))
                    .lineLimit(slip.kind == "Receipt" ? 1 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if slip.kind == "Receipt" {
                    ReceiptBarcode(seed: seed, height: 8, scale: 0.7)
                        .padding(.top, 1)
                }
            }
            .foregroundStyle(Ink.print)
            .padding(.horizontal, 8)
            .padding(.top, SpikeView.holeY + 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The hole the spike went through, with its torn rim.
            Circle()
                .fill(Color.black.opacity(0.42))
                .frame(width: 4.5, height: 4.5)
                .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 0.6).offset(y: 0.5))
                .position(x: SpikeView.slip.width / 2, y: SpikeView.holeY)
            if stamped {
                RubberStamp(text: "DONE", angle: -12, size: 9)
                    .position(x: SpikeView.slip.width - 26, y: SpikeView.slip.height - 16)
            }
        }
        .clipShape(ReceiptShape(seed: seed, tooth: 3))
        .accessibilityHidden(true)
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

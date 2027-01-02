import SwiftUI

/// The order spike on the kitchen counter. Done tickets are pushed down onto it; when it holds
/// `CompletionStore.spikeHolds` (7), a lighter slides in from the side and burns them. You can also
/// light it yourself with the small Burn button.
/// No Canvas here (it crashed on Intel Macs before): only shapes and plain views.
struct SpikeView: View {
    /// Oldest first.
    let slips: [SpikeSlip]
    /// The highlighter color of a slip's station.
    let stripe: (SpikeSlip) -> Color
    /// Called once the flames are out with what burned, so the store can take it off the spike.
    let onBurned: (Set<String>) -> Void
    /// How long a done ticket takes to get here: its slip comes down the rod then.
    var wait: Double = 0
    /// Held at one moment of the fire (0...1), for the sheets that show every stage of it.
    var held: CGFloat?
    /// On a page it's in a view of its own. (On the desktop it has a whole window to itself.)
    var apart = false

    @State private var burning = false
    /// Goes up when you press Burn.
    @State private var lights = 0

    static let size = CGSize(width: 176, height: 258)
    /// When a spike last started burning (there can be two: on the Tasks page and on the desktop).
    static var lastBurn: Date?
    /// When each slip last made its click landing on a spike.
    static var dropSounds: [String: Date] = [:]
    static let slip = CGSize(width: 122, height: 66)
    /// Where the spike pierces each slip, from its top edge.
    static let holeY: CGFloat = 15
    /// Where the rod stands, where it meets the base, and how high its point is.
    static let rodX: CGFloat = 88
    static let baseY: CGFloat = 238
    /// The little flame at its foot, that lights it.
    static let flame = CGRect(x: rodX + 43, y: baseY - 7, width: 22, height: 22)
    static let tipY: CGFloat = 12
    /// Where slip `i`'s hole sits on the rod (0 = the oldest, at the bottom).
    static func restY(_ i: Int) -> CGFloat { baseY - 60 - CGFloat(i) * step }
    /// How much further up each slip sits than the one below it.
    static let step: CGFloat = 8

    var body: some View {
        let scene = SpikeScene(slips: slips, stripe: stripe, onBurned: onBurned, wait: wait, held: held, lights: lights) { burning = $0 }
        ZStack(alignment: .topLeading) {
            // It sits in front of the rail but never blocks a ticket's buttons; only the Burn button takes clicks.
            Group {
                if apart { Apart { scene } } else { scene }
            }
            .allowsHitTesting(false)
            if !slips.isEmpty && held == nil {
                if burning { flamePlace } else { burnButton }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Order spike, \(slips.count) of \(CompletionStore.spikeHolds) done tickets")
    }

    /// Light it now, without waiting for seven.
    private var burnButton: some View {
        Button { lights += 1 } label: {
            Image(systemName: "flame.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color(hex: 0xFF7A2B))
                .frame(width: Self.flame.width, height: Self.flame.height)
                .background(Color(hex: 0x2C3237).opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .instantName("Burn the done tickets now")
        .position(x: Self.flame.midX, y: Self.flame.midY)
    }

    /// While it burns, clicks there are for nothing: the second half of a double click isn't meant for a ticket behind it.
    private var flamePlace: some View {
        Color.clear
            .frame(width: Self.flame.width, height: Self.flame.height)
            .contentShape(Rectangle())
            .onTapGesture {}
            .position(x: Self.flame.midX, y: Self.flame.midY)
            .accessibilityHidden(true)
    }

    /// How far the fire is up a pile of this many. A higher pile takes longer, but its lowest edge catches just as soon.
    nonisolated static func climbed(_ burn: CGFloat, sheets: Int) -> CGFloat {
        let more = CGFloat(max(0, sheets - 1))
        let up = burn * 1.6 / (1 + 0.08 * more)
        return min(1, up + min(0.012 * more, up) * max(0, 1 - up))
    }
}

/// The spike and everything that happens on it. It's only to look at.
private struct SpikeScene: View {
    let slips: [SpikeSlip]
    let stripe: (SpikeSlip) -> Color
    let onBurned: (Set<String>) -> Void
    let wait: Double
    let held: CGFloat?
    let lights: Int
    /// Told when it starts to burn, and when that's over.
    let burns: (Bool) -> Void

    /// The slips that are on the rod, or coming down it.
    @State private var landed: Set<String> = []
    /// The slips that lie still. Only then does one cover the slip under it, so that's when that one changes: nobody sees it.
    @State private var resting: Set<String> = []
    @State private var ready = false
    @State private var burning = false
    /// The slips that are burning. One that's done meanwhile isn't in the fire: it comes down once that's out.
    @State private var fire: Set<String> = []
    /// Goes up when a fire is out, so the lighter comes back if the spike is full again by then.
    @State private var fires = 0
    @State private var lighterIn = false
    @State private var lit = false
    @State private var burn: CGFloat = 0
    /// The rod shivers when a slip is pushed down onto it, in degrees.
    @State private var shiver: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look

    /// A slip coming down the rod, the rod shivering, and the lighter sliding in. They end when nobody could see them move
    /// any more: a fifth of a point is left then.
    private static let drop: Animation = .spring(response: 0.42, dampingFraction: 0.62).over(after: 0.8)
    private static let shivers: Animation = .interpolatingSpring(stiffness: 900, damping: 9).over(after: 0.8)
    private static let slide: Animation = .spring(response: 0.6, dampingFraction: 0.82).over(after: 1)
    private var onFire: Bool { burning || held != nil }
    private var size: CGSize { SpikeView.size }
    private var slip: CGSize { SpikeView.slip }
    private var rodX: CGFloat { SpikeView.rodX }
    private var baseY: CGFloat { SpikeView.baseY }
    private var tipY: CGFloat { SpikeView.tipY }
    private func restY(_ i: Int) -> CGFloat { SpikeView.restY(i) }

    var body: some View {
        let shown: [SpikeSlip] = Array((burning ? slips.filter { fire.contains($0.id) } : slips).suffix(CompletionStore.spikeHolds))
        let full: Bool = slips.count >= CompletionStore.spikeHolds
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                rod
                pile(shown)
                rodThrough(top: shown.lastIndex { resting.contains($0.id) })
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            // (It shivers as one piece: otherwise every line and shadow on it is worked out again for every picture.)
            .compositingGroup()
            .rotationEffect(.degrees(shiver), anchor: UnitPoint(x: rodX / size.width, y: baseY / size.height))
            base
            countTag
            lighter
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // (What a done ticket changes here is just there: a number or a line of print that changes bit by bit holds up the
        // whole window.)
        .transaction(value: slips.map(\.id)) { $0.animation = nil }
        .onAppear {
            // What's already on the spike when the page opens just sits there.
            landed = Set(slips.map(\.id))
            resting = landed
            ready = true
        }
        .onChange(of: burning ? nil : slips.map(\.id)) { _, ids in
            guard ready, let ids else { return }
            dropNew(ids)
        }
        .onChange(of: burning) { _, now in burns(now) }
        .onChange(of: lights) { startBurn() }
        // The burn follows the data: whenever the spike is full (when the page opens, after a Done here,
        // or after Dones on Today, the desktop, Siri or the widget), the lighter comes. It never reads an
        // old copy of the list.
        .task(id: full ? fires : -1) {
            guard full, held == nil else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            // (Undo took one off meanwhile, so it isn't full any more.)
            guard !Task.isCancelled else { return }
            startBurn()
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyBurnSpike)) { _ in startBurn() }
    }

    private func dropNew(_ ids: [String]) {
        let fresh = ids.filter { !landed.contains($0) }
        landed.formIntersection(ids)
        resting.formIntersection(ids)
        let drop: Animation = reduceMotion ? .easeOut(duration: 0.15) : Self.drop
        for (n, id) in fresh.enumerated() {
            let delay = wait + 0.08 + Double(n) * 0.16
            runAfter(delay) {
                withAnimation(drop) { _ = landed.insert(id) }
            }
            runAfter(delay + 0.2) {
                if landed.contains(id) { resting.insert(id) }
                shake()
                // With the spike on the Tasks page and on the desktop, each slip clicks on once.
                let now = Date()
                if let t = SpikeView.dropSounds[id], now.timeIntervalSince(t) < 3 { return }
                SpikeView.dropSounds = SpikeView.dropSounds.filter { now.timeIntervalSince($0.value) < 30 }
                SpikeView.dropSounds[id] = now
                Sounds.play(.spike)
            }
        }
    }

    /// A quick shiver that dies away, like any thin steel rod that's been knocked.
    private func shake() {
        guard !reduceMotion else { return }
        shiver = 1.5
        withAnimation(Self.shivers) { shiver = 0 }
    }

    // MARK: The spike

    /// The rod, down to the nut that holds it.
    private var rod: some View {
        let length: CGFloat = baseY - 9 - tipY
        return ChefSpikeRod()
            .frame(height: length)
            .shadow(color: Color.black.opacity(0.22), radius: 0.8, x: 1, y: 0)
            .position(x: rodX, y: tipY + length / 2)
    }

    /// The part of the rod above the top slip that's down, drawn in front of it, so the slips look pierced.
    @ViewBuilder private func rodThrough(top: Int?) -> some View {
        if let top, !onFire {
            let holeY: CGFloat = restY(top)
            let length: CGFloat = max(0, holeY - tipY)
            // Its shadow lies across the slip, down and to the right.
            Capsule()
                .fill(Color.black.opacity(0.2))
                .frame(width: 26, height: 3.4)
                .blur(radius: 1.4)
                .rotationEffect(.degrees(24), anchor: .leading)
                .position(x: rodX + 13, y: holeY + 1)
            ChefSpikeRod()
                .frame(height: length)
                .shadow(color: Color.black.opacity(0.28), radius: 1, x: 1, y: 0)
                .position(x: rodX, y: tipY + length / 2)
            // The torn rim of the hole around the rod.
            Ellipse()
                .stroke(Color.black.opacity(0.3), lineWidth: 0.9)
                .frame(width: 7.4, height: 3.6)
                .position(x: rodX, y: holeY)
            Ellipse()
                .trim(from: 0, to: 0.5)
                .stroke(Color.white.opacity(0.7), lineWidth: 0.7)
                .frame(width: 8.6, height: 4.6)
                .position(x: rodX, y: holeY + 0.4)
        }
    }

    private var base: some View {
        SpikeStand(look: look).position(x: rodX, y: baseY - 1)
    }

    /// "4/7": how close the stack is to burning.
    @ViewBuilder private var countTag: some View {
        if !slips.isEmpty && !onFire {
            Text("\(min(slips.count, CompletionStore.spikeHolds))/\(CompletionStore.spikeHolds)")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white)
                .padding(.horizontal, 6)
                .frame(height: 15)
                .background(Color(hex: 0x23282D), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                .position(x: rodX, y: baseY + 12)
                .accessibilityHidden(true)
        }
    }

    // MARK: Slips

    /// The slips, one above the other. They burn as one pile: the fire goes up through all of them at the same height.
    private func pile(_ shown: [SpikeSlip]) -> some View {
        let more = CGFloat(max(0, shown.count - 1))
        let side: CGFloat = rodX - slip.width / 2
        let top: CGFloat = restY(shown.count - 1) - SpikeView.holeY
        let paper = EdgeInsets(top: top, leading: side, bottom: size.height - top - slip.height - more * SpikeView.step,
                               trailing: size.width - side - slip.width)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, one in
                slipView(one, index: i, depth: shown[(i + 1)...].filter { resting.contains($0.id) }.count)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // (The lighter is on the right, so that side catches first.)
        .modifier(BurnAway(progress: SpikeView.climbed(held ?? burn, sheets: shown.count), seed: PaperTone.seed(shown.first?.id ?? ""), slant: 0.55,
                           sheets: max(1, shown.count), around: paper))
    }

    /// `depth`: how many lie on it.
    private func slipView(_ one: SpikeSlip, index i: Int, depth: Int) -> some View {
        let isDown: Bool = landed.contains(one.id)
        // A slip pivots on the rod, so it's placed by its hole.
        let centerY: CGFloat = restY(i) + slip.height / 2 - SpikeView.holeY
        let shade: Double = min(0.22, Double(depth) * 0.035)
        let pivot = UnitPoint(x: 0.5, y: SpikeView.holeY / slip.height)
        return SpikeSlipFace(slip: one, stripe: stripe(one), stamped: depth == 0)
            .frame(width: slip.width, height: slip.height)
            // Older slips sit lower in the stack and look a little worn.
            .overlay(ReceiptShape(seed: PaperTone.seed(one.id), tooth: 3).fill(Color.black.opacity(shade)))
            .shadow(color: Color.black.opacity(0.16), radius: 1.6, y: 1.2)
            .rotationEffect(.degrees(one.angle * 0.8), anchor: pivot)
            // (It comes down as one piece, from above the rod's point.)
            .compositingGroup()
            .offset(y: isDown ? 0 : tipY - 70 - restY(i))
            .opacity(isDown ? 1 : 0)
            .position(x: rodX, y: centerY)
    }

    // MARK: The lighter

    private var lighter: some View {
        LighterShape(lit: lit)
            .rotationEffect(.degrees(-32), anchor: .bottom)
            .position(x: rodX + 65, y: baseY - 68)
            .offset(x: lighterIn ? 0 : 560)
            .opacity(lighterIn ? 1 : 0)
    }

    /// The lighter slides in, clicks, and the stack burns from the bottom up.
    private func startBurn() {
        guard !onFire, !slips.isEmpty else { return }
        burning = true
        fire = Set(slips.map(\.id))
        landed = fire
        resting = fire
        // The spike on the desktop and the one on the Tasks page burn together: one set of sounds.
        let loud = SpikeView.lastBurn.map { Date().timeIntervalSince($0) > 5 } ?? true
        SpikeView.lastBurn = Date()
        let slide: Animation = reduceMotion ? .easeOut(duration: 0.2) : Self.slide
        withAnimation(slide) { lighterIn = true }
        runAfter(0.55) {
            if loud { Sounds.play(.lighter) }
            withAnimation(.easeOut(duration: 0.18)) { lit = true }
        }
        runAfter(0.85) {
            if loud { Sounds.play(.burn) }
            withAnimation(.fire(2.4)) { burn = 1 }
        }
        runAfter(3.4) {
            withAnimation(.easeOut(duration: 0.2)) { lit = false }
            withAnimation(slide.delay(0.25)) { lighterIn = false }
        }
        runAfter(4.1) {
            onBurned(fire)
            burning = false
            burn = 0
            landed = []
            resting = []
            fire = []
            fires += 1
        }
    }
}

/// The disc the spike stands on: steel in a kitchen, otherwise wood or a white plate.
struct SpikeStand: View {
    let look: RailLook

    var body: some View {
        if look == .kitchen || look == .tiles { SpikeBase() } else { ChefSpikeBase(look: look) }
    }
}

/// One done ticket on the spike: thermal paper, the station's highlighter mark, a torn edge, and a DONE stamp in the
/// corner, clear of what it says.
struct SpikeSlipFace: View {
    let slip: SpikeSlip
    let stripe: Color
    let stamped: Bool
    @Environment(\.railLook) private var look
    @Environment(\.roomLight) private var light

    var body: some View {
        let seed = PaperTone.seed(slip.id)
        // (In a room, the room's own paper and letters.)
        let tone = look.room.map { (top: light.on($0.paper.0), bottom: light.on($0.paper.1)) } ?? ReceiptPaper.tones(dark: false)
        let style = look.ticket
        let chef = look == .board || look == .whites
        ZStack(alignment: .topLeading) {
            // The same thermal paper as the tickets and receipts.
            ReceiptShape(seed: seed, tooth: 3)
                .fill(LinearGradient(colors: [Color(hex: tone.top), Color(hex: tone.bottom)], startPoint: .top, endPoint: .bottom))
            ReceiptShape(seed: seed, tooth: 3).fill(RollCurl.shade)
            CutEdge(shape: ReceiptShape(seed: seed, tooth: 3), strength: 0.8)
            VStack(alignment: .leading, spacing: 2) {
                Text(style.room == nil ? (slip.course ?? slip.kind).uppercased() : slip.course ?? slip.kind)
                    .font(style.font(7, weight: .bold))
                    .padding(.horizontal, 2)
                    .background(HighlighterShape().fill(style.room == nil ? stripe : Color.clear))
                    .lineLimit(1)
                    // (The corner is for the stamp.)
                    .frame(maxWidth: 56, alignment: .leading)
                Line()
                    .stroke(style.print.opacity(0.3), style: StrokeStyle(lineWidth: 0.8, dash: [2, 2]))
                    .frame(height: 1)
                Text(slip.title)
                    .font(style.font(9, weight: .semibold))
                    // (Under another one, a second line would show below its edge and read as part of it.)
                    .lineLimit(slip.kind == "Receipt" || !stamped ? 1 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if slip.kind == "Receipt" {
                    ReceiptBarcode(seed: seed, height: 8, scale: 0.7)
                        .padding(.top, 1)
                }
            }
            .foregroundStyle(style.print)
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
                // (In a chef's kitchen there's only one answer.)
                RubberStamp(text: chef ? "OUI, CHEF" : "DONE", color: style.pen, angle: -12, size: chef ? 7.5 : 9)
                    .position(x: SpikeView.slip.width - (chef ? 36 : 26), y: SpikeView.holeY + (chef ? 7 : 5))
            }
        }
        .clipShape(ReceiptShape(seed: seed, tooth: 3))
        .accessibilityHidden(true)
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

/// An animation that's over after a while. macOS goes on with a spring about twice as long as you can see it move, and all
/// that time it goes through the whole window for every picture on the screen.
struct EndsSooner: CustomAnimation {
    let of: Animation
    let seconds: Double

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        time < seconds ? of.animate(value: value, time: time, context: &context) : nil
    }
}

extension Animation {
    /// The same motion, over after `seconds`: for springs, when what's left of them is too little to see.
    func over(after seconds: Double) -> Animation { Animation(EndsSooner(of: self, seconds: seconds)) }
}

/// Runs `work` on the main thread after a moment (used for the spike's little animations).
@MainActor
func runAfter(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
    Task { @MainActor in
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        work()
    }
}

/// What the rail hangs in front of: a clean steel shelf (in Dark Mode, heat lamps glow over it), a warm wall behind the
/// chef's board, or a white one. (A room has a whole wall of its own: here there's only its color.)
struct KitchenPass: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.railLook) private var look

    /// A lamp's light: it falls off quickly and then trails away.
    private static let glow: [Gradient.Stop] = [
        .init(color: Color(hex: 0xFFB45C).opacity(0.17), location: 0),
        .init(color: Color(hex: 0xFFB45C).opacity(0.08), location: 0.4),
        .init(color: Color(hex: 0xFFB45C).opacity(0.02), location: 0.75),
        .init(color: Color(hex: 0xFFB45C).opacity(0), location: 1)
    ]

    private func shelf(dark: Bool) -> [Color] {
        switch look {
        case .kitchen: return dark ? [Color(hex: 0x2A2E33), Color(hex: 0x1E2125)] : [Color(hex: 0xF3F4F6), Color(hex: 0xE3E6E9)]
        case .board: return dark ? [Color(hex: 0x332A22), Color(hex: 0x241D17)] : [Color(hex: 0xFAF4EA), Color(hex: 0xF0E5D4)]
        case .whites: return dark ? [Color(hex: 0x2C2F33), Color(hex: 0x212327)] : [Color(hex: 0xFFFFFF), Color(hex: 0xF2F4F6)]
        case .cafe, .tiles, .pastry, .evening: return [Color(hex: look.room?.wall ?? 0xFFFFFF)]
        }
    }

    var body: some View {
        if let room = look.room {
            Color(hex: room.wall).roomLight(room, scheme).accessibilityHidden(true)
        } else {
            pass
        }
    }

    private var pass: some View {
        let dark = scheme == .dark
        let shelf = shelf(dark: dark)
        let sheen: Color = Color.white.opacity(dark ? 0.06 : 0.5)
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: shelf, startPoint: .top, endPoint: .bottom))
                .opacity(dark ? 0.75 : 0.6)
            // A soft sheen along the top edge, where it catches the light.
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [sheen, Color.clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.18)))
            if dark && look == .kitchen {
                // Three heat lamps keeping the orders warm.
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { _ in
                            // (As wide and as high as its room, so it's faded out before it gets to the edge.)
                            Rectangle()
                                .fill(EllipticalGradient(stops: Self.glow, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                                .frame(width: geo.size.width / 3, height: min(260, geo.size.height * 0.6))
                        }
                    }
                    .offset(y: -40)
                }
                .allowsHitTesting(false)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.hairline))
        .padding(.horizontal, Space.l)
        .accessibilityHidden(true)
    }
}

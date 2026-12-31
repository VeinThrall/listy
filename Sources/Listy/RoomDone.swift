import SwiftUI

// What becomes of a done ticket in a room: a coffee bean in the jar, a pastry in the box, or a stamp on the coffee card.
// It holds the same tickets the spike does (CompletionStore.spike). At seven the coffee is made, the box is tied up and goes,
// or the card is handed in, and then it starts again. Pictures and plain shapes, and nothing moves by itself at rest.

struct RoomDone: View {
    let room: Room
    /// Oldest first.
    let slips: [SpikeSlip]
    /// Called once it's empty again with what was in it, so the store can take that off its list.
    let onEmptied: (Set<String>) -> Void
    /// How long a done ticket takes to get here.
    var wait: Double = 0
    var black = false

    @State private var filling = true
    /// Goes up when you press the button.
    @State private var presses = 0

    static let size = CGSize(width: 199.5, height: 235.5)
    /// How far it stands from the window's right edge. (It's on the counter, down to the window's bottom.)
    static let trailing: CGFloat = 18
    /// Where a done ticket goes in, from the page's bottom right corner.
    static func opening(_ room: Room) -> CGSize { CGSize(width: trailing + size.width / 2, height: room.open) }
    /// How wide it is itself. (Its picture has air around it.)
    static func width(_ room: Room) -> CGFloat { room.done == .jar ? 112 : (room.done == .box ? 142 : 156) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // It stands in front of the rail but never blocks a ticket's buttons. (In a view of its own: nothing on the page
            // is gone through again for what moves in here.)
            Group {
                let scene = RoomDoneScene(room: room, slips: slips, onEmptied: onEmptied, wait: wait, black: black, presses: presses) { filling = $0 }
                if DemoSpeed.tries.contains("together") { scene } else { Apart { scene } }
            }
            .allowsHitTesting(false)
            if !slips.isEmpty && filling { nowButton }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(name), \(min(slips.count, CompletionStore.spikeHolds)) of \(CompletionStore.spikeHolds) done tickets")
    }

    private var name: String {
        switch room.done {
        case .spike, .jar: return "Coffee jar"
        case .box: return "Pastry box"
        case .card: return "Coffee card"
        }
    }

    /// Finish it now, without waiting for seven.
    private var nowButton: some View {
        Button { presses += 1 } label: {
            Image(systemName: room.done == .box ? "gift.fill" : "cup.and.saucer.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 24, height: 24)
                .background(Color.adaptive(room.glass).opacity(0.72), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .instantName(room.done == .jar ? "Make the coffee now" : (room.done == .box ? "Tie up the box now" : "Hand in the card now"))
        .position(x: Self.size.width - 13, y: Self.size.height - 22)
    }
}

/// The jar, the box or the card, and everything that happens with it. It's only to look at.
private struct RoomDoneScene: View {
    let room: Room
    let slips: [SpikeSlip]
    let onEmptied: (Set<String>) -> Void
    let wait: Double
    let black: Bool
    let presses: Int
    /// Told when it's being finished, and when it takes more again.
    let fills: (Bool) -> Void

    private enum Act { case filling, finished, gone }

    @State private var landed: Set<String> = []
    @State private var ready = false
    @State private var act = Act.filling
    /// The tickets it's being finished with. One that's done meanwhile isn't among them: it comes in once it's empty again.
    @State private var batch: Set<String> = []
    /// Goes up when it's empty again, so it's finished once more if it's full again by then.
    @State private var rounds = 0
    /// It gives a little when something lands in it, for as long as you can see that.
    @State private var press: CGFloat = 0
    /// A bean on its way down into the jar.
    @State private var falling = false
    @State private var fallen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var size: CGSize { RoomDone.size }
    private var holds: Int { CompletionStore.spikeHolds }

    var body: some View {
        let full = slips.count >= holds
        let n = act == .filling ? min(slips.filter { landed.contains($0.id) }.count, holds) : holds
        // (The box is shown a little smaller than it was painted, so that it covers less of the ticket behind it.)
        let k: CGFloat = room.done == .box ? 0.82 : 1
        thing(n)
            .scaleEffect(x: k * (1 + press * 0.012), y: k * (1 - press * 0.03), anchor: UnitPoint(x: 0.5, y: 0.9))
            // (The coffee card is paper, like the tickets: as light as they are.)
            .roomLight(room, scheme, black: black && !room.night)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .onAppear {
                // What's already in it when the page opens just is there.
                landed = Set(slips.map(\.id))
                ready = true
            }
            .onChange(of: act == .filling ? slips.map(\.id) : nil) { _, ids in
                guard ready, let ids else { return }
                dropNew(ids)
            }
            .onChange(of: act) { _, now in fills(now == .filling) }
            .onChange(of: presses) { finish() }
            // (It follows the data, like the spike: wherever you did the seventh.)
            .task(id: full ? rounds : -1) {
                guard full else { return }
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                // (Undo took one out meanwhile, so it isn't full any more.)
                guard !Task.isCancelled else { return }
                finish()
            }
            .onReceive(NotificationCenter.default.publisher(for: .listyBurnSpike)) { _ in finish() }
    }

    // MARK: What stands there

    @ViewBuilder private func thing(_ n: Int) -> some View {
        switch room.done {
        case .spike: EmptyView()
        case .jar: jar(n)
        case .box: box(n)
        case .card: card(n)
        }
    }

    @ViewBuilder private func picture(_ name: String) -> some View {
        if let p = RoomArt.picture(name, room.look) {
            Image(decorative: p, scale: 2).frame(width: size.width, height: size.height)
        }
    }

    private func jar(_ n: Int) -> some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                picture("done\(n)")
                if falling {
                    CoffeeBean()
                        .rotationEffect(.degrees(fallen ? 150 : 20))
                        .position(x: size.width / 2, y: fallen ? 184 : size.height - room.open + 8)
                }
                label(n, on: CGPoint(x: 100, y: 122))
            }
            .opacity(act == .filling ? 1 : 0)
            .offset(y: act == .finished && !reduceMotion ? -16 : 0)
            // A cup of coffee, as strong as seven done tasks.
            picture("shut")
                .opacity(act == .finished ? 1 : 0)
                .scaleEffect(act == .finished || reduceMotion ? 1 : 0.9, anchor: UnitPoint(x: 0.5, y: 0.9))
            if act == .finished { Steam().position(x: 95, y: 98) }
        }
    }

    private func box(_ n: Int) -> some View {
        ZStack(alignment: .topLeading) {
            picture(act == .filling ? "done\(n)" : "shut")
            if act == .filling {
                Group {
                    if n == 0 {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                    } else {
                        Text("\(n)").font(room.letters.font(14.5, strong: true)).monospacedDigit()
                    }
                }
                .foregroundStyle(Color.white)
                .position(x: 100, y: 200)
            }
        }
        // (Taken away over the counter, and a new one is put down.)
        .offset(x: act == .gone && !reduceMotion ? 230 : 0)
        .opacity(act == .gone ? 0 : 1)
    }

    private func card(_ n: Int) -> some View {
        ZStack(alignment: .topLeading) {
            picture("done0")
            StampCard(room: room, count: n)
                .frame(width: 154, height: 97)
                .position(StampCard.middle)
        }
        .offset(y: act == .gone && !reduceMotion ? -46 : 0)
        .opacity(act == .gone ? 0 : 1)
    }

    /// The paper label on the jar: "4/7", or a check mark on an empty one, so you know what it's for.
    private func label(_ n: Int, on p: CGPoint) -> some View {
        Group {
            if n == 0 {
                Image(systemName: "checkmark").font(.system(size: 10.5, weight: .bold))
            } else {
                Text("\(n)/\(holds)").font(room.letters.font(12.5, strong: true)).monospacedDigit()
            }
        }
        .foregroundStyle(Color(hex: room.print))
        .frame(width: 37, height: 21)
        .background(Color(hex: room.paper.0), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color(hex: room.print).opacity(0.18), lineWidth: 0.6))
        .shadow(color: Color(hex: room.print).opacity(0.22), radius: 0.8, y: 0.7)
        .position(p)
    }

    // MARK: What happens

    private func dropNew(_ ids: [String]) {
        let fresh = ids.filter { !landed.contains($0) }
        landed.formIntersection(ids)
        for (i, id) in fresh.enumerated() {
            let bean = room.done == .jar && !reduceMotion
            // (You can tick several together. A bean drops once the one before is in.)
            let at = wait + 0.02 + Double(i) * (bean ? 0.26 : 0.16)
            if bean { runAfter(at) { fall() } }
            runAfter(at + (bean ? 0.24 : 0)) { land(id) }
        }
    }

    private func fall() {
        falling = true
        fallen = false
        withAnimation(.easeIn(duration: 0.24)) { fallen = true }
    }

    private func land(_ id: String) {
        falling = false
        guard act == .filling, slips.contains(where: { $0.id == id }) else { return }
        withAnimation(reduceMotion || room.done != .card ? nil : .easeIn(duration: 0.12)) { _ = landed.insert(id) }
        if !reduceMotion {
            press = 1
            withAnimation(.interpolatingSpring(stiffness: 420, damping: 12).over(after: 0.6)) { press = 0 }
        }
        // With one here and a spike on the desktop, each ticket is heard once.
        let now = Date()
        if let t = SpikeView.dropSounds[id], now.timeIntervalSince(t) < 3 { return }
        SpikeView.dropSounds = SpikeView.dropSounds.filter { now.timeIntervalSince($0.value) < 30 }
        SpikeView.dropSounds[id] = now
        Sounds.play(room.done == .box ? .stick : .notch)
    }

    /// The coffee is made, the box is tied up, or the card is full: you see it for a moment, and then it starts again.
    /// (It takes as long as the lighter on the desktop's spike, so both are empty at the same time.)
    private func finish() {
        guard act == .filling, !slips.isEmpty else { return }
        let loud = SpikeView.lastBurn.map { Date().timeIntervalSince($0) > 5 } ?? true
        SpikeView.lastBurn = Date()
        batch = Set(slips.map(\.id))
        landed = batch
        withAnimation(room.done == .box ? nil : .easeInOut(duration: 0.35)) { act = .finished }
        if room.done != .jar, !reduceMotion {
            press = 1.6
            withAnimation(.interpolatingSpring(stiffness: 380, damping: 11).over(after: 0.75)) { press = 0 }
        }
        if loud { Sounds.play(.allDone) }
        runAfter(3.2) { withAnimation(.easeIn(duration: room.done == .box ? 0.45 : 0.35)) { act = .gone } }
        runAfter(3.75) {
            onEmptied(batch)
            batch = []
            landed = []
            rounds += 1
            withAnimation(.easeOut(duration: 0.3)) { act = .filling }
        }
    }
}

// MARK: - Its small parts

/// One roasted bean, dropping into the jar.
private struct CoffeeBean: View {
    var body: some View {
        ZStack {
            Ellipse().fill(RadialGradient(colors: [Color(hex: 0x8A5A38), Color(hex: 0x4A2A18), Color(hex: 0x2A160C)],
                                          center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 9))
            Crease().stroke(Color(hex: 0x1E0F08), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        }
        .frame(width: 10, height: 14)
    }

    private struct Crease: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.midX + 0.6, y: r.minY + 1.6))
            p.addCurve(to: CGPoint(x: r.midX - 0.6, y: r.maxY - 1.6), control1: CGPoint(x: r.midX - 2.6, y: r.minY + 5),
                       control2: CGPoint(x: r.midX + 2.6, y: r.maxY - 5))
            return p
        }
    }
}

/// The coffee card: seven rings, and a red cup stamped into each for a done task.
struct StampCard: View {
    let room: Room
    let count: Int

    /// Where the card is in its picture.
    static let middle = CGPoint(x: 100, y: 134.5)
    /// Four rings above, three below.
    private static let rows = [[0, 1, 2, 3], [4, 5, 6]]
    /// (Nobody stamps straight.)
    private static let turns: [Double] = [-9, 5, -3, 11, -6, 8, -12]

    var body: some View {
        VStack(spacing: 7) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { i in
                        ZStack {
                            Circle().strokeBorder(Color(hex: room.print).opacity(0.42), lineWidth: 0.9)
                            if i < count {
                                Image(systemName: "cup.and.saucer.fill")
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(Color(hex: room.pen))
                                    .rotationEffect(.degrees(Self.turns[i]))
                                    .transition(.scale(scale: 1.9).combined(with: .opacity))
                            }
                        }
                        .frame(width: 27, height: 27)
                    }
                }
            }
        }
    }
}

/// Three wisps of steam over the cup. (Only while it stands there, for about three seconds.)
private struct Steam: View {
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Wisp()
                    .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                    .frame(width: 9, height: 32)
                    .offset(y: up ? -14 : 8)
                    .opacity(up ? 0 : 0.9)
                    .animation(still ? nil : .easeOut(duration: 1.5).delay(0.3 + Double(i) * 0.28).repeatCount(2, autoreverses: false), value: up)
            }
        }
        .blur(radius: 1.6)
        .opacity(still ? 0 : 1)
        .onAppear { up = true }
        .accessibilityHidden(true)
    }

    private struct Wisp: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.midX, y: r.maxY))
            p.addCurve(to: CGPoint(x: r.midX, y: r.minY), control1: CGPoint(x: r.minX - 4, y: r.midY + 4), control2: CGPoint(x: r.maxX + 4, y: r.midY - 4))
            return p
        }
    }
}

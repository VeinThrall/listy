import SwiftUI

// Steel, the way it looks in a working kitchen: a brushed rail with a groove for the tickets, screws, turned knobs,
// and polished balls that reflect the counter below and the lamps above. Plain shapes and one brushed texture
// (Grain.steel), so it's sharp at any size and costs nothing once it's drawn.

// MARK: - Shades

enum SteelTone {
    /// Round steel lit from the left: a rod, a nut, a collar.
    static let round: [Gradient.Stop] = [
        .init(color: Color(hex: 0x5F6871), location: 0),
        .init(color: Color(hex: 0xC9D0D6), location: 0.16),
        .init(color: Color(hex: 0xFFFFFF), location: 0.34),
        .init(color: Color(hex: 0xB7BFC6), location: 0.52),
        .init(color: Color(hex: 0x6E7780), location: 0.78),
        .init(color: Color(hex: 0x8D969E), location: 1)
    ]
    /// A flat plate under kitchen lights.
    static let plate: [Gradient.Stop] = [
        .init(color: Color(hex: 0xF6F8F9), location: 0),
        .init(color: Color(hex: 0xDFE4E8), location: 0.10),
        .init(color: Color(hex: 0xB9C0C6), location: 0.42),
        .init(color: Color(hex: 0xA4ACB3), location: 0.60),
        .init(color: Color(hex: 0x868E95), location: 0.88),
        .init(color: Color(hex: 0x6D757C), location: 1)
    ]
    /// A beveled edge: bright on top, dark below.
    static func edge(_ dark: Double = 0.5) -> LinearGradient {
        LinearGradient(stops: [
            .init(color: Color.white.opacity(0.95), location: 0),
            .init(color: Color.white.opacity(0.25), location: 0.4),
            .init(color: Color.black.opacity(dark), location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }

    static func across(_ stops: [Gradient.Stop]) -> LinearGradient {
        LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    static func down(_ stops: [Gradient.Stop]) -> LinearGradient {
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - The ball

/// The steel ball that holds a ticket in the rail's groove.
struct RailBall: View {
    static let size: CGFloat = 12
    @Environment(\.displayScale) private var scale

    var body: some View {
        if Trial.has("ball"), let p = Kept.picture("ball", scale, { drawn.padding(6) }) {
            Image(decorative: p, scale: scale).padding(-6)
        } else {
            drawn
        }
    }

    private var drawn: some View {
        ZStack {
            Circle().fill(RadialGradient(stops: [
                .init(color: Color(hex: 0xFFFFFF), location: 0),
                .init(color: Color(hex: 0xE3E8EC), location: 0.28),
                .init(color: Color(hex: 0x9AA3AB), location: 0.55),
                .init(color: Color(hex: 0x565E66), location: 0.8),
                .init(color: Color(hex: 0x363C42), location: 0.93),
                .init(color: Color(hex: 0x6D757D), location: 1)
            ], center: UnitPoint(x: 0.34, y: 0.29), startRadius: 0, endRadius: Self.size * 0.725))
            // What it reflects: the dark counter below, a line of light under that, and the lamp.
            BallCounter().fill(Color(hex: 0x1F2428).opacity(0.45))
            BallRim().fill(Color.white.opacity(0.55))
            Ellipse().fill(Color.white.opacity(0.95))
                .frame(width: 3.6, height: 2.4)
                .offset(x: -1.8, y: -2.5)
        }
        .frame(width: Self.size, height: Self.size)
        .shadow(color: Color.black.opacity(0.38), radius: 1.2, x: 0.4, y: 1.3)
        .accessibilityHidden(true)
    }
}

private struct BallCounter: Shape {
    func path(in r: CGRect) -> Path {
        let q = r.width / 2, x = r.midX, y = r.midY
        var p = Path()
        p.move(to: CGPoint(x: x - q * 0.86, y: y + q * 0.22))
        p.addQuadCurve(to: CGPoint(x: x + q * 0.86, y: y + q * 0.22), control: CGPoint(x: x, y: y + q * 0.62))
        p.addQuadCurve(to: CGPoint(x: x, y: y + q * 0.93), control: CGPoint(x: x + q * 0.55, y: y + q * 0.9))
        p.addQuadCurve(to: CGPoint(x: x - q * 0.86, y: y + q * 0.22), control: CGPoint(x: x - q * 0.55, y: y + q * 0.9))
        p.closeSubpath()
        return p
    }
}

private struct BallRim: Shape {
    func path(in r: CGRect) -> Path {
        let q = r.width / 2, x = r.midX, y = r.midY
        var p = Path()
        p.move(to: CGPoint(x: x - q * 0.55, y: y + q * 0.7))
        p.addQuadCurve(to: CGPoint(x: x + q * 0.55, y: y + q * 0.7), control: CGPoint(x: x, y: y + q * 0.98))
        p.addQuadCurve(to: CGPoint(x: x - q * 0.55, y: y + q * 0.7), control: CGPoint(x: x, y: y + q * 0.84))
        p.closeSubpath()
        return p
    }
}

// MARK: - A screw

struct Screw: View {
    var size: CGFloat = 5.8
    var turn: Double = 28

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0xF4F6F8), Color(hex: 0xB4BBC2), Color(hex: 0x777F87)],
                                         startPoint: UnitPoint(x: 0.2, y: 0), endPoint: UnitPoint(x: 0.8, y: 1)))
            CrossSlot()
                .stroke(Color(hex: 0x2F353B), style: StrokeStyle(lineWidth: size * 0.17, lineCap: .round))
                .padding(size * 0.15)
                .rotationEffect(.degrees(turn))
            Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.9), Color.black.opacity(0.4)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: 0.5)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.35), radius: 0.5, y: 0.4)
        .accessibilityHidden(true)
    }
}

private struct CrossSlot: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        return p
    }
}

// MARK: - The rail

/// The steel rail tickets hang from: a brushed face, a groove along the bottom where the balls run, and a lip.
struct SteelRail: View {
    static let height: CGFloat = 16
    /// How tall it is with the plates that hold it up.
    static let plate: CGFloat = 24
    var inset: CGFloat = Space.l
    /// The plates that hold it to the wall. (The desktop rail has end caps you can pull instead.)
    var brackets = true

    var body: some View {
        ZStack {
            bar
            if brackets {
                HStack {
                    SteelPlate(size: CGSize(width: 18, height: Self.plate), turns: (18, 64))
                    Spacer()
                    SteelPlate(size: CGSize(width: 18, height: Self.plate), turns: (41, 7))
                }
            }
        }
        .padding(.horizontal, inset)
        .accessibilityHidden(true)
    }

    private var bar: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        return ZStack(alignment: .top) {
            shape.fill(SteelTone.down(Self.profile))
            BrushedOverlay(strength: 0.75).frame(height: Self.face)
            // The room, reflected slowly along its length.
            Rectangle().fill(SteelTone.across(Self.room)).frame(height: Self.face)
        }
        .frame(height: Self.height)
        .clipShape(shape)
        .compositingGroup()
        .overlay(shape.stroke(SteelTone.edge(0.45), lineWidth: 0.7))
        .shadow(color: Color.black.opacity(0.36), radius: 2.5, y: 2.5)
    }

    /// The face, above the groove.
    private static let face: CGFloat = 12

    /// From the top: a bright edge, a bevel, the brushed face, the groove, the lip.
    private static let profile: [Gradient.Stop] = [
        .init(color: Color(hex: 0xFBFCFD), location: 0),
        .init(color: Color(hex: 0xEEF1F3), location: 0.10),
        .init(color: Color(hex: 0xC6CCD2), location: 0.22),
        .init(color: Color(hex: 0xAAB1B8), location: 0.30),
        .init(color: Color(hex: 0xD5DADE), location: 0.34),
        .init(color: Color(hex: 0xE6EAED), location: 0.52),
        .init(color: Color(hex: 0xB3BAC1), location: 0.70),
        .init(color: Color(hex: 0x868E96), location: 0.755),
        .init(color: Color(hex: 0x2C3136), location: 0.76),
        .init(color: Color(hex: 0x4A5158), location: 0.86),
        .init(color: Color(hex: 0x6B737A), location: 0.90),
        .init(color: Color(hex: 0xDFE3E7), location: 0.905),
        .init(color: Color(hex: 0x9AA2A9), location: 1)
    ]

    private static let room: [Gradient.Stop] = [
        .init(color: Color.black.opacity(0.14), location: 0),
        .init(color: Color.white.opacity(0.10), location: 0.08),
        .init(color: Color.white.opacity(0.32), location: 0.22),
        .init(color: Color.white.opacity(0.05), location: 0.30),
        .init(color: Color.black.opacity(0.09), location: 0.48),
        .init(color: Color.white.opacity(0.24), location: 0.62),
        .init(color: Color.white.opacity(0.02), location: 0.70),
        .init(color: Color.black.opacity(0.07), location: 0.9),
        .init(color: Color.black.opacity(0.16), location: 1)
    ]
}

/// A small brushed plate with a screw at each end.
struct SteelPlate: View {
    let size: CGSize
    var turns: (Double, Double) = (20, 65)
    var corner: CGFloat = 3.5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            shape.fill(SteelTone.down(SteelTone.plate))
            BrushedOverlay(strength: 0.7)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .compositingGroup()
        .overlay(shape.strokeBorder(SteelTone.edge(), lineWidth: 0.8))
        .overlay(alignment: .top) { Screw(size: 4.6, turn: turns.0).padding(.top, 3) }
        .overlay(alignment: .bottom) { Screw(size: 4.6, turn: turns.1).padding(.bottom, 3) }
        .shadow(color: Color.black.opacity(0.32), radius: 2, y: 1.8)
    }
}

/// An end cap of the desktop rail: a brushed plate with an arrow cut into it, both ways.
struct SteelCap: View {
    /// Under the pointer, or in your hand: it lights up.
    let hot: Bool
    static let size = CGSize(width: 22, height: 32)

    var body: some View {
        SteelPlate(size: Self.size, corner: 4.5)
            .overlay {
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundStyle(Color(hex: 0x23282D).opacity(hot ? 1 : 0.78))
                    // A light lower edge makes it look cut into the steel.
                    .shadow(color: Color.white.opacity(0.7), radius: 0, y: 0.7)
            }
            .brightness(hot ? 0.05 : 0)
            .scaleEffect(hot ? 1.12 : 1)
            .animation(.easeOut(duration: 0.14), value: hot)
    }
}

/// The grip plate on the desktop rail's bar: three ridges you can hold to move the rail.
struct RailGrip: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3.5, style: .continuous)
        HStack(spacing: 2.6) {
            ForEach(0..<3, id: \.self) { _ in
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0x555D65), Color(hex: 0xF8FAFB)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 2.2, height: 8)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background {
            ZStack {
                shape.fill(SteelTone.down(SteelTone.plate))
                BrushedOverlay(strength: 0.7)
            }
            .clipShape(shape)
            .compositingGroup()
        }
        .overlay(shape.strokeBorder(SteelTone.edge(), lineWidth: 0.7))
        .shadow(color: Color.black.opacity(0.32), radius: 1.2, y: 1)
    }
}

/// A knob on the rail: turned steel with a knurled rim, polished copper or brass, or a cloth-covered button.
struct RailKnob: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.railLook) private var look

    private var face: [Color] {
        switch look.parts {
        case .steel: return [Color(hex: 0xFFFFFF), Color(hex: 0xD3D9DE), Color(hex: 0x929AA2)]
        case .copper: return [Color(hex: 0xFFEBDB), Color(hex: 0xE5A273), Color(hex: 0xA65B30)]
        case .cloth: return [Color(hex: 0xFFFFFF), Color(hex: 0xF7F8F9), Color(hex: 0xD9DDE1)]
        case .brass: return [Color(hex: 0xFFF8E0), Color(hex: 0xE4C478), Color(hex: 0xA07C33)]
        }
    }

    private var ink: Color {
        switch look.parts {
        case .steel: return Color(hex: 0x2B3137)
        case .copper: return ChefTone.engraved
        case .cloth: return Theme.accent
        case .brass: return ChefTone.etched
        }
    }

    private var rim: AnyShapeStyle {
        switch look.parts {
        case .steel: return AnyShapeStyle(SteelTone.across(SteelTone.round))
        case .copper: return AnyShapeStyle(SteelTone.across(ChefSpikeRod.copper))
        case .cloth: return AnyShapeStyle(Theme.accent)
        case .brass: return AnyShapeStyle(SteelTone.across(ChefTone.brassRound))
        }
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(rim)
                if look != .whites {
                    Circle()
                        .strokeBorder(Color.black.opacity(0.4), style: StrokeStyle(lineWidth: 2.2, dash: [0.9, 1.1]))
                }
                Circle()
                    .fill(RadialGradient(colors: face, center: UnitPoint(x: 0.35, y: 0.28), startRadius: 0.5, endRadius: 11))
                    .padding(look == .whites ? 1.6 : 2.8)
                Circle()
                    .strokeBorder(LinearGradient(colors: [Color.black.opacity(0.3), Color.white.opacity(0.8)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6)
                    .padding(look == .whites ? 1.6 : 2.6)
                Image(systemName: symbol)
                    .font(.system(size: 8.5, weight: .heavy))
                    .foregroundStyle(ink)
                    .shadow(color: Color.white.opacity(0.6), radius: 0, y: 0.6)
            }
            .frame(width: 20, height: 20)
            .shadow(color: Color.black.opacity(hovering ? 0.45 : 0.32), radius: hovering ? 2 : 1.2, y: 1)
            .scaleEffect(hovering ? 1.1 : 1)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .instantName(help)
    }
}

/// A small name plate on the rail ("No due date"): steel, copper, a name tag sewn on, or a room's paper label.
struct RailPlate: View {
    let text: String
    @Environment(\.railLook) private var look
    @Environment(\.roomLight) private var light

    /// A paper label, in every room but the kitchen.
    private var paper: Bool { look.room.map { $0.done != .spike } ?? false }

    private var ink: Color {
        if paper, let room = look.room { return Color(hex: room.print) }
        switch look.parts {
        case .steel: return Color(hex: 0x3A4047)
        case .copper: return ChefTone.engraved
        case .cloth: return Theme.accent
        case .brass: return ChefTone.etched
        }
    }

    @ViewBuilder private func pin(_ turn: Double) -> some View {
        if paper {
            EmptyView()
        } else {
            switch look.parts {
            case .steel, .brass: Screw(size: 4, turn: turn)
            case .copper: CopperBolt(size: 4)
            case .cloth: Circle().fill(Theme.accent.opacity(0.7)).frame(width: 2.4, height: 2.4)
            }
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        HStack(spacing: 6) {
            pin(12)
            if paper, let room = look.room {
                Text(text)
                    .font(room.letters.font(11, strong: true))
                    .foregroundStyle(ink)
            } else {
                Text(text.uppercased())
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(ink)
                    .shadow(color: Color.white.opacity(0.6), radius: 0, y: 0.7)
            }
            pin(57)
        }
        .padding(.horizontal, paper ? 9 : 5)
        .frame(height: 20)
        .background {
            ZStack {
                if paper {
                    shape.fill(look.ticket.sheet(light))
                } else {
                    switch look.parts {
                    case .steel:
                        shape.fill(LinearGradient(colors: [Color(hex: 0xF4F6F8), Color(hex: 0xB4BBC1)], startPoint: .top, endPoint: .bottom))
                        BrushedOverlay(strength: 0.6)
                    case .copper:
                        shape.fill(LinearGradient(colors: [Color(hex: 0xFFDFC4), Color(hex: 0xD88E5E)], startPoint: .top, endPoint: .bottom))
                    case .cloth:
                        shape.fill(SteelTone.down(ChefTone.cotton))
                    case .brass:
                        shape.fill(SteelTone.down(ChefTone.brass))
                    }
                }
            }
            .clipShape(shape)
            .compositingGroup()
        }
        .overlay(shape.strokeBorder(SteelTone.edge(0.35), lineWidth: 0.6))
        .shadow(color: Color.black.opacity(0.28), radius: 1.2, y: 1)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - The spike

/// The spike itself: a round steel rod ground to a point.
struct SteelRod: View {
    static let width: CGFloat = 4

    var body: some View {
        RodShape()
            .fill(SteelTone.across(SteelTone.round))
            .frame(width: Self.width)
    }
}

/// A rod whose top end narrows to a point over about 15 points.
struct RodShape: Shape {
    func path(in r: CGRect) -> Path {
        let tip = min(15.5, r.height), half = r.width / 2
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + tip))
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: r.midX - half * 0.75, y: r.minY + tip * 0.45))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + tip), control: CGPoint(x: r.midX + half * 0.75, y: r.minY + tip * 0.45))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// What the spike stands on: a heavy disc of turned steel on a rubber foot, with the nut that holds the rod.
/// Its middle is the middle of the disc's top.
struct SpikeBase: View {
    private static let radius: CGFloat = 43
    /// How flat the disc looks from here.
    private static let squash: CGFloat = 0.2186

    var body: some View {
        ZStack {
            Ellipse().fill(Color.black.opacity(0.42))
                .frame(width: 100, height: 18)
                .blur(radius: 4.5)
                .offset(x: 3, y: 10)
            Ellipse().fill(LinearGradient(colors: [Color(hex: 0x34393E), Color(hex: 0x15181A)], startPoint: .top, endPoint: .bottom))
                .frame(width: Self.radius * 2, height: 18)
                .offset(y: 5.5)
            DiscEdge(depth: 4)
                .fill(SteelTone.across([
                    .init(color: Color(hex: 0x5D656D), location: 0),
                    .init(color: Color(hex: 0xC9D0D6), location: 0.12),
                    .init(color: Color(hex: 0x7B848C), location: 0.25),
                    .init(color: Color(hex: 0xAEB6BD), location: 0.5),
                    .init(color: Color(hex: 0xE8ECEF), location: 0.62),
                    .init(color: Color(hex: 0x7A838B), location: 0.78),
                    .init(color: Color(hex: 0x4A5259), location: 1)
                ]))
                .frame(width: Self.radius * 2, height: Self.radius * 2 * Self.squash)
            top
            // The rod's shadow falls across the disc.
            Capsule().fill(Color.black.opacity(0.32))
                .frame(width: 24, height: 2.6)
                .blur(radius: 1)
                .rotationEffect(.degrees(13))
                .offset(x: 11, y: 1)
            nut(width: 13, height: 3.4).offset(y: -1.7)
            nut(width: 9.5, height: 6).offset(y: -6.2)
        }
        .frame(width: Self.radius * 2, height: Self.radius * 2 * Self.squash)
        .accessibilityHidden(true)
    }

    /// Spun metal shines in wedges, and keeps the fine rings of the tool that turned it.
    private var top: some View {
        ZStack {
            Circle().fill(AngularGradient(gradient: Gradient(stops: Self.wedges), center: .center))
            TurnedRings().stroke(Color.black.opacity(0.09), lineWidth: 0.8)
            TurnedRings(shift: 1).stroke(Color.white.opacity(0.16), lineWidth: 0.7)
            Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1.2)
        }
        .frame(width: Self.radius * 2, height: Self.radius * 2)
        .scaleEffect(x: 1, y: Self.squash)
        .frame(width: Self.radius * 2, height: Self.radius * 2 * Self.squash)
    }

    static let wedges: [Gradient.Stop] = (0...36).map { i in
        let a: Double = Double(i) / 36 * 2 * .pi
        let wide: Double = 0.5 + 0.5 * cos(2 * (a - 0.55))
        let fine: Double = 0.5 + 0.5 * cos(4 * (a + 0.35))
        let light: Double = min(1, 0.60 * wide * wide * wide + 0.22 * fine * fine)
        let v: Double = (118 + 137 * light) / 255
        return Gradient.Stop(color: Color(red: v, green: min(1, v + 0.012), blue: min(1, v + 0.024)), location: Double(i) / 36)
    }

    private func nut(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 1.2, style: .continuous)
            .fill(SteelTone.across(SteelTone.round))
            .overlay(RoundedRectangle(cornerRadius: 1.2, style: .continuous).stroke(Color(hex: 0x20262B).opacity(0.5), lineWidth: 0.4))
            .frame(width: width, height: height)
    }
}

/// The front edge of a disc seen from a little above.
private struct DiscEdge: Shape {
    let depth: CGFloat

    func path(in r: CGRect) -> Path {
        // The front half of an ellipse, from the left end around to the right, lowered by the disc's thickness.
        let steps = 28
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        for i in 0...steps {
            let a = Double.pi * (1 - Double(i) / Double(steps))
            p.addLine(to: CGPoint(x: r.midX + r.width / 2 * CGFloat(cos(a)), y: r.midY + depth + r.height / 2 * CGFloat(sin(a))))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

private struct TurnedRings: Shape {
    var shift: CGFloat = 0

    func path(in r: CGRect) -> Path {
        var p = Path()
        var q: CGFloat = 5 + shift
        while q < r.width / 2 - 1 {
            p.addEllipse(in: CGRect(x: r.midX - q, y: r.midY - q, width: q * 2, height: q * 2))
            q += 3
        }
        return p
    }
}

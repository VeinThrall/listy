import SwiftUI

// The rail's looks. Kitchen is the steel one (Steel.swift). Two are the chef's: a butcher-block board with copper hooks, and
// a chef's jacket with its piping and cloth buttons. The others are whole rooms, with a wall, paper and colors of their own
// (Rooms.swift). Each look has the same parts in the same places (bar, clip, end cap, grip, knob, cord, spike), so
// everything that hangs, stretches and swings works the same on all.

enum RailLook: String, Codable, CaseIterable, Identifiable {
    case kitchen, board, whites
    case cafe, tiles, pastry, evening

    /// Only the rail changes, or the whole room around it.
    static let bars: [RailLook] = [.kitchen, .board, .whites]
    static let rooms: [RailLook] = [.cafe, .tiles, .pastry, .evening]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kitchen: return "Kitchen"
        case .board: return "Chef's board"
        case .whites: return "Chef's whites"
        case .cafe: return "Corner café"
        case .tiles: return "Green kitchen"
        case .pastry: return "Pastry case"
        case .evening: return "Evening café"
        }
    }

    /// The room this look brings.
    var room: Room? {
        switch self {
        case .kitchen, .board, .whites: return nil
        case .cafe: return .cafe
        case .tiles: return .tiles
        case .pastry: return .pastry
        case .evening: return .evening
        }
    }

    /// What its small parts are made of: caps, knobs, cords, the spike's rod.
    enum Parts { case steel, copper, cloth, brass }

    var parts: Parts {
        switch self {
        case .kitchen, .tiles, .pastry: return .steel
        case .board: return .copper
        case .whites: return .cloth
        case .cafe, .evening: return .brass
        }
    }
}

private struct RailLookKey: EnvironmentKey {
    static let defaultValue: RailLook = .kitchen
}

extension EnvironmentValues {
    /// The look of the rail these belong to.
    var railLook: RailLook {
        get { self[RailLookKey.self] }
        set { self[RailLookKey.self] = newValue }
    }
}

// MARK: - Wood, copper and brass

enum ChefTone {
    /// Polished copper, lit from above.
    static let copper: [Gradient.Stop] = [
        .init(color: Color(hex: 0xFFE3CB), location: 0),
        .init(color: Color(hex: 0xF0B083), location: 0.16),
        .init(color: Color(hex: 0xC9743F), location: 0.46),
        .init(color: Color(hex: 0xA2532A), location: 0.68),
        .init(color: Color(hex: 0xD98C5B), location: 0.88),
        .init(color: Color(hex: 0x8C4722), location: 1)
    ]
    /// Polished brass, lit from above.
    static let brass: [Gradient.Stop] = [
        .init(color: Color(hex: 0xFFF6D8), location: 0),
        .init(color: Color(hex: 0xF3DC9A), location: 0.16),
        .init(color: Color(hex: 0xD2AC57), location: 0.46),
        .init(color: Color(hex: 0xA98237), location: 0.68),
        .init(color: Color(hex: 0xE2C277), location: 0.88),
        .init(color: Color(hex: 0x8A6826), location: 1)
    ]
    /// Round brass lit from the left.
    static let brassRound: [Gradient.Stop] = [
        .init(color: Color(hex: 0x8A6826), location: 0),
        .init(color: Color(hex: 0xE9CB85), location: 0.18),
        .init(color: Color(hex: 0xFFF6DC), location: 0.36),
        .init(color: Color(hex: 0xD8B766), location: 0.55),
        .init(color: Color(hex: 0x8A6826), location: 0.82),
        .init(color: Color(hex: 0xB8943F), location: 1)
    ]
    /// Oiled maple, from its top edge down.
    static let maple: [Gradient.Stop] = [
        .init(color: Color(hex: 0xF4D3A4), location: 0),
        .init(color: Color(hex: 0xE2B277), location: 0.14),
        .init(color: Color(hex: 0xD29D5F), location: 0.62),
        .init(color: Color(hex: 0xB37C43), location: 0.93),
        .init(color: Color(hex: 0x8C5B2C), location: 1)
    ]
    /// Pressed white cotton.
    static let cotton: [Gradient.Stop] = [
        .init(color: Color(hex: 0xFFFFFF), location: 0),
        .init(color: Color(hex: 0xFBFBFC), location: 0.5),
        .init(color: Color(hex: 0xECEEF1), location: 0.88),
        .init(color: Color(hex: 0xDDE0E4), location: 1)
    ]
    static let engraved = Color(hex: 0x4A2611)
    /// Cut into brass.
    static let etched = Color(hex: 0x3F2D0A)
    static func edge(_ dark: Double) -> LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.1), Color.black.opacity(dark)], startPoint: .top, endPoint: .bottom)
    }
}

/// The staves a butcher block is glued up from: every other one, or the seams between them.
private struct Staves: Shape {
    enum Part { case dark, light, seams }
    let part: Part
    private static let widths: [CGFloat] = [64, 82, 51, 73, 94, 58, 69]

    func path(in r: CGRect) -> Path {
        var p = Path()
        var x = r.minX - 22
        var i = 0
        while x < r.maxX {
            let w = Self.widths[i % Self.widths.count]
            switch part {
            case .dark where i % 2 == 0: p.addRect(CGRect(x: x, y: r.minY, width: w, height: r.height))
            case .light where i % 3 == 1: p.addRect(CGRect(x: x, y: r.minY, width: w, height: r.height))
            case .seams:
                p.move(to: CGPoint(x: x, y: r.minY))
                p.addLine(to: CGPoint(x: x, y: r.maxY))
            default: break
            }
            x += w
            i += 1
        }
        return p
    }
}

/// A few long, quiet lines of grain.
private struct WoodGrain: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (i, part) in [0.26, 0.47, 0.71].enumerated() {
            let y = r.minY + r.height * CGFloat(part)
            var x = r.minX + CGFloat(i * 23)
            while x < r.maxX {
                let end = min(r.maxX, x + 88 + CGFloat(i * 17))
                p.move(to: CGPoint(x: x, y: y))
                p.addQuadCurve(to: CGPoint(x: end, y: y + 0.4), control: CGPoint(x: (x + end) / 2, y: y + (i % 2 == 0 ? 1.3 : -1.2)))
                x = end + 30 + CGFloat(i * 11)
            }
        }
        return p
    }
}

/// The chef's board: a maple plank with a copper rod along it, where the hooks hang.
private struct BoardBar: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        ZStack(alignment: .bottom) {
            ZStack {
                shape.fill(SteelTone.down(ChefTone.maple))
                Staves(part: .dark).fill(Color(hex: 0x7A4A20).opacity(0.12))
                Staves(part: .light).fill(Color(hex: 0xFFF1D8).opacity(0.22))
                WoodGrain().stroke(Color(hex: 0x7A4A20).opacity(0.17), lineWidth: 0.6)
                Staves(part: .seams).stroke(Color(hex: 0x5E3714).opacity(0.38), lineWidth: 0.7)
                Staves(part: .seams).stroke(Color.white.opacity(0.28), lineWidth: 0.6).offset(x: 0.9)
            }
            .frame(height: 21)
            .clipShape(shape)
            .overlay(shape.strokeBorder(ChefTone.edge(0.28), lineWidth: 0.8))
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.3), radius: 2.5, y: 2.5)
            .padding(.bottom, 3)
            // The rod runs under the loops of the hooks.
            Capsule().fill(SteelTone.down(ChefTone.copper))
                .frame(height: 5)
                .overlay(Capsule().strokeBorder(Color(hex: 0x5E2D12).opacity(0.35), lineWidth: 0.4))
                .shadow(color: Color.black.opacity(0.4), radius: 1.4, y: 2)
                .padding(.horizontal, 5)
                .padding(.bottom, 10.5)
        }
    }
}

/// The front of a chef's jacket: white cotton, piped in your school's color and stitched along both edges.
private struct WhitesBar: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3.5, style: .continuous)
        ZStack {
            shape.fill(SteelTone.down(ChefTone.cotton))
            // Soft folds in the cloth.
            Rectangle().fill(LinearGradient(stops: Self.folds, startPoint: .leading, endPoint: .trailing))
            VStack(spacing: 0) {
                Rectangle().fill(Theme.accent).frame(height: 2.2)
                stitches.padding(.top, 2)
                Spacer(minLength: 0)
                stitches.padding(.bottom, 2)
                Rectangle().fill(Theme.accent).frame(height: 2.2)
            }
        }
        .frame(height: 23)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.black.opacity(0.13), lineWidth: 0.6))
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.24), radius: 2.5, y: 2.5)
    }

    private var stitches: some View {
        Line().stroke(Color.black.opacity(0.24), style: StrokeStyle(lineWidth: 0.7, lineCap: .round, dash: [3.2, 2.6])).frame(height: 1)
    }

    private static let folds: [Gradient.Stop] = [
        .init(color: Color.black.opacity(0.05), location: 0),
        .init(color: Color.black.opacity(0), location: 0.09),
        .init(color: Color.black.opacity(0.035), location: 0.31),
        .init(color: Color.black.opacity(0), location: 0.39),
        .init(color: Color.black.opacity(0.03), location: 0.68),
        .init(color: Color.black.opacity(0), location: 0.77),
        .init(color: Color.black.opacity(0.05), location: 1)
    ]
}

// MARK: - The bar

/// The rail tickets hang from, in its look. (The same height in every look, so whatever hangs from it stays put.)
struct RailBar: View {
    var inset: CGFloat = Space.l
    /// What holds it to the wall. (The desktop rail has end caps you can pull instead.)
    var brackets = true
    @Environment(\.railLook) private var look

    var body: some View {
        switch look {
        case .kitchen: SteelRail(inset: inset, brackets: brackets)
        case .board: chef { BoardBar() }
        case .whites: chef { WhitesBar() }
        case .cafe, .tiles, .pastry, .evening:
            if let room = look.room { RoomRail(room: room, inset: inset, brackets: brackets) }
        }
    }

    private func chef<Drawn: View>(@ViewBuilder _ drawn: () -> Drawn) -> some View {
        ZStack {
            drawn().fixedSize(horizontal: false, vertical: true)
            if brackets {
                HStack {
                    RailMount()
                    Spacer()
                    RailMount()
                }
                .padding(.horizontal, 6)
            }
        }
        // (As tall as the steel one, with its plates or without, so tickets hang at the same height.)
        .frame(height: brackets ? SteelRail.plate : SteelRail.height)
        .padding(.horizontal, inset)
        .accessibilityHidden(true)
    }
}

/// What holds a chef's rail up: a copper bolt, or a cloth button.
private struct RailMount: View {
    @Environment(\.railLook) private var look

    var body: some View {
        if look == .whites {
            KnotButton(size: 11)
        } else {
            CopperBolt(size: 10)
        }
    }
}

struct CopperBolt: View {
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(RadialGradient(colors: [Color(hex: 0xFFE9D6), Color(hex: 0xE39A68), Color(hex: 0x9A4F28)],
                                     center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: size * 0.75))
            .overlay(Circle().strokeBorder(Color(hex: 0x5E2D12).opacity(0.5), lineWidth: 0.5))
            .frame(width: size, height: size)
            .shadow(color: Color.black.opacity(0.35), radius: 0.8, y: 0.8)
            .accessibilityHidden(true)
    }
}

// MARK: - What a ticket hangs by

/// A steel ball in the groove, a copper hook over the rod, a cloth button, or the room's own clip.
struct RailClip: View {
    /// How far under the top of its rail its middle is. (A room's clip reaches up to the rail from there.)
    var under: CGFloat?
    @Environment(\.railLook) private var look
    @Environment(\.railPlace) private var place
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let room = look.room, let clip = RoomArt.picture("clip", look) {
            Color.clear
                .frame(width: RailBall.size, height: RailBall.size)
                .overlay {
                    Image(decorative: clip, scale: 2 / place.scale)
                        .fixedSize()
                        .offset(y: place.line(room) - (under ?? place.clip))
                        .roomLight(room, scheme)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            plain
        }
    }

    @ViewBuilder private var plain: some View {
        switch look.parts {
        case .steel: RailBall()
        case .copper: CopperHook()
        case .cloth: KnotButton(size: RailBall.size + 1)
        case .brass: BrassPin()
        }
    }
}

/// A paper that hangs from a short piece of rail by two clips: the quick bar, and the menu bar's ticket. It tucks under a
/// kitchen's rail. In a room it hangs in front of the rail, so the rail's shadow falls on the wall and not on the words.
struct HungPaper<Paper: View>: View {
    var brackets = true
    /// How far the clips are from the ends of the rail, and how far under its top their middle is.
    let clips: CGFloat
    let under: CGFloat
    @ViewBuilder let paper: () -> Paper
    @Environment(\.railLook) private var look

    var body: some View {
        let inRoom = look.room != nil
        VStack(spacing: 0) {
            RailBar(inset: 0, brackets: brackets)
                .overlay(alignment: .bottom) { if !inRoom { held } }
                .zIndex(inRoom ? 0 : 1)
            paper()
        }
        .overlay(alignment: .top) {
            if inRoom {
                Color.clear
                    .frame(height: brackets ? SteelRail.plate : SteelRail.height)
                    .overlay(alignment: .bottom) { held }
                    .allowsHitTesting(false)
            }
        }
        // (A room's rail reaches over the top of its bar. At the top of a window it would be cut off there.)
        .padding(.top, look.room?.over ?? 0)
    }

    private var held: some View {
        HStack {
            RailClip(under: under)
            Spacer()
            RailClip(under: under)
        }
        .padding(.horizontal, clips)
        .offset(y: 4)
    }
}

/// An S-shaped hook, over the rod and through the ticket.
struct CopperHook: View {
    var body: some View {
        ZStack {
            // The hole it goes through.
            Ellipse().fill(Color(hex: 0x3A2A1E).opacity(0.5)).frame(width: 4, height: 3).offset(x: -2.6, y: 4.6)
            HookShape().stroke(Color.black.opacity(0.28), style: StrokeStyle(lineWidth: 2.3, lineCap: .round)).offset(x: 0.7, y: 1.3)
            HookShape().stroke(SteelTone.down(ChefTone.copper), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
            HookShape().stroke(Color.white.opacity(0.65), style: StrokeStyle(lineWidth: 0.6, lineCap: .round)).offset(x: -0.5, y: -0.4)
        }
        .frame(width: RailBall.size, height: RailBall.size)
        .accessibilityHidden(true)
    }
}

private struct HookShape: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x, y: r.minY + y) }
        var p = Path()
        p.move(to: at(9.2, -0.8))
        p.addCurve(to: at(3.4, -1), control1: at(9.2, -6), control2: at(3.4, -6))
        p.addCurve(to: at(6.1, 4.6), control1: at(3.4, 1.8), control2: at(4.6, 2.9))
        p.addCurve(to: at(8.9, 10.1), control1: at(7.7, 6.4), control2: at(8.9, 7.6))
        p.addCurve(to: at(3.5, 10.6), control1: at(8.9, 14.8), control2: at(3.5, 14.8))
        return p
    }
}

/// The knotted cloth button of a chef's jacket.
struct KnotButton: View {
    var size: CGFloat = 12

    var body: some View {
        ZStack {
            Circle().fill(Theme.accent)
            Circle().fill(RadialGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0.04), Color.black.opacity(0.34)],
                                         center: UnitPoint(x: 0.34, y: 0.27), startRadius: 0, endRadius: size * 0.72))
            KnotStrands().stroke(Color.black.opacity(0.26), style: StrokeStyle(lineWidth: size * 0.2, lineCap: .round))
            KnotStrands().stroke(Theme.accent, style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round))
            KnotStrands().stroke(Color.white.opacity(0.36), style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round)).offset(x: -0.3, y: -0.4)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.black.opacity(0.28), lineWidth: 0.5))
        .shadow(color: Color.black.opacity(0.32), radius: 1.1, x: 0.3, y: 1.1)
        .accessibilityHidden(true)
    }
}

/// Two loops of cord going over and under each other.
private struct KnotStrands: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        p.move(to: at(0.08, 0.36))
        p.addQuadCurve(to: at(0.92, 0.60), control: at(0.46, 0.18))
        p.move(to: at(0.64, 0.06))
        p.addQuadCurve(to: at(0.38, 0.94), control: at(0.80, 0.52))
        p.move(to: at(0.14, 0.74))
        p.addQuadCurve(to: at(0.86, 0.26), control: at(0.52, 0.86))
        return p
    }
}

/// A chef's hat: three soft puffs over a band.
struct ToqueShape: Shape {
    func path(in r: CGRect) -> Path {
        func box(_ x: CGFloat, _ y: CGFloat, _ q: CGFloat) -> CGRect {
            CGRect(x: r.minX + r.width * (x - q), y: r.minY + r.height * (y - q * r.width / max(r.height, 1)), width: r.width * q * 2, height: r.width * q * 2)
        }
        var p = Path()
        p.addEllipse(in: box(0.25, 0.42, 0.225))
        p.addEllipse(in: box(0.75, 0.42, 0.225))
        p.addEllipse(in: box(0.5, 0.30, 0.27))
        p.addRect(CGRect(x: r.minX + r.width * 0.22, y: r.minY + r.height * 0.40, width: r.width * 0.56, height: r.height * 0.30))
        p.addRoundedRect(in: CGRect(x: r.minX + r.width * 0.20, y: r.minY + r.height * 0.77, width: r.width * 0.60, height: r.height * 0.19),
                         cornerSize: CGSize(width: r.width * 0.05, height: r.width * 0.05))
        return p
    }
}

// MARK: - Its ends

/// An end of the desktop rail, to pull: its arrow shows which way it goes, and it lights up under the pointer.
struct RailEndCap: View {
    let hot: Bool
    @Environment(\.railLook) private var look

    var body: some View {
        switch look.parts {
        case .steel: SteelCap(hot: hot)
        case .copper: chef(fill: AnyShapeStyle(SteelTone.down(ChefTone.copper)), ink: ChefTone.engraved) {
            VStack {
                CopperBolt(size: 4.6)
                Spacer(minLength: 0)
                CopperBolt(size: 4.6)
            }
            .padding(.vertical, 3)
        }
        case .brass: chef(fill: AnyShapeStyle(SteelTone.down(ChefTone.brass)), ink: ChefTone.etched) {
            VStack {
                BrassPin(size: 4.4)
                Spacer(minLength: 0)
                BrassPin(size: 4.4)
            }
            .padding(.vertical, 3)
        }
        case .cloth: chef(fill: AnyShapeStyle(SteelTone.down(ChefTone.cotton)), ink: Theme.accent) {
            HStack {
                Rectangle().fill(Theme.accent).frame(width: 1.8)
                Spacer(minLength: 0)
                Rectangle().fill(Theme.accent).frame(width: 1.8)
            }
        }
        }
    }

    private func chef<Trim: View>(fill: AnyShapeStyle, ink: Color, @ViewBuilder trim: () -> Trim) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        return shape.fill(fill)
            .overlay { trim() }
            .clipShape(shape)
            .frame(width: SteelCap.size.width, height: SteelCap.size.height)
            .overlay(shape.strokeBorder(ChefTone.edge(0.35), lineWidth: 0.7))
            .overlay {
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 9.5, weight: .black))
                    .foregroundStyle(ink.opacity(hot ? 1 : 0.82))
            }
            .shadow(color: Color.black.opacity(0.32), radius: 2, y: 1.8)
            .scaleEffect(hot ? 1.12 : 1)
            .animation(.easeOut(duration: 0.14), value: hot)
    }
}

// MARK: - The grip in the middle

/// The plate you hold to move the desktop rail. (Its name comes up from what lies in front of it: `DeskRailView.grasp`.)
struct RailGripPlate: View {
    @Environment(\.railLook) private var look

    var body: some View {
        Group {
            switch look.parts {
            case .steel: RailGrip()
            case .copper: chef(AnyShapeStyle(SteelTone.down(ChefTone.copper)), ink: ChefTone.engraved)
            case .cloth: chef(AnyShapeStyle(SteelTone.down(ChefTone.cotton)), ink: Theme.accent)
            case .brass: chef(AnyShapeStyle(SteelTone.down(ChefTone.brass)), ink: ChefTone.etched)
            }
        }
        .accessibilityHidden(true)
    }

    /// A chef's hat, stamped into the copper or stitched on the cloth. (A cup of coffee on the cafés' brass.)
    private func chef(_ fill: AnyShapeStyle, ink: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return Group {
            if look.parts == .brass {
                Image(systemName: "cup.and.saucer.fill").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(ink)
            } else {
                ToqueShape().fill(ink)
            }
        }
            .frame(width: 13, height: 12)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(look == .whites ? AnyShapeStyle(Theme.accent.opacity(0.55)) : AnyShapeStyle(ChefTone.edge(0.35)), lineWidth: 0.8))
            .shadow(color: Color.black.opacity(0.3), radius: 1.2, y: 1)
    }
}

// MARK: - Cords and ties

/// What the cord you pull is made of: a ball chain (steel or brass), twine, or cotton.
struct CordLine: View {
    @Environment(\.railLook) private var look

    var body: some View {
        switch look.parts {
        case .steel: chain(Color(hex: 0x5C656D), Color(hex: 0xF3F6F8))
        case .brass: chain(Color(hex: 0x7A5B1E), Color(hex: 0xF6E2A8))
        case .copper:
            UprightLine().stroke(Color(hex: 0xA9824F), lineWidth: 2.2)
                .overlay(UprightLine().stroke(Color(hex: 0xE4C795), style: StrokeStyle(lineWidth: 1.5, dash: [1.6, 1.4])))
        case .cloth:
            UprightLine().stroke(Color(hex: 0xB9BEC4), lineWidth: 2.4)
                .overlay(UprightLine().stroke(Color.white, lineWidth: 1.5))
        }
    }

    private func chain(_ dark: Color, _ light: Color) -> some View {
        UprightLine().stroke(dark, style: StrokeStyle(lineWidth: 3.4, lineCap: .round, dash: [0.01, 4.4]))
            .overlay(UprightLine().stroke(light, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, dash: [0.01, 4.4])).offset(x: -0.5, y: -0.4))
    }
}

/// The weight at the end of the cord.
struct CordEnd: View {
    static let size: CGFloat = 19
    let hot: Bool
    /// Nowhere further down to go: it points back up.
    var up = false
    @Environment(\.railLook) private var look

    private var ink: Color {
        switch look.parts {
        case .steel: return Color(hex: 0x2B3137)
        case .copper: return ChefTone.engraved
        case .cloth: return Theme.accent
        case .brass: return ChefTone.etched
        }
    }

    var body: some View {
        ZStack {
            switch look.parts {
            case .steel: ball(Color.white, Color(hex: 0xC9D0D6), Color(hex: 0x6E7780))
            case .copper: ball(Color(hex: 0xFBE3BF), Color(hex: 0xD9A566), Color(hex: 0x94602F))
            case .cloth: ball(Color.white, Color(hex: 0xF1F3F5), Color(hex: 0xC4C9CF))
            case .brass: ball(Color(hex: 0xFFF6D8), Color(hex: 0xDDB967), Color(hex: 0x8A6826))
            }
            Circle().strokeBorder(Color.black.opacity(0.22), lineWidth: 0.6)
            Image(systemName: up ? "chevron.up" : "chevron.down")
                .font(.system(size: 8.5, weight: .black))
                .switchesAtOnce()
                .foregroundStyle(ink)
                .offset(y: up ? -0.6 : 0.6)
        }
        .frame(width: Self.size, height: Self.size)
        .shadow(color: Color.black.opacity(hot ? 0.42 : 0.3), radius: hot ? 2.6 : 1.6, y: 1.4)
        .scaleEffect(hot ? 1.14 : 1)
        .animation(.easeOut(duration: 0.14), value: hot)
    }

    private func ball(_ light: Color, _ body: Color, _ dark: Color) -> some View {
        Circle().fill(RadialGradient(colors: [light, body, dark], center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: 15))
    }
}

/// What ties one rail to the next below it.
struct RailTie: View {
    @Environment(\.railLook) private var look

    var body: some View {
        switch look.parts {
        case .steel: rod(SteelTone.round)
        case .brass: rod(ChefTone.brassRound)
        case .copper, .cloth:
            CordLine().frame(width: 3).shadow(color: Color.black.opacity(0.2), radius: 0.8, x: 0.5, y: 0.5)
        }
    }

    private func rod(_ metal: [Gradient.Stop]) -> some View {
        Capsule().fill(SteelTone.across(metal)).frame(width: 2.6)
            .shadow(color: Color.black.opacity(0.25), radius: 1, x: 0.6, y: 0.6)
    }
}

struct UprightLine: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        return p
    }
}

// MARK: - The spike's own parts

/// The disc a chef's spike stands on: a small round of maple, or a white plate with a colored rim. (The steel one is
/// SpikeBase.) Its middle is the middle of the disc's top.
struct ChefSpikeBase: View {
    let look: RailLook
    private static let radius: CGFloat = 43
    private static let squash: CGFloat = 0.2186

    var body: some View {
        // (A wooden one goes with copper and brass.)
        let wood = look.parts == .copper || look.parts == .brass
        ZStack {
            Ellipse().fill(Color.black.opacity(0.36))
                .frame(width: 100, height: 18).blur(radius: 4.5).offset(x: 3, y: 9)
            // Its edge, then its top.
            Ellipse().fill(LinearGradient(colors: wood ? [Color(hex: 0xA36C38), Color(hex: 0xD6A265), Color(hex: 0x8A5829)]
                                                       : [Color(hex: 0xC6CBD1), Color(hex: 0xF7F8F9), Color(hex: 0xB4BAC1)],
                                          startPoint: .leading, endPoint: .trailing))
                .frame(width: Self.radius * 2, height: Self.radius * 2 * Self.squash)
                .offset(y: wood ? 6 : 3.4)
            ZStack {
                Circle().fill(RadialGradient(colors: wood ? [Color(hex: 0xF3D2A2), Color(hex: 0xDDAE72), Color(hex: 0xC48C50)]
                                                          : [Color(hex: 0xFFFFFF), Color(hex: 0xF6F7F9), Color(hex: 0xE4E7EB)],
                                             center: UnitPoint(x: 0.42, y: 0.36), startRadius: 4, endRadius: Self.radius * 1.1))
                if wood {
                    ForEach([12, 21, 31], id: \.self) { q in
                        Circle().strokeBorder(Color(hex: 0x7A4A20).opacity(0.2), lineWidth: 1).padding(Self.radius - CGFloat(q))
                    }
                } else {
                    Circle().strokeBorder(Theme.accent, lineWidth: 2.6).padding(3)
                    Circle().strokeBorder(Color.black.opacity(0.08), lineWidth: 1).padding(14)
                }
                Circle().strokeBorder(Color.white.opacity(wood ? 0.45 : 0.9), lineWidth: 1)
            }
            .frame(width: Self.radius * 2, height: Self.radius * 2)
            .scaleEffect(x: 1, y: Self.squash)
            .frame(width: Self.radius * 2, height: Self.radius * 2 * Self.squash)
            Capsule().fill(Color.black.opacity(0.26)).frame(width: 24, height: 2.6).blur(radius: 1).rotationEffect(.degrees(13)).offset(x: 11, y: 1)
            Capsule().fill(SteelTone.across(ChefSpikeRod.metal(look))).frame(width: 11, height: 6).offset(y: -3)
        }
        .frame(width: Self.radius * 2, height: Self.radius * 2 * Self.squash)
        .accessibilityHidden(true)
    }
}

/// The rod: copper for the board, brass in the cafés, steel for the others.
struct ChefSpikeRod: View {
    @Environment(\.railLook) private var look

    static func metal(_ look: RailLook) -> [Gradient.Stop] {
        switch look.parts {
        case .copper: return copper
        case .brass: return ChefTone.brassRound
        case .steel, .cloth: return SteelTone.round
        }
    }

    /// Round copper lit from the left.
    static let copper: [Gradient.Stop] = [
        .init(color: Color(hex: 0x8C4722), location: 0),
        .init(color: Color(hex: 0xE9A273), location: 0.18),
        .init(color: Color(hex: 0xFFE9D8), location: 0.36),
        .init(color: Color(hex: 0xD98C5B), location: 0.55),
        .init(color: Color(hex: 0x8C4722), location: 0.82),
        .init(color: Color(hex: 0xB9683A), location: 1)
    ]

    var body: some View {
        if look.parts == .copper || look.parts == .brass {
            RodShape().fill(SteelTone.across(Self.metal(look))).frame(width: SteelRod.width)
        } else {
            SteelRod()
        }
    }
}

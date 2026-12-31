import SwiftUI
import Testing
@testable import Listy

// For one run only: the drawings as they were, next to the pictures that are kept now.

extension ListyUnitTests {
    @MainActor
    struct OldDrawingsTests {
        private func show(_ name: String, _ v: some View) throws {
            let r = ImageRenderer(content: v.environment(\.displayScale, 2).background(Color(hex: 0xB9B1A6)))
            r.scale = 2
            let p = try #require(r.cgImage)
            let png = try #require(NSBitmapImageRep(cgImage: p).representation(using: .png, properties: [:])).base64EncodedString()
            var lines = "SCREENSHOT-BEGIN \(name)\n"
            var rest = Substring(png)
            while !rest.isEmpty { lines += rest.prefix(900) + "\n"; rest = rest.dropFirst(900) }
            print(lines + "SCREENSHOT-END \(name)")
        }

        @Test func testOldAndNewSteel() throws {
            for width in [CGFloat(240), 700, 1180] {
                for brackets in [true, false] {
                    let old = OldRail(inset: 14, brackets: brackets).frame(width: width).padding(14), new = SteelRail(inset: 14, brackets: brackets).frame(width: width).padding(14)
                    print("steel rail \(width) \(brackets):", try KeptTests.apart(old, new))
                    if width == 240 || (width == 700 && brackets) { try show("rail-\(Int(width))-\(brackets)", VStack(spacing: 0) { old; new }) }
                }
            }
            let old = OldBall().padding(10), new = RailBall().padding(10)
            print("steel ball:", try KeptTests.apart(old, new))
            try show("ball", HStack(spacing: 0) { old; new }.scaleEffect(4).frame(width: 260, height: 130))
        }

        @Test func testOldAndNewPaper() throws {
            for look in [RailLook.cafe, .tiles, .pastry, .evening] {
                let room = try #require(look.room)
                for light in [RoomLight.day, .lamp] {
                    let old = OldRoomPaper(room: room, seed: 3).frame(width: 236, height: 180).padding(44)
                    let new = TicketPaper(seed: 3, wide: 236).frame(width: 236, height: 180).padding(44)
                    let both = { (v: AnyView) in v.environment(\.railLook, look).environment(\.roomLight, light) }
                    print("paper \(look) \(light):", try KeptTests.apart(both(AnyView(old)), both(AnyView(new))))
                    if light == .day { try show("paper-\(look)", both(AnyView(HStack(spacing: 0) { old; new }))) }
                }
            }
            let old = ReceiptPaper(seed: 3).frame(width: 236, height: 180).padding(44), new = TicketPaper(seed: 3, wide: 236).frame(width: 236, height: 180).padding(44)
            try show("paper-kitchen", HStack(spacing: 0) { old; new })
        }
    }
}

private struct OldRail: View {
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

private struct OldBall: View {
    static let size: CGFloat = 12
    var body: some View { drawn }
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

private struct OldRoomPaper: View {
    let room: Room
    let seed: Int
    @Environment(\.roomLight) private var light

    var body: some View {
        paper(room.torn ? AnyShape(ReceiptShape(seed: seed, tooth: 3.4)) : AnyShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous)))
    }

    private func paper<S: Shape>(_ shape: S) -> some View {
        // (Its shadow is the room's own dark color, never grey.)
        let shade = Color(hex: room.night ? 0x0C0502 : room.print)
        return ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: light.on(room.paper.0)), Color(hex: light.on(room.paper.1))], startPoint: .top, endPoint: .bottom))
            shape.fill(RollCurl.shade).opacity(0.7)
            CutEdge(shape: shape, strength: 0.6)
        }
        .compositingGroup()
        .shadow(color: shade.opacity(room.night ? 0.5 : 0.2), radius: 0.9, y: 0.9)
        .shadow(color: shade.opacity(room.night ? 0.55 : 0.24), radius: 10, x: 3, y: 7)
        .accessibilityHidden(true)
    }
}

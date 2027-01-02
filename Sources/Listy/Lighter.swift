import SwiftUI

// The lighter: a see-through one in your school's color. You can see the gas in it, the holes in its steel hood, the
// ridges on its flint wheel. Plain shapes, like the rest of the kitchen.

struct LighterShape: View {
    let lit: Bool
    /// Its whole size, with the flame on top.
    static let size = CGSize(width: 28, height: 132)
    /// Where the body starts, below the flame and the hood.
    private static let bodyTop: CGFloat = 58
    private static let bodyHeight: CGFloat = 74

    var body: some View {
        ZStack(alignment: .topLeading) {
            tank
            collar
            hood
            button
            wheel
            if lit {
                ZStack(alignment: .bottom) {
                    LighterFlame()
                        .transition(.scale(scale: 0.2, anchor: .bottom).combined(with: .opacity))
                    // Sparks off the flint wheel as it catches.
                    IgnitionSparks().offset(x: 6, y: 2)
                }
                .frame(width: 26, height: 40, alignment: .bottom)
                .offset(x: 9 - 13, y: Self.bodyTop - 19.5 - 40)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    // MARK: The tank

    private var tank: some View {
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        let inside = RoundedRectangle(cornerRadius: 4.2, style: .continuous)
        return ZStack {
            // The plastic, darker where it curves away.
            shape.fill(SteelTone.across([
                .init(color: Color(hex: 0x04120B).opacity(0.62), location: 0),
                .init(color: Color(hex: 0x04120B).opacity(0.36), location: 0.10),
                .init(color: Color(hex: 0x04120B).opacity(0.04), location: 0.30),
                .init(color: Color(hex: 0x04120B).opacity(0.04), location: 0.52),
                .init(color: Color(hex: 0x04120B).opacity(0.34), location: 0.86),
                .init(color: Color(hex: 0x04120B).opacity(0.6), location: 1)
            ]))
            .background(shape.fill(Theme.accent))
            // Inside: the liquid, its curved surface, and the thin tube that feeds the flame.
            ZStack {
                inside.fill(Color.white.opacity(0.13))
                LiquidShape(level: 0.36).fill(Color.black.opacity(0.2))
                LiquidLine(level: 0.36).stroke(Color.white.opacity(0.55), lineWidth: 1.1)
                HStack(spacing: 0) {
                    Capsule().fill(Color.white.opacity(0.2)).frame(width: 1.1)
                    Capsule().fill(Color.black.opacity(0.18)).frame(width: 1.1)
                }
                .padding(.bottom, 7)
                inside.strokeBorder(LinearGradient(colors: [Color.black.opacity(0.25), Color.white.opacity(0.25)], startPoint: .leading, endPoint: .trailing),
                                    lineWidth: 0.7)
            }
            .clipShape(inside)
            .padding(EdgeInsets(top: 5, leading: 3.4, bottom: 4.5, trailing: 3.4))
            // Light down its left side, and a thin glint on the right.
            HStack(spacing: 0) {
                Capsule()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.4), Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 4.2)
                    .padding(EdgeInsets(top: 4, leading: 2.2, bottom: 6, trailing: 0))
                Spacer(minLength: 0)
                Capsule().fill(Color.white.opacity(0.32))
                    .frame(width: 1.5)
                    .padding(EdgeInsets(top: 8, leading: 0, bottom: 12, trailing: 2.7))
            }
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.35), Color.black.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7)
        }
        .frame(width: Self.size.width, height: Self.bodyHeight)
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.36), radius: 5, x: 2, y: 5)
        .offset(y: Self.bodyTop)
    }

    // MARK: The steel on top

    private var collar: some View {
        RoundedRectangle(cornerRadius: 1.6, style: .continuous)
            .fill(SteelTone.across([
                .init(color: Color(hex: 0x4D555D), location: 0),
                .init(color: Color(hex: 0xDFE4E8), location: 0.2),
                .init(color: Color(hex: 0xAAB2B9), location: 0.42),
                .init(color: Color(hex: 0xEEF1F3), location: 0.75),
                .init(color: Color(hex: 0x59626A), location: 1)
            ]))
            .overlay(RoundedRectangle(cornerRadius: 1.6, style: .continuous).stroke(Color(hex: 0x20262B).opacity(0.5), lineWidth: 0.4))
            .frame(width: Self.size.width - 1.2, height: 5.4)
            .offset(x: 0.6, y: Self.bodyTop - 3.2)
    }

    private var hood: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 2)
        return ZStack(alignment: .topLeading) {
            shape.fill(SteelTone.across([
                .init(color: Color(hex: 0x59626A), location: 0),
                .init(color: Color(hex: 0xF4F7F8), location: 0.18),
                .init(color: Color(hex: 0xB1B9C0), location: 0.42),
                .init(color: Color(hex: 0xDBE0E4), location: 0.7),
                .init(color: Color(hex: 0x7A848C), location: 1)
            ]))
            BrushedOverlay(strength: 0.45)
            // The air holes.
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(Color(hex: 0x23292E))
                    .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.35).offset(y: 0.35))
                    .frame(width: 2.5, height: 2.5)
                    .offset(x: i % 2 == 0 ? 2.95 : 7.55, y: i < 2 ? 4.25 : 9.25)
            }
        }
        .frame(width: 14.5, height: 17)
        .clipShape(shape)
        .compositingGroup()
        .overlay(shape.stroke(Color(hex: 0x20262B).opacity(0.55), lineWidth: 0.45))
        .offset(x: 2, y: Self.bodyTop - 20)
    }

    private var button: some View {
        ThumbButton()
            .fill(LinearGradient(colors: [Color(hex: 0x5A6168), Color(hex: 0x30363B), Color(hex: 0x14181B)], startPoint: .top, endPoint: .bottom))
            .overlay(ThumbButton().stroke(Color.white.opacity(0.28), lineWidth: 0.4))
            .frame(width: 10.2, height: 7.6)
            .offset(x: 17, y: Self.bodyTop - 10.8)
    }

    private var wheel: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(hex: 0xDFE3E7), Color(hex: 0x949CA4), Color(hex: 0x444C53)],
                                         center: UnitPoint(x: 0.36, y: 0.32), startRadius: 0, endRadius: 7.6))
            WheelTeeth().stroke(Color(hex: 0x1C2125).opacity(0.75), lineWidth: 0.6)
            Circle().fill(LinearGradient(colors: [Color(hex: 0xEEF1F3), Color(hex: 0x6E7780)], startPoint: .top, endPoint: .bottom))
                .frame(width: 5.3, height: 5.3)
            Circle().fill(Color(hex: 0x23292E)).frame(width: 1.8, height: 1.8)
        }
        .frame(width: 10.2, height: 10.2)
        .shadow(color: Color.black.opacity(0.4), radius: 1, y: 0.6)
        .offset(x: 18.6 - 5.1, y: Self.bodyTop - 13.4 - 5.1)
    }
}

/// The liquid gas, from its surface down.
private struct LiquidShape: Shape {
    let level: CGFloat

    func path(in r: CGRect) -> Path {
        let y = r.minY + r.height * level
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: y))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: y), control: CGPoint(x: r.midX, y: y + 3.2))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct LiquidLine: Shape {
    let level: CGFloat

    func path(in r: CGRect) -> Path {
        let y = r.minY + r.height * level
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: y))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: y), control: CGPoint(x: r.midX, y: y + 3.2))
        return p
    }
}

private struct ThumbButton: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        p.move(to: at(0, 1))
        p.addLine(to: at(0.04, 0.18))
        p.addQuadCurve(to: at(0.30, 0.02), control: at(0.10, 0))
        p.addLine(to: at(0.82, 0.37))
        p.addQuadCurve(to: at(0.98, 0.68), control: at(1, 0.43))
        p.addLine(to: at(0.94, 1))
        p.closeSubpath()
        return p
    }
}

private struct WheelTeeth: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let q = r.width / 2
        for k in 0..<18 {
            let a = Double(k) * .pi / 9
            let c = CGFloat(cos(a)), s = CGFloat(sin(a))
            p.move(to: CGPoint(x: r.midX + c * q * 0.62, y: r.midY + s * q * 0.62))
            p.addLine(to: CGPoint(x: r.midX + c * q * 0.98, y: r.midY + s * q * 0.98))
        }
        return p
    }
}

// MARK: - Its flame

/// The lighter's flame: blue where the gas comes out, then orange around a pale core. Never quite still.
struct LighterFlame: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let t: Double = timeline.date.timeIntervalSinceReferenceDate
            let tall: Double = 0.94 + 0.08 * sin(t * 9.5 + 1) + 0.04 * sin(t * 21)
            let wide: Double = 0.95 + 0.06 * sin(t * 13) + 0.03 * sin(t * 29)
            let lean: Double = sin(t * 6) * 3.2 + sin(t * 2.3) * 1.6
            ZStack(alignment: .bottom) {
                Circle()
                    .fill(Color(hex: 0xFF9A3C).opacity(0.3))
                    .frame(width: 44, height: 44)
                    .blur(radius: 11)
                    .offset(y: 8)
                tongue(width: 16.8, height: 38, [(0, 0xFFB347, 0.55), (0.35, 0xFF9A2E, 0.95), (0.75, 0xFF7A18, 0.95), (0.93, 0x5B8DFF, 0.75), (1, 0x3F6FFF, 0.35)])
                    .blur(radius: 0.6)
                tongue(width: 11.2, height: 29.6, [(0, 0xFFF3C4, 0.9), (0.5, 0xFFE07A, 1), (0.85, 0xFFB53A, 0.9), (1, 0x6FA0FF, 0.3)])
                    .blur(radius: 0.5)
                tongue(width: 5.8, height: 17, [(0, 0xFFFFFF, 0.95), (0.7, 0xFFF7D8, 0.9), (1, 0x9CC0FF, 0.4)])
                    .blur(radius: 0.4)
            }
            .scaleEffect(x: CGFloat(wide), y: CGFloat(tall), anchor: .bottom)
            .rotationEffect(.degrees(lean), anchor: .bottom)
            .frame(width: 26, height: 40, alignment: .bottom)
        }
    }

    private func tongue(width: CGFloat, height: CGFloat, _ stops: [(CGFloat, UInt32, Double)]) -> some View {
        Flame()
            .fill(LinearGradient(stops: stops.map { Gradient.Stop(color: Color(hex: $0.1).opacity($0.2), location: $0.0) },
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: width, height: height)
    }
}

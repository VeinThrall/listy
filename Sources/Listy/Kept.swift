import SwiftUI

// Paper and steel, drawn once and then kept as pictures. Every ticket hangs on the same few sheets of paper and every
// rail is the same piece of steel, so there's no need to draw them again for each one, or each time something moves.
// The pictures are made with the shades and shapes from Paper.swift and Steel.swift, away from the main thread while
// Listy opens, and stretch in the middle to any size.

// MARK: - What's kept

/// Pictures that were drawn once. (It can be asked from any thread.)
final class Kept: @unchecked Sendable {
    static let shared = Kept()
    /// Enough for all of the pages and the desktop together. When there are more, the one that wasn't asked for the longest goes.
    static let most = 48

    private let lock = NSLock()
    private var all: [AnyHashable: (picture: CGImage, asked: Int)] = [:]
    private var asked = 0

    func picture(_ name: AnyHashable, _ draw: () -> CGImage?) -> CGImage? {
        if let p = known(name) { return p }
        // (Drawn without holding the others up. If two want the same one at once it's drawn twice, and one of them is kept.)
        guard let p = draw() else { return nil }
        lock.lock()
        defer { lock.unlock() }
        all[name] = (p, asked)
        while all.count > Self.most, let old = all.min(by: { $0.value.asked < $1.value.asked })?.key { all[old] = nil }
        return p
    }

    private func known(_ name: AnyHashable) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        asked += 1
        guard let p = all[name]?.picture else { return nil }
        all[name] = (p, asked)
        return p
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return all.count
    }

    /// Makes the ones the Tasks page needs ahead of time, away from the main thread.
    @MainActor static func warmUp(_ c: Config) {
        let look = c.lookNow
        let dark = c.scheme == .dark
        let light = look.room.map { RoomLight($0, c.scheme, black: c.appearance == .black) } ?? .day
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        Task.detached(priority: .userInitiated) {
            if look == .kitchen {
                _ = SteelPicture.rail(brackets: true, scale)
                _ = SteelPicture.ball(scale)
            }
            for tear in 0..<PaperPicture.tears {
                _ = PaperPicture(seed: tear, width: TicketView.width, look: look, light: light, dark: dark, scale: scale).image
            }
        }
    }
}

// MARK: - Drawing one

/// Draws into a picture the way the views are drawn: in points, from the top left, with the same shadows and gradients.
struct Easel {
    typealias Stop = (at: CGFloat, color: UInt32, opacity: CGFloat)

    let on: CGContext
    let scale: CGFloat
    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// A picture of this size with `air` around it, for what sticks out. Its top left corner is at zero.
    static func picture(_ size: CGSize, air: EdgeInsets, scale: CGFloat, _ draw: (Easel) -> Void) -> CGImage? {
        let w = Int(((size.width + air.leading + air.trailing) * scale).rounded())
        let h = Int(((size.height + air.top + air.bottom) * scale).rounded())
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: scale, y: -scale)
        c.translateBy(x: air.leading, y: air.top)
        draw(Easel(on: c, scale: scale))
        return c.makeImage()
    }

    static func color(_ hex: UInt32, _ opacity: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: opacity)
    }

    /// Draws something and then forgets where it cut and how it was turned.
    func apart(_ draw: () -> Void) {
        on.saveGState()
        draw()
        on.restoreGState()
    }

    func fill(_ shape: CGPath, _ color: UInt32, _ opacity: CGFloat = 1) {
        on.addPath(shape)
        on.setFillColor(Self.color(color, opacity))
        on.fillPath()
    }

    /// Draws something with the shadow it throws, or the light.
    func casting(_ opacity: CGFloat, radius: CGFloat, x: CGFloat = 0, y: CGFloat, color: UInt32 = 0, _ draw: () -> Void) {
        apart {
            on.setShadow(offset: CGSize(width: x * scale, height: -y * scale), blur: radius * 2 * scale, color: Self.color(color, opacity))
            on.beginTransparencyLayer(auxiliaryInfo: nil)
            draw()
            on.endTransparencyLayer()
        }
    }

    /// Only the shadow of a shape. (The shape is drawn far beside the picture, and only what it throws lands in it.)
    func shadow(_ shape: CGPath, _ color: UInt32, _ opacity: CGFloat, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) {
        let far = CGFloat(on.width) * 2
        apart {
            on.setShadow(offset: CGSize(width: far + x * scale, height: -y * scale), blur: radius * 2 * scale, color: Self.color(color, opacity))
            on.translateBy(x: -far / scale, y: 0)
            fill(shape, 0)
        }
    }

    func gradient(_ stops: [Stop], from a: CGPoint, to b: CGPoint) {
        guard let g = Self.gradient(stops) else { return }
        on.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Light and shade over something: a white gradient and a black one. (One that goes from clear black to white in a single
    /// step would turn grey on the way.)
    func shade(black: [(CGFloat, CGFloat)], white: [(CGFloat, CGFloat)], strength: CGFloat = 1, from a: CGPoint, to b: CGPoint) {
        gradient(black.map { ($0.0, 0x000000, $0.1 * strength) }, from: a, to: b)
        gradient(white.map { ($0.0, 0xFFFFFF, $0.1 * strength) }, from: a, to: b)
    }

    static func gradient(_ stops: [Stop]) -> CGGradient? {
        CGGradient(colorsSpace: space, colors: stops.map { color($0.color, $0.opacity) } as CFArray, locations: stops.map(\.at))
    }

    /// The line around a shape, as a shape of its own.
    static func line(_ shape: CGPath, _ width: CGFloat) -> CGPath {
        shape.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .miter, miterLimit: 10)
    }

    static func rounded(_ r: CGRect, _ corner: CGFloat) -> CGPath {
        Path(roundedRect: r, cornerRadius: corner, style: .continuous).cgPath
    }

    static func circle(_ size: CGFloat, at p: CGPoint) -> CGPath {
        CGPath(ellipseIn: CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size), transform: nil)
    }
}

// MARK: - Ticket paper

/// A sheet of ticket paper: everything that makes it look the way it does. It's drawn short, and the strip in the middle is
/// stretched until it's as tall as what's printed on it.
struct PaperPicture: Hashable {
    /// How many different torn edges there are.
    static let tears = 8
    /// Its two ends, which are never stretched, and the strip between them.
    static let end: CGFloat = 16
    static let strip: CGFloat = 28
    /// How tall a ticket its light is worked out for.
    static let tall: CGFloat = 200
    /// Around it, for its shadow.
    static let air = EdgeInsets(top: 20, leading: 24, bottom: 34, trailing: 30)
    static let caps = EdgeInsets(top: air.top + end, leading: air.leading + end, bottom: air.bottom + end, trailing: air.trailing + end)

    let look: RailLook
    let light: RoomLight
    let dark: Bool
    let tear: Int
    let width: CGFloat
    let scale: CGFloat

    init(seed: Int, width: CGFloat, look: RailLook, light: RoomLight, dark: Bool, scale: CGFloat) {
        let room = look.room
        // (Every kitchen's tickets come off the same roll, and a room's paper is as light as the room.)
        self.look = room == nil ? .kitchen : look
        self.light = room == nil ? .day : light
        self.dark = room == nil && dark
        tear = room?.torn == false ? 0 : Int(UInt(bitPattern: seed) % UInt(Self.tears))
        self.width = width
        self.scale = scale
    }

    /// The nearest of the widths that are kept, a few percent apart: paper that changes its width along with the window is
    /// stretched to it from there.
    static func near(_ width: CGFloat) -> CGFloat {
        guard width > 40 else { return 40 }
        return pow(1.07, (log(width) / log(1.07)).rounded()).rounded()
    }

    var image: CGImage? { Kept.shared.picture(self, draw) }

    /// Its color, and how far inside its edges (the bottom one is torn) there's nothing but paper.
    var tone: UInt32 { look.room.map { light.on($0.paper.0) } ?? ReceiptPaper.tones(dark: dark).top }
    static let core = EdgeInsets(top: 2, leading: 2, bottom: 8, trailing: 2)

    private func draw() -> CGImage? {
        let size = CGSize(width: width, height: Self.end * 2 + Self.strip)
        return Easel.picture(size, air: Self.air, scale: scale) { easel in
            if let room = look.room { slip(room, size, easel) } else { ticket(size, easel) }
        }
    }

    /// The ticket printer's paper. (Its twin, which can bend and burn, is ReceiptPaper.)
    private func ticket(_ size: CGSize, _ easel: Easel) {
        let outline = ReceiptShape(seed: tear).path(in: CGRect(origin: .zero, size: size)).cgPath
        let tone = ReceiptPaper.tones(dark: dark)
        shadows(outline, 0, close: (0.13, 0.6), soft: (0.13, 9, 2, 6), easel)
        paper(outline, tone, size, curl: 1, edge: 0.8, easel) {
            // Where it tucks under the rail.
            easel.gradient([(0, 0, 0.06), (1, 0, 0)], from: .zero, to: CGPoint(x: 0, y: 12))
        }
    }

    /// A room's order slip. (Its shadow is the room's own dark color, never grey.)
    private func slip(_ room: Room, _ size: CGSize, _ easel: Easel) {
        let r = CGRect(origin: .zero, size: size)
        let outline = room.torn ? ReceiptShape(seed: tear, tooth: 3.4).path(in: r).cgPath : Easel.rounded(r, 2.5)
        let shade: UInt32 = room.night ? 0x0C0502 : room.print
        shadows(outline, shade, close: (room.night ? 0.5 : 0.2, 0.9), soft: (room.night ? 0.55 : 0.24, 10, 3, 7), easel)
        paper(outline, (light.on(room.paper.0), light.on(room.paper.1)), size, curl: 0.7, edge: 0.6, easel) {}
    }

    /// The two shadows under a sheet: one close to it, and a soft one that lies further out. (The close one throws the soft one
    /// as well, the way it does when a view has two shadows.)
    private func shadows(_ outline: CGPath, _ color: UInt32, close: (opacity: CGFloat, radius: CGFloat),
                         soft: (opacity: CGFloat, radius: CGFloat, x: CGFloat, y: CGFloat), _ easel: Easel) {
        easel.shadow(outline, color, soft.opacity, radius: soft.radius, x: soft.x, y: soft.y)
        easel.shadow(outline, color, soft.opacity * close.opacity, radius: soft.radius, x: soft.x, y: soft.y + close.radius)
        easel.shadow(outline, color, close.opacity, radius: close.radius, y: close.radius)
    }

    /// The sheet: its color from top to bottom, the curl it keeps from its roll, and its cut edge.
    private func paper(_ outline: CGPath, _ tone: (top: UInt32, bottom: UInt32), _ size: CGSize, curl: CGFloat, edge: CGFloat, _ easel: Easel, more: () -> Void) {
        let right = CGPoint(x: size.width, y: 0)
        easel.apart {
            easel.on.addPath(outline)
            easel.on.clip()
            asTall(size, easel) { easel.gradient([(0, tone.top, 1), (1, tone.bottom, 1)], from: .zero, to: CGPoint(x: 0, y: Self.tall)) }
            easel.shade(black: RollCurl.black, white: RollCurl.white, strength: curl, from: .zero, to: right)
            more()
        }
        easel.apart {
            easel.on.addPath(Easel.line(outline, 0.7))
            easel.on.clip()
            asTall(size, easel) {
                easel.shade(black: [(0, 0), (0.5, 0), (0.75, 0.10), (1, 0.22)], white: [(0, 0.75), (0.5, 0.15), (0.75, 0), (1, 0)], strength: edge,
                            from: .zero, to: CGPoint(x: size.width, y: Self.tall))
            }
        }
    }

    /// Draws something as it is on a ticket that's `tall`: its ends stay as they are, and what's between them is squeezed into
    /// the strip. (So it's right again once the strip is stretched.)
    private func asTall(_ size: CGSize, _ easel: Easel, _ draw: () -> Void) {
        let bands: [(from: ClosedRange<CGFloat>, to: ClosedRange<CGFloat>)] = [
            (0...Self.end, -20...Self.end),
            (Self.end...(Self.tall - Self.end), Self.end...(size.height - Self.end)),
            ((Self.tall - Self.end)...Self.tall, (size.height - Self.end)...(size.height + 20))
        ]
        for (i, band) in bands.enumerated() {
            easel.apart {
                easel.on.clip(to: CGRect(x: -20, y: band.to.lowerBound, width: size.width + 40, height: band.to.upperBound - band.to.lowerBound))
                switch i {
                case 1:
                    let squeeze = Self.strip / (Self.tall - Self.end * 2)
                    easel.on.translateBy(x: 0, y: Self.end)
                    easel.on.scaleBy(x: 1, y: squeeze)
                    easel.on.translateBy(x: 0, y: -Self.end)
                case 2:
                    easel.on.translateBy(x: 0, y: size.height - Self.tall)
                default:
                    break
                }
                draw()
            }
        }
    }
}

/// What a ticket is printed on: the ticket printer's paper, or the room's.
struct TicketPaper: View {
    var seed: Int = 0
    /// How wide it always is, if it is. (Then it doesn't have to be measured.)
    var wide: CGFloat?
    @Environment(\.railLook) private var look
    @Environment(\.roomLight) private var light
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale

    var body: some View {
        Group {
            if let wide { sheet(wide) } else { GeometryReader { geo in sheet(PaperPicture.near(geo.size.width)) } }
        }
        .accessibilityHidden(true)
    }

    private func sheet(_ width: CGFloat) -> some View {
        let air = PaperPicture.air
        let paper = PaperPicture(seed: seed, width: width, look: look, light: light, dark: scheme == .dark, scale: scale)
        // (You can click the paper, but not its shadow. The plain sheet under the picture is for windows you can see through,
        // like the ones on the desktop: there macOS sends a click on to whatever lies below, unless something is drawn that
        // can be clicked. Without it a click on bare paper, or on a box to tick, went to the desktop.)
        return Color(hex: paper.tone)
            .padding(PaperPicture.core)
            .contentShape(Rectangle())
            .overlay {
                if let picture = paper.image {
                    Image(decorative: picture, scale: scale)
                        .resizable(capInsets: PaperPicture.caps)
                        .padding(EdgeInsets(top: -air.top, leading: -air.leading, bottom: -air.bottom, trailing: -air.trailing))
                        .allowsHitTesting(false)
                }
            }
    }
}

// MARK: - Steel

enum SteelPicture {
    /// Around the ball, and around the rail, for their shadows.
    static let ballAir: CGFloat = 6
    static let railAir = EdgeInsets(top: 6, leading: 8, bottom: 11, trailing: 8)
    /// The ends of the rail, with the plates that hold it and their shadows. What's between them is stretched along it: steel
    /// that's brushed from left to right only gets longer strokes.
    static let end: CGFloat = 26
    static let caps = EdgeInsets(top: 0, leading: railAir.leading + end, bottom: 0, trailing: railAir.trailing + end)
    private static let long: CGFloat = 760

    private enum Name: Hashable {
        case ball(CGFloat)
        case rail(brackets: Bool, CGFloat)
    }

    static func ball(_ scale: CGFloat) -> CGImage? {
        Kept.shared.picture(Name.ball(scale)) {
            let d = RailBall.size
            let r = CGRect(x: 0, y: 0, width: d, height: d)
            let round = CGPath(ellipseIn: r, transform: nil)
            return Easel.picture(r.size, air: EdgeInsets(top: ballAir, leading: ballAir, bottom: ballAir, trailing: ballAir), scale: scale) { e in
                let cast = { (draw: () -> Void) in e.casting(0.38, radius: 1.2, x: 0.4, y: 1.3, draw) }
                cast {
                    e.on.addPath(round)
                    e.on.clip()
                    guard let steel = Easel.gradient([(0, 0xFFFFFF, 1), (0.28, 0xE3E8EC, 1), (0.55, 0x9AA3AB, 1), (0.8, 0x565E66, 1), (0.93, 0x363C42, 1), (1, 0x6D757D, 1)]) else { return }
                    let lamp = CGPoint(x: d * 0.34, y: d * 0.29)
                    e.on.drawRadialGradient(steel, startCenter: lamp, startRadius: 0, endCenter: lamp, endRadius: d * 0.725, options: .drawsAfterEndLocation)
                }
                // What it reflects: the dark counter below, a line of light under that, and the lamp.
                cast { e.fill(counter(d / 2), 0x1F2428, 0.45) }
                cast { e.fill(rim(d / 2), 0xFFFFFF, 0.55) }
                cast { e.fill(CGPath(ellipseIn: CGRect(x: d / 2 - 1.8 - 1.8, y: d / 2 - 2.5 - 1.2, width: 3.6, height: 2.4), transform: nil), 0xFFFFFF, 0.95) }
            }
        }
    }

    /// The counter in the lower half of a ball with this radius, and the line of light under it.
    private static func counter(_ q: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: q * 0.14, y: q * 1.22))
        p.addQuadCurve(to: CGPoint(x: q * 1.86, y: q * 1.22), control: CGPoint(x: q, y: q * 1.62))
        p.addQuadCurve(to: CGPoint(x: q, y: q * 1.93), control: CGPoint(x: q * 1.55, y: q * 1.9))
        p.addQuadCurve(to: CGPoint(x: q * 0.14, y: q * 1.22), control: CGPoint(x: q * 0.45, y: q * 1.9))
        p.closeSubpath()
        return p
    }

    private static func rim(_ q: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: q * 0.45, y: q * 1.7))
        p.addQuadCurve(to: CGPoint(x: q * 1.55, y: q * 1.7), control: CGPoint(x: q, y: q * 1.98))
        p.addQuadCurve(to: CGPoint(x: q * 0.45, y: q * 1.7), control: CGPoint(x: q, y: q * 1.84))
        p.closeSubpath()
        return p
    }

    static func rail(brackets: Bool, _ scale: CGFloat) -> CGImage? {
        Kept.shared.picture(Name.rail(brackets: brackets, scale)) {
            let tall = brackets ? SteelRail.plate : SteelRail.height
            return Easel.picture(CGSize(width: long, height: tall), air: railAir, scale: scale) { e in
                bar(CGRect(x: 0, y: (tall - SteelRail.height) / 2, width: long, height: SteelRail.height), e)
                if brackets {
                    plate(CGRect(x: 0, y: 0, width: 18, height: tall), turns: (18, 64), e)
                    plate(CGRect(x: long - 18, y: 0, width: 18, height: tall), turns: (41, 7), e)
                }
            }
        }
    }

    private static func bar(_ r: CGRect, _ e: Easel) {
        let shape = Easel.rounded(r, 3)
        let top = CGPoint(x: 0, y: r.minY), bottom = CGPoint(x: 0, y: r.maxY)
        let cast = { (draw: () -> Void) in e.casting(0.36, radius: 2.5, y: 2.5, draw) }
        cast {
            e.on.addPath(shape)
            e.on.clip()
            e.gradient(profile, from: top, to: bottom)
            // The face, above the groove: brushed, with the room reflected slowly along its length.
            e.on.clip(to: CGRect(x: r.minX, y: r.minY, width: r.width, height: 12))
            brushed(r, 0.75, e)
            e.shade(black: [(0, 0.14), (0.08, 0), (0.30, 0), (0.48, 0.09), (0.62, 0), (0.70, 0), (0.9, 0.07), (1, 0.16)],
                    white: [(0, 0), (0.08, 0.10), (0.22, 0.32), (0.30, 0.05), (0.48, 0), (0.62, 0.24), (0.70, 0.02), (0.9, 0)],
                    from: CGPoint(x: r.minX, y: 0), to: CGPoint(x: r.maxX, y: 0))
        }
        cast { edge(Easel.line(shape, 0.7), 0.45, from: top, to: bottom, e) }
    }

    /// From the top: a bright edge, a bevel, the brushed face, the groove, the lip.
    private static let profile: [Easel.Stop] = [
        (0, 0xFBFCFD, 1), (0.10, 0xEEF1F3, 1), (0.22, 0xC6CCD2, 1), (0.30, 0xAAB1B8, 1), (0.34, 0xD5DADE, 1), (0.52, 0xE6EAED, 1),
        (0.70, 0xB3BAC1, 1), (0.755, 0x868E96, 1), (0.76, 0x2C3136, 1), (0.86, 0x4A5158, 1), (0.90, 0x6B737A, 1), (0.905, 0xDFE3E7, 1), (1, 0x9AA2A9, 1)
    ]

    /// A small brushed plate with a screw at each end.
    private static func plate(_ r: CGRect, turns: (CGFloat, CGFloat), _ e: Easel) {
        let shape = Easel.rounded(r, 3.5)
        let top = CGPoint(x: 0, y: r.minY), bottom = CGPoint(x: 0, y: r.maxY)
        let cast = { (draw: () -> Void) in e.casting(0.32, radius: 2, y: 1.8, draw) }
        cast {
            e.on.addPath(shape)
            e.on.clip()
            e.gradient(SteelTone.plateStops, from: top, to: bottom)
            brushed(r, 0.7, e)
        }
        cast { edge(Easel.line(Easel.rounded(r.insetBy(dx: 0.4, dy: 0.4), 3.1), 0.8), 0.5, from: top, to: bottom, e) }
        cast { screw(CGPoint(x: r.midX, y: r.minY + 5.3), turn: turns.0, e) }
        cast { screw(CGPoint(x: r.midX, y: r.maxY - 5.3), turn: turns.1, e) }
    }

    private static func screw(_ p: CGPoint, turn: CGFloat, _ e: Easel) {
        let d: CGFloat = 4.6
        let head = Easel.circle(d, at: p)
        let corner = CGPoint(x: p.x - d / 2, y: p.y - d / 2)
        let cast = { (draw: () -> Void) in e.casting(0.35, radius: 0.5, y: 0.4, draw) }
        cast {
            e.on.addPath(head)
            e.on.clip()
            e.gradient([(0, 0xF4F6F8, 1), (0.5, 0xB4BBC2, 1), (1, 0x777F87, 1)],
                       from: CGPoint(x: corner.x + d * 0.2, y: corner.y), to: CGPoint(x: corner.x + d * 0.8, y: corner.y + d))
        }
        cast {
            // The cross cut into it.
            let arm = d * 0.35
            e.on.translateBy(x: p.x, y: p.y)
            e.on.rotate(by: turn * .pi / 180)
            e.on.move(to: CGPoint(x: -arm, y: 0))
            e.on.addLine(to: CGPoint(x: arm, y: 0))
            e.on.move(to: CGPoint(x: 0, y: -arm))
            e.on.addLine(to: CGPoint(x: 0, y: arm))
            e.on.setStrokeColor(Easel.color(0x2F353B))
            e.on.setLineWidth(d * 0.17)
            e.on.setLineCap(.round)
            e.on.strokePath()
        }
        e.apart {
            e.on.addPath(Easel.line(Easel.circle(d - 0.5, at: p), 0.5))
            e.on.clip()
            e.shade(black: [(0, 0), (1, 0.4)], white: [(0, 0.9), (1, 0)], from: corner, to: CGPoint(x: corner.x, y: corner.y + d))
        }
    }

    /// A beveled edge: bright on top, dark below. (SteelTone.edge)
    private static func edge(_ line: CGPath, _ dark: CGFloat, from a: CGPoint, to b: CGPoint, _ e: Easel) {
        e.apart {
            e.on.addPath(line)
            e.on.clip()
            e.shade(black: [(0, 0), (0.4, 0), (1, dark)], white: [(0, 0.95), (0.4, 0.25), (1, 0)], from: a, to: b)
        }
    }

    /// The fine lines of brushed steel, over whatever is there already. (BrushedOverlay)
    private static func brushed(_ r: CGRect, _ strength: CGFloat, _ e: Easel) {
        guard let steel = Grain.steel else { return }
        let w = CGFloat(steel.width) / 2, h = CGFloat(steel.height) / 2
        e.apart {
            e.on.setBlendMode(.overlay)
            e.on.setAlpha(strength)
            // (Pictures are drawn from the bottom up.)
            e.on.translateBy(x: 0, y: r.minY + h)
            e.on.scaleBy(x: 1, y: -1)
            for x in stride(from: r.minX, to: r.maxX, by: w) { e.on.draw(steel, in: CGRect(x: x, y: 0, width: w, height: h)) }
        }
    }
}

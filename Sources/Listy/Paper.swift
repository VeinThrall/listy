import SwiftUI
import AppKit

// Clean paper: sticky notes that curl and catch the light, kitchen tickets printed on white thermal paper,
// handwriting, a red pen, rubber stamps. The sheets are smooth, with no texture: only light and shadow shape them.
// Drawn with plain shapes (no Canvas: it crashed on Intel Macs before).

// MARK: - Ink and type

enum Ink {
    /// Felt-tip pen on a sticky note.
    static let pen = Color(hex: 0x23262E)
    /// Red pen: due dates, ticks and stamps.
    static let red = Color(hex: 0xC0392B)
    /// Blue ballpoint: your own notes on a ticket.
    static let blue = Color(hex: 0x23479B)
    /// A ticket printer's ink.
    static let print = Color(hex: 0x2D2B28)
    /// Rust orange: due soon.
    static let soon = Color(hex: 0xB0521C)
    /// Violet: no due date.
    static let violet = Color(hex: 0x5A3E97)
}

extension Font {
    /// Handwriting (Noteworthy, which comes with every Mac).
    static func hand(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Noteworthy-Bold" : "Noteworthy-Light", size: size)
    }

    /// What a kitchen ticket printer prints.
    static func receipt(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Lighter and darker shades of a paper color.
enum PaperTone {
    static func mix(_ c: UInt32, toward t: UInt32, _ f: Double) -> UInt32 {
        func part(_ v: UInt32, _ shift: UInt32) -> Double { Double((v >> shift) & 0xFF) }
        func blend(_ shift: UInt32) -> UInt32 {
            let a = part(c, shift), b = part(t, shift)
            return UInt32(max(0, min(255, (a + (b - a) * f).rounded())))
        }
        return (blend(16) << 16) | (blend(8) << 8) | blend(0)
    }

    /// The same color, richer: the shade a paper's own color falls into, never grey.
    static func deeper(_ c: UInt32, _ f: Double) -> UInt32 {
        func own(_ shift: UInt32) -> UInt32 {
            let v = Double((c >> shift) & 0xFF)
            return UInt32((v * v / 255 * 0.94).rounded())
        }
        return mix(c, toward: (own(16) << 16) | (own(8) << 8) | own(0), f)
    }

    static func lighter(_ c: UInt32, _ f: Double) -> UInt32 { mix(c, toward: 0xFFFFFF, f) }

    /// The same number every time for the same task, so its ticket number and torn edge never change.
    static func seed(_ text: String) -> Int {
        var h: UInt32 = 2_166_136_261
        for b in text.utf8 {
            h ^= UInt32(b)
            h = h &* 16_777_619
        }
        return Int(h & 0x7FFF_FFFF)
    }
}

// MARK: - Textures

/// Small pictures of real surfaces, worked out once when Listy opens: brushed steel, and the fine grain of molded
/// plastic. (Paper has none: it's clean.) The same numbers every time, so nothing ever flickers or changes.
enum Grain {
    /// Steel brushed from left to right. For overlaying on a grey (middle grey changes nothing).
    static let steel: CGImage? = brushed(width: 512, height: 64, seed: 0x0005_7EE1)
    /// The leathery grain of a plastic case, lit from the top left. For a soft light over its color.
    static let plastic: CGImage? = molded(size: 128, seed: 0x0009_1A57)

    /// Makes them ahead of time, away from the main thread, so the first rail never waits for its steel.
    static func warmUp() {
        Task.detached(priority: .userInitiated) { _ = (steel, plastic) }
    }

    /// Repeatable random numbers.
    struct Dice {
        var state: UInt32
        mutating func next() -> UInt32 {
            state = state &* 1_664_525 &+ 1_013_904_223
            return state
        }
        /// 0 up to 1.
        mutating func unit() -> Float { Float(next() >> 8) / 16_777_216 }
    }

    /// Soft noise that repeats at the edges: random numbers on a grid `cell` pixels apart, blended into each other.
    /// Adds `amount` of it (half up, half down) to `out`.
    static func addClouds(_ out: inout [Float], width: Int, height: Int, cell: Int, amount: Float, dice: inout Dice) {
        let gx = width / cell, gy = height / cell
        var grid = [Float](repeating: 0, count: gx * gy)
        for i in grid.indices { grid[i] = dice.unit() }
        // How far each column is between two grid points, eased.
        var part = [Float](repeating: 0, count: width)
        for x in 0..<width {
            let t = Float(x % cell) / Float(cell)
            part[x] = t * t * (3 - 2 * t)
        }
        for y in 0..<height {
            let ty0 = Float(y % cell) / Float(cell)
            let ty = ty0 * ty0 * (3 - 2 * ty0)
            let top = (y / cell) % gy * gx, bottom = (y / cell + 1) % gy * gx
            for x in 0..<width {
                let a = (x / cell) % gx, b = (x / cell + 1) % gx
                let tx = part[x]
                let up = grid[top + a] + (grid[top + b] - grid[top + a]) * tx
                let down = grid[bottom + a] + (grid[bottom + b] - grid[bottom + a]) * tx
                out[y * width + x] += amount * (up + (down - up) * ty - 0.5)
            }
        }
    }

    static func brushed(width: Int, height: Int, seed: UInt32) -> CGImage? {
        var dice = Dice(state: seed)
        var lines = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let base = (dice.unit() - 0.5) * 0.5
            for x in 0..<width { lines[y * width + x] = base }
            // Each scratch gets lighter and darker along its length.
            for (cell, amount) in [(128, Float(0.5)), (32, Float(0.3))] {
                let count = width / cell
                var grid = [Float](repeating: 0, count: count)
                for i in 0..<count { grid[i] = dice.unit() - 0.5 }
                for x in 0..<width {
                    let t0 = Float(x % cell) / Float(cell)
                    let t = t0 * t0 * (3 - 2 * t0)
                    let a = grid[(x / cell) % count], b = grid[(x / cell + 1) % count]
                    lines[y * width + x] += amount * (a + (b - a) * t)
                }
            }
        }
        // Neighbouring scratches run into each other a little.
        var v = [Float](repeating: 0.5, count: width * height)
        for y in 0..<height {
            let up = (y + height - 1) % height, down = (y + 1) % height
            for x in 0..<width {
                let mixed = (lines[up * width + x] + 2 * lines[y * width + x] + lines[down * width + x]) / 4
                v[y * width + x] += mixed * 0.62
            }
        }
        return picture(v, width: width, height: height)
    }

    static func molded(size n: Int, seed: UInt32) -> CGImage? {
        var dice = Dice(state: seed)
        var f = [Float](repeating: 0, count: n * n)
        addClouds(&f, width: n, height: n, cell: 4, amount: 0.6, dice: &dice)
        addClouds(&f, width: n, height: n, cell: 2, amount: 0.4, dice: &dice)
        // Lit from the top left: a bump is light on that side and dark on the other.
        var v = [Float](repeating: 0.5, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let behind = f[((y + n - 1) % n) * n + (x + n - 1) % n]
                v[y * n + x] += (f[y * n + x] - behind) * 0.55
            }
        }
        return picture(v, width: n, height: n)
    }

    /// A grey picture from numbers between 0 (black) and 1 (white).
    static func picture(_ v: [Float], width: Int, height: Int) -> CGImage? {
        let bytes = v.map { UInt8(max(0, min(255, $0 * 255))) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// One of the textures, laid over whatever is under it.
struct TextureOverlay: View {
    let tile: CGImage?
    let blend: BlendMode
    let strength: Double

    var body: some View {
        if let tile {
            Image(decorative: tile, scale: 2)
                .resizable(resizingMode: .tile)
                .blendMode(blend)
                .opacity(strength)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The fine lines of brushed steel.
struct BrushedOverlay: View {
    var strength: Double = 0.7

    var body: some View { TextureOverlay(tile: Grain.steel, blend: .overlay, strength: strength) }
}

/// The grain of a molded plastic case.
struct MoldedOverlay: View {
    var strength: Double = 0.3

    var body: some View { TextureOverlay(tile: Grain.plastic, blend: .softLight, strength: strength) }
}

// MARK: - Sticky note paper

/// A sticky note's outline: square, its sides drawing in a hair towards the bottom, where the paper curls up and its
/// two corners lift. In your hand it bends (Carry.swift).
struct PostItShape: Shape {
    var bend: PaperBend? = nil

    /// Points around a flat note of this size, from the top-left corner, clockwise.
    static func outline(_ w: CGFloat, _ h: CGFloat) -> [CGPoint] {
        func curve(_ a: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ b: CGPoint, _ n: Int) -> [CGPoint] {
            (1...n).map { i in
                let t = CGFloat(i) / CGFloat(n), u = 1 - t
                let ka = u * u * u, k1 = 3 * u * u * t, k2 = 3 * u * t * t, kb = t * t * t
                return CGPoint(x: ka * a.x + k1 * c1.x + k2 * c2.x + kb * b.x, y: ka * a.y + k1 * c1.y + k2 * c2.y + kb * b.y)
            }
        }
        func soft(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ n: Int) -> [CGPoint] {
            curve(a, CGPoint(x: a.x + (c.x - a.x) * 2 / 3, y: a.y + (c.y - a.y) * 2 / 3),
                  CGPoint(x: b.x + (c.x - b.x) * 2 / 3, y: b.y + (c.y - b.y) * 2 / 3), b, n)
        }
        let topLeft = CGPoint(x: 0, y: 0), topRight = CGPoint(x: w, y: 0)
        let right = CGPoint(x: w - 2.6, y: h - 3.2), middle = CGPoint(x: w * 0.5, y: h + 0.4), left = CGPoint(x: 2.2, y: h - 2.2)
        var p: [CGPoint] = [topLeft, topRight]
        p += curve(topRight, CGPoint(x: w, y: h * 0.55), CGPoint(x: w - 0.4, y: h * 0.8), right, 12)
        p += soft(right, CGPoint(x: w * 0.62, y: h + 2.2), middle, 8)
        p += soft(middle, CGPoint(x: w * 0.3, y: h - 1.6), left, 8)
        p += curve(left, CGPoint(x: 0.4, y: h * 0.8), CGPoint(x: 0, y: h * 0.55), topLeft, 12)
        return p
    }

    func path(in r: CGRect) -> Path {
        var path = Path()
        guard r.width > 1, r.height > 1 else { return path }
        var points = Self.outline(r.width, r.height)
        if let bend, !bend.isFlat {
            // The top edge bends too, so it needs points of its own.
            points.insert(contentsOf: (1..<6).map { CGPoint(x: r.width * CGFloat($0) / 6, y: 0) }, at: 1)
            points = points.map { bend.point(x: $0.x, y: $0.y) }
        }
        path.addLines(points.map { CGPoint(x: r.minX + $0.x, y: r.minY + $0.y) })
        path.closeSubpath()
        return path
    }
}

/// The edge of a sheet of paper: light where it faces the lamp, dark where it doesn't.
struct CutEdge<S: Shape>: View {
    let shape: S
    var strength: Double = 1

    var body: some View {
        shape.stroke(LinearGradient(stops: [
            .init(color: Color.white.opacity(0.75 * strength), location: 0),
            .init(color: Color.white.opacity(0.15 * strength), location: 0.5),
            .init(color: Color.black.opacity(0.10 * strength), location: 0.75),
            .init(color: Color.black.opacity(0.22 * strength), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7)
    }
}

/// The shadow under a note's two lifted corners: wide at the corners, thin in the middle.
struct LiftedCorners: Shape {
    var drop: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 10, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 10, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 3, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + 3, y: r.maxY), control: CGPoint(x: r.midX, y: r.maxY - drop))
        p.closeSubpath()
        return p
    }
}

/// Sticky note paper: flat where the glue holds it, a soft crease where the paper leaves the wall, and a curl along
/// the bottom that catches the light, with a shadow that's deepest under the two lifted corners. In your hand it
/// bends, and everything on it bends with it.
struct PostItPaper: View {
    let color: UInt32
    var lifted: Bool = false
    @Environment(\.sheetBend) private var bend
    @Environment(\.sheetScrunched) private var scrunched

    /// How far past its own edges the paper's surface is drawn while it's bent, so a bent edge is never bare.
    private static let reach: CGFloat = 120

    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            let shape = PostItShape(bend: bend)
            ZStack(alignment: .topLeading) {
                shadows(shape, w: w, h: h)
                ZStack(alignment: .topLeading) {
                    surface(w: w, h: h)
                    crease(w: w, h: h)
                    curl(w: w, h: h)
                    corners(w: w, h: h)
                }
                .frame(width: w, height: h, alignment: .topLeading)
                .clipShape(shape)
                .compositingGroup()
                CutEdge(shape: shape)
            }
            .frame(width: w, height: h)
        }
        .opacity(scrunched ? 0 : 1)
        .accessibilityHidden(true)
    }

    // MARK: Its parts

    @ViewBuilder private func shadows(_ shape: PostItShape, w: CGFloat, h: CGFloat) -> some View {
        if lifted {
            shape.fill(Color.black.opacity(0.24)).blur(radius: 13).offset(x: 4, y: 20)
            LiftedCorners(drop: 14).fill(Color.black.opacity(0.18))
                .blur(radius: 8)
                .onSheet(x: 0, y: h - 26, width: w, height: 42)
        } else {
            shape.fill(Color.black.opacity(0.2)).blur(radius: 2.5).offset(y: 1.5)
            LiftedCorners(drop: 11).fill(Color.black.opacity(0.4))
                .blur(radius: 4.5)
                .onSheet(x: 0, y: h - 26, width: w, height: 34)
        }
    }

    /// The paper itself: its own clear color, a touch deeper where it starts to curl.
    private func surface(w: CGFloat, h: CGFloat) -> some View {
        let m: CGFloat = (bend?.isFlat ?? true) ? 0 : Self.reach
        let top = UnitPoint(x: 0.5, y: m / (h + m * 2)), bottom = UnitPoint(x: 0.5, y: 1 - m / (h + m * 2))
        let base: [Gradient.Stop] = [
            .init(color: Color(hex: PaperTone.lighter(color, 0.1)), location: 0),
            .init(color: Color(hex: color), location: 0.18),
            .init(color: Color(hex: PaperTone.lighter(color, 0.14)), location: 0.21),
            .init(color: Color(hex: color), location: 0.55),
            .init(color: Color(hex: PaperTone.deeper(color, 0.12)), location: 0.86),
            .init(color: Color(hex: PaperTone.deeper(color, 0.05)), location: 0.94),
            .init(color: Color(hex: PaperTone.lighter(color, 0.25)), location: 1)
        ]
        let light: [Gradient.Stop] = [
            .init(color: Color.white.opacity(0.24), location: 0),
            .init(color: Color.white.opacity(0), location: 0.5),
            .init(color: Color.black.opacity(0), location: 0.75),
            .init(color: Color.black.opacity(0.012), location: 1)
        ]
        return ZStack {
            Rectangle().fill(LinearGradient(stops: base, startPoint: top, endPoint: bottom))
            Rectangle().fill(LinearGradient(stops: light, startPoint: UnitPoint(x: m / (w + m * 2), y: top.y), endPoint: UnitPoint(x: 1 - m / (w + m * 2), y: bottom.y)))
        }
        .onSheet(x: -m, y: -m, width: w + m * 2, height: h + m * 2)
    }

    /// Where the glue strip ends and the paper starts to lift.
    private func crease(w: CGFloat, h: CGFloat) -> some View {
        Rectangle()
            .fill(LinearGradient(stops: [
                .init(color: Color.black.opacity(0), location: 0),
                .init(color: Color.black.opacity(0.02), location: 0.38),
                .init(color: Color.white.opacity(0.16), location: 0.46),
                .init(color: Color.white.opacity(0.06), location: 0.7),
                .init(color: Color.white.opacity(0), location: 1)
            ], startPoint: .top, endPoint: .bottom))
            .onSheet(x: -20, y: h * 0.185 - 5, width: w + 40, height: 14)
    }

    /// The bottom edge, turned up into the light.
    private func curl(w: CGFloat, h: CGFloat) -> some View {
        Rectangle()
            .fill(LinearGradient(stops: [
                .init(color: Color.black.opacity(0), location: 0),
                .init(color: Color.black.opacity(0.01), location: 0.6),
                .init(color: Color.white.opacity(0.06), location: 0.86),
                .init(color: Color.white.opacity(0.3), location: 1)
            ], startPoint: .top, endPoint: .bottom))
            .onSheet(x: -20, y: h * 0.72, width: w + 40, height: h * 0.28 + 4)
    }

    /// The two bottom corners, the right one lifted the most.
    @ViewBuilder private func corners(w: CGFloat, h: CGFloat) -> some View {
        let right: CGFloat = min(62, w * 0.36), left: CGFloat = min(44, w * 0.26)
        Rectangle()
            .fill(RadialGradient(stops: [
                .init(color: Color.white.opacity(0.42), location: 0),
                .init(color: Color.white.opacity(0.13), location: 0.32),
                .init(color: Color.black.opacity(0.018), location: 0.62),
                .init(color: Color.black.opacity(0), location: 1)
            ], center: UnitPoint(x: 0.97, y: 0.97), startRadius: 0, endRadius: right))
            .onSheet(x: w - right, y: h - right, width: right + 4, height: right + 4)
        Rectangle()
            .fill(RadialGradient(stops: [
                .init(color: Color.white.opacity(0.28), location: 0),
                .init(color: Color.white.opacity(0.07), location: 0.4),
                .init(color: Color.black.opacity(0.015), location: 0.7),
                .init(color: Color.black.opacity(0), location: 1)
            ], center: UnitPoint(x: 0.04, y: 0.96), startRadius: 0, endRadius: left))
            .onSheet(x: -4, y: h - left, width: left + 4, height: left + 4)
    }
}

extension View {
    /// Part of a sheet of paper, at its place on it (measured from the sheet's top-left corner). It rides along when
    /// the sheet bends.
    func onSheet(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        frame(width: width, height: height)
            .ridesOnSheet()
            .position(x: x + width / 2, y: y + height / 2)
    }
}

/// A sheet tipped back from its top edge, seen from the front: all you see is that it gets shorter. (Drawn flat on
/// purpose. While a window opens nothing in it has a size yet, and a 3D turn would divide by that: macOS 27 then stops
/// the app, because the buttons on the paper would be nowhere.)
enum Tipped {
    static func height(_ degrees: Double) -> CGFloat { CGFloat(cos(degrees * .pi / 180)) }
}

/// Classic sticky-note colors, a little muted, like real paper under room light.
enum PostIt {
    static let canary: UInt32 = 0xFCF0A0
    static let pink: UInt32 = 0xF8D3DC
    static let blue: UInt32 = 0xCFE3F4
    static let green: UInt32 = 0xD5ECC7
    static let orange: UInt32 = 0xFAD8B6
    static let lilac: UInt32 = 0xE3DAF3
    static let all: [UInt32] = [canary, pink, blue, green, orange, lilac]

    /// A station's color as a real sticky-note color: the classic pad color nearest its hue, so a pale pink
    /// station is a pink sticky note and a blue one is blue. White or grey stations get canary yellow.
    static func paper(for station: UInt32) -> UInt32 {
        let (hue, saturation) = hueAndSaturation(station)
        if saturation < 0.045 { return canary }
        let pads: [(color: UInt32, hue: Double)] = [(canary, 52), (orange, 30), (pink, 345), (lilac, 262), (blue, 207), (green, 97)]
        func apart(_ a: Double, _ b: Double) -> Double {
            let d = abs(a - b).truncatingRemainder(dividingBy: 360)
            return min(d, 360 - d)
        }
        return pads.min { apart($0.hue, hue) < apart($1.hue, hue) }?.color ?? canary
    }

    /// Hue in degrees (0–360) and saturation (0–1) of an 0xRRGGBB color.
    static func hueAndSaturation(_ c: UInt32) -> (Double, Double) {
        let r = Double((c >> 16) & 0xFF) / 255, g = Double((c >> 8) & 0xFF) / 255, b = Double(c & 0xFF) / 255
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        let saturation = hi == 0 ? 0 : d / hi
        guard d > 0 else { return (0, saturation) }
        var hue: Double
        if hi == r {
            hue = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6)
        } else if hi == g {
            hue = 60 * ((b - r) / d + 2)
        } else {
            hue = 60 * ((r - g) / d + 4)
        }
        if hue < 0 { hue += 360 }
        return (hue, saturation)
    }
}

// MARK: - Ticket paper

/// A kitchen ticket: cut straight at the top, torn unevenly at the bottom. It can be bent.
struct ReceiptShape: Shape {
    var seed: Int = 0
    var tooth: CGFloat = 4
    var bend: PaperBend? = nil

    func path(in r: CGRect) -> Path {
        var p = Path()
        guard r.width > 1, r.height > 1 else { return p }
        let bent: PaperBend? = (bend?.isFlat ?? true) ? nil : bend
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            guard let bent else { return CGPoint(x: x, y: y) }
            let q = bent.point(x: x - r.minX, y: y - r.minY)
            return CGPoint(x: r.minX + q.x, y: r.minY + q.y)
        }
        /// A long side: straight when it's flat, and in short pieces when it's bent.
        func side(_ x: CGFloat, from a: CGFloat, to b: CGFloat) {
            let pieces = bent == nil ? 1 : 12
            for i in 1...pieces { p.addLine(to: at(x, a + (b - a) * CGFloat(i) / CGFloat(pieces))) }
        }
        let bottom = r.maxY - tooth * 1.4
        p.move(to: at(r.minX, r.minY))
        p.addLine(to: at(r.maxX, r.minY))
        side(r.maxX, from: r.minY, to: bottom)
        let n = max(3, Int(r.width / 7))
        let step = r.width / CGFloat(n)
        var s = UInt32(truncatingIfNeeded: seed) &* 2_654_435_761
        var x = r.maxX
        for i in 0..<n {
            s = s &* 1_664_525 &+ 1_013_904_223
            let depth: CGFloat = tooth * (0.5 + CGFloat(s >> 24) / 255 * 0.9)
            let lean: CGFloat = 0.3 + CGFloat((s >> 16) & 0xFF) / 255 * 0.4
            p.addLine(to: at(x - step * lean, min(r.maxY, bottom + depth)))
            x -= step
            p.addLine(to: at(max(r.minX, x), bottom + (i % 3 == 0 ? 0.8 : 0)))
        }
        side(r.minX, from: bottom, to: r.minY)
        p.closeSubpath()
        return p
    }
}

/// The curl thermal paper keeps from its roll: rounded towards you, so light runs down the middle and both edges turn
/// away into shade.
enum RollCurl {
    static let shade = LinearGradient(stops: [
        .init(color: Color.black.opacity(0.05), location: 0),
        .init(color: Color.black.opacity(0.012), location: 0.06),
        .init(color: Color.white.opacity(0.2), location: 0.3),
        .init(color: Color.white.opacity(0), location: 0.62),
        .init(color: Color.black.opacity(0.01), location: 0.93),
        .init(color: Color.black.opacity(0.04), location: 1)
    ], startPoint: .leading, endPoint: .trailing)
    /// The same in two layers, a black one and a white one. (PaperPicture)
    static let black: [(CGFloat, CGFloat)] = [(0, 0.05), (0.06, 0.012), (0.3, 0), (0.62, 0), (0.93, 0.01), (1, 0.04)]
    static let white: [(CGFloat, CGFloat)] = [(0, 0), (0.06, 0), (0.3, 0.2), (0.62, 0), (1, 0)]
}

/// Thermal paper, fresh from the receipt printer: clean white, with the slight curl it keeps from the roll, hanging a few
/// millimetres off the wall. It can bend. (Tickets are on the same paper, but they hang still: PaperPicture.)
struct ReceiptPaper: View {
    var seed: Int = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.sheetBend) private var bend
    @Environment(\.sheetScrunched) private var scrunched

    /// The paper's white, top and bottom (a hair softer in Dark Mode).
    nonisolated static func tones(dark: Bool) -> (top: UInt32, bottom: UInt32) {
        dark ? (0xFDFDFC, 0xF7F7F5) : (0xFFFFFF, 0xFAFAF8)
    }

    var body: some View {
        let tone = Self.tones(dark: scheme == .dark)
        let shape = ReceiptShape(seed: seed, bend: bend)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: tone.top), Color(hex: tone.bottom)], startPoint: .top, endPoint: .bottom))
            shape.fill(RollCurl.shade)
            // Where it tucks under the rail, or came off the roll.
            shape.fill(LinearGradient(stops: [
                .init(color: Color.black.opacity(0.06), location: 0),
                .init(color: Color.black.opacity(0), location: 0.06)
            ], startPoint: .top, endPoint: .bottom))
            CutEdge(shape: shape, strength: 0.8)
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.13), radius: 0.6, y: 0.6)
        .shadow(color: Color.black.opacity(0.13), radius: 9, x: 2, y: 6)
        .opacity(scrunched ? 0 : 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Pen marks

/// A box drawn by hand: no two sides quite straight.
struct HandBox: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 1.2, y: r.minY + 1.8))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 0.6, y: r.minY + 0.8), control: CGPoint(x: r.midX, y: r.minY - 0.6))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 1.4, y: r.maxY - 0.6), control: CGPoint(x: r.maxX + 0.9, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.minX + 0.4, y: r.maxY - 1.4), control: CGPoint(x: r.midX, y: r.maxY + 0.7))
        p.addQuadCurve(to: CGPoint(x: r.minX + 1.6, y: r.minY + 0.4), control: CGPoint(x: r.minX - 0.7, y: r.midY))
        return p
    }
}

/// A quick tick, the kind a teacher makes in red pen.
struct HandTick: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.1, y: r.minY + r.height * 0.5))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.42, y: r.maxY - r.height * 0.06),
                       control: CGPoint(x: r.minX + r.width * 0.28, y: r.minY + r.height * 0.72))
        p.addQuadCurve(to: CGPoint(x: r.maxX + r.width * 0.16, y: r.minY - r.height * 0.22),
                       control: CGPoint(x: r.minX + r.width * 0.56, y: r.minY + r.height * 0.28))
        return p
    }
}

/// A wavy pen underline.
struct Squiggle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + 1))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.midY - 0.5),
                   control1: CGPoint(x: r.minX + r.width * 0.3, y: r.minY - 1),
                   control2: CGPoint(x: r.minX + r.width * 0.66, y: r.maxY + 1))
        return p
    }
}

/// A highlighter swipe behind a word: a little wider at one end, not quite straight.
struct HighlighterShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 1, y: r.minY + 2))
        p.addLine(to: CGPoint(x: r.maxX - 0.5, y: r.minY + 0.5))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 1.5, y: r.maxY - 0.5), control: CGPoint(x: r.maxX + 1.5, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + 0.5, y: r.maxY - 1.2))
        p.addQuadCurve(to: CGPoint(x: r.minX + 1, y: r.minY + 2), control: CGPoint(x: r.minX - 1.2, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// A dashed line, the way a ticket printer separates sections.
struct DashedRule: View {
    var color: Color = Ink.print

    var body: some View {
        Line()
            .stroke(color.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [3, 2.6]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A rubber stamp: RUSH, LATE, DONE.
struct RubberStamp: View {
    let text: String
    var color: Color = Ink.red
    var angle: Double = -9
    var size: CGFloat = 10

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .black, design: .rounded))
            .tracking(1.4)
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(color, lineWidth: 1.5))
            .opacity(0.78)
            .rotationEffect(.degrees(angle))
            .accessibilityHidden(true)
    }
}

/// A box you tick with a pen. Ticking draws the mark, then does the action.
struct HandCheckButton: View {
    var ink: Color = Ink.pen
    var tickInk: Color = Ink.red
    var size: CGFloat = 20
    let help: String
    let action: () -> Void
    @State private var ticked = false
    /// How often it's been ticked.
    @State private var times = 0
    @State private var hovering = false
    @Environment(\.onFire) private var onFire
    /// The line of a list it's on: ticked there, it's crossed out until you've stopped ticking.
    @Environment(\.tickLine) private var line

    var body: some View {
        let drawn = ticked || onFire || line?.crossed == true
        Button {
            Demo.at("box pressed, drawn \(drawn) \(line?.key ?? "")")
            if line?.takeBack() == true { ticked = false }
            guard !drawn else { return }
            withAnimation(.easeOut(duration: 0.22)) { ticked = true }
            times += 1
            let this = times
            // (You may be pressing the next box by then.)
            runAfter(0.28) { whenLetGo { action() } }
            // (Still here after that, it wasn't done after all: it can be ticked again.)
            runAfter(2.5) { if times == this { ticked = false } }
        } label: {
            ZStack {
                HandBox()
                    .stroke(ink.opacity(hovering ? 0.95 : 0.6), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                // The tick that's waiting to be drawn: faint, so you can see it's a check mark, and red when you point at it.
                HandTick()
                    .stroke((hovering ? tickInk : ink).opacity(drawn ? 0 : (hovering ? 0.55 : 0.2)),
                            style: StrokeStyle(lineWidth: max(1.8, size * 0.12), lineCap: .round, lineJoin: .round))
                HandTick()
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(tickInk, style: StrokeStyle(lineWidth: max(2.2, size * 0.14), lineCap: .round, lineJoin: .round))
            }
            .frame(width: size, height: size)
            .padding(6)
            .background(HighlighterShape().fill(Color(hex: 0xFFE45C).opacity(hovering ? 0.5 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in
            withAnimation(.easeOut(duration: 0.12)) { hovering = h }
            line?.point(h)
        }
        .instantName(help)
        // Taken back while its paper was still on its way out: SwiftUI keeps the same box for it, so the tick comes off.
        .onReceive(NotificationCenter.default.publisher(for: .listyTaskUnfinished)) { _ in ticked = false }
    }
}

// MARK: - Paper coming out of a printer

/// A window onto a view that opens across (as a print head lays down a line) or down (as paper feeds out).
/// Fully open, it covers well past the view's edges, so shadows aren't cut.
struct RevealShape: Shape {
    var progress: CGFloat
    var across: Bool = true

    func path(in r: CGRect) -> Path {
        let out: CGFloat = 80
        if progress >= 1 { return Path(r.insetBy(dx: -out, dy: -out)) }
        let p = max(0, progress)
        if across {
            return Path(CGRect(x: r.minX - out, y: r.minY - out, width: out + r.width * p, height: r.height + out * 2))
        }
        return Path(CGRect(x: r.minX - out, y: r.minY - out, width: r.width + out * 2, height: out + r.height * p))
    }
}

/// A line printing: the ink goes down left to right and darkens as the thermal paper develops.
struct PrintReveal: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(0.45 + 0.55 * Double(max(0, min(1, progress))))
            .mask(RevealShape(progress: progress, across: true))
    }
}

/// A ticket feeding out of the printer: it slides down from the top as it's revealed.
struct FeedIn: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .mask(RevealShape(progress: progress, across: false))
            .offset(y: (min(1, progress) - 1) * 14)
    }
}

extension AnyTransition {
    /// A new ticket prints onto the rail; one that leaves fades.
    static var feedIn: AnyTransition {
        .asymmetric(insertion: .modifier(active: FeedIn(progress: 0), identity: FeedIn(progress: 1)), removal: .opacity)
    }
}

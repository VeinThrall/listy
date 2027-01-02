import SwiftUI
import AppKit
import CoreText
import ImageIO

// Whole rooms to hang your tasks in: a corner café, a green kitchen, a pastry case and an evening café. A room brings its
// wall, its rail and what stands beside it, its paper, its letters and its colors. The pictures were painted once and are
// only shown (Support/Rooms), so nothing is drawn while you look at them.

// MARK: - What a room is made of

/// Two quiet colors and one loud one. The loud one is only for what you press and for what can't wait.
/// (Colors come in pairs: for Light and for Dark Mode.)
struct Room {
    /// Where done tickets go: onto a spike, into a jar as beans, into a box as pastries, or onto a card as stamps.
    enum Done { case spike, jar, box, card }
    /// The line between the parts of a ticket.
    enum Rule { case line, dashes, hair }

    let look: RailLook
    /// It's evening there, so it's dark whatever you picked under Appearance.
    var night = false

    /// Buttons and what's picked, and the words on them.
    let loud: (UInt32, UInt32)
    var onLoud: (UInt32, UInt32) = (0xFFFFFF, 0xFFFFFF)
    /// Words and symbols in the room's own dark color, a second one beside it, and small print.
    let ink: (UInt32, UInt32)
    let second: (UInt32, UInt32)
    let quiet: (UInt32, UInt32)
    /// Behind a sheet, and its cards.
    let page: (UInt32, UInt32)
    let card: (UInt32, UInt32)
    /// What the glass and the cards in front of the wall are tinted with.
    let glass: (UInt32, UInt32)
    /// The wall's own color, while its picture is on its way.
    let wall: UInt32

    /// A ticket's paper (its top and its bottom), what's printed on it, and the pen for what can't wait.
    let paper: (UInt32, UInt32)
    let print: UInt32
    let pen: UInt32
    /// The pen's color on a dark card.
    let penAtNight: UInt32
    var torn = true
    let rule: Rule
    let letters: Letters

    /// How far under the top of the bar tickets hang from: on the Tasks page and on the desktop.
    let line: CGFloat
    let deskLine: CGFloat
    /// Room over each rail for what stands on it.
    let above: CGFloat
    /// How far the rail itself reaches over the top of its bar.
    let over: CGFloat
    /// Where a ticket is held, along its top edge.
    let clips: [CGFloat]
    /// A pastry for each kind of task stands over its ticket.
    var treats = false
    /// How far up a name plate sits on the rail.
    let plate: CGFloat
    /// Where it starts: before the first ticket's only clip, or after the first of two. (The spike's rail has a face for it.)
    @MainActor var plateStart: CGFloat {
        if done == .spike { return 52 }
        return Space.page + (clips.count > 1 ? clips[0] * TicketView.width + 11 : 4)
    }

    let done: Done
    /// How high over the bottom of the window a done ticket goes in, and how high what holds them stands.
    var open: CGFloat = 0
    var tall: CGFloat = 0

    /// Letters that go with a room, and how much bigger than the ticket printer's they're set to read as easily.
    struct Letters {
        let regular: String
        let strong: String
        let grow: CGFloat
        /// Whether big titles are set in them too.
        var titles = true

        func font(_ size: CGFloat, strong heavy: Bool = false) -> Font {
            _ = RoomArt.lettersReady
            return .custom(heavy ? strong : regular, fixedSize: size * grow)
        }
    }
}

extension Room {
    /// Birch and brass in the morning light, green order slips and one blue coffee pot.
    static let cafe = Room(
        look: .cafe,
        loud: (0x2C4FD0, 0x4A67DE), ink: (0x1D4634, 0x9FD2B6), second: (0x794D1B, 0xDDB37C), quiet: (0x4F5C55, 0xBDB7AA),
        page: (0xF6F0E4, 0x1B1A16), card: (0xFFFDF8, 0x26241E), glass: (0xFFFFFF, 0x1C1812), wall: 0xEEE3D0,
        paper: (0xEAF5E1, 0xE1EED6), print: 0x17382A, pen: 0x2545BD, penAtNight: 0xA9B8FF, rule: .line,
        letters: Letters(regular: "BricolageGrotesque-Regular", strong: "BricolageGrotesque-SemiBold", grow: 1.06),
        line: 8.3, deskLine: 8.4, above: 14, over: 21, clips: [0.5], plate: -19, done: .jar, open: 150, tall: 152
    )

    /// Green tiles and a steel rail with marbles in it, the spike, a bell and a red timer.
    static let tiles = Room(
        look: .tiles,
        loud: (0xC62818, 0xCF3B2A), ink: (0x1F4A38, 0x9CD0B7), second: (0x6B5411, 0xD9B95E), quiet: (0x4E5B54, 0xA9B5AF),
        page: (0xEDF3EF, 0x141A17), card: (0xFFFFFF, 0x1E2622), glass: (0xFFFFFF, 0x121A16), wall: 0x82A993,
        paper: (0xFEFFFE, 0xF6F8F6), print: 0x1B1D1F, pen: 0xAE1E10, penAtNight: 0xFF8E7C, rule: .dashes,
        letters: Letters(regular: "DMMono-Regular", strong: "DMMono-Medium", grow: 1, titles: false),
        line: 8.3, deskLine: 8.4, above: 12, over: 21.5, clips: [0.25, 0.75], plate: -15.6, done: .spike
    )

    /// A pink wall, a glass shelf, a pastry for every kind of task and a box to take the finished ones away.
    static let pastry = Room(
        look: .pastry,
        loud: (0xB5122B, 0xCC2F47), ink: (0x5B0F1C, 0xF5AFB6), second: (0x8A4B14, 0xE8B27C), quiet: (0x6B4C51, 0xC2ADB0),
        page: (0xFBEDE9, 0x1E1416), card: (0xFFFBF9, 0x2A1C1F), glass: (0xFFFFFF, 0x201214), wall: 0xF0AEA6,
        paper: (0xFFFCF9, 0xFFF6F0), print: 0x5B0F1C, pen: 0xA50F27, penAtNight: 0xFF9AA8, torn: false, rule: .hair,
        letters: Letters(regular: "Fraunces-Regular", strong: "Fraunces-SemiBold", grow: 1.08),
        line: 14.5, deskLine: 12.1, above: 66, over: 7, clips: [0.18, 0.82], treats: true, plate: -5, done: .box, open: 82, tall: 154
    )

    /// Walnut and brass by lamplight, and a coffee card that gets a stamp for every task.
    static let evening = Room(
        look: .evening, night: true,
        loud: (0xA8402A, 0xFFB29B), onLoud: (0xFFFFFF, 0x341307), ink: (0x5A3416, 0xFFD9B0), second: (0x7D6215, 0xE2BE7A), quiet: (0x6B5441, 0xD2BAA3),
        page: (0xF3E7D3, 0x1E120A), card: (0xFFF8EC, 0x2B1B10), glass: (0xFFFFFF, 0x2A160A), wall: 0x2A170C,
        paper: (0xF9ECD0, 0xF2E1BF), print: 0x2F1809, pen: 0x992311, penAtNight: 0xFFB29B, rule: .hair,
        letters: Letters(regular: "Jost-Regular", strong: "Jost-SemiBold", grow: 1.12),
        line: 5.2, deskLine: 6.5, above: 8, over: 15.5, clips: [0.2, 0.8], plate: -16, done: .card, open: 110, tall: 150
    )

    /// The glass of a pane: as clear as it can be with every word on it still easy to read, wherever it stands on the wall.
    /// (testEveryWordCanBeReadThroughTheGlass)
    static let clear: (Double, Double) = (0.64, 0.72)
    var cardFill: Color { Color.adaptive(glass, opacity: Self.clear) }
}

extension Config {
    /// The look that's on. A room needs a rail somewhere to hang in it: with sticky notes only, the one on Today is steel.
    var lookNow: RailLook { railLook.room == nil || hasRail ? railLook : .kitchen }

    /// The room that's on.
    var room: Room? { lookNow.room }

    /// Light or dark, for windows. (In the evening café it's always evening.)
    var scheme: ColorScheme { room?.night == true ? .dark : appearance.scheme }

    /// Whether there's a wall, a color or a picture behind the pages, so words and cards need something under them.
    var hasBackdrop: Bool { room != nil || backgroundID != "none" }

    /// Changes when the app's colors do, so that what doesn't watch them is drawn again.
    var colorsID: String { school.rawValue + "/" + (room?.look.rawValue ?? "") }
}

// MARK: - Where a rail is

/// A rail on the Tasks page, on the desktop, or in a small picture of either.
enum RailPlace {
    case page, desk, small

    /// How big a room's rail is drawn there.
    var scale: CGFloat {
        switch self {
        case .page: return 1
        case .desk: return 0.6
        case .small: return 0.42
        }
    }

    /// How far under the top of its frame the tickets hang from it.
    func line(_ room: Room) -> CGFloat {
        switch self {
        case .page: return room.line
        case .desk: return room.deskLine
        case .small: return 13
        }
    }

    /// How far down the middle of what holds a ticket is.
    var clip: CGFloat { self == .desk ? 13 : 16 }
}

private struct RailPlaceKey: EnvironmentKey {
    static let defaultValue: RailPlace = .page
}

extension EnvironmentValues {
    var railPlace: RailPlace {
        get { self[RailPlaceKey.self] }
        set { self[RailPlaceKey.self] = newValue }
    }
}

// MARK: - The pictures

/// The rooms' pictures and letters, from inside the app. Only the room you're in is kept.
enum RoomArt {
    @MainActor private static var kept: [String: CGImage] = [:]

    /// Where they are. (The tests look in Listy's own folder instead.)
    static var folder = Bundle.main.resourceURL?.appendingPathComponent("Rooms", isDirectory: true)

    static func url(_ name: String, _ look: RailLook) -> URL? {
        for kind in ["webp", "jpg"] {
            if let u = folder?.appendingPathComponent(look.rawValue + "/" + name + "." + kind), FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    /// A small picture, read the first time it's needed. Nil where there are none (in the tests).
    @MainActor static func picture(_ name: String, _ look: RailLook, _ light: RoomLight = .day) -> CGImage? {
        let key = look.rawValue + "/" + name + (light == .day ? "" : "@" + light.rawValue)
        if let p = kept[key] { return p }
        guard let p = read(name, look).map({ light.on($0, name) }) else { return nil }
        kept[key] = p
        return p
    }

    /// Reads a picture, ready to be shown.
    static func read(_ name: String, _ look: RailLook) -> CGImage? {
        guard let u = url(name, look), let source = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// The big sharp wall, for as long as a window shows it. (Two at once share it.)
    final class Wall {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    @MainActor private static weak var wallNow: Wall?
    @MainActor private static var wallID = ""

    /// A room's wall, if it's been read already.
    @MainActor static func readyWall(_ look: RailLook, _ light: RoomLight) -> Wall? {
        wallID == look.rawValue + "@" + light.rawValue ? wallNow : nil
    }

    /// Reads a room's wall and lights it, away from the page.
    @MainActor static func wall(_ look: RailLook, _ light: RoomLight = .day) async -> Wall? {
        if let w = readyWall(look, light) { return w }
        let lit = Task.detached(priority: .userInitiated) { RoomArt.read("wall", look).map { light.on($0, "wall") } }
        guard let image = await lit.value else { return nil }
        if let w = readyWall(look, light) { return w }
        let w = Wall(image)
        wallNow = w
        wallID = look.rawValue + "@" + light.rawValue
        return w
    }

    /// Lets go of every room's pictures but one's. (The little ones in the picker are small enough to stay.)
    @MainActor static func keepOnly(_ look: RailLook?) {
        let here = look.map { $0.rawValue + "/" } ?? "/"
        kept = kept.filter { $0.key.hasPrefix(here) || $0.key.hasSuffix("/small") }
    }

    /// The rooms' letters, made known to Listy alone. (Once, the first time a room needs them.)
    static let lettersReady: Bool = {
        guard let fonts = folder?.appendingPathComponent("Fonts", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil) else { return false }
        for f in files where f.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
        return !files.isEmpty
    }()
}

// MARK: - Light

/// How light it is in a room.
enum RoomLight: String {
    /// The way it was painted.
    case day
    /// Dark Mode: it's dusk, and a lamp is on over the counter.
    case lamp
    /// Black: it's late, and the lamp is turned down.
    case late
    /// Black in the evening café, where it was painted by lamplight already.
    case low

    init(_ room: Room, _ scheme: ColorScheme, black: Bool = false) {
        if room.night {
            self = black ? .low : .day
        } else {
            self = scheme == .dark ? (black ? .late : .lamp) : .day
        }
    }

    /// The colors of its light, from under the lamp to the far corners.
    private var tones: [UInt32] {
        switch self {
        case .day: return []
        case .lamp: return [0xDAB489, 0xA68C74, 0x6E6460, 0x3A3F52]
        case .late: return [0x94765A, 0x6A564A, 0x433A3C, 0x1E212C]
        case .low: return [0xB0A69C, 0xA0978F, 0x8A8580, 0x6E6C6C]
        }
    }

    /// The same as one color, for the small things.
    var tone: UInt32? {
        switch self {
        case .day: return nil
        case .lamp: return 0x7E7066
        case .late: return 0x4B423E
        case .low: return 0x9A9A9A
        }
    }

    /// A color of paper in this light. (Paper is there to be read, so it stays the brightest thing in the room.)
    func on(_ paper: UInt32) -> UInt32 {
        let tone: UInt32
        switch self {
        case .day: return paper
        case .lamp, .late: tone = 0xEADDCC
        case .low: tone = 0xE9E1D8
        }
        func part(_ shift: UInt32) -> UInt32 { (((paper >> shift) & 0xFF) * ((tone >> shift) & 0xFF) / 0xFF) << shift }
        return part(16) | part(8) | part(0)
    }

    /// Where in the wall a picture belongs. (A rail hangs all the way across, somewhere under the lamp.)
    private static func place(_ name: String) -> CGRect? {
        switch name {
        case "wall", "soft", "glass": return CGRect(origin: .zero, size: RoomWall.size)
        case "rail": return CGRect(x: 0, y: 540, width: RoomWall.size.width, height: 112)
        default: return nil
        }
    }

    /// Paints the light into a picture, once, when it's read. (As a layer over the window it would cost something each time
    /// anything in front of the wall moves.) What isn't the wall or a rail is left as it is.
    func on(_ p: CGImage, _ name: String) -> CGImage {
        let steps: [CGFloat] = [0, 0.3, 0.6, 1]
        guard self != .day, let part = Self.place(name), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let light = CGGradient(colorsSpace: space, colors: tones.map { NSColor(hex: $0).cgColor } as CFArray, locations: steps),
              let c = CGContext(data: nil, width: p.width, height: p.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return p }
        let all = CGRect(x: 0, y: 0, width: p.width, height: p.height)
        c.draw(p, in: all)
        c.saveGState()
        c.setBlendMode(.multiply)
        // (In the wall's own points, down from its top left corner.)
        c.translateBy(x: 0, y: all.height)
        c.scaleBy(x: all.width / part.width, y: -all.height / part.height)
        c.translateBy(x: -part.minX, y: -part.minY)
        let lamp = CGPoint(x: 1008, y: 292)
        c.drawRadialGradient(light, startCenter: lamp, startRadius: 0, endCenter: lamp, endRadius: 1040, options: .drawsAfterEndLocation)
        c.restoreGState()
        // (On the thing itself, and not on the air around it.)
        c.setBlendMode(.destinationIn)
        c.draw(p, in: all)
        return c.makeImage() ?? p
    }
}

private struct RoomLightKey: EnvironmentKey {
    static let defaultValue = RoomLight.day
}

extension EnvironmentValues {
    /// The light that falls on the papers. (What's on a ticket always looks the way it does in Light Mode, so the paper
    /// can't tell by that.)
    var roomLight: RoomLight {
        get { self[RoomLightKey.self] }
        set { self[RoomLightKey.self] = newValue }
    }
}

extension View {
    /// The look for the rails and papers in here, and the light that falls on them.
    func railLook(_ look: RailLook, _ scheme: ColorScheme, black: Bool) -> some View {
        environment(\.railLook, look)
            .environment(\.roomLight, look.room.map { RoomLight($0, scheme, black: black) } ?? .day)
    }

    /// Something small from a room, in the light there is.
    @ViewBuilder func roomLight(_ room: Room, _ scheme: ColorScheme, black: Bool = false) -> some View {
        if let tone = RoomLight(room, scheme, black: black).tone {
            colorMultiply(Color(hex: tone))
        } else {
            self
        }
    }
}

// MARK: - The wall

/// A room's wall and its counter, behind everything. It's in focus: only the glass in front of it blurs it.
struct RoomWall: View {
    let room: Room
    var black = false
    /// Told how much bigger than painted it's shown.
    var onScale: (CGFloat) -> Void = { _ in }
    @State private var picture: RoomArt.Wall?
    @Environment(\.colorScheme) private var scheme

    /// How big it was painted, and how high the counter's back edge is over the bottom.
    nonisolated static let size = CGSize(width: 1440, height: 860)
    static let counter: CGFloat = 65
    /// What the pages in front of it call the place it's in. Its bottom right corner is the wall's.
    nonisolated static let space = "the wall"

    /// How much bigger it's shown in a window of this size. (It's never smaller: what's cut off is wall.)
    nonisolated static func scale(_ window: CGSize) -> CGFloat { max(1, window.width / size.width, window.height / size.height) }

    var body: some View {
        let light = RoomLight(room, scheme, black: black)
        GeometryReader { geo in
            let k = Self.scale(geo.size)
            ZStack(alignment: .bottomTrailing) {
                Color(hex: room.wall)
                // (Out of focus for the moment it takes to read the big one.)
                shown(RoomArt.picture("soft", room.look, light), k)
                if let sharp = picture ?? RoomArt.readyWall(room.look, light) {
                    shown(sharp.image, k).id(ObjectIdentifier(sharp)).transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
            .clipped()
            .onChange(of: k, initial: true) { _, k in onScale(k) }
        }
        // A little haze at the top, for the page's name and the window's buttons.
        .overlay(alignment: .top) {
            LinearGradient(colors: [Color.adaptive(room.glass).opacity(room.night ? 0.42 : 0.5), Color.adaptive(room.glass).opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 104)
        }
        .accessibilityHidden(true)
        // (It's a big one: read away from the page, and gone with the window.)
        .task(id: light) {
            guard let p = await RoomArt.wall(room.look, light), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { picture = p }
        }
    }

    @ViewBuilder private func shown(_ p: CGImage?, _ k: CGFloat) -> some View {
        if let p {
            Image(decorative: p, scale: 2)
                .resizable()
                .frame(width: Self.size.width * k, height: Self.size.height * k)
        }
    }
}

/// A window's pages in front of what's behind them: the room's wall, or the background you picked.
struct BeforeTheWall: ViewModifier {
    @State private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .environment(\.wallScale, scale)
            .background(DashboardBackground { scale = $0 })
            .coordinateSpace(.named(RoomWall.space))
    }
}

private struct WallScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// How much bigger than painted the wall behind this page is shown. Zero where there's no wall: on a sheet, or in Settings.
    var wallScale: CGFloat {
        get { self[WallScaleKey.self] }
        set { self[WallScaleKey.self] = newValue }
    }
}

// MARK: - Glass

/// The tray with the pages is clear glass in front of a room's wall: the real thing on macOS 26, frosted glass with a lit edge
/// before that. Outside a room it's what it always was.
struct RoomGlass<S: Shape>: ViewModifier {
    let shape: S
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        if let room = store.config.room { glass(content, room) } else { content.background(store.cardFill, in: shape) }
    }

    @ViewBuilder private func glass(_ content: Content, _ room: Room) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(Color.adaptive(room.glass).opacity(room.night ? 0.5 : 0.34)), in: shape)
        } else {
            frosted(content, room)
        }
        #else
        frosted(content, room)
        #endif
    }

    private func frosted(_ content: Content, _ room: Room) -> some View {
        content
            .background { shape.fill(Color.adaptive(room.glass).opacity(0.42)).background(shape.fill(.ultraThinMaterial)) }
            .overlay {
                shape.stroke(LinearGradient(colors: [Color.white.opacity(room.night ? 0.42 : 0.9), Color.white.opacity(room.night ? 0.08 : 0.3)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
    }
}

/// A pane of frosted glass in front of a room's wall, for cards and for words that would sit straight on it. What you see
/// through it is a soft and lively picture of the wall, held still behind the pane while the page scrolls: nothing is
/// blurred live.
struct RoomPane<S: InsettableShape>: View {
    let room: Room
    let shape: S
    /// Whether it stands in front of the wall, with a shadow and a lit edge, or is a part of a pane that does.
    var stands = true
    /// How much of the glass's own color is on it, by day and in the dark.
    var veil = Room.clear
    @Environment(\.wallScale) private var wall
    @Environment(\.colorScheme) private var scheme
    /// (Asked for in System Settings: then it's a plain card.)
    @Environment(\.accessibilityReduceTransparency) private var solid
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            // (Its shadow is the room's own dark color, never grey.)
            shape.fill(Color.adaptive(room.card))
                .shadow(color: Color(hex: dark ? 0x000000 : room.print).opacity(stands ? (dark ? 0.34 : 0.17) : 0), radius: 9, y: 4)
            if wall > 0, !solid, let behind = RoomArt.picture("glass", room.look, RoomLight(room, scheme, black: store.config.appearance == .black)) {
                Color.clear
                    .overlay(alignment: .topLeading) {
                        Image(decorative: behind, scale: 2)
                            .resizable()
                            .frame(width: RoomWall.size.width, height: RoomWall.size.height)
                            .modifier(HeldStill(scale: wall))
                    }
                    .clipShape(shape)
            }
            if !solid { shape.fill(Color.adaptive(room.glass, opacity: veil)) }
            if stands {
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(dark ? 0.26 : 0.95), Color.white.opacity(dark ? 0.07 : 0.35)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Keeps a picture of the wall where the wall is, wherever the pane in front of it goes. (Not seen where there's no wall
    /// behind it, like in a popover.)
    private struct HeldStill: ViewModifier {
        let scale: CGFloat

        func body(content: Content) -> some View {
            let k = scale, size = RoomWall.size
            return content.visualEffect { seen, here in
                let wall = here.bounds(of: .named(RoomWall.space))
                let corner = CGPoint(x: wall?.maxX ?? 0, y: wall?.maxY ?? 0)
                return seen
                    .scaleEffect(k, anchor: .topLeading)
                    .offset(x: corner.x - size.width * k, y: corner.y - size.height * k)
                    .opacity(wall == nil ? 0 : 1)
            }
        }
    }
}

/// What cards and plates on a page are made of: a pane of glass in a room, and otherwise what they always were.
struct PaneStyle<S: InsettableShape>: ViewModifier {
    let shape: S
    var stands = true
    var edge = true
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        if let room = store.config.room {
            content.background { RoomPane(room: room, shape: shape, stands: stands) }
        } else {
            content
                .background(store.cardFill, in: shape)
                .overlay { if edge { shape.strokeBorder(Theme.hairline, lineWidth: 0.75) } }
        }
    }
}

extension View {
    func pane<S: InsettableShape>(_ shape: S, stands: Bool = true, edge: Bool = true) -> some View {
        modifier(PaneStyle(shape: shape, stands: stands, edge: edge))
    }
}

/// Words that sit straight on a room's wall get a card of their own under them.
struct RoomPlate: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        if store.config.room != nil {
            content
                .frame(maxWidth: 380)
                .pane(RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
        } else {
            content
        }
    }
}

/// Buttons that sit straight on a room's wall get a bar of glass under them.
struct RoomBar<S: InsettableShape>: ViewModifier {
    let shape: S
    let space: CGFloat
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        if store.config.room != nil { content.padding(space).pane(shape) } else { content }
    }
}

/// Behind cards that stand close together: a paler pane, so you don't see slivers of what's on the counter between them.
struct RoomBehind: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        content.background {
            if let room = store.config.room {
                RoomPane(room: room, shape: RoundedRectangle(cornerRadius: Radius.l, style: .continuous), stands: false, veil: (0.5, 0.5))
            }
        }
    }
}

/// One of a few, side by side. In a room Listy draws the switch itself: macOS takes the color off what's picked as soon as
/// another app is in front, and on a room's glass you'd hardly see which one it is.
struct RoomSwitch<Choice: Hashable>: View {
    let name: String
    let choices: [Choice]
    @Binding var picked: Choice
    let title: (Choice) -> String
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        if store.config.room == nil {
            Picker(name, selection: $picked) {
                ForEach(choices, id: \.self) { c in Text(title(c)).tag(c) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .background {
                // (It's see-through. On a color or picture of yours you couldn't read what isn't picked.)
                if store.config.hasBackdrop {
                    RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(.thickMaterial)
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(choices, id: \.self) { c in part(c) }
            }
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(name)
        }
    }

    private func part(_ c: Choice) -> some View {
        let on = c == picked
        return Button { picked = c } label: {
            // (As wide as it is when it's picked, so nothing moves.)
            Text(title(c)).font(.system(size: 13, weight: .semibold)).hidden()
                .overlay {
                    Text(title(c))
                        .font(.system(size: 13, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.onAccent : Color.primary)
                }
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(on ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        }
        .buttonStyle(RowStyle(radius: Radius.s, wash: !on))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension View {
    /// What a bar on the page is made of: a pane in a room, and otherwise what it always was. (Not macOS's own glass: a wide
    /// piece of that so close to the window's buttons is drawn a second time under them.)
    @ViewBuilder func bar<S: InsettableShape>(_ room: Room?, _ shape: S, else plain: AnyShapeStyle) -> some View {
        if let room {
            background { RoomPane(room: room, shape: shape) }
        } else {
            background(plain, in: shape)
        }
    }
}

// MARK: - The rail

/// A room's rail: a picture whose middle stretches, wider than the bar it stands for and with a shadow of its own.
struct RoomRail: View {
    let room: Room
    let inset: CGFloat
    let brackets: Bool
    @Environment(\.railPlace) private var place
    @Environment(\.colorScheme) private var scheme

    /// How far the picture goes past the rail's ends, how far down it the tickets hang, how tall it is, and how much of each
    /// end keeps its shape.
    private static let past: CGFloat = 30.8
    static let line: CGFloat = 50.05
    private static let tall: CGFloat = 112
    private static let end: CGFloat = 170

    var body: some View {
        let k = place.scale
        let line = place.line(room)
        Color.clear
            .frame(height: brackets ? SteelRail.plate : SteelRail.height)
            .overlay(alignment: .top) {
                if let p = RoomArt.picture("rail", room.look, RoomLight(room, scheme)) {
                    drawn(p, k)
                        .frame(height: Self.tall * k)
                        .padding(.horizontal, -Self.past * k)
                        .offset(y: line - Self.line * k)
                } else {
                    Capsule().fill(Color.adaptive(room.second)).frame(height: 5).offset(y: line - 2.5)
                }
            }
            .allowsHitTesting(false)
            .padding(.horizontal, inset)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func drawn(_ p: CGImage, _ k: CGFloat) -> some View {
        if place == .small {
            // (Much shorter than the picture: its two ends side by side, or the wood in between would be squeezed.)
            HStack(spacing: 0) {
                Color.clear.overlay(alignment: .leading) { Image(decorative: p, scale: 2 / k).fixedSize() }.clipped()
                Color.clear.overlay(alignment: .trailing) { Image(decorative: p, scale: 2 / k).fixedSize() }.clipped()
            }
        } else {
            Image(decorative: p, scale: 2 / k)
                .resizable(capInsets: EdgeInsets(top: 0, leading: Self.end * k, bottom: 0, trailing: Self.end * k))
        }
    }
}

/// What holds a ticket on its rail. It's as big as a rail's ball for whatever is around it; in a room it's a picture, and
/// there may be two.
struct TicketClip: View {
    /// The station of its task: in the pastry case, that says which pastry stands over it.
    var station: String?
    var width: CGFloat = TicketView.width
    @Environment(\.railLook) private var look
    @Environment(\.railPlace) private var place
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let room = look.room, let clip = RoomArt.picture("clip", look) {
            Color.clear
                .frame(width: RailBall.size, height: RailBall.size)
                .overlay {
                    ZStack {
                        ForEach(room.clips, id: \.self) { part in
                            Image(decorative: clip, scale: 2 / place.scale)
                                .offset(x: width * (part - 0.5), y: place.line(room) - place.clip)
                        }
                    }
                    .fixedSize()
                    .roomLight(room, scheme)
                }
                .overlay(alignment: .bottom) {
                    if room.treats, place != .desk, let station { TicketTreat(room: room, station: station) }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            RailClip()
        }
    }
}

/// The pastry over a ticket: a different one for each kind of task.
private struct TicketTreat: View {
    let room: Room
    let station: String
    @Environment(\.railPlace) private var place
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let p = RoomArt.picture("t-" + Treats.kind(station), room.look) {
            let k = place.scale
            // (Its foot is 6.2 points up from the picture's edge, and the shelf 15.4 over the line.)
            Image(decorative: p, scale: 2 / (0.72 * k))
                .fixedSize()
                .offset(y: place.line(room) + (6.2 * 0.72 - 15.4) * k - 22)
                .roomLight(room, scheme)
        }
    }
}

enum Treats {
    static let kinds = ["exam", "quiz", "assignment", "deadline", "discussion", "other"]

    /// Which pastry a station has. (One you made yourself always gets the same one.)
    static func kind(_ station: String) -> String {
        kinds.contains(station) ? station : kinds[PaperTone.seed(station) % kinds.count]
    }
}

/// A small brass pin, for paper that's held up in a room anywhere but on its rail.
struct BrassPin: View {
    var size: CGFloat = RailBall.size

    var body: some View {
        Circle().fill(RadialGradient(colors: [Color(hex: 0xFFF7DC), Color(hex: 0xE2BE6C), Color(hex: 0x8F6B25)],
                                     center: UnitPoint(x: 0.34, y: 0.28), startRadius: 0, endRadius: size * 0.78))
            .overlay(Circle().strokeBorder(Color(hex: 0x5C4312).opacity(0.45), lineWidth: 0.5))
            .frame(width: size, height: size)
            .shadow(color: Color.black.opacity(0.34), radius: 1.1, x: 0.4, y: 1.2)
            .accessibilityHidden(true)
    }
}

// MARK: - Tickets

/// A room in the picker: a piece of its wall, with something that stands there.
struct RoomSmall: View {
    let room: Room
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color(hex: room.wall)
            .overlay(alignment: .bottomTrailing) {
                if let p = RoomArt.picture("small", room.look) {
                    Image(decorative: p, scale: 2).resizable().scaledToFill()
                }
            }
            .clipped()
            .roomLight(room, scheme)
            .accessibilityHidden(true)
    }
}

/// What a ticket is written with: the ticket printer's ink and letters, or the room's.
struct TicketStyle {
    let room: Room?

    func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard let room else { return .receipt(size, weight: weight) }
        return room.letters.font(size, strong: weight != .regular && weight != .medium)
    }

    var print: Color { room.map { Color(hex: $0.print) } ?? Ink.print }
    /// For what can't wait: late, due today, a tick, a stamp.
    var pen: Color { room.map { Color(hex: $0.pen) } ?? Ink.red }
    var soon: Color { room == nil ? Ink.soon : pen }
    /// The paper itself, where it's one flat color.
    func sheet(_ light: RoomLight) -> Color { Color(hex: room.map { light.on($0.paper.0) } ?? ReceiptPaper.tones(dark: false).top) }
    /// Your own handwriting.
    var hand: Color { room == nil ? Ink.blue : print.opacity(0.9) }
    /// Small print. (Never so faint in a room that its paper's color swallows it.)
    func faint(_ usual: Double) -> Double { room == nil ? usual : max(usual, 0.76) }

    func countdown(due: Date, undated: Bool, now: Date) -> Color {
        guard room != nil else { return PaperDue.ink(due: due, undated: undated, now: now) }
        return !undated && due.timeIntervalSince(now) < 86_400 ? pen : print
    }
}

extension RailLook {
    var ticket: TicketStyle { TicketStyle(room: room) }
}

/// The line between the parts of a ticket: the printer's dashes, or the one on the room's slips.
struct TicketRule: View {
    @Environment(\.railLook) private var look

    var body: some View {
        if let room = look.room, room.rule != .dashes {
            Rectangle()
                .fill(Color(hex: room.print).opacity(room.rule == .line ? 0.45 : 0.2))
                .frame(height: room.rule == .line ? 1 : 0.7)
                .accessibilityHidden(true)
        } else {
            DashedRule(color: look.ticket.print)
        }
    }
}

// MARK: - A room opens

/// A new look opens as a circle from where you pointed: its wall grows over the page, and then the page comes back in it.
/// (Without this the whole window would change in one blink.)
@MainActor
final class RoomChange: ObservableObject {
    static let shared = RoomChange()
    /// The look that's opening, from the click until it's on.
    @Published private(set) var next: RailLook?
    /// Its circle is growing: its wall has been read.
    @Published private(set) var open = false
    /// Where the circle starts, as parts of the window's width and height from its top left corner.
    private(set) var from = UnitPoint.center
    /// Whether it will be light or dark in there.
    private(set) var scheme = ColorScheme.light
    static let seconds: Double = 0.5 * Demo.slow
    /// Picked while the one before was still opening: it's next.
    private var after: RailLook?

    /// Puts a look on: with the circle when a room is involved and you can see the window, otherwise at once.
    func go(to look: RailLook, in store: ConfigStore) {
        guard next == nil else {
            after = look
            return
        }
        guard look != store.config.railLook else { return }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard !still, look.room != nil || store.config.room != nil, let window = Self.window() else {
            put(on: look, in: store)
            return
        }
        let mouse = NSEvent.mouseLocation, f = window.frame
        from = UnitPoint(x: min(1, max(0, (mouse.x - f.minX) / max(1, f.width))), y: min(1, max(0, (f.maxY - mouse.y) / max(1, f.height))))
        var then = store.config
        then.railLook = look
        scheme = then.scheme
        next = look
        Task {
            // Its big wall first, so that's what you see in the circle. (Held until the page shows it.)
            var wall: RoomArt.Wall?
            if let room = then.room { wall = await RoomArt.wall(look, RoomLight(room, then.scheme, black: then.appearance == .black)) }
            open = true
            try? await Task.sleep(for: .seconds(Self.seconds))
            put(on: look, in: store)
            // (A moment for the page to be laid out in the new room.)
            try? await Task.sleep(for: .seconds(0.12))
            open = false
            next = nil
            withExtendedLifetime(wall) {}
            if let look = after {
                after = nil
                go(to: look, in: store)
            }
        }
    }

    private func put(on look: RailLook, in store: ConfigStore) {
        // (Settings stays where it's scrolled to.)
        SamePlace.Marker.keep()
        store.config.railLook = look
    }

    private static func window() -> NSWindow? {
        guard let w = OwnWindows.shared.main, w.isVisible, w.occlusionState.contains(.visible) else { return nil }
        return w
    }
}

/// The circle, in front of the page while it grows.
struct RoomOpening: View {
    @ObservedObject private var change = RoomChange.shared

    var body: some View {
        ZStack {
            if change.open, let next = change.next {
                Growing(from: change.from) { DashboardBackground(look: next).environment(\.colorScheme, change.scheme) }
                    // (Each has a circle of its own, also when the last one is still fading.)
                    .id(next)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.3), value: change.open)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Growing<Wall: View>: View {
        let from: UnitPoint
        @ViewBuilder let wall: () -> Wall
        @State private var open = false

        var body: some View {
            wall()
                .mask {
                    GeometryReader { geo in
                        // (Big enough to reach the farthest corner from anywhere.)
                        let across = 2 * hypot(geo.size.width, geo.size.height)
                        Circle()
                            .frame(width: across, height: across)
                            .scaleEffect(open ? 1 : 0.001)
                            .position(x: geo.size.width * from.x, y: geo.size.height * from.y)
                    }
                    .ignoresSafeArea()
                }
                .onAppear { withAnimation(.easeIn(duration: RoomChange.seconds * 0.94)) { open = true } }
        }
    }
}

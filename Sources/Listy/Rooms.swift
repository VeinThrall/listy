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
    /// Words and symbols in the room's own dark color, and a second one beside it.
    let ink: (UInt32, UInt32)
    let second: (UInt32, UInt32)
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
    var torn = true
    let rule: Rule
    let letters: Letters

    /// How far under the top of the bar tickets hang from: on the Tasks page and on the desktop.
    let line: CGFloat
    let deskLine: CGFloat
    /// Room over each rail for what stands on it.
    let above: CGFloat
    /// Where a ticket is held, along its top edge.
    let clips: [CGFloat]
    /// A pastry for each kind of task stands over its ticket.
    var treats = false
    /// How far up a name plate sits on the rail.
    let plate: CGFloat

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
        loud: (0x2C4FD0, 0x4A67DE), ink: (0x1D4634, 0x9FD2B6), second: (0x8A5A22, 0xDDB37C),
        page: (0xF6F0E4, 0x1B1A16), card: (0xFFFDF8, 0x26241E), glass: (0xFFFFFF, 0x1C1812), wall: 0xEEE3D0,
        paper: (0xEAF5E1, 0xE1EED6), print: 0x17382A, pen: 0x2545BD, rule: .line,
        letters: Letters(regular: "BricolageGrotesque-Regular", strong: "BricolageGrotesque-SemiBold", grow: 1.06),
        line: 8.3, deskLine: 8.4, above: 14, clips: [0.5], plate: -19, done: .jar, open: 150, tall: 152
    )

    /// Green tiles and a steel rail with marbles in it, the spike, a bell and a red timer.
    static let tiles = Room(
        look: .tiles,
        loud: (0xC62818, 0xCF3B2A), ink: (0x1F4A38, 0x9CD0B7), second: (0x7D6215, 0xD9B95E),
        page: (0xEDF3EF, 0x141A17), card: (0xFFFFFF, 0x1E2622), glass: (0xFFFFFF, 0x121A16), wall: 0x82A993,
        paper: (0xFEFFFE, 0xF6F8F6), print: 0x1B1D1F, pen: 0xBD2314, rule: .dashes,
        letters: Letters(regular: "DMMono-Regular", strong: "DMMono-Medium", grow: 1, titles: false),
        line: 8.3, deskLine: 8.4, above: 12, clips: [0.25, 0.75], plate: -15.6, done: .spike
    )

    /// A pink wall, a glass shelf, a pastry for every kind of task and a box to take the finished ones away.
    static let pastry = Room(
        look: .pastry,
        loud: (0xB5122B, 0xCC2F47), ink: (0x5B0F1C, 0xF5AFB6), second: (0x8A4B14, 0xE8B27C),
        page: (0xFBEDE9, 0x1E1416), card: (0xFFFBF9, 0x2A1C1F), glass: (0xFFFFFF, 0x201214), wall: 0xF0AEA6,
        paper: (0xFFFCF9, 0xFFF6F0), print: 0x5B0F1C, pen: 0xA50F27, torn: false, rule: .hair,
        letters: Letters(regular: "Fraunces-Regular", strong: "Fraunces-SemiBold", grow: 1.08),
        line: 14.5, deskLine: 12.1, above: 66, clips: [0.18, 0.82], treats: true, plate: -5, done: .box, open: 95, tall: 184
    )

    /// Walnut and brass by lamplight, and a coffee card that gets a stamp for every task.
    static let evening = Room(
        look: .evening, night: true,
        loud: (0xA8402A, 0xFFB29B), onLoud: (0xFFFFFF, 0x341307), ink: (0x5A3416, 0xFFD9B0), second: (0x7D6215, 0xE2BE7A),
        page: (0xF3E7D3, 0x1E120A), card: (0xFFF8EC, 0x2B1B10), glass: (0xFFFFFF, 0x2A160A), wall: 0x2A170C,
        paper: (0xF9ECD0, 0xF2E1BF), print: 0x2F1809, pen: 0x992311, rule: .hair,
        letters: Letters(regular: "Jost-Regular", strong: "Jost-SemiBold", grow: 1.12),
        line: 5.2, deskLine: 6.5, above: 8, clips: [0.2, 0.8], plate: -16, done: .card, open: 110, tall: 150
    )

    /// The cards on the pages, over the soft wall. (Nothing is blurred live: the wall behind them already is.)
    var cardFill: Color { Color.adaptive(glass).opacity(0.8) }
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
    @MainActor static func picture(_ name: String, _ look: RailLook) -> CGImage? {
        let key = look.rawValue + "/" + name
        if let p = kept[key] { return p }
        guard let p = read(name, look) else { return nil }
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
    @MainActor private static var wallLook: RailLook?

    /// Reads a room's wall, away from the page.
    @MainActor static func wall(_ look: RailLook) async -> Wall? {
        if let w = wallNow, wallLook == look { return w }
        guard let image = await Task.detached(priority: .userInitiated, operation: { read("wall", look) }).value else { return nil }
        if let w = wallNow, wallLook == look { return w }
        let w = Wall(image)
        wallNow = w
        wallLook = look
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

extension View {
    /// Something from a room with the lights turned down, in Dark Mode.
    @ViewBuilder func roomLight(_ room: Room, _ scheme: ColorScheme, black: Bool = false) -> some View {
        if scheme == .dark && !room.night {
            colorMultiply(Color(hex: black ? 0x423E3B : 0x6E6862))
        } else if room.night && black {
            colorMultiply(Color(hex: 0x9A9A9A))
        } else {
            self
        }
    }
}

// MARK: - The wall

/// A room's wall and its counter, behind everything. It's in focus behind the rail; on the other pages it's a little out of
/// focus, so what's in front of it is easy to read.
struct RoomWall: View {
    let room: Room
    var sharp = true
    var black = false
    @State private var picture: RoomArt.Wall?
    @Environment(\.colorScheme) private var scheme

    /// How big it was painted, and how high the counter's back edge is over the bottom.
    static let size = CGSize(width: 1440, height: 860)
    static let counter: CGFloat = 65

    /// How much bigger it's shown in a window of this size. (It's never smaller: what's cut off is wall.)
    static func scale(_ window: CGSize) -> CGFloat { max(1, window.width / size.width, window.height / size.height) }

    var body: some View {
        GeometryReader { geo in
            let k = Self.scale(geo.size)
            ZStack(alignment: .bottomTrailing) {
                Color(hex: room.wall)
                shown(RoomArt.picture("soft", room.look), k)
                if sharp, let picture { shown(picture.image, k).transition(.opacity) }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
            .clipped()
        }
        .roomLight(room, scheme, black: black)
        .animation(.easeInOut(duration: 0.3), value: sharp)
        .accessibilityHidden(true)
        // (It's a big one: read away from the page, and gone with the window.)
        .task(id: sharp) {
            guard sharp, picture == nil, let p = await RoomArt.wall(room.look), !Task.isCancelled else { return }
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

// MARK: - Glass

/// Clear glass in front of a room's wall: the real thing on macOS 26, frosted glass with a lit edge before that.
struct RoomGlass<S: Shape>: ViewModifier {
    let room: Room
    let shape: S

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(Color.adaptive(room.glass).opacity(room.night ? 0.5 : 0.34)), in: shape)
        } else {
            frosted(content)
        }
        #else
        frosted(content)
        #endif
    }

    private func frosted(_ content: Content) -> some View {
        content
            .background { shape.fill(Color.adaptive(room.glass).opacity(0.42)).background(shape.fill(.ultraThinMaterial)) }
            .overlay {
                shape.stroke(LinearGradient(colors: [Color.white.opacity(room.night ? 0.42 : 0.9), Color.white.opacity(room.night ? 0.08 : 0.3)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
    }
}

/// Words that sit straight on a room's wall get a card of their own under them.
struct RoomPlate: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        if store.config.room != nil {
            content
                .frame(maxWidth: 380)
                .background(store.cardFill, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
        } else {
            content
        }
    }
}

extension View {
    /// What a bar on the page is made of: glass in a room, and otherwise what it always was.
    @ViewBuilder func bar<S: Shape>(_ room: Room?, _ shape: S, else plain: AnyShapeStyle) -> some View {
        if let room {
            modifier(RoomGlass(room: room, shape: shape))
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
    private static let line: CGFloat = 50.05
    private static let tall: CGFloat = 112
    private static let end: CGFloat = 170

    var body: some View {
        let k = place.scale
        let line = place.line(room)
        Color.clear
            .frame(height: brackets ? SteelRail.plate : SteelRail.height)
            .overlay(alignment: .top) {
                if let p = RoomArt.picture("rail", room.look) {
                    drawn(p, k)
                        .frame(height: Self.tall * k)
                        .padding(.horizontal, -Self.past * k)
                        .offset(y: line - Self.line * k)
                        .roomLight(room, scheme)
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
    var sheet: Color { Color(hex: room?.paper.0 ?? ReceiptPaper.tones(dark: false).top) }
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

/// What a ticket is printed on: the ticket printer's paper, or the room's.
struct TicketPaper: View {
    var seed: Int = 0
    @Environment(\.railLook) private var look

    var body: some View {
        if let room = look.room { RoomPaper(room: room, seed: seed) } else { ReceiptPaper(seed: seed) }
    }
}

private struct RoomPaper: View {
    let room: Room
    let seed: Int

    var body: some View {
        let shape = room.torn ? AnyShape(ReceiptShape(seed: seed, tooth: 3.4)) : AnyShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
        // (Its shadow is the room's own dark color, never grey.)
        let shade = Color(hex: room.night ? 0x0C0502 : room.print)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: room.paper.0), Color(hex: room.paper.1)], startPoint: .top, endPoint: .bottom))
            shape.fill(RollCurl.shade).opacity(0.7)
            CutEdge(shape: shape, strength: 0.6)
        }
        .compositingGroup()
        .shadow(color: shade.opacity(room.night ? 0.5 : 0.2), radius: 0.9, y: 0.9)
        .shadow(color: shade.opacity(room.night ? 0.55 : 0.24), radius: 10, x: 3, y: 7)
        .accessibilityHidden(true)
    }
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
    /// The look that's opening, until it's on.
    @Published private(set) var next: RailLook?
    /// Where its circle starts, as parts of the window's width and height from its top left corner.
    private(set) var from = UnitPoint.center
    static let seconds: Double = 0.5 * Demo.slow

    /// Puts a look on: with the circle when a room is involved and you can see the window, otherwise at once.
    func go(to look: RailLook, in store: ConfigStore) {
        guard next == nil, look != store.config.railLook else { return }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard !still, look.room != nil || store.config.room != nil, let window = Self.window() else {
            store.config.railLook = look
            return
        }
        let mouse = NSEvent.mouseLocation, f = window.frame
        from = UnitPoint(x: min(1, max(0, (mouse.x - f.minX) / max(1, f.width))), y: min(1, max(0, (f.maxY - mouse.y) / max(1, f.height))))
        next = look
        runAfter(Self.seconds) { [weak self] in
            store.config.railLook = look
            // (A moment for the page to be laid out in the new room.)
            runAfter(0.12) { self?.next = nil }
        }
    }

    private static func window() -> NSWindow? {
        guard let w = OwnWindows.shared.main, w.isVisible, w.occlusionState.contains(.visible) else { return nil }
        return w
    }
}

/// The circle, in front of the page while it grows.
struct RoomOpening: View {
    /// The Tasks page is open, so the new wall is in focus.
    let rail: Bool
    @ObservedObject private var change = RoomChange.shared

    var body: some View {
        ZStack {
            if let next = change.next {
                Growing(from: change.from) { DashboardBackground(rail: rail, look: next) }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.3), value: change.next)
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

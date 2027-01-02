import SwiftUI
import AppKit

// MARK: - School colors

/// Your school's colors, used for every accent in the app. Pick one in Settings → Look.
enum SchoolTheme: String, Codable, CaseIterable, Identifiable {
    /// De La Salle University: La Salle green and gold.
    case dlsu
    /// University of the Philippines: UP maroon and forest green, with gold.
    case up

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dlsu: return "De La Salle"
        case .up: return "UP"
        }
    }

    var detail: String {
        switch self {
        case .dlsu: return "Green and gold"
        case .up: return "Maroon and forest green"
        }
    }

    /// The main color, for fills with white text on them (light mode, dark mode).
    var accentHex: (UInt32, UInt32) {
        switch self {
        case .dlsu: return (0x00703C, 0x13865A)
        case .up: return (0x7B1113, 0xA3292D)
        }
    }

    /// The main color for text and icons: the same hue, lighter in dark mode so it stays readable.
    var inkHex: (UInt32, UInt32) {
        switch self {
        case .dlsu: return (0x00703C, 0x5CCB8D)
        case .up: return (0x7B1113, 0xEE8B8D)
        }
    }

    /// The school's colors as little swatches, for the picker.
    var swatches: [UInt32] {
        switch self {
        case .dlsu: return [0x00703C, 0xC9A43A]
        case .up: return [0x7B1113, 0x014421, 0xE5A01F]
        }
    }

    /// The second school color: DLSU gold, or UP forest green.
    var secondHex: (UInt32, UInt32) {
        switch self {
        case .dlsu: return (0x7D6215, 0xD9B95E)
        case .up: return (0x014421, 0x5FAE80)
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua, .accessibilityHighContrastVibrantDark]) != nil
    }
}

extension Color {
    /// One color in light mode and another in dark mode.
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color { adaptive((light, dark), opacity: (1, 1)) }

    static func adaptive(_ pair: (UInt32, UInt32)) -> Color { adaptive(pair, opacity: (1, 1)) }

    /// The same, see-through: a little more or less in Dark Mode.
    static func adaptive(_ pair: (UInt32, UInt32), opacity: (Double, Double)) -> Color {
        MixedColors.color(MixedColors.Name(light: pair.0, dark: pair.1, clear: opacity.0, clearInDark: opacity.1))
    }
}

/// Every color that's one thing in light mode and another in dark mode is made once and then kept: a new one each time would
/// be another color to SwiftUI, and all the words in it would be drawn again. (It can be asked from any thread.)
private enum MixedColors {
    struct Name: Hashable {
        let light: UInt32, dark: UInt32
        let clear: Double, clearInDark: Double
    }

    private static let lock = NSLock()
    private static var made: [Name: Color] = [:]

    static func color(_ n: Name) -> Color {
        lock.lock()
        defer { lock.unlock() }
        if let c = made[n] { return c }
        let c = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark ? NSColor(hex: n.dark, alpha: n.clearInDark) : NSColor(hex: n.light, alpha: n.clear)
        })
        made[n] = c
        return c
    }
}

// MARK: - Colors

enum Theme {
    /// Set from your settings when the app starts and whenever you change it.
    static var school: SchoolTheme = .dlsu
    /// The room your tasks hang in, if you've picked one: it brings its own colors (Rooms.swift).
    static var room: Room?

    /// Buttons, selection, progress: your school's main color, or the room's loud one.
    static var accent: Color { .adaptive(room?.loud ?? school.accentHex) }
    /// Words and symbols on that color.
    static var onAccent: Color { room.map { Color.adaptive($0.onLoud) } ?? Color.white }
    /// Text and icons in your school's main color, or the room's dark one.
    static var ink: Color { .adaptive(room?.ink ?? school.inkHex) }
    /// A soft wash of the main color, behind selected rows and icons.
    static var accentSoft: Color { (room == nil ? accent : ink).opacity(0.11) }
    /// Your school's second color: DLSU gold or UP forest green. (Or the room's.)
    static var second: Color { .adaptive(room?.second ?? school.secondHex) }

    /// The name of a page, at the top of it.
    static var title: Color { room == nil ? .primary : ink }

    // Status colors, the same for every school, chosen to sit calmly next to green and maroon. Each is dark enough (or in
    // Dark Mode, light enough) for small words on a card, on the page and on a wash of itself: at least 4.5 to 1.
    // (A room has one loud color, for all that can't wait, and the rest is quiet.)
    /// Late or missed.
    static var late: Color { room.map { Color.adaptive($0.pen, $0.penAtNight) } ?? Color.adaptive(0xB5341F, 0xFF7A63) }
    /// Due within a day.
    static var soon: Color { room == nil ? .adaptive(0x9C4D0E, 0xF2A250) : late }
    /// Due within three days; also "held".
    static var gold: Color { room == nil ? .adaptive(0x7D6215, 0xD9B95E) : ink }
    /// Red and amber, and the words on them.
    static var lateFill: Color { room == nil ? .adaptive(0xC23A28, 0xC8402D) : accent }
    static var soonFill: Color { room == nil ? .adaptive(0xAD5711, 0xB45A12) : accent }
    static var onFill: Color { room == nil ? .white : onAccent }
    /// Small print. (macOS's own secondary grey is too light for it in Light Mode.)
    static var quiet: Color { .adaptive(room?.quiet ?? (0x5F6368, 0xA6A8AD)) }

    // Surfaces: Apple's soft greys, so the school color is the only color that stands out. (A room has its own paper tones.)
    /// Behind every page.
    static var page: Color { page(in: room) }
    static func page(in room: Room?) -> Color { .adaptive(room?.page ?? (0xF5F5F7, 0x161618)) }
    /// Cards.
    static var card: Color { .adaptive(room?.card ?? (0xFFFFFF, 0x1E1E21)) }
    /// A very light fill for rows and secondary buttons.
    static let fill = Color.primary.opacity(0.055)
    /// Hairline borders.
    static let hairline = Color.primary.opacity(0.07)
}

// MARK: - Spacing, corners and type

/// Spacing on an 8-point grid, so every gap in the app lines up.
enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    /// Padding around a whole page.
    static let page: CGFloat = 32
}

/// One scale for every rounded corner: small things on rows, rows on cards, cards on the page.
enum Radius {
    static let s: CGFloat = 6
    static let m: CGFloat = 10
    static let l: CGFloat = 16
}

extension Font {
    /// The app's text style: San Francisco, like Apple's own apps. (The name is kept from earlier versions.)
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    /// (A room's own letters, if it has any for titles.)
    static var pageTitle: Font {
        if let letters = Theme.room?.letters, letters.titles { return letters.font(26, strong: true) }
        return .system(size: 26, weight: .bold)
    }
    static let cardTitle: Font = .system(size: 14, weight: .semibold)
}

// MARK: - Cards

/// The one card look used everywhere: a clean surface, a hairline edge and a barely-there shadow.
struct CardStyle: ViewModifier {
    @EnvironmentObject var store: ConfigStore
    var padding: CGFloat = Space.l

    func body(content: Content) -> some View {
        let light = store.config.appearance == .light && !store.config.hasBackdrop
        return content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .pane(RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
            .shadow(color: .black.opacity(light ? 0.035 : 0), radius: 1, y: 1)
            .shadow(color: .black.opacity(light ? 0.045 : 0), radius: 14, y: 6)
    }
}

extension ConfigStore {
    /// What cards are made of: plain, near-black in Black mode, or frosted glass over a background of your own. (In a room
    /// they're panes of glass, and this is only its tint: see RoomPane.)
    var cardFill: AnyShapeStyle {
        if let room = config.room { return AnyShapeStyle(room.cardFill) }
        if config.backgroundID != "none" { return AnyShapeStyle(.regularMaterial) }
        return AnyShapeStyle(plainCard)
    }

    private var plainCard: Color { config.appearance == .black ? Color(white: 0.075) : Theme.card }

    /// What lies on that glass when your color or picture fights the look. Dark blue shines through a light card and turns it
    /// gray, and the small gray words on it couldn't be read. (Nothing where they go together.)
    var cardVeil: Color? {
        guard config.room == nil, config.backgroundID != "none" else { return nil }
        let goes = Backgrounds.goesWith(config)
        return goes == config.appearance.scheme ? nil : plainCard.opacity(goes == nil ? 0.5 : 0.7)
    }
}

extension View {
    /// What a card is made of, in any shape.
    @MainActor func cardGround<S: Shape>(_ store: ConfigStore, _ shape: S) -> some View {
        background { if let veil = store.cardVeil { shape.fill(veil) } }.background(store.cardFill, in: shape)
    }
    func card(padding: CGFloat = Space.l) -> some View { modifier(CardStyle(padding: padding)) }
    /// For words that sit straight on the page: over a color or picture of your own they get a frosted plate, so you can
    /// always read them.
    func readable() -> some View { modifier(ReadablePlate()) }
    /// The same for a small button that sits straight on the page, in its own shape.
    func plated<S: InsettableShape>(_ shape: S) -> some View { modifier(ButtonPlate(shape: shape)) }
}

private struct ButtonPlate<S: InsettableShape>: ViewModifier {
    let shape: S
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        if store.config.hasBackdrop { content.pane(shape, edge: false) } else { content }
    }
}

private struct ReadablePlate: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        if store.config.hasBackdrop {
            content
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .pane(RoundedRectangle(cornerRadius: Radius.m, style: .continuous), edge: false)
        } else {
            content
        }
    }
}

/// Small grey heading above a group, with an optional symbol and something on the right.
struct SectionHeading<Trailing: View>: View {
    let title: String
    var symbol: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: Space.s) {
            if let symbol {
                Symbol(symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.quiet)
                    .accessibilityHidden(true)
            }
            Text(title).font(.cardTitle).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s)
            trailing()
        }
    }
}

extension SectionHeading where Trailing == EmptyView {
    init(_ title: String, symbol: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.trailing = { EmptyView() }
    }
}

/// Title and subtitle at the top of a page. (On a plate of their own when there's something behind the page.)
struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.pageTitle).foregroundStyle(Theme.title).lineLimit(2).accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(.callout).foregroundStyle(Theme.quiet)
                }
            }
            .readable()
            Spacer(minLength: Space.l)
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
    }
}

/// A friendly empty state: a symbol, one line, maybe one more, and at most one thing to do about it.
struct EmptyState: View {
    let symbol: String
    let title: String
    var message: String = ""
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Space.s) {
            Symbol(symbol)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: 52, height: 52)
                .background(Theme.accentSoft, in: Circle())
                .accessibilityHidden(true)
            Text(title).font(.cardTitle).multilineTextAlignment(.center)
            if !message.isEmpty {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(Theme.quiet)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 360)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PillButtonStyle(prominent: true))
                    .padding(.top, Space.xs)
            }
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity)
    }
}

/// What to do when a list is empty only because your tasks couldn't be read.
enum EmptyFix {
    /// What its button says. Nothing, when there's nothing for you to do.
    static func name(_ why: EmptyReason) -> String? {
        switch why {
        case .clear, .reading: return nil
        case .trouble: return needsYes(why) ? "Allow" : "Try again"
        }
    }

    /// Trying again wouldn't help: macOS wants to hear that Listy may read your calendars.
    static func needsYes(_ why: EmptyReason) -> Bool { why == .trouble(AppleCalendarService.askAgain) }

    static func symbol(_ why: EmptyReason) -> String {
        switch why {
        case .clear: return "checkmark"
        case .reading: return "ellipsis"
        case .trouble: return "exclamationmark.triangle"
        }
    }

    @MainActor static func run(_ why: EmptyReason) {
        switch why {
        case .clear, .reading: break
        case .trouble:
            if needsYes(why) { AppModel.shared.allowCalendars() } else { AppModel.shared.refresh() }
        }
    }
}

/// A list with nothing on it. When that's only because your tasks couldn't be read, it says so, with the button for it.
struct WhyEmpty: View {
    let why: EmptyReason
    /// What it says when there really is nothing.
    let symbol: String
    let title: String
    var message: String = ""
    /// What its button does here. (Left out, what it does everywhere.)
    var fix: ((EmptyReason) -> Void)?

    var body: some View {
        switch why {
        case .clear:
            EmptyState(symbol: symbol, title: title, message: message)
        case .reading:
            WaitingLine(text: why.title).padding(Space.xl).frame(maxWidth: .infinity)
        case .trouble:
            EmptyState(symbol: EmptyFix.symbol(why), title: why.title, message: why.detail, actionTitle: EmptyFix.name(why)) {
                if let fix { fix(why) } else { EmptyFix.run(why) }
            }
        }
    }
}

/// The same, printed small on paper. (What a paper says when there really is nothing is its own.)
struct PaperWhy: View {
    let why: EmptyReason
    @Environment(\.railLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Symbol(EmptyFix.symbol(why))
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(look.ticket.pen)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(why.title).font(look.ticket.font(12, weight: .semibold))
                    if !why.detail.isEmpty { Text(why.detail).font(look.ticket.font(10.5)).opacity(0.7).lineLimit(4) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let name = EmptyFix.name(why) {
                Button(name) { EmptyFix.run(why) }.buttonStyle(PillButtonStyle(prominent: true))
            }
        }
        .foregroundStyle(look.ticket.print)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}

/// Something's on its way: a small spinner and what it is.
struct WaitingLine: View {
    let text: String

    var body: some View {
        HStack(spacing: Space.s) {
            ProgressView().controlSize(.small)
            Text(text).font(.callout).foregroundStyle(Theme.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small tinted capsule: course codes, counts, statuses.
struct Chip: View {
    let text: String
    var color: Color = Theme.quiet
    var symbol: String?

    var body: some View {
        HStack(spacing: Space.xs) {
            if let symbol { Symbol(symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).lineLimit(1)
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .frame(minHeight: 20)
        .background(color.opacity(0.11), in: Capsule())
    }
}

// MARK: - Buttons

/// Rounded capsule buttons. Prominent ones are filled with your school color; the rest are quiet grey.
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    /// A color for a special button (like a red "Sign out"). Leave it out for the usual look.
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        PillFace(configuration: configuration, prominent: prominent, tint: tint)
    }
}

private struct PillFace: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let tint: Color?
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color: Color = tint ?? (prominent ? Theme.accent : Color.primary)
        let lit: Bool = hovering && enabled
        let wash: Color = tint == nil ? Color.primary.opacity(lit ? 0.1 : 0.055) : color.opacity(lit ? 0.18 : 0.11)
        let pressed: Bool = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: prominent ? .semibold : .medium))
            .foregroundStyle(prominent ? (tint == nil ? Theme.onAccent : Color.white) : color)
            .padding(.horizontal, Space.m + 2)
            .frame(minHeight: 30)
            .background(prominent ? color : wash, in: Capsule())
            .brightness(prominent && lit ? 0.05 : 0)
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .opacity(enabled ? (pressed ? 0.85 : 1) : 0.4)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .animation(.easeOut(duration: 0.12), value: lit)
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            .onHover { hovering = $0 }
    }
}

/// A symbol, by its name. Use it wherever the name isn't written out right there, so wherever it can become another one.
/// Each name is a view of its own: inside a motion the old symbol fades out and the new one fades in.
/// Left as one `Image`, macOS redraws the old symbol into the new one through a picture of both (RenderBox). That holds the
/// window up for a moment the first time, and it stops Listy on GitHub's Macs with macOS 15, whose graphics chip can't do it.
/// (`.contentTransition(.identity)` doesn't prevent that. Words that change are fine, and so is a symbol that only changes
/// its color or weight.)
struct Symbol: View {
    let name: String

    init(_ name: String) { self.name = name }

    var body: some View { Image(systemName: name).id(name) }
}

/// A round button that's just an icon. Its name shows the moment you point at it, and VoiceOver reads it.
struct IconButton: View {
    let symbol: String
    let name: String
    /// The keys that do the same ("⌘R"), shown after its name.
    var keys: String?
    var prominent = false
    /// A color for a special button. Leave it out for the usual look.
    var tint: Color?
    var size: CGFloat = 32
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Symbol(symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(RoundIconStyle(prominent: prominent, tint: tint))
        .instantName(name, keys: keys)
    }
}

/// The round buttons at the top right of every sheet: ✓ keeps what you did, ✕ closes it.
struct SheetButtons: View {
    /// What ✓ does, for VoiceOver and its label.
    var save = "Save"
    var canSave = true
    let onSave: () -> Void
    /// Leave it out where there's nothing to call off.
    var onClose: (() -> Void)?
    /// You've typed something that isn't saved: Listy can't quit under it. (See `Sheets`.)
    var unsaved = false

    var body: some View {
        HStack(spacing: Space.s) {
            if let onClose {
                IconButton(symbol: "xmark", name: "Cancel", keys: "esc", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            IconButton(symbol: "checkmark", name: save, keys: "↩", prominent: true, action: onSave)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
        }
        .fixedSize()
        .background(ReturnSaves(unsaved: unsaved) { if canSave { onSave() } })
    }
}

struct RoundIconStyle: ButtonStyle {
    var prominent = false
    var tint: Color?
    /// Lit up as if you were pointing at it.
    var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        RoundIconFace(configuration: configuration, prominent: prominent, tint: tint, lit: hovering)
    }
}

private struct RoundIconFace: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let tint: Color?
    let lit: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color: Color = tint ?? (prominent ? Theme.accent : Color.primary)
        let on: Bool = (hovering || lit) && enabled
        let pressed: Bool = configuration.isPressed
        configuration.label
            .foregroundStyle(prominent ? (tint == nil ? Theme.onAccent : Color.white) : color)
            .background(prominent ? color : color.opacity(on ? 0.14 : 0.065), in: Circle())
            .brightness(prominent && on ? 0.06 : 0)
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .opacity(enabled ? (pressed ? 0.82 : 1) : 0.38)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .animation(.easeOut(duration: 0.12), value: on)
            // (A little room around it counts too, so it's easy to hit.)
            .contentShape(Circle().inset(by: -4))
            .contentShape(.focusEffect, Circle())
            .onHover { hovering = $0 }
    }
}

/// A row or a tile you can click: a soft wash under the pointer, and it gives a little when you press it.
struct RowStyle: ButtonStyle {
    var radius: CGFloat = Radius.m
    /// Whether it washes over when you point at it. (A tile that lights up by itself doesn't need it.)
    var wash = true

    func makeBody(configuration: Configuration) -> some View {
        RowFace(configuration: configuration, radius: radius, wash: wash)
    }
}

private struct RowFace: View {
    let configuration: ButtonStyleConfiguration
    let radius: CGFloat
    let wash: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let lit: Bool = hovering && enabled && wash
        configuration.label
            .background(lit ? Theme.fill : Color.clear, in: shape)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: lit)
            .contentShape(shape)
            .contentShape(.focusEffect, shape)
            .onHover { hovering = $0 }
    }
}

/// The small number on a symbol: amber for what's due today, red for what's late (a room's loud color for both). Nothing at
/// all for zero.
struct CountBadge: View {
    let count: Int
    var late = false

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.onFill)
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(late ? Theme.lateFill : Theme.soonFill, in: Capsule())
                .fixedSize()
                // (The button it sits on says it.)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Names of symbols

/// Which side of a control its name comes up on.
enum NameSide: CaseIterable {
    case below, above, right, left

    var other: NameSide {
        switch self {
        case .below: return .above
        case .above: return .below
        case .right: return .left
        case .left: return .right
        }
    }
}

extension View {
    /// Says what a symbol does the moment you point at it, on a small dark label that no edge cuts off, and to VoiceOver.
    /// Use it instead of `.help` and `.accessibilityLabel` (with `.help` too, two labels would come up).
    func instantName(_ name: String, keys: String? = nil, side: NameSide = .below, wait: Double = 0.1) -> some View {
        modifier(InstantName(words: NameTag.Words(name: name, keys: keys), side: side, wait: wait))
    }
}

/// Where a name goes. No windows here, so it can be tested.
enum NamePlace {
    /// Between the control and its name.
    static let gap: CGFloat = 6

    /// The bottom-left corner of a label this big (screen points, y going up): on the side asked for, on the other side
    /// when there's no room for it there, and always whole on the screen.
    static func corner(_ size: NSSize, beside r: NSRect, side: NameSide, screen: NSRect) -> NSPoint {
        let first = spot(size, beside: r, side: side)
        let p = fits(first, size, side: side, screen: screen) ? first : spot(size, beside: r, side: side.other)
        return NSPoint(x: max(screen.minX, min(p.x, screen.maxX - size.width)),
                       y: max(screen.minY, min(p.y, screen.maxY - size.height)))
    }

    private static func spot(_ size: NSSize, beside r: NSRect, side: NameSide) -> NSPoint {
        switch side {
        case .below: return NSPoint(x: r.midX - size.width / 2, y: r.minY - gap - size.height)
        case .above: return NSPoint(x: r.midX - size.width / 2, y: r.maxY + gap)
        case .right: return NSPoint(x: r.maxX + gap, y: r.midY - size.height / 2)
        case .left: return NSPoint(x: r.minX - gap - size.width, y: r.midY - size.height / 2)
        }
    }

    /// Whether there's room for it on that side. (Along the other direction it can always be moved over.)
    private static func fits(_ p: NSPoint, _ size: NSSize, side: NameSide, screen: NSRect) -> Bool {
        switch side {
        case .below: return p.y >= screen.minY
        case .above: return p.y + size.height <= screen.maxY
        case .right: return p.x + size.width <= screen.maxX
        case .left: return p.x >= screen.minX
        }
    }
}

/// A control's place on the screen, looked up when its name comes up.
@MainActor
final class ScreenSpot {
    weak var view: NSView?
}

/// The label itself. There's one for the whole app, in a small window of its own.
@MainActor
final class NameTag {
    static let shared = NameTag()

    struct Words: Equatable {
        var name: String
        var keys: String?
    }

    private var panel: NSPanel?
    /// The control you're pointing at.
    private weak var owner: ScreenSpot?
    private var turn = 0
    private var closedAt = Date.distantPast
    private var monitor: Any?
    /// A menu is open. A name would lie over its first line.
    private var menuOpen = false

    /// Room around the label for its shadow.
    static let air: CGFloat = 8

    private init() {
        for (name, open) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    NameTag.shared.menuOpen = open
                    if open { NameTag.shared.close() }
                }
            }
        }
    }

    /// You're pointing at a control. Its name comes up after a moment, or straight away if you've just read another one.
    func point(at spot: ScreenSpot, words: Words, side: NameSide, wait: Double) {
        guard !words.name.isEmpty else { return }
        owner = spot
        turn += 1
        let mine = turn
        let reading: Bool = panel?.isVisible == true || Date().timeIntervalSince(closedAt) < 0.35
        runAfter(reading ? 0 : wait) { [weak self] in
            guard let self, self.turn == mine else { return }
            self.show(words, at: spot, side: side)
        }
        watch()
    }

    /// The control you're pointing at does something else now ("Skip for now" on one page is "Next" on the following).
    func rename(at spot: ScreenSpot, words: Words, side: NameSide, wait: Double) {
        guard owner === spot else { return }
        point(at: spot, words: words, side: side, wait: wait)
    }

    func leave(_ spot: ScreenSpot) {
        guard owner === spot else { return }
        close()
    }

    func close() {
        turn += 1
        owner = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        closedAt = Date()
    }

    private func show(_ words: Words, at spot: ScreenSpot, side: NameSide, tries: Int = 50) {
        guard !menuOpen else { return }
        guard let view = spot.view, let window = view.window, window.isVisible else {
            // (You've only just come over it, and what marks its place takes a moment to get there. On a busy Mac that's a
            // longer one, and without this its name wouldn't come at all. Leaving it ends this.)
            let mine = turn
            if tries > 0 {
                runAfter(0.02) { [weak self] in
                    if let self, self.turn == mine { self.show(words, at: spot, side: side, tries: tries - 1) }
                }
            }
            return
        }
        let control = window.convertToScreen(view.convert(view.bounds, to: nil))
        let on = NSScreen.screens.first { $0.frame.intersects(control) } ?? window.screen
        guard let screen = on?.visibleFrame, screen.width > 1 else { return }
        let label = DeskHosting(rootView: NameLabel(words: words))
        let all = label.fittingSize
        let size = NSSize(width: max(1, all.width - Self.air * 2), height: max(1, all.height - Self.air * 2))
        let corner = NamePlace.corner(size, beside: control, side: side, screen: screen)
        let p = panel ?? make()
        panel = p
        p.contentView = label
        p.setFrame(NSRect(x: corner.x - Self.air, y: corner.y - Self.air, width: all.width, height: all.height), display: true)
        p.orderFrontRegardless()
        // (In case nothing tells us you've left: its window closed under the pointer, say.)
        let mine = turn
        runAfter(6) { [weak self] in
            if let self, self.turn == mine { self.close() }
        }
    }

    /// A click, a key or scrolling puts it away.
    private func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]) { event in
            MainActor.assumeIsolated { NameTag.shared.close() }
            return event
        }
    }

    private func make() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.helpWindow)))
        // (It isn't paper: there's nothing on it to click, and one that caught the mouse would blink.)
        p.ignoresMouseEvents = true
        return p
    }
}

private struct NameLabel: View {
    let words: NameTag.Words

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(words.name)
            if let keys = words.keys { Text(keys).foregroundStyle(Color.white.opacity(0.68)) }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color.white)
        .fixedSize()
        .padding(.horizontal, Space.s)
        .padding(.vertical, 5)
        .background(Color(hex: 0x26282C), in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
        .shadow(color: Color.black.opacity(0.25), radius: 4, y: 2)
        .padding(NameTag.air)
        .accessibilityHidden(true)
    }
}

private struct InstantName: ViewModifier {
    let words: NameTag.Words
    let side: NameSide
    let wait: Double
    /// Where the control is, for as long as you point at it. (A page can have a hundred of these: there's nothing behind the
    /// others.)
    @State private var spot: ScreenSpot?

    /// `--demo-point "Calendar"`: that name comes up by itself, for a picture of it.
    private static let demo: String? = Demo.isOn ? Demo.argument("--demo-point") : nil

    init(words: NameTag.Words, side: NameSide, wait: Double) {
        self.words = words
        self.side = side
        self.wait = wait
        _spot = State(initialValue: Self.demo != nil && Self.demo == words.name ? ScreenSpot() : nil)
    }

    func body(content: Content) -> some View {
        content
            .background {
                if let spot {
                    SpotMarker(spot: spot)
                        .onChange(of: words) { _, now in NameTag.shared.rename(at: spot, words: now, side: side, wait: wait) }
                        .onAppear {
                            if Self.demo != nil { runAfter(2) { NameTag.shared.point(at: spot, words: words, side: side, wait: 0) } }
                        }
                }
            }
            .onHover { inside in
                if inside {
                    let here = spot ?? ScreenSpot()
                    spot = here
                    NameTag.shared.point(at: here, words: words, side: side, wait: wait)
                } else if let was = spot {
                    spot = nil
                    NameTag.shared.leave(was)
                }
            }
            .accessibilityLabel(words.name)
    }
}

/// Sits behind a control to know where it is on the screen. Nothing to see, and the mouse goes straight through it.
private struct SpotMarker: NSViewRepresentable {
    let spot: ScreenSpot

    final class Marker: NSView {
        weak var spot: ScreenSpot?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// (A control that goes from under the pointer doesn't say that you've left it.)
        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if window == nil, let spot { NameTag.shared.leave(spot) }
        }
    }

    func makeNSView(context: Context) -> Marker { Marker() }

    func updateNSView(_ view: Marker, context: Context) {
        view.spot = spot
        spot.view = view
    }
}

// MARK: - Taking it back

/// Something that was just done, and how to take it back.
struct UndoOffer: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var symbol = "checkmark"
    /// What the symbol means, for VoiceOver.
    var label = "Done"
    let undo: @MainActor () -> Void

    static func == (a: UndoOffer, b: UndoOffer) -> Bool { a.id == b.id }
}

extension View {
    /// A paper slip at the bottom of the page for a few seconds after something's done, with an arrow to take it back.
    func undoSlip(_ offer: Binding<UndoOffer?>) -> some View { modifier(UndoTray(offer: offer)) }
}

private struct UndoTray: ViewModifier {
    @Binding var offer: UndoOffer?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottomLeading) {
                if let o = offer {
                    UndoSlip(text: o.text, symbol: o.symbol, label: o.label) {
                        offer = nil
                        o.undo()
                    }
                    .frame(maxWidth: 300, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, Space.xl)
                    .padding(.bottom, Space.l)
                    .id(o.id)
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: offer)
            .task(id: offer?.id) {
                guard let id = offer?.id else { return }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if !Task.isCancelled, offer?.id == id { offer = nil }
            }
    }
}

// MARK: - How long until

/// "in 3 days", "in 5 hours", "2 days late".
enum Countdown {
    /// In the time zone you chose. Kept in step with Settings by ConfigStore.
    static var calendar = Calendar.current

    static func text(to date: Date, now: Date = Date(), cal: Calendar = Countdown.calendar) -> String {
        let seconds = date.timeIntervalSince(now)
        let hours = abs(seconds) / 3600
        let unit: String
        if hours < 1 {
            unit = "\(max(1, Int((abs(seconds) / 60).rounded()))) min"
        } else if hours < 24 {
            let h = Int(hours.rounded())
            unit = h == 1 ? "1 hour" : "\(h) hours"
        } else {
            // (What's ahead goes by the calendar, whatever the hour: what's due tomorrow night isn't 2 days away. Midnight is
            // the end of the day before it: that's when an all-day task is due.)
            let ahead = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date.addingTimeInterval(-1))).day ?? 1
            let d: Int = seconds > 0 ? max(1, ahead) : Int((hours / 24).rounded())
            unit = d == 1 ? "1 day" : "\(d) days"
        }
        return seconds >= 0 ? "in " + unit : unit + " late"
    }

    static func color(to date: Date, now: Date = Date()) -> Color {
        let h = date.timeIntervalSince(now) / 3600
        if h < 0 { return Theme.late }
        if h <= 24 { return Theme.soon }
        if h <= 72 { return Theme.gold }
        return Theme.quiet
    }
}

// MARK: - Sources

extension SourceKind {
    var color: Color {
        switch self {
        case .apple: return .adaptive(0x5F6269, 0xA4A7AD)
        case .manual: return Theme.ink
        }
    }

    var symbol: String {
        switch self {
        case .apple: return "calendar.badge.clock"
        case .manual: return "square.and.pencil"
        }
    }
}

extension DeadlineGroup {
    var chipColor: Color { kind == "Holiday" ? Theme.second : lead.source.color }
}

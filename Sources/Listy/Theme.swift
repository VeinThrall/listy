import SwiftUI
import AppKit

// MARK: - School colors

/// Your school's colors, used for every accent in the app. Pick one in Settings → General.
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
        case .dlsu: return (0xA8862B, 0xD9B95E)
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

extension Color {
    /// One color in light mode and another in dark mode.
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua,
                                        .accessibilityHighContrastVibrantDark]) != nil
                ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }

    static func adaptive(_ pair: (UInt32, UInt32)) -> Color { adaptive(pair.0, pair.1) }
}

// MARK: - Colors

enum Theme {
    /// Set from your settings when the app starts and whenever you change it.
    static var school: SchoolTheme = .dlsu

    /// Buttons, selection, progress: your school's main color.
    static var accent: Color { .adaptive(school.accentHex) }
    /// Text and icons in your school's main color.
    static var ink: Color { .adaptive(school.inkHex) }
    /// A soft wash of the main color, behind selected rows and icons.
    static var accentSoft: Color { accent.opacity(0.11) }
    /// Your school's second color: DLSU gold or UP forest green.
    static var second: Color { .adaptive(school.secondHex) }

    // Status colors, the same for every school, chosen to sit calmly next to green and maroon.
    /// Late or missed.
    static let late = Color.adaptive(0xC8402D, 0xFF7A63)
    /// Due within a day.
    static let soon = Color.adaptive(0xC0651A, 0xF2A250)
    /// Due within three days; also "held".
    static let gold = Color.adaptive(0xA8862B, 0xD9B95E)
    /// "To do" counts.
    static let blue = Color.adaptive(0x3A6EA5, 0x86AEE3)
    /// Activities with no due date.
    static let purple = Color.adaptive(0x6B5BA8, 0xA99AE6)

    // Older names, kept so every screen reads the same palette.
    static var green: Color { accent }
    static var mint: Color { accentSoft }
    static var red: Color { late }
    static var orange: Color { soon }

    // Surfaces: Apple's soft greys, so the school color is the only color that stands out.
    /// Behind every page.
    static let page = Color.adaptive(0xF5F5F7, 0x161618)
    /// Cards.
    static let card = Color.adaptive(0xFFFFFF, 0x1E1E21)
    /// A very light fill for rows and secondary buttons.
    static let fill = Color.primary.opacity(0.055)
    /// Hairline borders.
    static let hairline = Color.primary.opacity(0.07)
}

/// Lifts tinted text a little in dark mode, so colored text on a dark card stays readable.
struct DarkLift: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var amount: Double = 0.28

    func body(content: Content) -> some View {
        content.brightness(scheme == .dark ? amount : 0)
    }
}

extension View {
    func liftInDark(_ amount: Double = 0.28) -> some View { modifier(DarkLift(amount: amount)) }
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

enum Radius {
    static let s: CGFloat = 6
    static let m: CGFloat = 10
    static let l: CGFloat = 16
    static let xl: CGFloat = 22
}

extension Font {
    /// The app's text style: San Francisco, like Apple's own apps. (The name is kept from earlier versions.)
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    static let pageTitle: Font = .system(size: 26, weight: .bold)
    static let cardTitle: Font = .system(size: 14, weight: .semibold)
    /// Big numbers (counts, countdowns): rounded figures read well at a glance.
    static let bigNumber: Font = .system(size: 28, weight: .semibold, design: .rounded)
}

// MARK: - Cards

/// The one card look used everywhere: a clean surface, a hairline edge and a barely-there shadow.
struct CardStyle: ViewModifier {
    @EnvironmentObject var store: ConfigStore
    var padding: CGFloat = Space.l

    func body(content: Content) -> some View {
        let light = store.config.appearance == .light && store.config.backgroundID == "none"
        return content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
            .shadow(color: .black.opacity(light ? 0.035 : 0), radius: 1, y: 1)
            .shadow(color: .black.opacity(light ? 0.045 : 0), radius: 14, y: 6)
    }

    var fill: AnyShapeStyle {
        if store.config.backgroundID != "none" { return AnyShapeStyle(.regularMaterial) }
        switch store.config.appearance {
        case .light, .dark: return AnyShapeStyle(Theme.card)
        case .black: return AnyShapeStyle(Color(white: 0.075))
        }
    }
}

extension View {
    func card(padding: CGFloat = Space.l) -> some View { modifier(CardStyle(padding: padding)) }
}

/// Small grey heading above a group, with an optional symbol and something on the right.
struct SectionHeading<Trailing: View>: View {
    let title: String
    var symbol: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: Space.s) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            }
            Text(title).font(.cardTitle)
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

/// Title and subtitle at the top of a page.
struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.pageTitle)
                if let subtitle {
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                }
            }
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

/// A friendly empty state: symbol, one line, one sentence, and maybe a button.
struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(Theme.ink.opacity(0.85))
                .frame(width: 52, height: 52)
                .background(Theme.mint, in: Circle())
            Text(title).font(.cardTitle)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 360)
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

/// A small tinted capsule: course codes, counts, statuses.
struct Chip: View {
    let text: String
    var color: Color = .secondary
    var symbol: String?

    var body: some View {
        HStack(spacing: Space.xs) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).lineLimit(1)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(color.opacity(0.11), in: Capsule())
    }
}

/// Rounded capsule buttons. Prominent ones are filled with your school color; the rest are quiet grey.
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    /// A color for a special button (like a red "Sign out"). Leave it out for the usual look.
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        let color = tint ?? (prominent ? Theme.accent : Color.primary)
        return configuration.label
            .font(.system(size: 13, weight: prominent ? .semibold : .medium))
            .foregroundStyle(prominent ? Color.white : color)
            .padding(.horizontal, Space.m + 2)
            .frame(minHeight: 30)
            .background(prominent ? color : (tint == nil ? Theme.fill : color.opacity(0.11)), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// A round button that's just an icon. Its name shows when you point at it, and VoiceOver reads it.
struct IconButton: View {
    let symbol: String
    let name: String
    var prominent = false
    /// A color for a special button. Leave it out for the usual look.
    var tint: Color?
    var size: CGFloat = 32
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(RoundIconStyle(prominent: prominent, tint: tint, hovering: hovering))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .help(name)
        .accessibilityLabel(name)
    }
}

/// The round buttons at the top right of every sheet: ✓ keeps what you did, ✕ closes it.
struct SheetButtons: View {
    /// What ✓ does, for VoiceOver and the tooltip.
    var save = "Save"
    var canSave = true
    let onSave: () -> Void
    /// Leave it out where there's nothing to call off.
    var onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: Space.s) {
            if let onClose {
                IconButton(symbol: "xmark", name: "Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            IconButton(symbol: "checkmark", name: save, prominent: true, action: onSave)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.4)
        }
        .fixedSize()
    }
}

struct RoundIconStyle: ButtonStyle {
    var prominent = false
    var tint: Color?
    var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let color: Color = tint ?? (prominent ? Theme.accent : Color.primary)
        return configuration.label
            .foregroundStyle(prominent ? Color.white : color)
            .background(prominent ? color : color.opacity(hovering ? 0.12 : 0.06), in: Circle())
            .brightness(prominent && hovering ? 0.05 : 0)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Circle())
    }
}

/// "in 3 days", "in 5 hours", "2 days late".
enum Countdown {
    static func text(to date: Date, now: Date = Date()) -> String {
        let seconds = date.timeIntervalSince(now)
        let hours = abs(seconds) / 3600
        let unit: String
        if hours < 1 {
            unit = "\(max(1, Int((abs(seconds) / 60).rounded()))) min"
        } else if hours < 24 {
            let h = Int(hours.rounded())
            unit = h == 1 ? "1 hour" : "\(h) hours"
        } else {
            let d = Int((hours / 24).rounded())
            unit = d == 1 ? "1 day" : "\(d) days"
        }
        return seconds >= 0 ? "in " + unit : unit + " late"
    }

    static func color(to date: Date, now: Date = Date()) -> Color {
        let h = date.timeIntervalSince(now) / 3600
        if h < 0 { return Theme.red }
        if h <= 24 { return Theme.orange }
        if h <= 72 { return Theme.gold }
        return .secondary
    }
}

// MARK: - Sources

extension SourceKind {
    var color: Color {
        switch self {
        case .canvas: return .adaptive(0xB5553A, 0xE38A6E)
        case .classroom: return .adaptive(0x2E7F76, 0x6CC3B8)
        case .gmail: return .adaptive(0x8A4C86, 0xC58CC1)
        case .google: return .adaptive(0x3D6AA8, 0x86AEE3)
        case .apple: return .adaptive(0x6E7178, 0xA4A7AD)
        case .manual: return Theme.ink
        }
    }

    var symbol: String {
        switch self {
        case .canvas: return "graduationcap"
        case .classroom: return "studentdesk"
        case .gmail: return "envelope"
        case .google: return "calendar"
        case .apple: return "calendar.badge.clock"
        case .manual: return "square.and.pencil"
        }
    }
}

extension DeadlineGroup {
    var chipColor: Color { kind == "Holiday" ? Theme.second : lead.source.color }
}

struct Pill: View {
    let text: String
    var plain = false
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, Space.s)
            .frame(height: 20)
            .background(plain ? Color.clear : Color.secondary.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.secondary.opacity(plain ? 0.3 : 0), lineWidth: 1))
            .lineLimit(1)
    }
}

struct SourceBadge: View {
    let source: SourceKind
    var body: some View {
        HStack(spacing: Space.xs) {
            Circle().fill(source.color).frame(width: 6, height: 6)
            Text(source.shortLabel)
        }
        .font(.rounded(11, .semibold))
        .padding(.horizontal, Space.s)
        .frame(height: 20)
        .background(source.color.opacity(0.12), in: Capsule())
        .help(source.label)
    }
}

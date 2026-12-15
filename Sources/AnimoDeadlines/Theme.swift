import SwiftUI
import AppKit

// MARK: - Colors

enum Theme {
    /// La Salle green
    static let green = Color(red: 0.0, green: 0.44, blue: 0.235)
    static let gold = Color(red: 0.72, green: 0.47, blue: 0.0)
    static let red = Color(red: 0.72, green: 0.16, blue: 0.12)
    static let blue = Color(hex: 0x2166CC)
    static let orange = Color(hex: 0xD9820B)
    static let purple = Color(hex: 0x7A5AF8)
    /// Soft tint behind green accents.
    static let mint = Color(hex: 0x00703C).opacity(0.10)
    /// Green for text and icons: La Salle green in light mode, a brighter green in dark mode so it stays readable.
    static let ink = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
            ? NSColor(srgbRed: 0.36, green: 0.80, blue: 0.55, alpha: 1)
            : NSColor(srgbRed: 0.0, green: 0.44, blue: 0.235, alpha: 1)
    })
}

/// Lifts tinted text a little in dark mode, so green, blue or red on a dark card stays readable.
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
    static let page: CGFloat = 28
}

enum Radius {
    static let s: CGFloat = 6
    static let m: CGFloat = 10
    static let l: CGFloat = 14
    static let xl: CGFloat = 20
}

extension Font {
    /// SF Pro Rounded: friendlier than the default for headings and numbers.
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    static let pageTitle: Font = .system(size: 28, weight: .bold, design: .rounded)
    static let cardTitle: Font = .system(size: 15, weight: .semibold, design: .rounded)
    static let bigNumber: Font = .system(size: 30, weight: .bold, design: .rounded)
}

// MARK: - Cards

/// The one card look used everywhere: a soft surface, a hairline border and a gentle shadow.
struct CardStyle: ViewModifier {
    @EnvironmentObject var store: ConfigStore
    var padding: CGFloat = Space.l

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
            .shadow(color: .black.opacity(store.config.appearance == .light ? 0.05 : 0), radius: 8, y: 3)
    }

    var fill: AnyShapeStyle {
        if store.config.backgroundID != "none" { return AnyShapeStyle(.regularMaterial) }
        switch store.config.appearance {
        case .light: return AnyShapeStyle(Color.white)
        case .dark: return AnyShapeStyle(Color(hex: 0x232624))
        case .black: return AnyShapeStyle(Color(white: 0.07))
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
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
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
        .font(.rounded(11, .semibold))
        .foregroundStyle(color)
        .liftInDark(0.22)
        .padding(.horizontal, Space.s)
        .frame(height: 20)
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// Rounded capsule buttons. Prominent ones are green.
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    var tint: Color = Theme.green

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(13, .semibold))
            .foregroundStyle(prominent ? Color.white : tint)
            .liftInDark(prominent ? 0 : 0.3)
            .padding(.horizontal, Space.m + 2)
            .frame(minHeight: 30)
            .background(prominent ? tint : tint.opacity(0.12), in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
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
        return Theme.green
    }
}

// MARK: - Sources

extension SourceKind {
    var color: Color {
        switch self {
        case .canvas: return Color(red: 0.78, green: 0.27, blue: 0.13)
        case .classroom: return Color(red: 0.0, green: 0.50, blue: 0.52)
        case .gmail: return Color(red: 0.60, green: 0.22, blue: 0.54)
        case .google: return Color(red: 0.13, green: 0.40, blue: 0.80)
        case .apple: return Color(red: 0.42, green: 0.44, blue: 0.47)
        case .manual: return Color(red: 0.0, green: 0.44, blue: 0.235)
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
    var chipColor: Color { kind == "Holiday" ? Theme.green : lead.source.color }
}

struct Pill: View {
    let text: String
    var plain = false
    var body: some View {
        Text(text)
            .font(.rounded(11, plain ? .medium : .semibold))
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

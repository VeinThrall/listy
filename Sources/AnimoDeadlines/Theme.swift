import SwiftUI

enum Theme {
    /// La Salle green
    static let green = Color(red: 0.0, green: 0.44, blue: 0.235)
    static let gold = Color(red: 0.72, green: 0.47, blue: 0.0)
    static let red = Color(red: 0.72, green: 0.16, blue: 0.12)
}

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
            .font(.caption.weight(plain ? .regular : .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(plain ? Color.clear : Color.secondary.opacity(0.12))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .lineLimit(1)
    }
}

struct SourceBadge: View {
    let source: SourceKind
    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(source.color).frame(width: 7, height: 7)
            Text(source.shortLabel).font(.caption)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(source.color.opacity(0.12))
        .clipShape(Capsule())
        .help(source.label)
    }
}

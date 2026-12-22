import SwiftUI
import AppKit

/// The keys that bring your notes and rail in front of everything.
enum PeekKey: String, Codable, CaseIterable, Identifiable {
    /// Control-Option-Space.
    case space
    /// Control-Option-L.
    case letter
    /// Shift-Option-Space.
    case shiftSpace
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .space: return "\u{2303}\u{2325}Space"
        case .letter: return "\u{2303}\u{2325}L"
        case .shiftSpace: return "\u{21E7}\u{2325}Space"
        case .off: return "None"
        }
    }
}

/// Brings your notes and rail in front of everything, and puts them back.
@MainActor
final class Peek: ObservableObject {
    static let shared = Peek()
    /// Whether your paper is in front of everything right now.
    @Published private(set) var up = false

    func toggle() { up ? drop() : raise() }
    func raise(typing: Bool = false) {}
    func drop() {}
}

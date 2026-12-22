import SwiftUI
import AppKit

/// One task on a card of its own, so you never need the main window for it.
@MainActor
final class TaskCard {
    static let shared = TaskCard()

    /// Opens the card for a task, beside where you clicked.
    func open(_ key: String) {}
    func close() {}
}

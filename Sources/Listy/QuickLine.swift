import SwiftUI

/// One line to type a new task on: "Quiz 3 FDNACCT fri 3pm". The same line is used in front of everything (Peek), in the
/// menu bar and wherever else a task can be added.
struct QuickLine: View {
    var autofocus = false
    /// After it's been added (its title).
    var onAdded: (String) -> Void = { _ in }

    var body: some View { EmptyView() }
}

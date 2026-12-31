import SwiftUI
import AppKit
import Combine

// Ticking tasks off a list. The lines stay where they are while you're at it: with one gone at once, the next would move up
// under your pointer, and the second tick would land on the wrong task. Every list with boxes to tick uses this: the lined
// note, the sticky notes on the Tasks page, Today, the menu bar, the quick bar, and the To do and Missed lists.

/// What you've ticked on a list. A line is crossed out right away and stays in its place. Once you've stopped ticking,
/// everything you crossed out goes together, and one Undo brings it all back.
@MainActor
final class TickedLines: ObservableObject {
    typealias Done = @MainActor ([DeadlineGroup]) -> Void

    /// In the order you ticked them.
    @Published private(set) var crossed: [DeadlineGroup] = []
    /// The list is closing up: a click now would be meant for the line that was there before.
    @Published private(set) var closing = false
    /// The box under your pointer.
    private var pointed: String?
    private var last = Date.distantPast
    private var waiting = false
    /// Listy is closing: nothing waits any more.
    private var over = false
    private var done: Done?
    private var watch: [AnyCancellable] = []

    init() {
        // Taken back with Undo before the list had closed up: it isn't crossed out any more, or it couldn't be ticked again.
        watch.append(NotificationCenter.default.publisher(for: .listyTaskUnfinished).sink { [weak self] note in
            if let key = note.userInfo?["key"] as? String { self?.uncross(key) }
        })
        // (Listy is closing: what's crossed out is done.)
        watch.append(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification).sink { [weak self] _ in
            self?.over = true
            self?.goNow()
        })
    }

    /// They go this long after the last tick. While you're pointing at the next box they stay a little longer.
    nonisolated static let wait: TimeInterval = 1.5, longest: TimeInterval = 6

    nonisolated static func mayGo(after passed: TimeInterval, pointing: Bool, pressed: Bool) -> Bool {
        !pressed && passed >= (pointing ? longest : wait)
    }

    func has(_ key: String) -> Bool { crossed.contains { $0.taskKey == key } }

    /// (`quietly`: it has made its sound already.)
    func tick(_ g: DeadlineGroup, quietly: Bool = false, done: @escaping Done) {
        guard !has(g.taskKey) else { return }
        guard !over else { return done([g]) }
        crossed.append(g)
        last = Date()
        self.done = done
        if !quietly { Sounds.play(.tap) }
        guard !waiting else { return }
        waiting = true
        look()
    }

    func point(at key: String, _ on: Bool) {
        if on { pointed = key } else if pointed == key { pointed = nil }
    }

    func uncross(_ key: String) {
        if has(key) { crossed.removeAll { $0.taskKey == key } }
    }

    /// (It holds on to itself until they're gone, also when its window has been closed meanwhile.)
    private func look() {
        runAfter(0.2) {
            guard self.waiting else { return }
            let next = self.pointed.map { !self.has($0) } ?? false
            if Self.mayGo(after: Date().timeIntervalSince(self.last), pointing: next, pressed: NSEvent.pressedMouseButtons != 0) {
                self.goNow()
            } else {
                self.look()
            }
        }
    }

    /// What's crossed out is done.
    func goNow() {
        guard waiting else { return }
        waiting = false
        let all = crossed, finish = done
        done = nil
        guard !all.isEmpty else { return }
        closing = true
        finish?(all)
        // (They're off the list by then. One that's still there wasn't done after all, and can be ticked again.)
        runAfter(0.4) {
            self.closing = false
            for g in all { self.uncross(g.taskKey) }
        }
    }
}

/// The line a box to tick is on.
struct TickLine: Equatable {
    let key: String
    let crossed: Bool
    let list: TickedLines

    static func == (a: TickLine, b: TickLine) -> Bool { a.key == b.key && a.crossed == b.crossed && a.list === b.list }

    @MainActor func point(_ on: Bool) { list.point(at: key, on) }

    /// Clicked again: not done after all. (Not with the second half of a double click.)
    @MainActor @discardableResult func takeBack() -> Bool {
        guard crossed, !TaskListSheet.isSecondClickNow else { return false }
        Sounds.play(.tap)
        list.uncross(key)
        return true
    }
}

private struct TickLineKey: EnvironmentKey {
    static let defaultValue: TickLine? = nil
}

extension EnvironmentValues {
    var tickLine: TickLine? {
        get { self[TickLineKey.self] }
        set { self[TickLineKey.self] = newValue }
    }
}

extension View {
    /// A line of a list you can tick off. It lets go of the mouse while the lines move up.
    func tickable(_ g: DeadlineGroup, _ ticks: TickedLines) -> some View {
        environment(\.tickLine, TickLine(key: g.taskKey, crossed: ticks.has(g.taskKey), list: ticks))
            .allowsHitTesting(!ticks.closing)
    }

    /// A task's name, with a line through it once it's ticked.
    func crossedWhenTicked() -> some View { modifier(CrossedWhenTicked()) }
}

private struct CrossedWhenTicked: ViewModifier {
    @Environment(\.tickLine) private var line

    func body(content: Content) -> some View {
        content
            .strikethrough(line?.crossed == true)
            .opacity(line?.crossed == true ? 0.6 : 1)
    }
}

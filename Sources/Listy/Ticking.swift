import SwiftUI
import AppKit
import Combine

// Ticking tasks off a list. The lines stay where they are while you're at it: with one gone at once, the next would move up
// under your pointer, and the second tick would land on the wrong task. Every list with boxes to tick uses this: the lined
// note, the sticky notes on the Tasks page, Today, the menu bar, the quick bar, and the To do and Missed lists. (A ticket on a
// rail goes to the spike at once. Its place on the rail stays free just as long.)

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
    /// How the tickets hung when the last one went.
    private var order: [String] = []
    private var watch: [AnyCancellable] = []

    init() {
        // Taken back with Undo before the list had closed up: it isn't crossed out any more, or it couldn't be ticked again.
        watch.append(NotificationCenter.default.publisher(for: .listyTaskUnfinished).sink { [weak self] note in
            guard let key = note.userInfo?["key"] as? String else { return }
            // (Not before it's back on the list, or the others would start to close up.)
            runAfter(0.1) { self?.uncross(key) }
        })
        watch.append(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification).sink { [weak self] _ in self?.finish() })
    }

    /// They go this long after the last tick. While you're pointing at the next box they stay a little longer.
    nonisolated static let wait: TimeInterval = 1.5, longest: TimeInterval = 6
    /// How long clicks don't count while the list closes up: until it has come to rest. With the pointer still where it was,
    /// a moment longer: that click was meant for what was there before.
    nonisolated static let closes: TimeInterval = 0.5, settles: TimeInterval = 0.9

    nonisolated static func settled(after passed: TimeInterval, moved: Bool) -> Bool { passed >= (moved ? closes : settles) }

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

    // MARK: Places on a rail

    /// A ticket has gone to the spike: its place stays free for now. `hung`: the tickets as they hang, with the free places.
    func leaveFree(_ g: DeadlineGroup, among hung: [DeadlineGroup]) {
        guard !closing, !over, !has(g.taskKey) else { return }
        order = hung.map(\.taskKey)
        tick(g, quietly: true) { _ in }
    }

    func isFree(_ key: String) -> Bool { !closing && has(key) }

    /// The tickets with the free places in between.
    func hung(_ tickets: [DeadlineGroup]) -> [DeadlineGroup] {
        closing || crossed.isEmpty ? tickets : Self.hung(tickets, free: crossed, order: order)
    }

    nonisolated static func hung(_ tickets: [DeadlineGroup], free: [DeadlineGroup], order: [String]) -> [DeadlineGroup] {
        var all = tickets
        // (From the last one back, so the one after it is there already.)
        for i in order.indices.reversed() {
            guard let g = free.first(where: { $0.taskKey == order[i] }), !all.contains(where: { $0.taskKey == order[i] }) else { continue }
            let next = order[(i + 1)...].lazy.compactMap { key in all.firstIndex { $0.taskKey == key } }.first
            all.insert(g, at: next ?? all.count)
        }
        return all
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

    /// Listy is closing: what's crossed out is done, and so is anything that still comes (a note that was burning).
    func finish() {
        over = true
        goNow()
    }

    /// What's crossed out is done.
    func goNow() {
        guard waiting else { return }
        waiting = false
        let all = crossed, tell = done
        done = nil
        guard !all.isEmpty else { return }
        closing = true
        tell?(all)
        settle(all, since: Date(), from: NSEvent.mouseLocation)
    }

    private func settle(_ all: [DeadlineGroup], since start: Date, from spot: NSPoint) {
        let at = NSEvent.mouseLocation
        guard Self.settled(after: Date().timeIntervalSince(start), moved: hypot(at.x - spot.x, at.y - spot.y) > 12) else {
            return runAfter(0.05) { self.settle(all, since: start, from: spot) }
        }
        // (They're off the list by now. One that's still there wasn't done after all, and can be ticked again.)
        closing = false
        for g in all { uncross(g.taskKey) }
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

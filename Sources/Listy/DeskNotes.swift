import SwiftUI
import AppKit
import Combine

/// Where a task note sits on your Mac's desktop: its window's bottom-left corner, in screen points.
struct DeskSpot: Codable, Hashable {
    var x: Double
    var y: Double
}

// MARK: - Which tasks are notes

/// Task notes are your own tasks pinned to the board. The same notes show on Today and on the desktop.
@MainActor
enum TaskNotes {
    /// Pinned tasks that aren't done yet.
    static func open(engine: SyncEngine, completions: CompletionStore) -> [ManualTask] {
        engine.manualTasks.filter { $0.board != nil && !isFinished($0, engine: engine, completions: completions) }
    }

    static func groups(for t: ManualTask, engine: SyncEngine) -> [DeadlineGroup] {
        (engine.groups + engine.anytime).filter { g in
            g.entries.contains { $0.source == .manual && ManualTask.seriesID(of: $0.id) == t.id }
        }
    }

    /// The ticket a note stands for. For a repeating task that's its next open date, or when there's none, the last one you
    /// missed.
    static func group(for t: ManualTask, engine: SyncEngine, completions: CompletionStore, config: Config, now: Date = Date()) -> DeadlineGroup {
        let open = groups(for: t, engine: engine).filter { !completions.isDone($0) }
        if let g = next(open, now: now) { return g }
        return DeadlineGroup(entries: [t.entry(stations: Stations.list(config), at: t.due, id: t.id)])
    }

    /// The first of a task's dates that isn't over, or else its last. (An all-day one isn't over before its day is.)
    static func next(_ dates: [DeadlineGroup], now: Date, cal: Calendar = Countdown.calendar) -> DeadlineGroup? {
        dates.first { $0.undated || $0.due(cal: cal, now: now) > now } ?? dates.last
    }

    /// The task with the day that counts now: a repeating one's next open date.
    static func dated(_ t: ManualTask, engine: SyncEngine, completions: CompletionStore, config: Config) -> ManualTask {
        guard t.repeatRule != nil, !t.isUndated else { return t }
        var t = t
        t.due = group(for: t, engine: engine, completions: completions, config: config).start
        return t
    }

    static func isFinished(_ t: ManualTask, engine: SyncEngine, completions: CompletionStore) -> Bool {
        let gs = groups(for: t, engine: engine)
        if gs.isEmpty { return completions.isDone(key: t.id) }
        return gs.allSatisfy { completions.isDone($0) }
    }

    /// "Thu 6:00 PM" this week, "Dec 28" later or longer ago, nil with no due date.
    static func dueText(_ t: ManualTask, tz: TimeZone, now: Date = Date()) -> String? {
        guard !t.isUndated else { return nil }
        let fmt = Fmt(tz: tz)
        let away = t.due.timeIntervalSince(now)
        let soon = away < 6 * 86_400 && away > -86_400
        let day = fmt.string(t.due, soon ? "EEE" : "MMM d")
        return t.allDay || !soon ? day : day + " " + fmt.time(t.due)
    }

    /// Marks the note's task done. (Its note has burned, so there's nothing for the spike.)
    static func finish(_ t: ManualTask, engine: SyncEngine, completions: CompletionStore, store: ConfigStore) -> String {
        let g = group(for: t, engine: engine, completions: completions, config: store.config)
        if !completions.isDone(g) { completions.toggle(g, cal: store.calendar, spike: false) }
        return g.taskKey
    }

    /// A new note nobody has written on: there's nothing on it to do, or to be done with.
    nonisolated static func isBlank(_ t: ManualTask) -> Bool { t.title == "New note" && (t.note ?? "").isEmpty }

    /// The task with what you wrote on its note: the first line is the title, the rest its note. On a new one the title can
    /// say when it's due too, as anywhere else you type a task. Nil when there are no words to keep.
    static func written(_ text: String, on t: ManualTask, engine: SyncEngine, store: ConfigStore, now: Date = Date()) -> ManualTask? {
        let courses = Array(Set(engine.groups.compactMap { $0.course })).sorted()
        return written(text, on: t, now: now, cal: store.calendar, stations: Stations.list(store.config), courses: courses)
    }

    nonisolated static func written(_ text: String, on t: ManualTask, now: Date, cal: Calendar, stations: [StationDef], courses: [String]) -> ManualTask? {
        let words = BoardText.words(text)
        guard !words.title.isEmpty else { return nil }
        var t = t
        let new = t.title.isEmpty || isBlank(t)
        t.title = words.title
        t.note = words.note
        guard new, let said = NewTask.dated(words.title, now: now, cal: cal, stations: stations, courses: courses) else { return t }
        t.title = said.title
        t.course = said.course
        if said.stationID != nil {
            t.stationID = said.stationID
            t.kind = said.kind
        }
        t.due = said.due
        t.noDueDate = said.noDueDate
        t.repeatRule = said.repeatRule
        return t
    }

    /// A new note, pinned to the board (and so on the desktop, if that's on).
    static func newTask(engine: SyncEngine, cal: Calendar, title: String = "New note", desk: DeskSpot? = nil) -> ManualTask {
        var t = ManualTask.blank(cal: cal)
        t.title = title
        t.noDueDate = true
        t.kind = "To-do"
        let taken = engine.manualTasks.compactMap(\.board)
        t.board = BoardLayout.free(among: taken, seed: engine.manualTasks.count)
        t.desk = desk
        return t
    }
}

// MARK: - Writing on a note

/// Typing in a note. The first line becomes the title.
struct NoteTextEditor: View {
    @Binding var text: String
    let ink: Color
    let bottom: CGFloat
    let hint: String
    let font: Font
    let onSave: () -> Void
    @FocusState private var focused: Bool
    /// When it came up, and with what in it.
    @State private var since = Date()
    @State private var first = ""

    init(text: Binding<String>, ink: Color, bottom: CGFloat, hint: String = "First line is the title",
         font: Font = .system(size: 12.5, weight: .medium, design: .rounded), onSave: @escaping () -> Void) {
        self._text = text
        self.ink = ink
        self.bottom = bottom
        self.hint = hint
        self.font = font
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            TextEditor(text: $text)
                .font(font)
                .foregroundStyle(ink)
                .scrollContentBackground(.hidden)
                // (With a mouse plugged in, macOS would keep a scroll bar on a white strip here.)
                .scrollIndicators(.never)
                .focused($focused)
                .padding(EdgeInsets(top: 12, leading: 7, bottom: 0, trailing: 7))
            HStack {
                if text.isEmpty { Text(hint).font(.system(size: 9.5)).foregroundStyle(ink.opacity(0.45)) }
                Spacer(minLength: 0)
                Button(action: onSave) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ink)
                        .frame(width: 24, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: [.command])
                .instantName("Keep it, or just click away", keys: "⌘↩")
            }
            .padding(.horizontal, 10)
            .padding(.bottom, bottom)
        }
        .background(ClickAway(action: onSave))
        .onAppear {
            since = Date()
            first = text
            runAfter(0.05) { focused = true }
        }
        .onChange(of: focused) { _, now in
            guard !now else { return }
            if Self.asksAgain(after: Date().timeIntervalSince(since), written: text != first) {
                runAfter(0.1) { focused = true }
            } else {
                onSave()
            }
        }
        .onExitCommand(perform: onSave)
    }

    /// Without the keyboard, what's written is kept. But in its first moment it may just have been refused it (pressed by
    /// VoiceOver, or on a slow Mac). Then it asks again: kept at once, a new note with nothing on it yet would be thrown away.
    nonisolated static func asksAgain(after passed: TimeInterval, written: Bool) -> Bool { !written && passed < 1 }
}

/// Behind what you're writing on in Listy's window: a click anywhere else there keeps it. (An empty part of a page doesn't take
/// the keyboard by itself.)
private struct ClickAway: NSViewRepresentable {
    let action: @MainActor () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.action = action }
    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var action: @MainActor () -> Void = {}
        private var monitor: Any?
        /// Whether the click that's going on began somewhere else. (One that began in the words may end anywhere: you're
        /// picking some of them.)
        private var away = false
        /// What to do about it: for the note as it was then. (The click may put another one in its place.)
        private var leave: @MainActor () -> Void = {}

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            // (On the desktop it's kept when its window lets go of the keyboard.)
            guard let window, !(window is NotePanel) else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.saw(event) }
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func saw(_ event: NSEvent) {
            if event.type == .leftMouseDown {
                away = event.window === window && !convert(bounds, to: nil).insetBy(dx: -4, dy: -4).contains(event.locationInWindow)
                leave = action
            } else if away {
                away = false
                // (What was clicked has its click first.)
                runAfter(0.05) { [weak self, leave] in if self != nil { leave() } }
            }
        }
    }
}

// MARK: - Picking a day

/// The day (and time) a task is due, in your time zone in Listy. An all-day task has only a day.
struct DuePicker: View {
    @Binding var due: Date
    let dayOnly: Bool
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        DatePicker("Due", selection: $due, displayedComponents: dayOnly ? [.date] : [.date, .hourAndMinute])
            .datePickerStyle(.field)
            .labelsHidden()
            .environment(\.timeZone, store.timeZone)
            .environment(\.calendar, store.calendar)
    }
}

// MARK: - Notes on the desktop

extension Notification.Name {
    /// Demo screenshots only: the first task note is marked done.
    static let listyDemoFinish = Notification.Name("listyDemoFinish")
    /// Demo screenshots only: Done on the next ticket on the rail.
    static let listyDemoServe = Notification.Name("listyDemoServe")
    /// Demo screenshots only: "More" in the New Task sheet is pressed.
    static let listyDemoMore = Notification.Name("listyDemoMore")
}

/// Lets a view on the desktop move its own window.
final class WindowRef {
    weak var window: NSWindow?

    /// Whether a notice is about this window. (Listening for the window itself, as `object:`, would keep it in memory, and
    /// everything on it going, long after it's closed.)
    func sent(_ notice: Notification) -> Bool {
        guard let window else { return false }
        return (notice.object as? NSWindow) === window
    }
}

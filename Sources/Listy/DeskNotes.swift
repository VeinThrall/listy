import SwiftUI
import AppKit
import Combine

// MARK: - Settings

/// How task notes look, on the Today board and on your Mac's desktop.
enum TaskNoteLook: String, Codable, CaseIterable, Identifiable {
    /// A sticky note: Done crumples it, and its ticket goes on the spike.
    case sticky
    /// An order ticket: Done burns it away.
    case ticket

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sticky: return "Sticky notes"
        case .ticket: return "Order tickets"
        }
    }

    var short: String {
        switch self {
        case .sticky: return "Sticky"
        case .ticket: return "Ticket"
        }
    }

    var symbol: String {
        switch self {
        case .sticky: return "note.text"
        case .ticket: return "ticket"
        }
    }
}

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

    /// The ticket a note stands for (its next open date, for a repeating task).
    static func group(for t: ManualTask, engine: SyncEngine, completions: CompletionStore, config: Config) -> DeadlineGroup {
        if let g = groups(for: t, engine: engine).first(where: { !completions.isDone($0) }) { return g }
        return DeadlineGroup(entries: [t.entry(stations: Stations.list(config), at: t.due, id: t.id)])
    }

    static func isFinished(_ t: ManualTask, engine: SyncEngine, completions: CompletionStore) -> Bool {
        let gs = groups(for: t, engine: engine)
        if gs.isEmpty { return completions.isDone(key: t.id) }
        return gs.allSatisfy { completions.isDone($0) }
    }

    static func station(for t: ManualTask, config: Config) -> StationDef {
        let list = Stations.list(config)
        let g = DeadlineGroup(entries: [t.entry(stations: list, at: t.due, id: t.id)])
        return Stations.station(for: g, in: list)
    }

    /// "Thu 6:00 PM" this week, "Dec 28" later, nil with no due date.
    static func dueText(_ t: ManualTask, tz: TimeZone) -> String? {
        guard !t.isUndated else { return nil }
        let fmt = Fmt(tz: tz)
        let soon = t.due.timeIntervalSinceNow < 6 * 86_400
        let day = fmt.string(t.due, soon ? "EEE" : "MMM d")
        return t.allDay || !soon ? day : day + " " + fmt.time(t.due)
    }

    /// Marks the note's task done. A sticky note's ticket goes on the spike; a burned ticket is already gone.
    static func finish(_ t: ManualTask, look: TaskNoteLook, engine: SyncEngine, completions: CompletionStore, store: ConfigStore) -> String {
        let g = group(for: t, engine: engine, completions: completions, config: store.config)
        if !completions.isDone(g) { completions.toggle(g, cal: store.calendar, spike: look == .sticky) }
        return g.taskKey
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

// MARK: - What a note looks like

/// One task note's face: a sticky note or an order ticket. Used on the Today board.
struct TaskNoteFace: View {
    let task: ManualTask
    let look: TaskNoteLook
    let station: StationDef
    let dueText: String?
    let countdown: String?
    let editing: Bool
    @Binding var text: String
    let hovering: Bool
    let lifted: Bool
    let onSave: () -> Void
    let onEdit: () -> Void
    let onDone: () -> Void

    var body: some View {
        let now = Date()
        let undated = task.isUndated
        if look == .sticky {
            StickyFace(paper: task.board?.paper ?? PostIt.canary, header: task.course, title: task.title, note: task.note,
                       due: dueText, dueUrgent: !undated && task.due.timeIntervalSince(now) < 86_400,
                       lifted: lifted, hovering: hovering, editing: editing, text: $text,
                       onSave: onSave, onEdit: onEdit, compact: true, onDone: onDone)
        } else {
            ReceiptNoteFace(seed: PaperTone.seed(task.id), station: station, title: task.title, note: task.note,
                            countdown: countdown, countdownInk: PaperDue.ink(due: task.due, undated: undated, now: now),
                            stamp: PaperDue.stamp(due: task.due, undated: undated, now: now),
                            hovering: hovering, editing: editing, text: $text,
                            onSave: onSave, onEdit: onEdit, onDone: onDone)
        }
    }
}

/// Typing in a note. The first line becomes the title.
struct NoteTextEditor: View {
    @Binding var text: String
    let ink: Color
    let bottom: CGFloat
    let hint: String
    let font: Font
    let onSave: () -> Void
    @FocusState private var focused: Bool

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
                .focused($focused)
                .padding(EdgeInsets(top: 12, leading: 7, bottom: 0, trailing: 7))
            HStack {
                Text(hint).font(.system(size: 9.5)).foregroundStyle(ink.opacity(0.45))
                Spacer(minLength: 0)
                Button("Save", action: onSave)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ink)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .help("Save (⌘Return)")
            }
            .padding(.horizontal, 10)
            .padding(.bottom, bottom)
        }
        .onAppear { runAfter(0.05) { focused = true } }
        .onChange(of: focused) { _, now in if !now { onSave() } }
        .onExitCommand(perform: onSave)
    }
}

// MARK: - Burning a ticket

/// Burns a view away from the bottom up: the paper chars, a line of flame climbs, and the burnt part falls away.
/// `progress` goes from 0 (whole) to 1 (gone).
struct BurnAway: ViewModifier, Animatable {
    var progress: CGFloat
    /// Sparks rising from the flames (left off for all but one slip on the spike).
    var embers: Bool = true

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let charred: CGFloat = min(1, progress * 1.3)
        let eaten: CGFloat = max(0, (progress - 0.3) / 0.7)
        let lit: Bool = progress > 0.01 && progress < 0.97
        return content
            .overlay {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(colors: [Color(hex: 0xFFC46B).opacity(0.95), Color(hex: 0x5A3A22), Color.black.opacity(0.92)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: geo.size.height * charred)
                    }
                }
                .allowsHitTesting(false)
            }
            .mask {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        Rectangle().frame(height: geo.size.height * (1 - eaten))
                        Spacer(minLength: 0)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                GeometryReader { geo in
                    if lit {
                        FlameRow()
                            .frame(width: geo.size.width, height: 22)
                            .offset(y: geo.size.height * (1 - charred) - 18)
                        if embers {
                            Embers(active: true)
                                .offset(x: geo.size.width / 2 - 40, y: geo.size.height * (1 - charred) - 140)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

/// A row of little flames along the burning edge.
struct FlameRow: View {
    @State private var flicker = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<7, id: \.self) { i in
                flame(i)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)) { flicker = true }
        }
    }

    func flame(_ i: Int) -> some View {
        let tall: Bool = (i % 2 == 0) == flicker
        let h: CGFloat = tall ? 20 : 13
        let w: CGFloat = i % 3 == 0 ? 12 : 9
        return Flame()
            .fill(RadialGradient(colors: [Color(hex: 0xFFF4C2), Color(hex: 0xFFB13B), Color(hex: 0xFF5E1A).opacity(0.8)],
                                 center: UnitPoint(x: 0.5, y: 0.8), startRadius: 1, endRadius: 14))
            .frame(width: w, height: h)
            .shadow(color: Color(hex: 0xFF8A2A).opacity(0.6), radius: 5)
            .frame(maxWidth: .infinity, alignment: .bottom)
            .frame(height: 22, alignment: .bottom)
    }
}

// MARK: - Notes on the desktop

extension Notification.Name {
    /// Demo screenshots only: the first task note is marked done.
    static let listyDemoFinish = Notification.Name("listyDemoFinish")
    /// Demo screenshots only: Done on the next ticket on the rail.
    static let listyDemoServe = Notification.Name("listyDemoServe")
}

/// Lets a view on the desktop move its own window.
final class WindowRef {
    weak var window: NSWindow?
}

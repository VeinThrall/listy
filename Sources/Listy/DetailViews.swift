import SwiftUI
import AppKit

// A task in full: the sheet in the main window, and the pieces it shares with the task's card (TaskCard.swift). The pieces
// are printed on the card's ticket and drawn round and quiet in the window, and they do the same thing in both.

// MARK: - On paper or in a window

private struct OnPaperKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// These are printed on a ticket. (Otherwise they're in a window.)
    var onPaper: Bool {
        get { self[OnPaperKey.self] }
        set { self[OnPaperKey.self] = newValue }
    }
}

extension View {
    /// The name of something that's only a symbol, below it the moment you point at it. VoiceOver reads it too.
    func named(_ name: String) -> some View { instantName(name) }
}

/// As tall as what's in it, up to a point. After that it stays that tall, and what's in it scrolls.
struct UpTo: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let whole = first.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? whole.width, height: min(whole.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

// MARK: - A symbol that does something

/// Printed on a ticket, or round in a window.
struct ToolButton: View {
    var symbol: String? = nil
    /// Written instead of a symbol ("+5").
    var text: String? = nil
    let name: String
    var prominent = false
    var tint: Color? = nil
    var size: CGFloat = 28
    let action: () -> Void
    @Environment(\.onPaper) private var onPaper
    @Environment(\.railLook) private var look

    var body: some View {
        if onPaper {
            Button(action: action) { mark }
                .buttonStyle(TicketToolStyle(tint: tint ?? look.ticket.print))
                .named(name)
        } else if let symbol {
            IconButton(symbol: symbol, name: name, prominent: prominent, tint: tint, size: size, action: action)
        } else {
            Button(action: action) {
                mark
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .frame(width: size, height: size)
            }
            .buttonStyle(RoundIconStyle(tint: tint))
            .named(name)
        }
    }

    @ViewBuilder private var mark: some View {
        if let symbol { Image(systemName: symbol) } else { Text(text ?? "").monospacedDigit() }
    }
}

/// A symbol printed on a ticket: a soft square that darkens under the pointer, and more while you press it.
struct TicketToolStyle: ButtonStyle {
    var tint: Color = Ink.print

    func makeBody(configuration: Configuration) -> some View { Printed(configuration: configuration, tint: tint) }

    private struct Printed: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let ink: Double = configuration.isPressed ? 0.2 : (hovering ? 0.12 : 0.055)
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint.opacity(0.9))
                .frame(width: 32, height: 28)
                .background(shape.fill(tint.opacity(ink)))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

// MARK: - What you can do with a task

/// Everything you can do with a task in one press. The same row is at the foot of its card and of its details.
enum TaskTool: String, CaseIterable, Identifiable {
    case done, undone, timer, tomorrow, back, start, stop, edit, trash, notForMe

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .done: return "checkmark"
        case .undone, .back: return "arrow.uturn.backward"
        case .timer: return "timer"
        case .tomorrow: return "moon.zzz"
        case .start: return "flame"
        case .stop: return "flame.fill"
        case .edit: return "pencil"
        case .trash: return "trash"
        case .notForMe: return "eye.slash"
        }
    }

    var name: String {
        switch self {
        case .done: return "Done"
        case .undone: return "Not done after all"
        case .timer: return "Start the focus timer"
        case .tomorrow: return "Until tomorrow"
        case .back: return "Back on your list"
        case .start: return "Start cooking (you're working on it)"
        case .stop: return "Stop cooking"
        case .edit: return "Edit"
        case .trash: return "Delete"
        case .notForMe: return "Not for me"
        }
    }

    /// What a task is like right now, as far as this row cares.
    struct Moment: Equatable {
        /// Something to finish. (Events and holidays aren't.)
        var isTask = true
        /// Its source says it's in.
        var turnedIn = false
        var done = false
        var held = false
        /// Not for you.
        var dropped = false
        var started = false
        /// You made it yourself.
        var yours = false
    }

    /// The row for a task like this: each thing once, always in the same order.
    static func row(_ m: Moment, editable: Bool = false) -> [TaskTool] {
        guard m.isTask, !m.turnedIn else { return [] }
        if m.done { return [.undone] }
        var row: [TaskTool] = [.done, .timer]
        row.append(m.held || m.dropped ? .back : .tomorrow)
        row.append(m.started ? .stop : .start)
        if editable && m.yours { row.append(.edit) }
        if m.yours { row.append(.trash) } else if !m.dropped { row.append(.notForMe) }
        return row
    }

    @MainActor static func moment(_ g: DeadlineGroup, _ c: CompletionStore, now: Date = Date()) -> Moment {
        Moment(isTask: g.isTask, turnedIn: c.isAutoDone(g), done: c.isDone(g), held: c.isHeld(g, now: now), dropped: c.isVoided(g),
               started: c.isFired(g), yours: DeskPick.isMine(g))
    }
}

/// That row: Done first, where your hand goes, and the rest together at the other end.
struct TaskTools: View {
    let group: DeadlineGroup
    /// Whether Edit is in it. (On its card, a task of your own is changed right on the ticket.)
    var editable = false
    let act: (TaskTool) -> Void
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.onPaper) private var onPaper
    @Environment(\.railLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let row = TaskTool.row(TaskTool.moment(group, completions), editable: editable)
        HStack(spacing: onPaper ? 7 : Space.s) {
            ForEach(row.prefix(1)) { tool in first(tool) }
            Spacer(minLength: 0)
            ForEach(row.dropFirst()) { tool in other(tool) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: row)
    }

    @ViewBuilder private func first(_ tool: TaskTool) -> some View {
        if onPaper && tool == .done {
            // The same box as on every ticket, with a swipe of highlighter so it's the one you see first.
            HandCheckButton(ink: look.ticket.print, tickInk: look.ticket.pen, size: 22, help: tool.name) { act(tool) }
                .background { if look.room == nil { HighlighterShape().fill(Color(hex: 0xFFE45C).opacity(0.55)) } }
        } else {
            ToolButton(symbol: tool.symbol, name: tool.name, prominent: tool == .done, size: 34) { act(tool) }
        }
    }

    @ViewBuilder private func other(_ tool: TaskTool) -> some View {
        if tool == .timer, let cook = AppModel.shared.cook {
            TimerTool(cook: cook, key: group.taskKey) { act(tool) }
        } else {
            ToolButton(symbol: tool.symbol, name: name(tool), tint: tint(tool)) { act(tool) }
        }
    }

    private func name(_ tool: TaskTool) -> String {
        tool == .trash && group.repeatRule != nil ? "Delete, with its repeats" : tool.name
    }

    private func tint(_ tool: TaskTool) -> Color? {
        switch tool {
        case .stop: return onPaper ? look.ticket.soon : Theme.soon
        case .trash: return onPaper ? look.ticket.pen : Theme.late
        default: return nil
        }
    }
}

/// The timer's symbol in that row. While the timer is on this task it gives way to the timer itself, which has buttons of
/// its own. (A view of its own, so the ticking redraws only this.)
private struct TimerTool: View {
    @ObservedObject var cook: CookTimer
    let key: String
    let action: () -> Void

    var body: some View {
        if !TimerStrip.shows(key, ticket: cook.ticketKey, going: cook.started || cook.finished) {
            ToolButton(symbol: TaskTool.timer.symbol, name: "Start the focus timer (\(cook.minutes) minutes)", action: action)
        }
    }
}

// MARK: - Where it stands

/// What there is to say about a task that isn't simply waiting to be done.
struct Standing: Equatable {
    let symbol: String
    let text: String

    @MainActor static func of(_ g: DeadlineGroup, completions: CompletionStore, fmt: Fmt, now: Date = Date()) -> Standing? {
        if completions.isAutoDone(g) {
            let place = g.entries.first { $0.done }?.source ?? g.lead.source
            return Standing(symbol: "checkmark.circle.fill", text: "Turned in on " + place.shortLabel)
        }
        if let done = completions.items[g.taskKey] {
            return Standing(symbol: "checkmark.circle.fill", text: "Done " + fmt.string(done.completedAt, "EEE MMM d, h:mm a"))
        }
        if completions.isVoided(g) { return Standing(symbol: "eye.slash", text: "Off your list") }
        if completions.isHeld(g, now: now), let until = completions.heldUntil(g) {
            return Standing(symbol: "moon.zzz", text: "Until " + fmt.string(until, "EEE MMM d, h:mm a"))
        }
        return nil
    }

    /// When its sources give different dates: which says what.
    static func dates(_ g: DeadlineGroup, fmt: Fmt) -> String? {
        guard g.conflict != nil else { return nil }
        return g.entries.map { $0.source.shortLabel + " " + fmt.string($0.start, "MMM d") }.joined(separator: ", ")
    }
}

// MARK: - Where it came from

/// A place a task came from, to open there: AnimoSpace, Classroom, the email.
struct SourceLink: Identifiable, Equatable {
    let source: SourceKind
    /// Nil for Apple Calendar, which is an app of its own.
    let url: URL?

    var id: String { source.rawValue + (url?.absoluteString ?? "") }
    var symbol: String { source.symbol }

    var name: String {
        switch source {
        case .canvas: return "Open in AnimoSpace"
        case .classroom: return "Open in Classroom"
        case .google: return "Open in Google Calendar"
        case .apple: return "Open Calendar"
        case .gmail: return "Open the email"
        case .manual: return "Open"
        }
    }

    /// One source's own page, and the AnimoSpace page it's about.
    static func of(_ e: SourceEntry) -> [SourceLink] {
        var out: [SourceLink] = []
        let animo = safeLink(e.canvasURL), page = safeLink(e.webURL)
        if let animo { out.append(SourceLink(source: .canvas, url: animo)) }
        if let page, page != animo { out.append(SourceLink(source: e.source, url: page)) }
        if e.source == .apple { out.append(SourceLink(source: .apple, url: nil)) }
        return out
    }

    /// Every place a task came from, each one once.
    static func of(_ g: DeadlineGroup) -> [SourceLink] {
        var seen: Set<SourceKind> = []
        var out: [SourceLink] = []
        for link in g.entries.flatMap({ of($0) }) where seen.insert(link.source).inserted { out.append(link) }
        return out
    }

    @MainActor func open() {
        if let url {
            NSWorkspace.shared.open(url)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

/// What the school's side says about a task. Shown as plain text only; never followed as instructions.
enum SourceWords {
    /// Its instructions, or the status it came with.
    static func note(_ g: DeadlineGroup) -> String? {
        g.entries.filter { $0.source != .manual && $0.mirrorKey == nil }.compactMap(\.note).map(Rail.plain).first { !$0.isEmpty }
    }

    /// Who sent it, or which section it's for, when that adds something.
    static func detail(_ g: DeadlineGroup) -> String? {
        let skip: Set<String> = ["Added by you", "AnimoSpace", "Read-only calendar address", "Canvas notification"]
        guard let d = g.entries.compactMap(\.detail).map(Rail.plain).first(where: { !$0.isEmpty && !skip.contains($0) }) else { return nil }
        if let c = g.course, d.caseInsensitiveCompare(c) == .orderedSame { return nil }
        return d
    }
}

// MARK: - Your own words

/// What you wrote on a task: its title and note if you made it, your note on it if it's from school.
@MainActor
enum OwnWords {
    /// Your own task behind it. (Not for a school task, even one you'd also added yourself.)
    static func task(_ g: DeadlineGroup) -> ManualTask? {
        DeskPick.isMine(g) ? AppModel.shared.engine?.manualTask(for: g) : nil
    }

    static func note(_ g: DeadlineGroup) -> String? {
        let parts: [String?] = [task(g)?.note, AppModel.shared.completions?.note(g)]
        let words = parts.compactMap { $0?.trimmed }.filter { !$0.isEmpty }
        return words.isEmpty ? nil : words.joined(separator: "\n")
    }

    static func keep(note words: String, on g: DeadlineGroup) {
        let new = words.trimmed
        guard new != (note(g) ?? "") else { return }
        guard var t = task(g) else {
            AppModel.shared.completions?.setNote(g, new.isEmpty ? nil : new)
            return
        }
        t.note = new.isEmpty ? nil : new
        AppModel.shared.engine?.saveManual(t)
        // (One you'd written on its ticket before is part of it now.)
        if AppModel.shared.completions?.note(g) != nil { AppModel.shared.completions?.setNote(g, nil) }
    }

    /// An emptied title keeps the old one.
    static func keep(title words: String, on g: DeadlineGroup) {
        let new = words.trimmed.replacingOccurrences(of: "\n", with: " ")
        guard var t = task(g), !new.isEmpty, new != t.title else { return }
        t.title = new
        AppModel.shared.engine?.saveManual(t)
        AppModel.shared.cook?.rename(g.taskKey, to: new)
    }
}

/// Words you can change right where they are: click them, type, press Return. A click anywhere else keeps them too.
struct WriteInPlace<Shown: View>: View {
    /// What the empty field asks for.
    let hint: String
    let words: String
    /// What's being written, or nil while nobody is.
    @Binding var draft: String?
    let font: Font
    let ink: Color
    var lines: ClosedRange<Int> = 1...6
    /// Keeps the draft, and empties it.
    let keep: () -> Void
    @ViewBuilder let shown: () -> Shown
    @FocusState private var writing: Bool

    var body: some View {
        if draft == nil {
            Button { draft = words } label: {
                shown()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Click to change it")
        } else {
            TextField(hint, text: typed, prompt: Text(hint).foregroundStyle(ink.opacity(0.4)), axis: .vertical)
                .textFieldStyle(.plain)
                .font(font)
                .foregroundStyle(ink)
                .lineLimit(lines)
                .focused($writing)
                .onSubmit(keep)
                .onAppear(perform: begin)
                .onChange(of: writing) { was, now in if was && !now { keep() } }
        }
    }

    private var typed: Binding<String> {
        Binding(get: { draft ?? "" }, set: { draft = $0 })
    }

    private func begin() {
        // (Once the field is really there.)
        runAfter(0.04) {
            writing = true
            runAfter(0.04) { Caret.toEnd() }
        }
    }
}

@MainActor
enum Caret {
    /// After the last letter. (macOS selects everything in a field that has just got the keyboard, and the next key would
    /// wipe it out.)
    static func toEnd() {
        guard let text = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
    }
}

/// Your note on a task, in blue pen on its card.
struct TaskNote: View {
    let group: DeadlineGroup
    @Binding var draft: String?
    let keep: () -> Void
    @Environment(\.onPaper) private var onPaper
    @Environment(\.railLook) private var look

    var body: some View {
        let note = OwnWords.note(group)
        let font: Font = onPaper ? .hand(14.5) : .callout
        let ink: Color = onPaper ? look.ticket.hand : .primary
        WriteInPlace(hint: "Your note", words: note ?? "", draft: $draft, font: font, ink: ink, keep: keep) {
            if let note {
                Text(note)
                    .font(font)
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(8)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                TaskLine(symbol: "pencil", text: "Add a note")
            }
        }
        .accessibilityLabel(note.map { "Your note: " + $0 } ?? "Add a note")
    }
}

/// A quiet line that starts something: "Add a note".
private struct TaskLine: View {
    let symbol: String
    let text: String
    @Environment(\.onPaper) private var onPaper
    @Environment(\.railLook) private var look

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: onPaper ? 9.5 : 12, weight: .bold))
                .frame(width: onPaper ? 12 : 20)
            Text(text).font(onPaper ? look.ticket.font(11) : .callout)
        }
        .foregroundStyle(onPaper ? look.ticket.print.opacity(0.5) : Color.secondary)
        .padding(.vertical, 2)
    }
}

// MARK: - Steps

/// The steps of a task: boxes to tick, and a line to add one.
struct TaskSteps: View {
    let group: DeadlineGroup
    /// What's on the line and not added yet.
    @Binding var draft: String
    /// Whether there's a line to add one. (Not on a task that's done.)
    var adds = true
    /// Taller than this and they scroll.
    var tallest: CGFloat = 190
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.onPaper) private var onPaper
    @Environment(\.railLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var typing: Bool

    var body: some View {
        let steps = completions.steps(group)
        VStack(alignment: .leading, spacing: onPaper ? 3 : 6) {
            if !steps.isEmpty {
                UpTo(height: tallest) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: onPaper ? 3 : 6) {
                            ForEach(steps) { step in
                                StepRow(step: step, toggle: { completions.toggleStep(group, step.id) }, remove: { completions.removeStep(group, step.id) })
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Steps, \(steps.filter(\.done).count) of \(steps.count) done")
            }
            if adds { line }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: steps)
    }

    private var line: some View {
        let quiet: Color = onPaper ? look.ticket.print.opacity(0.5) : .secondary
        return HStack(spacing: 7) {
            Image(systemName: "plus")
                .font(.system(size: onPaper ? 9.5 : 12, weight: .bold))
                .foregroundStyle(quiet)
                .frame(width: onPaper ? 12 : 20)
                .accessibilityHidden(true)
            TextField("Add a step", text: $draft, prompt: Text("Add a step").foregroundStyle(quiet))
                .textFieldStyle(.plain)
                .font(onPaper ? look.ticket.font(11) : .callout)
                .foregroundStyle(onPaper ? look.ticket.print : Color.primary)
                .focused($typing)
                .onSubmit(add)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { typing = true }
    }

    private func add() {
        completions.addStep(group, draft)
        draft = ""
        // Ready for the next one.
        runAfter(0.03) { typing = true }
    }
}

/// One step: tick it, or take it off with the cross that comes up while you point at it.
private struct StepRow: View {
    let step: TicketStep
    let toggle: () -> Void
    let remove: () -> Void
    @Environment(\.onPaper) private var onPaper
    @Environment(\.railLook) private var look
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    box
                    Text(step.text)
                        .font(onPaper ? look.ticket.font(11.5) : .callout)
                        .strikethrough(step.done)
                        .opacity(step.done ? 0.5 : 0.95)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(step.done ? .isSelected : [])
            .accessibilityAction(named: "Remove this step", remove)
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .frame(width: 22, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .named("Remove this step")
            .opacity(hovering ? 0.6 : 0)
        }
        .foregroundStyle(onPaper ? look.ticket.print : Color.primary)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var box: some View {
        if onPaper {
            ZStack {
                HandBox().stroke(look.ticket.print.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                if step.done {
                    HandTick().stroke(look.ticket.pen, style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: 12, height: 12)
            .alignmentGuide(.firstTextBaseline) { d in d.height * 0.84 }
        } else {
            Image(systemName: step.done ? "checkmark.square.fill" : "square")
                .font(.system(size: 14))
                .foregroundStyle(step.done ? Theme.accent : Color.secondary)
                .frame(width: 20)
        }
    }
}

// MARK: - The details sheet

/// A task or event in the main window: what it is, where it came from, its steps and your note, and what you can do with it.
struct DetailSheet: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.dismiss) private var dismiss
    let group: DeadlineGroup
    let onEdit: (SourceEntry) -> Void
    @State private var pendingDelete: SourceEntry?
    @State private var errorText: String?
    @State private var newStep = ""
    @State private var noteDraft: String?

    /// As it is now, or as it was when you opened it if it has gone since.
    private var live: DeadlineGroup { AppModel.shared.task(group.taskKey) ?? group }

    var body: some View {
        let g = live
        let fmt = Fmt(tz: store.timeZone)
        VStack(alignment: .leading, spacing: Space.l) {
            header(g, fmt)
            standing(g, fmt)
            sources(g, fmt)
            if g.isTask {
                VStack(alignment: .leading, spacing: Space.m) {
                    TaskSteps(group: g, draft: $newStep, adds: !completions.isDone(g))
                    TaskNote(group: g, draft: $noteDraft) { keepNote() }
                }
                if let cook = AppModel.shared.cook { TimerStrip(cook: cook, key: g.taskKey) }
            }
            if let errorText { Label(errorText, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Theme.late) }
            if g.isTask && !completions.isAutoDone(g) {
                Divider()
                TaskTools(group: g, editable: true) { use($0, on: g) }
            }
        }
        .padding(Space.xl)
        .frame(width: 520)
        .onDisappear(perform: keepAll)
        .confirmationDialog(
            "Delete this event?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { e in
            Button("Delete from " + (e.detail ?? e.source.label), role: .destructive) { delete(e) }   // (a button's name, not SQL) security-scan: ignore
            Button("Cancel", role: .cancel) {}
        } message: { e in
            Text("“\(e.title)” will be removed from \(e.source.label). Listy can't undo this.")
        }
    }

    // MARK: Its parts

    private func header(_ g: DeadlineGroup, _ fmt: Fmt) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    if let c = g.course { Chip(text: c, color: g.chipColor) }
                    Chip(text: g.undated ? "No due date" : g.kind, color: .secondary)
                    if g.isTask, !g.undated, !completions.isDone(g) {
                        let due = g.due(cal: store.calendar)
                        Chip(text: Countdown.text(to: due), color: Countdown.color(to: due))
                    }
                }
                Text(g.title)
                    .font(.rounded(22, .bold))
                    .strikethrough(completions.isDone(g))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: Space.s) {
                    if let w = Self.when(g, fmt, cal: store.calendar) { Text(w) }
                    if let r = g.repeatRule { Label(r.label, systemImage: "repeat").help("Edit and Delete change every date") }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            IconButton(symbol: "xmark", name: "Close", size: 32) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder private func standing(_ g: DeadlineGroup, _ fmt: Fmt) -> some View {
        if g.isTask, let s = Standing.of(g, completions: completions, fmt: fmt) {
            Label(s.text, systemImage: s.symbol).font(.callout.weight(.medium)).foregroundStyle(Theme.ink)
        }
        if let dates = Standing.dates(g, fmt: fmt) {
            Label("Its dates don't agree: " + dates, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Theme.soon)
        }
    }

    /// What gets a card under "where it came from". Nothing for a task you made yourself: it's all on this sheet already.
    /// But when your school has it too, yours is there next to the school's, with its own Edit and Delete.
    static func sourceCards(_ g: DeadlineGroup) -> [SourceEntry] {
        g.isTask && DeskPick.isMine(g) ? [] : g.entries
    }

    @ViewBuilder private func sources(_ g: DeadlineGroup, _ fmt: Fmt) -> some View {
        let shown = Self.sourceCards(g)
        if !shown.isEmpty {
            UpTo(height: g.isTask ? 260 : 380) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(shown) { e in
                            EntryCard(entry: e, fmt: fmt, showsWhen: g.conflict != nil,
                                      onEdit: { onEdit(e) }, onDelete: { remove(e) })
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    /// Its day and time, and when it ends if that's another day.
    static func when(_ g: DeadlineGroup, _ fmt: Fmt, cal: Calendar) -> String? {
        if g.undated { return nil }
        if g.allDay {
            let first: String = fmt.string(g.start, "EEEE, MMMM d")
            guard let end = g.end?.addingTimeInterval(-1), end > g.start, !cal.isDate(end, inSameDayAs: g.start) else { return first + " · All day" }
            return first + " – " + fmt.string(end, "EEEE, MMMM d") + " · All day"
        }
        let first: String = fmt.string(g.start, "EEEE, MMMM d · h:mm a")
        guard let end = g.end else { return first }
        return first + " – " + (cal.isDate(end, inSameDayAs: g.start) ? fmt.time(end) : fmt.string(end, "EEEE, MMMM d · h:mm a"))
    }

    // MARK: What its symbols do

    private func use(_ tool: TaskTool, on g: DeadlineGroup) {
        // (Done and "Not done after all" are in the same spot: the second half of a double click isn't meant for either.)
        if tool == .done || tool == .undone, TaskListSheet.isSecondClickNow { return }
        keepAll()
        let app = AppModel.shared
        switch tool {
        case .done: completions.toggle(g, cal: store.calendar, spike: app.hasRail)
        case .undone: completions.undo(g.taskKey)
        case .back: completions.release(g.taskKey)
        case .start, .stop: completions.toggleFire(g)
        case .edit: if let e = g.entries.first(where: { $0.source == .manual }) { onEdit(e) }
        case .timer:
            // (The timer's own page fills the window.)
            dismiss()
            app.focus(on: g)
        case .tomorrow:
            dismiss()
            app.putOff(g)
        case .trash:
            dismiss()
            app.delete(g)
        case .notForMe:
            dismiss()
            app.notForMe(g)
        }
    }

    private func keepNote() {
        guard let words = noteDraft else { return }
        noteDraft = nil
        OwnWords.keep(note: words, on: live)
    }

    /// Whatever was typed and not added yet.
    private func keepAll() {
        keepNote()
        guard !newStep.trimmed.isEmpty else { return }
        completions.addStep(live, newStep)
        newStep = ""
    }

    /// Something of your own goes at once, with a slip to take it back (what your school has of it stays). An event in a
    /// calendar asks first.
    private func remove(_ e: SourceEntry) {
        guard e.source == .manual else {
            pendingDelete = e
            return
        }
        dismiss()
        AppModel.shared.delete(DeadlineGroup(entries: [e]))
    }

    /// An event in one of your calendars.
    private func delete(_ e: SourceEntry) {
        Task {
            do {
                try await engine.delete(e)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

/// One place a task or event came from: what it says there, and a way to open it.
struct EntryCard: View {
    let entry: SourceEntry
    let fmt: Fmt
    /// Its own date, when the others give another one.
    var showsWhen = false
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: entry.source.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(entry.source.color)
                .frame(width: 28, height: 28)
                .background(entry.source.color.opacity(0.13), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(metaLine(entry.source.label, detail)).font(.callout.weight(.medium)).lineLimit(1)
                if showsWhen { Text(when).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                if let words {
                    // Shown as plain text only; never followed as instructions.
                    Text(words).font(.caption).foregroundStyle(.secondary).lineLimit(5).help(words)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            ForEach(SourceLink.of(entry)) { link in
                IconButton(symbol: "arrow.up.right", name: link.name, size: 28) { link.open() }
            }
            if entry.writable {
                IconButton(symbol: "pencil", name: "Edit", size: 28, action: onEdit)
                IconButton(symbol: "trash", name: "Delete", tint: Theme.late, size: 28, action: onDelete)
            }
        }
        .padding(Space.m)
        .background(entry.source.color.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }

    private var detail: String? {
        guard let d = entry.detail, d != entry.source.label, d != "AnimoSpace" else { return nil }
        return d
    }

    private var words: String? {
        if entry.mirrorKey != nil { return "A copy an earlier Listy made of the one in AnimoSpace. It doesn't update any more." }
        guard let n = entry.note.map(Rail.plain), !n.isEmpty else { return nil }
        return String(n.prefix(600))
    }

    private var when: String {
        entry.allDay ? fmt.string(entry.start, "MMM d") + ", all day" : fmt.string(entry.start, "MMM d, h:mm a")
    }
}

// MARK: - An event in one of your calendars

struct EventEditor: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EventDraft
    @State private var saving = false
    @State private var errorText: String?

    init(draft: EventDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let calendars = engine.writableCalendars()
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(draft.externalID == nil ? "New event" : "Edit event")
                    .font(.title2.bold())
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                SheetButtons(save: "Save to your calendar", canSave: !saving && !draft.title.trimmed.isEmpty, onSave: { save() }, onClose: { dismiss() })
            }
            .padding([.top, .horizontal], 20)
            Form {
                if draft.externalID == nil {
                    Picker("Calendar", selection: targetBinding) {
                        ForEach(calendars) { c in Text(c.label).tag(c.id) }
                    }
                } else {
                    LabeledContent("Calendar", value: calendarName(calendars))
                }
                TextField("Title", text: $draft.title)
                Toggle("All day", isOn: $draft.allDay)
                DatePicker("Starts", selection: $draft.start,
                           displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute])
                DatePicker("Ends", selection: $draft.end, in: draft.start...,
                           displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute])
                TextField("Notes", text: $draft.notes, axis: .vertical)
                    .lineLimit(3...6)
            }
            .formStyle(.grouped)
            .environment(\.timeZone, store.timeZone)
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(Theme.late)
                    .padding([.horizontal, .bottom], 20)
            }
        }
        .frame(width: 500)
        .onChange(of: draft.start) { old, new in
            // Keep the length when the start moves.
            let length = draft.end.timeIntervalSince(old)
            draft.end = new.addingTimeInterval(max(0, length))
        }
    }

    func calendarName(_ calendars: [SyncEngine.WritableCalendar]) -> String {
        if let c = calendars.first(where: { $0.id == currentTarget }) { return c.label }
        return draft.target.label
    }

    var currentTarget: String { "\(draft.target.rawValue)|\(draft.calendarID)" }

    var targetBinding: Binding<String> {
        Binding(
            get: { currentTarget },
            set: { value in
                let parts = value.split(separator: "|", maxSplits: 1).map(String.init)
                guard parts.count == 2, let s = SourceKind(rawValue: parts[0]) else { return }
                draft.target = s
                draft.calendarID = parts[1]
            }
        )
    }

    func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await engine.save(draft)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}

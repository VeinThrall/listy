import SwiftUI

// Adding a task by typing it the way you'd say it: what the words mean, and the line you type them on.

// MARK: - From words to a task

/// A task from a typed line, like "Quiz 3 FDNACCT fri 3pm". Every place that adds one from words does it here, so the same
/// words always make the same task.
@MainActor
enum NewTask {
    /// Adds it to your tasks. Nil when nothing was typed.
    @discardableResult
    static func add(_ text: String, engine: SyncEngine, store: ConfigStore, now: Date = Date()) -> ManualTask? {
        guard let t = read(text, engine: engine, store: store, now: now) else { return nil }
        engine.saveManual(t)
        NotificationCenter.default.post(name: .listyTaskAdded, object: nil, userInfo: ["title": t.title, "id": t.id])
        return t
    }

    /// The task the words would make, without adding it.
    static func read(_ text: String, engine: SyncEngine, store: ConfigStore, now: Date = Date()) -> ManualTask? {
        let courses = Array(Set(engine.groups.compactMap { $0.course })).sorted()
        return task(text, now: now, cal: store.calendar, stations: Stations.list(store.config), courses: courses)
    }

    /// What the words mean: the class, the kind, the day and time and how often are taken out, and the rest is the title.
    nonisolated static func task(_ text: String, now: Date, cal: Calendar, stations: [StationDef], courses: [String]) -> ManualTask? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let split = QuickAdd.splitUndated(raw)
        let p = QuickAdd.parse(split.text, now: now, cal: cal, stations: stations, courses: courses)
        var t = ManualTask(due: p.due)
        // (When nothing's left, only a day or a class was typed: then that's what it's called.)
        t.title = [p.title, split.text, raw].first { !$0.isEmpty }?.oneLine ?? raw
        t.course = p.course
        t.stationID = p.stationID
        if let kind = p.stationName { t.kind = kind }
        if split.undated { t.noDueDate = true } else { t.repeatRule = p.repeatRule }
        return t
    }

    /// A new note's title that says when it's due, read like a typed line: "Essay outline FDNECON jan 8 5pm". Nil when it
    /// says nothing about that: then the title stays as you wrote it, and there's no due date.
    nonisolated static func dated(_ title: String, now: Date, cal: Calendar, stations: [StationDef], courses: [String]) -> ManualTask? {
        let split = QuickAdd.splitUndated(title)
        guard split.undated || QuickAdd.parse(split.text, now: now, cal: cal, stations: stations, courses: courses).saysWhen else { return nil }
        return task(title, now: now, cal: cal, stations: stations, courses: courses)
    }

    /// When it's due, in a few words: "Today, 3:00 PM", "Fri Dec 25, 11:59 PM", "Anytime".
    nonisolated static func when(_ t: ManualTask, cal: Calendar, now: Date = Date()) -> String {
        guard !t.isUndated else { return "Anytime" }
        let fmt = Fmt(tz: cal.timeZone)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now
        let day: String
        if cal.isDate(t.due, inSameDayAs: now) {
            day = "Today"
        } else if cal.isDate(t.due, inSameDayAs: tomorrow) {
            day = "Tomorrow"
        } else {
            // (In another year it says which.)
            let sameYear = cal.component(.year, from: t.due) == cal.component(.year, from: now)
            day = fmt.string(t.due, sameYear ? "EEE MMM d" : "EEE MMM d, yyyy")
        }
        return t.allDay ? day : day + ", " + fmt.time(t.due)
    }

    /// "On your list from Feb 15", for a task that's further off than you look ahead (Settings → General). Until then it's in
    /// the calendar, and it would look lost if nothing said so.
    nonisolated static func later(_ t: ManualTask, daysAhead: Int, cal: Calendar, now: Date = Date()) -> String? {
        // (The list has the days before the last one you look ahead to, and what's due as that one begins: see Rail.tickets.)
        let last = cal.startOfDay(for: t.allDay ? t.due : t.due.addingTimeInterval(-1))
        guard !t.isUndated, let from = cal.date(byAdding: .day, value: 1 - daysAhead, to: last),
              from > cal.startOfDay(for: now) else { return nil }
        let sameYear = cal.component(.year, from: from) == cal.component(.year, from: now)
        return "On your list from " + Fmt(tz: cal.timeZone).string(from, sameYear ? "MMM d" : "MMM d, yyyy")
    }
}

// MARK: - The line

/// One line to type a new task on. Under it you see how it's understood, and Return adds it. The same line is used in front
/// of everything (Peek), on the desktop's rail, on Today and wherever else a task can be added. It has no paper of its own.
struct QuickLine: View {
    /// Takes the keyboard as soon as it's there.
    var autofocus = false
    /// After it's been added (its title).
    var onAdded: (String) -> Void = { _ in }
    /// Where the words are kept, for a view that uses them too (Peek looks for tasks like them).
    var words: Binding<String>? = nil
    var size: CGFloat = 14
    /// Half a task typed here is still there when you come back to the page.
    var keeps = false
    private static var kept = ""
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look
    @State private var own = ""
    /// What was just added, for a few seconds.
    @State private var added: ManualTask?
    /// Those seconds are over: it's no longer seen. (Its room stays, or everything under the line would jump up just as you're
    /// about to click something.)
    @State private var faded = false
    @FocusState private var focused: Bool

    private var text: Binding<String> { words ?? $own }
    /// It's written with whatever the tickets are.
    private var style: TicketStyle { look.ticket }

    var body: some View {
        let task = NewTask.read(text.wrappedValue, engine: engine, store: store)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                plus(ready: task != nil)
                field
            }
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Rectangle().fill(style.print.opacity(focused ? 0.6 : 0.24)).frame(height: 1)
            }
            if let task {
                meaning(task).transition(.opacity)
            } else if let added {
                confirmation(added)
                    .opacity(faded ? 0 : 1)
                    .allowsHitTesting(!faded)
                    .accessibilityHidden(faded)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(style.print)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: task == nil)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: added?.id)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: faded)
        // Paper is light in Dark Mode too, and so is what's printed on it.
        .environment(\.colorScheme, .light)
        .onDisappear { if keeps { Self.kept = own } }
        .onAppear {
            if keeps, own.isEmpty { own = Self.kept }
            guard autofocus else { return }
            // (Once its window is up.)
            runAfter(0.05) { focused = true }
        }
    }

    // MARK: Its parts

    /// Lights up when there's something to add.
    private func plus(ready: Bool) -> some View {
        let side: CGFloat = max(24, size * 1.7)
        let fill: Color = ready ? Theme.accent : style.print.opacity(0.07)
        return Button(action: add) {
            Image(systemName: "plus")
                .font(.system(size: size * 0.85, weight: .bold))
                .foregroundStyle(ready ? Theme.onAccent : style.print.opacity(0.55))
                .frame(width: side, height: side)
                .background(fill, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .instantName(ready ? "Add it" : "New task", keys: ready ? "↩" : nil)
    }

    private var field: some View {
        TextField("New task", text: text, prompt: Text("Quiz 3 FDNACCT fri 3pm").foregroundStyle(style.print.opacity(0.42)))
            .textFieldStyle(.plain)
            // (Class codes aren't spelling mistakes.)
            .autocorrectionDisabled()
            .font(style.font(size, weight: .semibold))
            .foregroundStyle(style.print)
            .focused($focused)
            .onSubmit(add)
            .accessibilityLabel("New task")
    }

    /// How it's understood so far.
    private func meaning(_ t: ManualTask) -> some View {
        let kind = Stations.list(store.config).first { $0.id == t.stationID }
        return FlowLayout(spacing: 5) {
            if let course = t.course { PaperChip(text: course) }
            if let kind { PaperChip(text: kind.name, fill: kind.marker) }
            PaperChip(text: NewTask.when(t, cal: store.calendar), symbol: t.isUndated ? "infinity" : "calendar")
            if let rule = t.repeatRule { PaperChip(text: rule.label, symbol: "repeat") }
            if let later = later(t) { PaperChip(text: later, symbol: "clock") }
        }
        .accessibilityElement(children: .combine)
    }

    /// What was just added and when it's due, with an arrow to take it back.
    private func confirmation(_ t: ManualTask) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(style.pen)
                .accessibilityLabel("Added")
            Text(t.title)
                .font(style.font(10.5, weight: .bold))
                .lineLimit(1)
            Text(later(t) ?? NewTask.when(t, cal: store.calendar))
                .font(style.font(10.5))
                .opacity(0.66)
                .lineLimit(1)
                .layoutPriority(1)
            Button { takeBack(t) } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 26, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .instantName("Undo")
            Spacer(minLength: 0)
        }
        .frame(height: 20)
    }

    private func later(_ t: ManualTask) -> String? { NewTask.later(t, daysAhead: store.config.daysAhead, cal: store.calendar) }

    // MARK: What it does

    private func add() {
        guard let t = NewTask.add(text.wrappedValue, engine: engine, store: store) else {
            focused = true
            return
        }
        Sounds.play(.serve)
        text.wrappedValue = ""
        added = t
        faded = false
        // The keyboard stays here, for the next one.
        runAfter(0.03) { focused = true }
        runAfter(6) { if added?.id == t.id { faded = true } }
        onAdded(t.title)
    }

    private func takeBack(_ t: ManualTask) {
        engine.deleteManual(id: t.id)
        Sounds.play(.undo)
        added = nil
        focused = true
    }
}

/// One thing Listy understood, printed small on the paper.
private struct PaperChip: View {
    let text: String
    var symbol: String? = nil
    var fill: Color? = nil
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        HStack(spacing: 4) {
            if let symbol { Symbol(symbol).font(.system(size: 9, weight: .bold)).opacity(0.7) }
            Text(text).font(style.font(10.5, weight: .bold)).lineLimit(1)
        }
        .foregroundStyle(style.print)
        .padding(.horizontal, 6)
        .frame(height: 20)
        .background(fill ?? style.print.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

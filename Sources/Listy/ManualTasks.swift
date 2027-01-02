import SwiftUI

// MARK: - Tasks you add yourself

/// A task added with the + button. Saved in Application Support/Listy/manual-tasks.json on this Mac only.
struct ManualTask: Codable, Identifiable, Hashable {
    var id: String = "manual:" + UUID().uuidString
    var title: String = ""
    var course: String?
    var kind: String = "Assignment"
    /// The station you picked (Settings → Stations). The task follows it if you rename it.
    var stationID: String?
    /// For an all-day task this is the start of its day in your time zone.
    var due: Date
    var allDay: Bool = false
    var note: String?
    /// How often it repeats. Nil for a one-off task. (Optional so task files from earlier versions still load.)
    var repeatRule: RepeatRule?
    /// True for a task with no due date. (Optional so task files from earlier versions still load.)
    var noDueDate: Bool?
    /// Where it sits on the sticky board on Today, if it's pinned there. (Optional so older files still load.)
    var board: BoardSpot?
    /// Where its note sits on your Mac's desktop, once you've moved it there.
    var desk: DeskSpot?
    /// You added it when one just like it was done already, so it's another one: it's never taken for that one.
    var apart: Bool?

    /// The time zone its dates are counted in, since you picked another one in Settings. (Only for one that repeats at a
    /// time. Optional so older files still load.)
    var zone: String?

    var isUndated: Bool { noDueDate == true }

    /// The calendar its dates are counted in: yours, or the one from before you changed your time zone.
    func days(_ cal: Calendar) -> Calendar {
        guard !allDay, repeatRule != nil, let tz = zone.flatMap({ TimeZone(identifier: $0) }) else { return cal }
        var own = cal
        own.timeZone = tz
        return own
    }

    /// The series id inside an occurrence id like "manual:…@2026-12-18".
    static func seriesID(of id: String) -> String {
        id.components(separatedBy: "@").first ?? id
    }

    /// A blank task due tonight at 11:59 PM.
    static func blank(cal: Calendar, now: Date = Date()) -> ManualTask {
        let tonight = cal.date(bySettingHour: 23, minute: 59, second: 0, of: now) ?? now
        return ManualTask(due: tonight)
    }

    /// One entry per date. A repeating task gets an entry for its first date (however far away) and for every one from two
    /// months ago (or from `since`, when that's longer ago) up to `until`; each date is served on its own.
    func entries(stations: [StationDef], since: Date? = nil, until: Date, cal: Calendar, now: Date = Date()) -> [SourceEntry] {
        if isUndated {
            var e = entry(stations: stations, at: due, id: id)
            e.undated = true
            return [e]
        }
        guard let rule = repeatRule else { return [entry(stations: stations, at: due, id: id)] }
        let cal = days(cal)
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var out: [SourceEntry] = []
        let oldest = min(min(until, now).addingTimeInterval(-60 * 86_400), since ?? .distantFuture)
        var n = 0
        while let d = rule.occurrence(n, from: due, cal: cal), n == 0 || d <= until {
            defer { n = n == 0 ? max(1, rule.dates(from: due, to: oldest)) : n + 1 }
            if n > 0 && d < oldest { continue }
            var e = entry(stations: stations, at: d, id: id + "@" + f.string(from: d))
            e.seriesID = id
            e.repeatRule = rule
            out.append(e)
        }
        return out
    }

    func entry(stations: [StationDef], at date: Date, id entryID: String) -> SourceEntry {
        var e = SourceEntry(id: entryID, source: .manual, title: title, start: date)
        e.allDay = allDay
        e.course = course
        // A station's name is what sends a task to it, so use the current name of the one you picked.
        e.kind = stations.first { $0.id == stationID }?.name ?? kind
        e.station = stationID
        e.note = note
        e.detail = "Added by you"
        // Lets the details window show Edit and Delete.
        e.writable = true
        e.calendarID = "manual"
        // Edit and Delete work on the whole series.
        e.externalID = id
        e.apart = apart
        return e
    }
}

enum ManualTaskFile {
    static let name = "manual-tasks.json"

    static func load() -> [ManualTask] { Storage.load([ManualTask].self, from: name) ?? [] }

    @discardableResult
    static func save(_ list: [ManualTask]) -> Bool { Storage.save(list, to: name) }
}

// MARK: - The New task form

struct NewTaskSheet: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State var task: ManualTask
    let isNew: Bool
    /// The way it was when the form opened.
    private let opened: ManualTask
    @State private var quick = ""
    /// What the words on the line said, up to the last key you pressed.
    @State private var read: ManualTask?
    /// Title, course, repeat and note: filled in from what you typed, there if you want to change them.
    @State private var more = false
    @FocusState private var titleFocused: Bool
    @FocusState private var quickFocused: Bool

    init(task: ManualTask, isNew: Bool) {
        _task = State(initialValue: task)
        self.isNew = isNew
        opened = task
    }

    var courses: [String] {
        Set(engine.groups.compactMap { $0.course } + [task.course].compactMap { $0 }).sorted()
    }

    var body: some View {
        let cal = store.calendar
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: Space.m) {
                // Type it the way you'd say it: the station, day, time and course are read from it.
                if isNew {
                    TextField("FDNACCT quiz fri 3pm", text: $quick)
                        .textFieldStyle(.plain)
                        .font(.system(size: 22, weight: .semibold))
                        .focused($quickFocused)
                        .onChange(of: quick) { _, text in applyQuick(text, cal: cal) }
                        .accessibilityLabel("What do you need to do?")
                } else {
                    TextField("What do you need to do?", text: $task.title)
                        .textFieldStyle(.plain)
                        .font(.system(size: 22, weight: .semibold))
                        .focused($titleFocused)
                }
                SheetButtons(save: isNew ? "Add" : "Save", canSave: !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                             onSave: { save(cal) }, onClose: { dismiss() }, unsaved: !task.title.trimmed.isEmpty && task != opened)
            }
            Divider()

            let stations = Stations.list(store.config)
            FlowLayout(spacing: 6) {
                ForEach(stations) { st in
                    let on: Bool = selectedStationID(stations) == st.id
                    Button {
                        task.stationID = st.id
                        task.kind = st.name
                    } label: {
                        Text(st.name)
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .foregroundStyle(on ? Color.white : st.text)
                            .background(on ? st.ink : st.paper, in: Capsule())
                            .overlay(Capsule().stroke(st.ink, lineWidth: on ? 0 : 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            HStack(spacing: Space.m) {
                Image(systemName: "calendar").foregroundStyle(.secondary).frame(width: 20)
                if task.isUndated {
                    Text("No due date").foregroundStyle(.secondary)
                } else {
                    DatePicker("Due", selection: $task.due, displayedComponents: task.allDay ? [.date] : [.date, .hourAndMinute])
                        .labelsHidden()
                    if let later = NewTask.later(task, daysAhead: store.config.daysAhead, cal: cal) {
                        Text(later).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                IconButton(symbol: "infinity", name: task.isUndated ? "Give it a due date" : "No due date", prominent: task.isUndated, size: 28) {
                    undatedBinding.wrappedValue.toggle()
                }
            }
            .environment(\.timeZone, store.timeZone)
            .environment(\.calendar, cal)

            VStack(alignment: .leading, spacing: 0) {
                // (Only the heading. What it opens is under it, not in it: a disclosure group grows a little at a time, and
                // the sheet doesn't grow along, so its top and bottom were cut off.)
                DisclosureGroup(isExpanded: moreAtOnce) { EmptyView() } label: {
                    // (macOS only listens on the little arrow.)
                    Text("More")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { moreAtOnce.wrappedValue.toggle() }
                }
                if more {
                    VStack(alignment: .leading, spacing: 12) { moreFields }
                        .padding(.top, Space.s)
                }
            }
            .font(.callout)
            // (Like a click on it, which comes with an animation.)
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoMore)) { _ in
                if engine.demo { withAnimation { moreAtOnce.wrappedValue.toggle() } }
            }
        }
        .padding(24)
        // Wide enough for the six stations on one line.
        .frame(width: 488)
        .onAppear {
            if isNew { quickFocused = true } else { titleFocused = true }
            // Editing something that already uses them: they're open.
            more = !isNew && (task.course != nil || task.repeatRule != nil || task.note?.isEmpty == false)
        }
    }

    private func save(_ cal: Calendar) {
        var t = task
        t.title = t.title.oneLine
        t.course = t.course.map(\.oneLine).flatMap { $0.isEmpty ? nil : $0 }
        if t.allDay { t.due = cal.startOfDay(for: t.due) }
        if !isNew, let completions = AppModel.shared.completions, let was = engine.manualTask(id: t.id) {
            Self.change(was, to: t, engine: engine, completions: completions, store: store)
        } else {
            engine.saveManual(t)
        }
        if isNew {
            NotificationCenter.default.post(name: .listyTaskAdded, object: nil, userInfo: ["title": t.title, "id": t.id, "form": true])
        }
        dismiss()
    }

    /// Saves a task you've changed. When it starts or stops repeating, or moves to other days, its ticket goes by another key:
    /// its steps, its note and the time you spent on it go along.
    @MainActor
    static func change(_ was: ManualTask, to new: ManualTask, engine: SyncEngine, completions: CompletionStore, store: ConfigStore) {
        var before = TaskNotes.group(for: was, engine: engine, completions: completions, config: store.config)
        let days = TaskNotes.groups(for: was, engine: engine)
        var t = new
        if let rule = was.repeatRule, t.repeatRule == nil, !t.isUndated, t.due == was.due {
            // The day that's next is the one that stays, not the first one there ever was.
            let done = completions.isDone(before) || before.taskKey == was.id
            t.due = done ? rule.next(after: Date(), from: was.due, cal: was.days(store.calendar)) ?? was.due : before.start
            // (You may have done that one already: then it stays done.)
            if done, let that = days.first(where: { $0.start == t.due }) { before = that }
        }
        // (On another day, it's counted where you are now.)
        if t.due != was.due, !TaskDates.onlyTime(was, shown: was.due, to: t.due, cal: store.calendar) { t.zone = nil }
        engine.saveManual(t)
        let after = TaskNotes.group(for: t, engine: engine, completions: completions, config: store.config)
        let old = before.taskKey
        AppModel.shared.cook?.rename(old, to: t.title)
        defer { completions.keepWords(from: days, on: TaskNotes.groups(for: t, engine: engine)) }
        guard after.taskKey != old, !(engine.groups + engine.anytime).contains(where: { $0.taskKey == old }) else { return }
        completions.carry(from: old, to: after.taskKey)
        AppModel.shared.cook?.follow(old, to: after.taskKey)
    }

    @ViewBuilder private var moreFields: some View {
        if isNew && !task.title.isEmpty {
            labelled("Title") { TextField("Title", text: $task.title).textFieldStyle(.roundedBorder) }
        }
        labelled("Course") {
            HStack {
                TextField("Optional", text: courseBinding).textFieldStyle(.roundedBorder)
                if !courses.isEmpty {
                    Menu {
                        ForEach(courses, id: \.self) { c in Button(c) { task.course = c } }
                        Divider()
                        Button("None") { task.course = nil }
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .instantName("Your courses")
                }
            }
        }
        if !task.isUndated {
            labelled("Repeat") {
                Picker("Repeat", selection: $task.repeatRule) {
                    Text("Never").tag(RepeatRule?.none)
                    ForEach(RepeatRule.allCases) { r in Text(r.short).tag(RepeatRule?.some(r)) }
                }
                .labelsHidden()
                .fixedSize()
                .help(isNew ? "" : "Changes apply to every date in the series")
            }
            labelled("All day") {
                Toggle("All day", isOn: $task.allDay).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        labelled("Note") {
            TextField("Optional", text: noteBinding, axis: .vertical)
                // (One with macOS's border stays one line high, whatever you write in it.)
                .textFieldStyle(.plain)
                .lineLimit(3, reservesSpace: true)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
        }
    }

    private var courseBinding: Binding<String> {
        Binding(get: { task.course ?? "" }, set: { v in
            // (Trimmed when it's saved: the space in "MATH 101" is typed before the 1.)
            task.course = v.isEmpty ? nil : v.uppercased()
        })
    }

    private var noteBinding: Binding<String> {
        Binding(get: { task.note ?? "" }, set: { v in task.note = v.isEmpty ? nil : v })
    }

    private func labelled<Content: View>(_ name: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(name).foregroundStyle(.secondary).frame(width: 56, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    /// Opens and closes "More" in one go, so the sheet has its new height at once.
    private var moreAtOnce: Binding<Bool> {
        Binding(get: { more }, set: { open in
            var at = Transaction(animation: nil)
            at.disablesAnimations = true
            withTransaction(at) { more = open }
        })
    }

    var undatedBinding: Binding<Bool> {
        Binding(get: { task.isUndated }, set: { on in
            if on {
                task.noDueDate = true
                task.repeatRule = nil
            } else {
                task = Self.dated(task, opened: opened, cal: store.calendar)
            }
        })
    }

    /// The task with a due date. One that never had a date is offered tonight, like a new one: the day it has inside is only when
    /// you made it, and that has passed.
    static func dated(_ form: ManualTask, opened: ManualTask, cal: Calendar, now: Date = Date()) -> ManualTask {
        var t = form
        t.noDueDate = nil
        if opened.isUndated, t.due == opened.due { t.due = ManualTask.blank(cal: cal, now: now).due }
        return t
    }

    /// The station picked in the form, or the one matching the task's type.
    func selectedStationID(_ stations: [StationDef]) -> String? {
        if let id = task.stationID { return id }
        return stations.first(where: { $0.name == task.kind })?.id
    }

    /// Fills the form from the line as you type. (The words mean the same here as anywhere else.)
    func applyQuick(_ text: String, cal: Calendar) {
        let blank = ManualTask.blank(cal: cal)
        let words = NewTask.read(text, engine: engine, store: store) ?? blank
        task = Self.filled(task, from: words, before: read ?? blank)
        read = words
    }

    /// The form after another key on the line. What the words say now, and didn't before, is filled in. The rest stays the way
    /// you picked it.
    static func filled(_ form: ManualTask, from words: ManualTask, before: ManualTask) -> ManualTask {
        var t = form
        if words.title != before.title { t.title = words.title }
        if words.course != before.course { t.course = words.course }
        if words.stationID != before.stationID {
            t.stationID = words.stationID
            t.kind = words.kind
        }
        if words.due != before.due || words.isUndated != before.isUndated {
            t.due = words.due
            t.noDueDate = words.noDueDate
            t.allDay = false
        }
        if words.repeatRule != before.repeatRule { t.repeatRule = words.repeatRule }
        if t.isUndated { t.repeatRule = nil }
        return t
    }
}

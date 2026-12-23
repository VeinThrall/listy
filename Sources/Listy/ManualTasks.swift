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

    var isUndated: Bool { noDueDate == true }

    /// The series id inside an occurrence id like "manual:…@2026-12-18".
    static func seriesID(of id: String) -> String {
        id.components(separatedBy: "@").first ?? id
    }

    /// A blank task due tonight at 11:59 PM.
    static func blank(cal: Calendar, now: Date = Date()) -> ManualTask {
        let tonight = cal.date(bySettingHour: 23, minute: 59, second: 0, of: now) ?? now
        return ManualTask(due: tonight)
    }

    /// One entry per date. A repeating task gets an entry for every date up to `until`; each date is served on its own.
    func entries(stations: [StationDef], until: Date, cal: Calendar) -> [SourceEntry] {
        if isUndated {
            var e = entry(stations: stations, at: due, id: id)
            e.undated = true
            return [e]
        }
        guard let rule = repeatRule else { return [entry(stations: stations, at: due, id: id)] }
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var out: [SourceEntry] = []
        var n = 0
        while n < 400, let d = rule.occurrence(n, from: due, cal: cal), d <= until {
            var e = entry(stations: stations, at: d, id: id + "@" + f.string(from: d))
            e.seriesID = id
            e.repeatRule = rule
            out.append(e)
            n += 1
        }
        return out
    }

    func entry(stations: [StationDef], at date: Date, id entryID: String) -> SourceEntry {
        var e = SourceEntry(id: entryID, source: .manual, title: title, start: date)
        e.allDay = allDay
        e.course = course
        // A station's name is what sends a task to it, so use the current name of the one you picked.
        e.kind = stations.first { $0.id == stationID }?.name ?? kind
        e.note = note
        e.detail = "Added by you"
        // Lets the details window show Edit and Delete.
        e.writable = true
        e.calendarID = "manual"
        // Edit and Delete work on the whole series.
        e.externalID = id
        return e
    }
}

enum ManualTaskFile {
    static let name = "manual-tasks.json"
    /// When the file was last read or written here, so a change made on another Mac (through iCloud) is noticed.
    static var lastSeen: Date?

    static func load() -> [ManualTask] {
        lastSeen = modified
        return Storage.load([ManualTask].self, from: name) ?? []
    }

    static func save(_ list: [ManualTask]) {
        Storage.save(list, to: name)
        lastSeen = modified
    }

    static var modified: Date? {
        (try? FileManager.default.attributesOfItem(atPath: Storage.url(name).path))?[.modificationDate] as? Date
    }

    /// True when the file changed since Listy last read or wrote it (edited on another Mac, say).
    static var changedElsewhere: Bool {
        guard let now = modified else { return false }
        guard let seen = lastSeen else { return true }
        return now.timeIntervalSince(seen) > 1
    }
}

// MARK: - The New task form

struct NewTaskSheet: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State var task: ManualTask
    let isNew: Bool
    @State private var quick = ""
    /// Title, course, repeat and note: filled in from what you typed, there if you want to change them.
    @State private var more = false
    @FocusState private var titleFocused: Bool
    @FocusState private var quickFocused: Bool

    init(task: ManualTask, isNew: Bool) {
        _task = State(initialValue: task)
        self.isNew = isNew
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
                             onSave: { save(cal) }, onClose: { dismiss() })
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
                }
                Spacer(minLength: 0)
                IconButton(symbol: "infinity", name: task.isUndated ? "Give it a due date" : "No due date", prominent: task.isUndated, size: 28) {
                    undatedBinding.wrappedValue.toggle()
                }
            }
            .environment(\.timeZone, store.timeZone)
            .environment(\.calendar, cal)

            DisclosureGroup("More", isExpanded: $more) {
                VStack(alignment: .leading, spacing: 12) { moreFields }
                    .padding(.top, Space.s)
            }
            .font(.callout)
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
        t.title = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.allDay { t.due = cal.startOfDay(for: t.due) }
        engine.saveManual(t)
        if isNew {
            NotificationCenter.default.post(name: .animoTaskAdded, object: nil, userInfo: ["title": t.title, "id": t.id])
        }
        dismiss()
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
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
        }
    }

    private var courseBinding: Binding<String> {
        Binding(get: { task.course ?? "" }, set: { v in
            let t = v.trimmingCharacters(in: .whitespaces).uppercased()
            task.course = t.isEmpty ? nil : t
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

    var undatedBinding: Binding<Bool> {
        Binding(get: { task.isUndated }, set: { on in
            task.noDueDate = on ? true : nil
            if on { task.repeatRule = nil }
        })
    }

    /// The station picked in the form, or the one matching the task's type.
    func selectedStationID(_ stations: [StationDef]) -> String? {
        if let id = task.stationID { return id }
        return stations.first(where: { $0.name == task.kind })?.id
    }

    /// Fills the form from a Quick add line as you type.
    func applyQuick(_ text: String, cal: Calendar) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let list = Stations.list(store.config)
        let p = QuickAdd.parse(text, now: Date(), cal: cal, stations: list, courses: courses)
        task.title = p.title
        task.course = p.course
        task.due = p.due
        task.allDay = false
        task.repeatRule = p.repeatRule
        if let id = p.stationID, let name = p.stationName {
            task.stationID = id
            task.kind = name
        }
    }
}

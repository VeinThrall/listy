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
            Text(isNew ? "New task" : "Edit task").font(.title2.bold())

            if isNew {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Quick add · type it the way you'd say it").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                    TextField("FDNACCT quiz fri 3pm", text: $quick)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                        .focused($quickFocused)
                        .onChange(of: quick) { _, text in applyQuick(text, cal: cal) }
                    Text(understood(cal: cal)).font(.caption).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Theme.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("What do you need to do?").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextField("e.g. Finish lab report", text: $task.title)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                    .focused($titleFocused)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Course").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                HStack {
                    TextField("Course (optional)", text: Binding(
                        get: { task.course ?? "" },
                        set: { v in
                            let t = v.trimmingCharacters(in: .whitespaces).uppercased()
                            task.course = t.isEmpty ? nil : t
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    if !courses.isEmpty {
                        Menu("Choose") {
                            ForEach(courses, id: \.self) { c in Button(c) { task.course = c } }
                            Divider()
                            Button("None") { task.course = nil }
                        }
                        .fixedSize()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Station").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                let stations = Stations.list(store.config)
                HStack(spacing: 6) {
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
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Due").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    if !task.isUndated {
                        DatePicker("Due", selection: $task.due, displayedComponents: task.allDay ? [.date] : [.date, .hourAndMinute])
                            .labelsHidden()
                        Toggle("All day", isOn: $task.allDay)
                    }
                    Toggle("No due date", isOn: undatedBinding)
                }
                .environment(\.timeZone, store.timeZone)
                .environment(\.calendar, cal)
            }

            if !task.isUndated {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Repeat").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Picker("Repeat", selection: $task.repeatRule) {
                        Text("Never").tag(RepeatRule?.none)
                        ForEach(RepeatRule.allCases) { r in Text(r.short).tag(RepeatRule?.some(r)) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if task.repeatRule != nil && !isNew {
                        Text("Changes apply to every date in the series.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Note").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextField("Optional", text: Binding(get: { task.note ?? "" }, set: { task.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
            }

            HStack {
                Text("Saved on this Mac only.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add to rail" : "Save") {
                    var t = task
                    t.title = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if t.allDay { t.due = cal.startOfDay(for: t.due) }
                    engine.saveManual(t)
                    if isNew {
                        NotificationCenter.default.post(name: .animoTaskAdded, object: nil, userInfo: ["title": t.title, "id": t.id])
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Theme.green)
                .disabled(task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onAppear {
            if isNew { quickFocused = true } else { titleFocused = true }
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

    func understood(cal: Calendar) -> String {
        if quick.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Try “NSTP101 reflection every friday 5pm” or “Midterm review dec 18 9am”."
        }
        let fmt = Fmt(tz: cal.timeZone)
        let list = Stations.list(store.config)
        var bits: [String] = [list.first(where: { $0.id == task.stationID })?.name ?? task.kind]
        if let c = task.course { bits.append(c) }
        bits.append(fmt.string(task.due, "EEE MMM d, h:mm a"))
        if let r = task.repeatRule { bits.append("repeats " + r.label.lowercased()) }
        return "Got it: " + bits.joined(separator: " · ") + ". Adjust anything below."
    }
}

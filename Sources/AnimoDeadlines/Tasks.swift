import Foundation
import SwiftUI

// MARK: - What counts as a task

extension DeadlineGroup {
    /// Events, holidays and birthdays are shown but aren't things to finish.
    var isTask: Bool { !["Event", "Holiday", "Birthday"].contains(kind) }

    /// Stable across refreshes: the AnimoSpace link when there is one, else the leading source's id.
    var taskKey: String {
        if let u = entries.compactMap({ $0.canvasURL }).first { return "url:" + u.absoluteString }
        return lead.id
    }

    /// All-day items are due at the end of their day.
    func due(cal: Calendar) -> Date {
        allDay ? (cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: start)) ?? start) : start
    }
}

// MARK: - Ticket extras: steps, hold, void and time cooked

struct TicketStep: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var text: String
    var done: Bool = false
}

/// Minutes spent on the Get cooking timer. `key` is the ticket it was for, if any.
struct CookEntry: Codable, Hashable {
    var key: String?
    var day: Date
    var minutes: Int
}

struct TicketExtras: Codable {
    var steps: [String: [TicketStep]] = [:]
    /// Held tickets come back on the rail at this time.
    var held: [String: Date] = [:]
    /// Voided tickets stay off the rail until you bring them back.
    var voided: [String: Date] = [:]
    var cooked: [CookEntry] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        steps = (try? c.decodeIfPresent([String: [TicketStep]].self, forKey: .steps)) ?? [:]
        held = (try? c.decodeIfPresent([String: Date].self, forKey: .held)) ?? [:]
        voided = (try? c.decodeIfPresent([String: Date].self, forKey: .voided)) ?? [:]
        cooked = (try? c.decodeIfPresent([CookEntry].self, forKey: .cooked)) ?? []
    }
}

// MARK: - Completed tasks, kept on this Mac only

struct CompletedTask: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var course: String?
    var due: Date
    var completedAt: Date
}

/// Ticks are stored in Application Support/AnimoDeadlines/completed.json. Nothing is sent to Canvas, Classroom or any calendar.
@MainActor
final class CompletionStore: ObservableObject {
    @Published private(set) var items: [String: CompletedTask] = [:]
    /// Tickets you've fired (started), with when. Kept in UserDefaults on this Mac.
    @Published private(set) var fired: [String: Date] = [:]
    private let firedKey = "firedTasks"
    /// Called after every change, so widgets and reminders follow your ticks.
    var onChange: (@MainActor () -> Void)?

    /// Steps, holds, voids and cooked time, saved in Application Support/AnimoDeadlines/tickets.json.
    @Published private(set) var extras = TicketExtras()

    private var url: URL { Backgrounds.folder.appendingPathComponent("completed.json") }
    private var extrasURL: URL { Backgrounds.folder.appendingPathComponent("tickets.json") }

    init() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let d = try? Data(contentsOf: url), let list = try? dec.decode([CompletedTask].self, from: d) {
            for t in list { items[t.id] = t }
        }
        if let raw = UserDefaults.standard.dictionary(forKey: firedKey) as? [String: Double] {
            fired = raw.mapValues { Date(timeIntervalSince1970: $0) }
        }
        if let d = try? Data(contentsOf: extrasURL), let x = try? dec.decode(TicketExtras.self, from: d) {
            extras = x
        }
    }

    // MARK: Steps

    func steps(_ g: DeadlineGroup) -> [TicketStep] { extras.steps[g.taskKey] ?? [] }

    func addStep(_ g: DeadlineGroup, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        extras.steps[g.taskKey, default: []].append(TicketStep(text: t))
        saveExtras()
    }

    func toggleStep(_ g: DeadlineGroup, _ id: String) {
        guard var list = extras.steps[g.taskKey], let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].done.toggle()
        extras.steps[g.taskKey] = list
        if list[i].done { Sounds.play(.fire) }
        saveExtras()
    }

    func removeStep(_ g: DeadlineGroup, _ id: String) {
        extras.steps[g.taskKey]?.removeAll { $0.id == id }
        if extras.steps[g.taskKey]?.isEmpty == true { extras.steps.removeValue(forKey: g.taskKey) }
        saveExtras()
    }

    // MARK: Hold and void

    func heldUntil(_ g: DeadlineGroup) -> Date? { extras.held[g.taskKey] }
    func isHeld(_ g: DeadlineGroup, now: Date = Date()) -> Bool { (extras.held[g.taskKey] ?? .distantPast) > now }
    func isVoided(_ g: DeadlineGroup) -> Bool { extras.voided[g.taskKey] != nil }
    /// Off the rail for now: held until later, or voided.
    func isParked(_ g: DeadlineGroup, now: Date = Date()) -> Bool { isVoided(g) || isHeld(g, now: now) }

    func hold(_ g: DeadlineGroup, until date: Date) {
        extras.held[g.taskKey] = date
        if fired.removeValue(forKey: g.taskKey) != nil { saveFired() }
        Sounds.play(.undo)
        saveExtras(notify: true)
    }

    func void(_ g: DeadlineGroup) {
        extras.voided[g.taskKey] = Date()
        if fired.removeValue(forKey: g.taskKey) != nil { saveFired() }
        Sounds.play(.undo)
        saveExtras(notify: true)
    }

    /// Puts a held or voided ticket back on the rail.
    func release(_ key: String) {
        extras.held.removeValue(forKey: key)
        extras.voided.removeValue(forKey: key)
        Sounds.play(.fire)
        saveExtras(notify: true)
    }

    // MARK: Time cooked

    func logCooked(key: String?, minutes: Int, at date: Date = Date()) {
        guard minutes > 0 else { return }
        extras.cooked.append(CookEntry(key: key, day: date, minutes: minutes))
        // Keep about a term's worth.
        if extras.cooked.count > 2000 { extras.cooked.removeFirst(extras.cooked.count - 2000) }
        saveExtras()
    }

    func cookedMinutes(_ key: String) -> Int { extras.cooked.filter { $0.key == key }.reduce(0) { $0 + $1.minutes } }

    func cookedMinutes(from: Date, to: Date) -> Int {
        extras.cooked.filter { $0.day >= from && $0.day < to }.reduce(0) { $0 + $1.minutes }
    }

    private func saveExtras(notify: Bool = false) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        try? FileManager.default.createDirectory(at: Backgrounds.folder, withIntermediateDirectories: true)
        try? enc.encode(extras).write(to: extrasURL, options: .atomic)
        if notify { onChange?() }
    }

    func isFired(_ g: DeadlineGroup) -> Bool { fired[g.taskKey] != nil }

    func toggleFire(_ g: DeadlineGroup) {
        let key = g.taskKey
        if fired[key] != nil {
            fired.removeValue(forKey: key)
        } else {
            fired[key] = Date()
            Sounds.play(.fire)
        }
        saveFired()
    }

    private func saveFired() {
        UserDefaults.standard.set(fired.mapValues { $0.timeIntervalSince1970 }, forKey: firedKey)
    }

    /// Everything on the spike: your own serves plus tasks the source marks as turned in.
    func servedCount(_ groups: [DeadlineGroup]) -> Int {
        items.count + groups.filter { $0.isTask && isAutoDone($0) }.count
    }

    func isDone(_ g: DeadlineGroup) -> Bool { g.done || items[g.taskKey] != nil }

    /// Done because the source says so (turned in on Classroom, submitted on Canvas with a token).
    func isAutoDone(_ g: DeadlineGroup) -> Bool { g.done && items[g.taskKey] == nil }

    func toggle(_ g: DeadlineGroup, cal: Calendar) {
        let key = g.taskKey
        if items[key] != nil {
            items.removeValue(forKey: key)
            Sounds.play(.undo)
        } else if !g.done {
            items[key] = CompletedTask(id: key, title: g.title, course: g.course, due: g.due(cal: cal), completedAt: Date())
            if fired.removeValue(forKey: key) != nil { saveFired() }
            Sounds.play(.serve)
        }
        save()
    }

    func undo(_ key: String) {
        if items.removeValue(forKey: key) != nil { Sounds.play(.undo) }
        save()
    }

    var history: [CompletedTask] { items.values.sorted { $0.completedAt > $1.completedAt } }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        do {
            try FileManager.default.createDirectory(at: Backgrounds.folder, withIntermediateDirectories: true)
            try enc.encode(Array(items.values)).write(to: url, options: .atomic)
        } catch {
            // Keeping the in-memory state is enough until the next successful save.
        }
        onChange?()
    }
}

// MARK: - Overview: completed, pending, missing

enum OverviewRange: String, Codable, CaseIterable, Identifiable {
    case week, twoWeeks, term

    var id: String { rawValue }

    var short: String {
        switch self {
        case .week: return "Week"
        case .twoWeeks: return "2 Weeks"
        case .term: return "Term"
        }
    }

    var title: String {
        switch self {
        case .week: return "This week"
        case .twoWeeks: return "These 2 weeks"
        case .term: return "This term"
        }
    }
}

struct OverviewResult {
    var completed: [DeadlineGroup] = []
    var pending: [DeadlineGroup] = []
    var missing: [DeadlineGroup] = []
    var window: DateInterval
    var total: Int { completed.count + pending.count + missing.count }
}

enum Overview {
    static func window(_ c: Config, cal: Calendar, now: Date) -> DateInterval {
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
        switch c.overviewRange {
        case .week:
            return DateInterval(start: weekStart, end: cal.date(byAdding: .day, value: 7, to: weekStart) ?? now)
        case .twoWeeks:
            return DateInterval(start: weekStart, end: cal.date(byAdding: .day, value: 14, to: weekStart) ?? now)
        case .term:
            let s = c.termStart ?? cal.date(byAdding: .day, value: -30, to: now) ?? now
            let e = c.termEnd ?? cal.date(byAdding: .day, value: 75, to: now) ?? now
            let start = cal.startOfDay(for: min(s, e))
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(s, e))) ?? max(s, e)
            return DateInterval(start: start, end: end)
        }
    }

    @MainActor
    static func compute(groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar, now: Date = Date()) -> OverviewResult {
        let w = window(config, cal: cal, now: now)
        var r = OverviewResult(window: w)
        for g in groups where g.isTask && !completions.isVoided(g) {
            let due = g.due(cal: cal)
            guard due > w.start, due <= w.end else { continue }
            if completions.isDone(g) {
                r.completed.append(g)
            } else if due < now {
                r.missing.append(g)
            } else {
                r.pending.append(g)
            }
        }
        return r
    }
}

// MARK: - Views

struct CheckButton: View {
    let done: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? Theme.green : Color.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .help(locked ? "Marked done by its source" : (done ? "Mark as not done" : "Mark as done"))
        .accessibilityLabel(done ? "Done" : "Not done")
    }
}

enum TaskListKind: String, Identifiable {
    case completed, pending, missing, held
    var id: String { rawValue }
}

struct OverviewCard: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Binding var showing: TaskListKind?

    var body: some View {
        let o = Overview.compute(groups: engine.groups, completions: completions, config: store.config, cal: store.calendar)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.config.overviewRange.title).font(.headline)
                Spacer()
                Picker("Range", selection: $store.config.overviewRange) {
                    ForEach(OverviewRange.allCases) { r in Text(r.short).tag(r) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)
            }
            HStack(spacing: 8) {
                StatTile(label: "Served", count: o.completed.count, color: Theme.green) { showing = .completed }
                StatTile(label: "Pending", count: o.pending.count, color: SourceKind.google.color) { showing = .pending }
                StatTile(label: "Missed", count: o.missing.count, color: Theme.red) { showing = .missing }
            }
            ProgressView(value: Double(o.completed.count), total: Double(max(o.total, 1)))
                .tint(Theme.green)
            Text(o.total == 0 ? "No tasks due in this range." : "\(o.completed.count) of \(o.total) tasks done")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

struct StatTile: View {
    let label: String
    let count: Int
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text("\(count)").font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(color)
                Text(label).font(.caption).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(label.lowercased()) tasks")
    }
}

struct TaskListSheet: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.dismiss) private var dismiss
    let kind: TaskListKind

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let o = Overview.compute(groups: engine.groups, completions: completions, config: store.config, cal: cal)
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold())
            Text(subtitle(o, fmt)).foregroundStyle(.secondary)
            List {
                if kind == .completed {
                    let auto = engine.groups.filter { $0.isTask && completions.isAutoDone($0) }
                    if completions.history.isEmpty && auto.isEmpty {
                        Text("Nothing served yet. Press Serve on a ticket when you finish it.").foregroundStyle(.secondary)
                    }
                    ForEach(completions.history) { t in
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).strikethrough()
                                Text(metaLine(t.course, "Due " + fmt.string(t.due, "MMM d"), "Done " + fmt.string(t.completedAt, "MMM d, h:mm a")))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Back to rail") { completions.undo(t.id) }
                        }
                    }
                    ForEach(auto) { g in
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.title).strikethrough()
                                Text(metaLine(g.course, "Due " + fmt.string(g.start, "MMM d"), "Turned in on " + g.lead.source.shortLabel))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else if kind == .held {
                    let items = engine.groups.filter { $0.isTask && !completions.isDone($0) && completions.isParked($0) }
                    if items.isEmpty {
                        Text("Nothing on hold. Use Hold or Void on a ticket to take it off the rail for a while.").foregroundStyle(.secondary)
                    }
                    ForEach(items) { g in
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: completions.isVoided(g) ? "xmark.circle" : "pause.circle")
                                .foregroundStyle(completions.isVoided(g) ? Color.secondary : Theme.gold)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.title)
                                Text(metaLine(g.course, "Due " + fmt.string(g.start, g.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a"), heldNote(g, fmt)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Back to rail") { completions.release(g.taskKey) }
                        }
                    }
                } else {
                    let items = kind == .pending ? o.pending : Rail.missed(groups: engine.groups, completions: completions, cal: cal)
                    if items.isEmpty {
                        Text(kind == .pending ? "Nothing pending in this range." : "Nothing missing. Nice work.").foregroundStyle(.secondary)
                    }
                    ForEach(items) { g in
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.title)
                                Text(metaLine(g.course, "Due " + fmt.string(g.start, g.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")))
                                    .font(.caption)
                                    .foregroundStyle(kind == .missing ? Theme.red : Color.secondary)
                            }
                            Spacer()
                            Button("Serve ✓") { completions.toggle(g, cal: cal) }
                                .tint(Theme.green)
                        }
                    }
                }
            }
            .frame(minHeight: 300)
            HStack {
                Text("Saved on this Mac only. Nothing is changed in Canvas or Classroom.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 520)
    }

    var title: String {
        switch kind {
        case .completed: return "The spike"
        case .pending: return "Pending tickets"
        case .missing: return "Missed tickets"
        case .held: return "Held & voided"
        }
    }

    func heldNote(_ g: DeadlineGroup, _ fmt: Fmt) -> String {
        if completions.isVoided(g) { return "Voided" }
        if let until = completions.heldUntil(g) { return "On hold until " + fmt.string(until, "EEE MMM d") }
        return ""
    }

    func subtitle(_ o: OverviewResult, _ fmt: Fmt) -> String {
        if kind == .completed { return "Everything you've served, newest first." }
        if kind == .missing { return "Past due and not served. Serve anything you actually finished." }
        if kind == .held { return "Held tickets come back on their date. Voided ones stay off the rail until you bring them back." }
        let end = o.window.end.addingTimeInterval(-1)
        return store.config.overviewRange.title + ": " + fmt.string(o.window.start, "MMM d") + " – " + fmt.string(end, "MMM d")
    }
}

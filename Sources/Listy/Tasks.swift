import Foundation
import SwiftUI

// MARK: - What counts as a task

extension DeadlineGroup {
    var isTask: Bool { entries[0].isTask }

    /// What everything you do with it is saved under. A task of yours goes by its own name, also when it's in your calendar too:
    /// events come and go and move, and on your other Mac the same event has another name.
    var taskKey: String {
        // (Every ticket, count and list asks for it, so nothing is copied to find it.)
        for i in entries.indices where entries[i].source == .manual { return entries[i].id }
        return entries[0].id
    }

    /// All-day items are due at the end of their day. One of several days ("Final exams, Dec 14 to 18") is due on its first,
    /// and once that's over, on its last.
    func due(cal: Calendar, now: Date = Date()) -> Date {
        guard allDay else { return start }
        let first = cal.endOfDay(for: start)
        guard let end, first <= now else { return first }
        // (Some calendars end it at midnight, and some a second before.)
        let last = cal.endOfDay(for: end.addingTimeInterval(-1))
        return max(first, last)
    }
}

extension Calendar {
    /// The midnight that ends this day. (Where the clocks change at midnight, a day can begin at one: a day after that is one at
    /// night, and not the next day's beginning.)
    func endOfDay(for date: Date) -> Date { dateInterval(of: .day, for: date)?.end ?? date }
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
    /// Your own notes on tickets.
    var notes: [String: String] = [:]
    /// Done tickets waiting on the spike (newest last). After 7 the lighter burns them.
    var spike: [SpikeSlip] = []
    /// How many tickets have gone up in flames, for fun.
    var burned: Int = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        steps = (try? c.decodeIfPresent([String: [TicketStep]].self, forKey: .steps)) ?? [:]
        held = (try? c.decodeIfPresent([String: Date].self, forKey: .held)) ?? [:]
        voided = (try? c.decodeIfPresent([String: Date].self, forKey: .voided)) ?? [:]
        // (Nobody cooks for more than a day in one go. A wild number in a damaged file can't be added up.)
        cooked = ((try? c.decodeIfPresent([CookEntry].self, forKey: .cooked)) ?? []).map { e in
            var e = e
            e.minutes = min(1440, max(0, e.minutes))
            return e
        }
        notes = (try? c.decodeIfPresent([String: String].self, forKey: .notes)) ?? [:]
        spike = (try? c.decodeIfPresent([SpikeSlip].self, forKey: .spike)) ?? []
        burned = min(1_000_000, max(0, (try? c.decodeIfPresent(Int.self, forKey: .burned)) ?? 0))
    }
}

/// A done ticket on the spike.
struct SpikeSlip: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var course: String?
    var kind: String
    var at: Date
    /// A small random turn, so the stack looks like real paper.
    var angle: Double
}

// MARK: - Completed tasks, kept on this Mac only

struct CompletedTask: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var course: String?
    /// The day and time it was due. (For an all-day one, its day.)
    var due: Date
    var completedAt: Date
    /// It had no due date: `due` only says when it was found. (Optional so older files still load.)
    var undated: Bool?
}

/// Ticks are stored in Application Support/Listy/completed.json. Nothing is sent to any calendar.
@MainActor
final class CompletionStore: ObservableObject {
    @Published private(set) var items: [String: CompletedTask] = [:]
    /// Tickets you've fired (started), with when. Kept in UserDefaults on this Mac.
    @Published private(set) var fired: [String: Date] = [:]
    /// When you last served a ticket: lets the app celebrate the moment today's list is cleared.
    private(set) var lastServed: Date?
    private let firedKey = "firedTasks"
    /// Called after every change, so widgets and reminders follow your ticks.
    var onChange: (@MainActor () -> Void)?

    /// Steps, holds, voids and cooked time, saved in tickets.json in your data folder.
    @Published private(set) var extras = TicketExtras()
    /// Demo mode doesn't touch your saved settings.
    let demo: Bool

    init(demo: Bool = false) {
        self.demo = demo
        reload()
    }

    /// Reads everything again from the data folder (after it moves between this Mac and iCloud Drive).
    func reload() {
        items = [:]
        for t in Storage.load([CompletedTask].self, from: "completed.json") ?? [] { items[t.id] = t }
        if !demo {
            // (None saved is none: after "Delete everything", nothing of what you'd started is left.)
            let raw = UserDefaults.standard.dictionary(forKey: firedKey) as? [String: Double] ?? [:]
            fired = raw.mapValues { Date(timeIntervalSince1970: $0) }
        }
        extras = Storage.load(TicketExtras.self, from: "tickets.json") ?? TicketExtras()
    }

    /// Ticked or written on another Mac since they were read here (iCloud Drive): start from that, so saving here never takes
    /// it away. Says whether there was anything.
    @discardableResult
    func catchUp() -> Bool {
        var changed = false
        if Storage.changedElsewhere("completed.json"), let latest = Storage.load([CompletedTask].self, from: "completed.json") {
            items = Dictionary(latest.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            changed = true
        }
        if Storage.changedElsewhere("tickets.json"), let latest = Storage.load(TicketExtras.self, from: "tickets.json") {
            extras = latest
            changed = true
        }
        return changed
    }

    /// What you did on this Mac while iCloud Drive was off goes with what's there. Says whether it's saved.
    /// `without`: what you took back.
    func bring(_ ticks: [CompletedTask], _ more: TicketExtras, without undone: WhileOff.Undone = .init()) -> Bool {
        // (One that was ticked on your other Mac after that stays.)
        for (key, at) in undone.ticks where items[key].map({ $0.completedAt <= at }) ?? false {
            items[key] = nil
            extras.spike.removeAll { $0.id == key }
        }
        for (key, at) in undone.parked {
            extras.held[key] = nil
            if let since = extras.voided[key], since <= at { extras.voided[key] = nil }
        }
        let ticks = ticks.filter { undone.ticks[$0.id] == nil }
        // (Their tickets go back on the spike. Others that were on it here may have burned on your other Mac.)
        let did = Set(ticks.map(\.id)).subtracting(items.keys)
        extras.spike.append(contentsOf: more.spike.filter { s in did.contains(s.id) && !extras.spike.contains { $0.id == s.id } })
        extras.spike.sort { $0.at < $1.at }
        for t in ticks where items[t.id] == nil { items[t.id] = t }
        extras.steps.merge(more.steps, uniquingKeysWith: Self.joined)
        extras.held.merge(more.held) { there, _ in there }
        extras.voided.merge(more.voided) { there, _ in there }
        extras.notes.merge(more.notes, uniquingKeysWith: Self.joined)
        extras.cooked += more.cooked.filter { !extras.cooked.contains($0) }
        let saved = Storage.save(Array(items.values), to: "completed.json")
        return Storage.save(extras, to: "tickets.json") && saved
    }

    /// Told just before a task is done, while its minutes can still be counted: the timer on it stops.
    var finishing: ((String) -> Void)?

    // MARK: Steps

    func steps(_ g: DeadlineGroup) -> [TicketStep] { extras.steps[g.taskKey] ?? [] }

    // MARK: Notes

    func note(_ g: DeadlineGroup) -> String? { extras.notes[g.taskKey] }

    func setNote(_ g: DeadlineGroup, _ text: String?) {
        let t = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // (Nothing was changed here, so what may be written on another Mac stays.)
        guard t != (extras.notes[g.taskKey] ?? "") else { return }
        catchUp()
        if t.isEmpty { extras.notes.removeValue(forKey: g.taskKey) } else { extras.notes[g.taskKey] = t }
        saveExtras(notify: true)
    }

    // MARK: The spike

    static let spikeHolds = 7

    var spike: [SpikeSlip] { extras.spike }

    /// After the lighter has done its work: what burned is gone. (Nil: all of it. A ticket done while the others burned
    /// wasn't in the fire, so it stays.)
    func burnSpike(_ burnt: Set<String>? = nil) {
        catchUp()
        let left = extras.spike.filter { !(burnt?.contains($0.id) ?? true) }
        let gone = extras.spike.count - left.count
        guard gone > 0 else { return }
        if demo { Demo.log("spike burned \(gone)") }
        extras.burned += gone
        extras.spike = left
        saveExtras()
    }

    func addStep(_ g: DeadlineGroup, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        catchUp()
        extras.steps[g.taskKey, default: []].append(TicketStep(text: t))
        saveExtras()
    }

    func toggleStep(_ g: DeadlineGroup, _ id: String) {
        // (What you see is what changes, whatever happened on another Mac.)
        guard let done = extras.steps[g.taskKey]?.first(where: { $0.id == id })?.done else { return }
        catchUp()
        guard var list = extras.steps[g.taskKey], let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].done = !done
        extras.steps[g.taskKey] = list
        Sounds.play(.tap)
        saveExtras()
    }

    func removeStep(_ g: DeadlineGroup, _ id: String) {
        catchUp()
        extras.steps[g.taskKey]?.removeAll { $0.id == id }
        if extras.steps[g.taskKey]?.isEmpty == true { extras.steps.removeValue(forKey: g.taskKey) }
        saveExtras()
    }

    // MARK: The same task by another key

    /// What you did with a ticket goes along to the key it goes by from now on.
    func carry(from old: String, to new: String) {
        guard old != new else { return }
        catchUp()
        move(old, new)
        saveMoved()
        onChange?()
    }

    /// The same for several, of which you may have done nothing with most.
    func carry(_ moves: [(from: String, to: String)]) {
        let used = usedKeys
        take(moves.filter { $0.from != $0.to && used.contains($0.from) })
    }

    /// A ticket can go by another key from now on: your calendar has your task too, or hasn't any more, or its event moved. It
    /// stays done, on hold or started, and what you wrote on it stays. (Called while the tickets are put together, so nobody's
    /// told.) `mine`: the tasks of your own there are, also the ones without a day.
    func adopt(_ groups: [DeadlineGroup], mine: Set<String>) {
        func isUsed(_ key: String) -> Bool {
            items[key] != nil || fired[key] != nil || extras.steps[key] != nil || extras.notes[key] != nil
                || extras.held[key] != nil || extras.voided[key] != nil
        }
        guard Self.canSave() else { return }
        let moved = movedEvents(groups).filter { !$0.isMine || !isUsed($0.to) }.map { (from: $0.from, to: $0.to) }
        let several = groups.filter { $0.entries.count > 1 }
        guard !(moved.isEmpty && several.isEmpty && together.isEmpty) else { return }
        let keys = Set(groups.map(\.taskKey)), used = usedKeys.subtracting(moved.map(\.from))
        // Something you did with an event is with your own task now.
        let joined = several.filter { !isUsed($0.taskKey) }.compactMap { g in
            g.entries.first { $0.id != g.taskKey && !keys.contains($0.id) && used.contains($0.id) }.map { (from: $0.id, to: g.taskKey) }
        }
        // Your own task has gone, and the event it was with is still there.
        let there = Set(groups.flatMap { $0.entries.map(\.id) })
        let parted = together.compactMap { key, others in
            keys.contains(key) || there.contains(key) || mine.contains(ManualTask.seriesID(of: key)) || !used.contains(key) ? nil
                : others.first { keys.contains($0) && !isUsed($0) }.map { (from: key, to: $0) }
        }
        together = Dictionary(several.map { g in (g.taskKey, g.entries.map(\.id).filter { $0 != g.taskKey }) }, uniquingKeysWith: { a, _ in a })
        take(moved + joined + parted)
    }

    /// Whether what's saved could be read. (Until then nothing is carried along: it would put a list with nothing on it in its
    /// place, and it's done as soon as the list is here.)
    private static func canSave() -> Bool { !["completed.json", "tickets.json"].contains(where: Storage.isUnread) }

    /// Tickets for a task that was found in more than one place, by their key, with what else is in them.
    private var together: [String: [String]] = [:]

    /// Events that are at another time in your calendar now, or that you did something with when they still went by the name they
    /// have on this Mac only. (Of one that repeats, each date is a task of its own, so those never count as moved.) `isMine`:
    /// it's in a task of your own now.
    private func movedEvents(_ groups: [DeadlineGroup]) -> [(from: String, to: String, isMine: Bool)] {
        var now: [String: (id: String, key: String)] = [:], renamed: [String: (id: String, key: String)] = [:]
        var twice = Set<String>()
        for g in groups {
            for x in g.entries where x.source == .apple {
                let there = (id: x.id, key: g.taskKey), here = x.externalID
                if let here, AppleCalendarService.event(x.id) != here { renamed[AppleCalendarService.entryID(here, x.start)] = there }
                guard x.repeats == false else { continue }
                for name in Set([AppleCalendarService.event(x.id), here].compactMap { $0 }) {
                    // (Twice in your calendars, at two times: which of them it was can't be told.)
                    if now[name] == nil { now[name] = there } else { twice.insert(name) }
                }
            }
        }
        guard !(now.isEmpty && renamed.isEmpty) else { return [] }
        let ids = Set(groups.flatMap { $0.entries.map(\.id) })
        return usedKeys.sorted().compactMap { key in
            guard !ids.contains(key), let event = AppleCalendarService.event(key),
                  let there = renamed[key] ?? (twice.contains(event) ? nil : now[event]) else { return nil }
            return (from: key, to: there.key, isMine: there.key != there.id)
        }
    }

    /// Everything you did something with, by its key. (Putting its note somewhere on the desktop counts too, and so does
    /// a timer that's on it.)
    private var usedKeys: Set<String> {
        var all = Set(items.keys).union(fired.keys).union(extras.steps.keys).union(extras.notes.keys)
        all.formUnion(extras.held.keys)
        all.formUnion(extras.voided.keys)
        all.formUnion(extras.cooked.compactMap(\.key))
        all.formUnion(DeskPlaces.shared.placedNotes)
        if let timed = AppModel.shared.cook?.ticketKey { all.insert(timed) }
        return all
    }

    /// Takes along what you did with each, and the timer that's on it.
    private func take(_ moves: [(from: String, to: String)]) {
        guard !moves.isEmpty, Self.canSave() else { return }
        catchUp()
        for m in moves {
            move(m.from, m.to)
            AppModel.shared.cook?.follow(m.from, to: m.to)
        }
        saveMoved()
    }

    private func move(_ old: String, _ new: String) {
        if var t = items.removeValue(forKey: old), items[new] == nil {
            t.id = new
            items[new] = t
        }
        moveWords(old, new)
        if let v = extras.held.removeValue(forKey: old), extras.held[new] == nil { extras.held[new] = v }
        if let v = extras.voided.removeValue(forKey: old), extras.voided[new] == nil { extras.voided[new] = v }
        if let v = fired.removeValue(forKey: old), fired[new] == nil { fired[new] = v }
        DeskPlaces.shared.follow(note: old, to: new)
        for i in extras.cooked.indices where extras.cooked[i].key == old { extras.cooked[i].key = new }
        if let i = extras.spike.firstIndex(where: { $0.id == old }), !extras.spike.contains(where: { $0.id == new }) { extras.spike[i].id = new }
    }

    /// (What you wrote is never thrown away: with something there already, it goes under that.)
    private func moveWords(_ old: String, _ new: String) {
        if let v = extras.steps.removeValue(forKey: old) { extras.steps[new] = Self.joined(extras.steps[new] ?? [], v) }
        if let v = extras.notes.removeValue(forKey: old) { extras.notes[new] = extras.notes[new].map { Self.joined($0, v) } ?? v }
    }

    private static func joined(_ there: [TicketStep], _ more: [TicketStep]) -> [TicketStep] {
        var all = there
        for s in more {
            if let i = all.firstIndex(where: { $0.text == s.text }) { all[i].done = all[i].done || s.done } else { all.append(s) }
        }
        return all
    }

    private static func joined(_ there: String, _ more: String) -> String {
        if there.isEmpty || more.contains(there) { return more }
        return there.contains(more) ? there : there + "\n" + more
    }

    /// A repeating task is on other days now: what you wrote on a day that's gone goes to the one nearest to it. (What was on
    /// hold or skipped was that day, so that doesn't.)
    func keepWords(from before: [DeadlineGroup], on now: [DeadlineGroup]) {
        let keys = Set(now.map(\.taskKey)), open = now.filter { !isDone($0) }, days = open.isEmpty ? now : open
        let gone = before.filter { !keys.contains($0.taskKey) && !isDone($0) && !(steps($0).isEmpty && note($0) == nil) }
        guard !gone.isEmpty, !days.isEmpty, Self.canSave() else { return }
        catchUp()
        for g in gone {
            func away(_ other: DeadlineGroup) -> TimeInterval { abs(other.start.timeIntervalSince(g.start)) }
            if let near = days.min(by: { away($0) < away($1) }) { moveWords(g.taskKey, near.taskKey) }
        }
        saveExtras(notify: true)
    }

    private func saveMoved() {
        Storage.save(Array(items.values), to: "completed.json")
        saveExtras()
        saveFired()
    }

    // MARK: Hold and void

    func heldUntil(_ g: DeadlineGroup) -> Date? { extras.held[g.taskKey] }
    func isHeld(_ g: DeadlineGroup, now: Date = Date()) -> Bool { (extras.held[g.taskKey] ?? .distantPast) > now }
    func isVoided(_ g: DeadlineGroup) -> Bool { extras.voided[g.taskKey] != nil }
    /// Off the rail for now: held until later, or voided.
    func isParked(_ g: DeadlineGroup, now: Date = Date()) -> Bool { isVoided(g) || isHeld(g, now: now) }

    func hold(_ g: DeadlineGroup, until date: Date) {
        catchUp()
        extras.held[g.taskKey] = date
        if fired.removeValue(forKey: g.taskKey) != nil { saveFired() }
        Sounds.play(.hold)
        saveExtras(notify: true)
    }

    func void(_ g: DeadlineGroup) {
        catchUp()
        extras.voided[g.taskKey] = Date()
        if fired.removeValue(forKey: g.taskKey) != nil { saveFired() }
        Sounds.play(.void)
        saveExtras(notify: true)
    }

    /// Puts a held or voided ticket back on the rail.
    func release(_ key: String) {
        WhileOff.note { $0.parked[key] = Date() }
        catchUp()
        extras.held.removeValue(forKey: key)
        extras.voided.removeValue(forKey: key)
        Sounds.play(.undo)
        saveExtras(notify: true)
    }

    // MARK: Time cooked

    func logCooked(key: String?, minutes: Int, at date: Date = Date()) {
        guard minutes > 0 else { return }
        catchUp()
        extras.cooked.append(CookEntry(key: key, day: date, minutes: minutes))
        // Keep about a term's worth.
        if extras.cooked.count > 2000 { extras.cooked.removeFirst(extras.cooked.count - 2000) }
        saveExtras()
    }

    func cookedMinutes(_ key: String) -> Int { extras.cooked.filter { $0.key == key }.reduce(0) { $0 + $1.minutes } }

    func cookedMinutes(from: Date, to: Date) -> Int {
        extras.cooked.filter { $0.day >= from && $0.day < to }.reduce(0) { $0 + $1.minutes }
    }

    /// All of that day. (When the clocks change it isn't 24 hours long.)
    func cookedMinutes(on day: Date, cal: Calendar) -> Int {
        guard let whole = cal.dateInterval(of: .day, for: day) else { return 0 }
        return cookedMinutes(from: whole.start, to: whole.end)
    }

    private func saveExtras(notify: Bool = false) {
        Storage.save(extras, to: "tickets.json")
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
        guard !demo else { return }
        UserDefaults.standard.set(fired.mapValues { $0.timeIntervalSince1970 }, forKey: firedKey)
    }


    func isDone(_ g: DeadlineGroup) -> Bool { items[g.taskKey] != nil }

    /// Done by its key, for a task that isn't on the rail right now (a sticky-board note due later than the rail shows).
    func isDone(key: String) -> Bool { items[key] != nil }

    /// Demo mode: a few done tickets already on the spike.
    func loadDemoSpike(_ slips: [SpikeSlip]) {
        guard demo else { return }
        extras.spike = slips + extras.spike
    }

    /// Done or not done. `spike: false` is for a ticket that burned away on the board or desktop: it's done,
    /// but it doesn't go on the spike.
    func toggle(_ g: DeadlineGroup, cal: Calendar, spike: Bool = true) {
        let key = g.taskKey
        if items[key] == nil { finishing?(key) }
        // (What you see is what changes: a task already done on another Mac stays done.)
        let undoing = items[key] != nil
        catchUp()
        WhileOff.note { $0.ticks[key] = undoing ? Date() : nil }
        if undoing {
            items.removeValue(forKey: key)
            Sounds.play(.undo)
            NotificationCenter.default.post(name: .listyTaskUnfinished, object: nil, userInfo: ["key": key])
        } else if items[key] == nil {
            items[key] = CompletedTask(id: key, title: g.title, course: g.course, due: g.start, completedAt: Date(), undated: g.undated ? true : nil)
            if fired.removeValue(forKey: key) != nil { saveFired() }
            if spike {
                spikeIt(key: key, title: g.title, course: g.course, kind: g.kind)
            } else {
                extras.burned += 1
                saveExtras()
            }
            Sounds.play(.serve)
            lastServed = Date()
            // It prints on today's receipt (with the time you cooked it, if you used the focus timer).
            NotificationCenter.default.post(name: .listyTaskFinished, object: nil,
                                            userInfo: ["key": key, "title": g.title, "minutes": cookedMinutes(key)])
        }
        if items[key] == nil { unspike(key) }
        save()
    }

    func undo(_ key: String) {
        WhileOff.note { $0.ticks[key] = Date() }
        catchUp()
        if items.removeValue(forKey: key) != nil {
            Sounds.play(.undo)
            NotificationCenter.default.post(name: .listyTaskUnfinished, object: nil, userInfo: ["key": key])
        }
        unspike(key)
        save()
    }

    /// A receipt from the printer, pushed onto the spike: it sits with the done tickets and burns with them.
    func spikeReceipt(id: String, title: String) {
        // (The spike plays its click as the receipt lands on it.)
        catchUp()
        spikeIt(key: id, title: title, course: nil, kind: "Receipt")
    }

    private func spikeIt(key: String, title: String, course: String?, kind: String) {
        extras.spike.removeAll { $0.id == key }
        extras.spike.append(SpikeSlip(id: key, title: title, course: course, kind: kind, at: Date(), angle: Double.random(in: -9...9)))
        saveExtras()
    }

    private func unspike(_ key: String) {
        guard extras.spike.contains(where: { $0.id == key }) else { return }
        extras.spike.removeAll { $0.id == key }
        saveExtras()
    }

    var history: [CompletedTask] { items.values.sorted { $0.completedAt > $1.completedAt } }

    private func save() {
        // If saving fails, the in-memory state is kept until the next successful save.
        Storage.save(Array(items.values), to: "completed.json")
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

struct OverviewResult: Equatable {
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
            let end = cal.endOfDay(for: max(s, e))
            return DateInterval(start: start, end: end)
        }
    }

    @MainActor
    static func compute(groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar, now: Date = Date()) -> OverviewResult {
        let w = window(config, cal: cal, now: now)
        var r = OverviewResult(window: w)
        for g in groups where g.isTask && !completions.isVoided(g) {
            let due = g.due(cal: cal, now: now)
            guard due > w.start, due <= w.end else { continue }
            if completions.isDone(g) {
                r.completed.append(g)
            } else if due < now {
                // (On hold, you've put it off yourself.)
                if !completions.isHeld(g, now: now) { r.missing.append(g) }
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // (One grows in over the other. macOS's own way of replacing a symbol holds the window up for a moment the first time.)
            ZStack {
                Image(systemName: "circle").foregroundStyle(Theme.quiet).opacity(done ? 0 : 1)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.ink).scaleEffect(done ? 1 : 0.6).opacity(done ? 1 : 0)
            }
            .font(.system(size: 17, weight: .regular))
            .frame(width: 28, height: 28)
            .animation(.easeOut(duration: 0.16), value: done)
        }
        .buttonStyle(RowStyle(radius: 14))
        .instantName(done ? "Not done after all" : "Done")
        .accessibilityValue(done ? "Done" : "Not done")
    }
}

/// One line in the Done, To do, Missed and On hold lists: a symbol, the task, and one thing to do about it.
struct TaskListRow<Action: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var struck = false
    var metaTint: Color?
    let meta: String
    @ViewBuilder var action: () -> Action

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            Symbol(symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).strikethrough(struck).lineLimit(2)
                Text(meta).font(.caption).foregroundStyle(metaTint ?? Theme.quiet).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s)
            action()
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s + 2)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }
}

enum TaskListKind: String, Identifiable {
    case completed, pending, missing, held
    var id: String { rawValue }
}

struct TaskListSheet: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ticks = TickedLines()
    let kind: TaskListKind

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let o = Overview.compute(groups: engine.groups, completions: completions, config: store.config, cal: cal)
        let n: Int = count(o, cal)
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text(title).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                        if n > 0 { Text("\(n)").font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.quiet) }
                    }
                    if let counted = dates(o, fmt) { Text(counted).font(.callout).foregroundStyle(Theme.quiet) }
                }
                Spacer()
                IconButton(symbol: "xmark", name: "Close", keys: "esc") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.s) {
                    rows(o: o, cal: cal, fmt: fmt)
                }
                .padding(.vertical, Space.xs)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(Space.xl)
        // As tall as what's in it, up to a point (then it scrolls).
        .frame(width: 540, height: min(600, 118 + CGFloat(max(3, n)) * 62))
        .onDisappear { ticks.goNow() }
    }

    var parked: [DeadlineGroup] { Self.parked(groups: engine.groups, anytime: engine.anytime, completions: completions) }

    /// What you've put aside, with or without a due date. (Kitchen counts it here too, so the number and the list agree.)
    static func parked(groups: [DeadlineGroup], anytime: [DeadlineGroup], completions: CompletionStore, now: Date = Date()) -> [DeadlineGroup] {
        (groups.filter { $0.isTask } + anytime).filter { !completions.isDone($0) && completions.isParked($0, now: now) }
    }

    /// (Without a due date, its `start` only says when it was found.)
    private func dueWords(_ g: DeadlineGroup, _ fmt: Fmt, _ pattern: String) -> String {
        g.undated ? "No due date" : "Due " + fmt.string(g.start, pattern)
    }

    func count(_ o: OverviewResult, _ cal: Calendar) -> Int {
        switch kind {
        case .completed: return completions.history.count
        case .held: return parked.count
        case .pending: return o.pending.count
        case .missing: return Rail.missed(groups: engine.groups, completions: completions, cal: cal).count
        }
    }

    @ViewBuilder
    func rows(o: OverviewResult, cal: Calendar, fmt: Fmt) -> some View {
        switch kind {
        case .completed:
            if completions.history.isEmpty {
                EmptyState(symbol: "checkmark.circle", title: "Nothing done yet", message: "Tick a task when you finish it.")
            }
            ForEach(completions.history) { t in
                let g = Self.group(t), back = ticks.has(t.id)
                TaskListRow(symbol: back ? "circle" : "checkmark.circle.fill", tint: back ? Theme.quiet : Theme.ink, title: t.title, struck: !back,
                            meta: metaLine(t.course, t.undated == true ? "No due date" : "Due " + fmt.string(t.due, "MMM d"), "Done " + fmt.string(t.completedAt, "MMM d, h:mm a"))) {
                    bringBack(g, back) { all in for g in all { completions.undo(g.taskKey) } }
                }
                .tickable(g, ticks)
            }
        case .held:
            let items = parked
            if items.isEmpty {
                EmptyState(symbol: "pause.circle", title: "Nothing on hold", message: "Tasks you put off, or that aren't for you, wait here.")
            }
            ForEach(items) { g in
                let back = ticks.has(g.taskKey)
                TaskListRow(symbol: back ? "circle" : (completions.isVoided(g) ? "xmark.circle" : "pause.circle.fill"),
                            tint: back || completions.isVoided(g) ? Theme.quiet : Theme.gold, title: g.title,
                            meta: metaLine(g.course, dueWords(g, fmt, g.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a"), heldNote(g, fmt))) {
                    bringBack(g, back) { all in for g in all { completions.release(g.taskKey) } }
                }
                .tickable(g, ticks)
            }
        case .pending, .missing:
            let items = kind == .pending ? o.pending : Rail.missed(groups: engine.groups, completions: completions, cal: cal)
            if items.isEmpty {
                WhyEmpty(why: EmptyReason.now(engine: engine, store: store),
                         symbol: kind == .pending ? "tray" : "hand.thumbsup",
                         title: kind == .pending ? "Nothing to do" : "Nothing missed",
                         message: kind == .pending ? "" : "Nice work.")
            }
            ForEach(items) { g in
                let crossed = ticks.has(g.taskKey)
                TaskListRow(symbol: crossed ? "checkmark.circle.fill" : (kind == .missing ? "exclamationmark.circle.fill" : "circle"),
                            tint: crossed ? Theme.ink : (kind == .missing ? Theme.late : Theme.quiet),
                            title: g.title, struck: crossed, metaTint: kind == .missing ? Theme.late : nil,
                            meta: metaLine(g.course, "Due " + fmt.string(g.start, g.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a"))) {
                    IconButton(symbol: crossed ? "arrow.uturn.backward" : "checkmark", name: crossed ? "Bring it back" : "Done", prominent: !crossed, size: 28) {
                        // (Both are in the same spot: the second half of a double click isn't meant for either.)
                        guard !Self.isSecondClickNow else { return }
                        if crossed { ticks.uncross(g.taskKey) } else { ticks.tick(g) { done($0) } }
                    }
                    .onHover { ticks.point(at: g.taskKey, $0) }
                }
                .tickable(g, ticks)
            }
        }
    }

    /// Brings one back, together with the others you pick. (`back`: it's on its way, and stays after all when you click again.)
    private func bringBack(_ g: DeadlineGroup, _ back: Bool, all: @escaping TickedLines.Done) -> some View {
        IconButton(symbol: back ? "xmark" : "arrow.uturn.backward", name: back ? "Leave it here" : "Bring it back", size: 28) {
            guard !Self.isSecondClickNow else { return }
            if back { ticks.uncross(g.taskKey) } else { ticks.tick(g, done: all) }
        }
        .onHover { ticks.point(at: g.taskKey, $0) }
    }

    /// A done task as one you can pick. (It may not be in any calendar any more.)
    private static func group(_ t: CompletedTask) -> DeadlineGroup {
        DeadlineGroup(entries: [SourceEntry(id: t.id, source: .manual, title: t.title, start: t.due)])
    }

    private func done(_ ticked: [DeadlineGroup]) {
        for g in TaskFind.still(ticked, engine: engine, completions: completions) {
            completions.toggle(g, cal: store.calendar, spike: store.config.hasRail)
        }
    }

    /// Half of a double click. (Pressed with the keyboard or by VoiceOver, it never is.)
    static func isSecondClick(_ type: NSEvent.EventType?, count: Int) -> Bool { type == .leftMouseUp && count > 1 }

    /// Whether what's being done right now is that.
    @MainActor static var isSecondClickNow: Bool {
        let click = NSApp.currentEvent
        return isSecondClick(click?.type, count: click?.type == .leftMouseUp ? click?.clickCount ?? 1 : 1)
    }

    var title: String {
        switch kind {
        case .completed: return "Done"
        case .pending: return "To do"
        case .missing: return "Missed"
        case .held: return "On hold"
        }
    }

    func heldNote(_ g: DeadlineGroup, _ fmt: Fmt) -> String {
        if completions.isVoided(g) { return "Not for you" }
        if let until = completions.heldUntil(g) { return "On hold until " + fmt.string(until, "EEE MMM d") }
        return ""
    }

    /// The dates being counted, for the list that has some.
    func dates(_ o: OverviewResult, _ fmt: Fmt) -> String? {
        guard kind == .pending else { return nil }
        return fmt.string(o.window.start, "MMM d") + " – " + fmt.string(o.window.end.addingTimeInterval(-1), "MMM d")
    }
}

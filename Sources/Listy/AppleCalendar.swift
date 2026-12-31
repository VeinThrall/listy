import Foundation
import EventKit
import AppKit
import Combine

/// Apple Calendar through EventKit. Includes every account added to macOS Calendar (iCloud, Exchange, subscriptions).
@MainActor
final class AppleCalendarService: ObservableObject {
    let store = EKEventStore()
    @Published private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    /// What macOS says about reading your calendars. (The tests answer for it.)
    var answer: () -> EKAuthorizationStatus = { EKEventStore.authorizationStatus(for: .event) }

    var hasAccess: Bool { status == .fullAccess }

    /// You said no, or whoever manages this Mac did. (Anything else that isn't a yes: macOS hasn't asked yet, or asks once more
    /// after an update.)
    var isDenied: Bool { status == .denied || status == .restricted }

    /// Whether to let macOS ask as soon as Listy opens: your calendars were on, and macOS has no answer (after an update). After
    /// a no it never asks by itself.
    nonisolated static func asksAtOnce(on: Bool, status: EKAuthorizationStatus) -> Bool { on && status == .notDetermined }

    /// What Listy says when it could read your calendars, and macOS now wants to hear it again.
    nonisolated static let askAgain = "macOS asks once more whether Listy may read your calendars. It does that after some updates."

    private var returns: AnyCancellable?

    init() {
        // (You can change your answer in System Settings at any time.)
        returns = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    /// Whether Listy may read your calendar now.
    func look() {
        let now = answer()
        guard now != status else { return }
        // (What it had before you allowed it is nothing.)
        if now == .fullAccess { store.reset() }
        status = now
    }

    /// Whether the calendars you picked are all gone (deleted, or their account was removed). That's not the same as nothing
    /// being on them.
    func isGone(_ picked: [String]) -> Bool {
        hasAccess && Self.isGone(picked, there: store.calendars(for: .event).map(\.calendarIdentifier))
    }

    nonisolated static func isGone(_ picked: [String], there: [String]) -> Bool {
        !picked.isEmpty && !there.isEmpty && !picked.contains { there.contains($0) }
    }

    /// What's picked after a click on one of the calendars that are there, and whether any still shows. The first click hides
    /// just that calendar; later clicks add or remove. All of them is the same as no choice, and none of them is your calendars
    /// off. (One you picked that isn't on this Mac any more doesn't count.)
    nonisolated static func picking(_ id: String, picked: [String], there: [String]) -> (on: Bool, ids: [String]) {
        var ids = picked.filter { there.contains($0) }
        if picked.isEmpty {
            ids = there.filter { $0 != id }
        } else if let i = ids.firstIndex(of: id) {
            ids.remove(at: i)
        } else {
            ids.append(id)
        }
        guard !ids.isEmpty else { return (false, []) }
        return (true, ids.count == there.count ? [] : ids)
    }

    /// Your time zone in Listy. (An all-day event is a day, wherever you are, but macOS gives it as midnight where the Mac is.)
    var zone: TimeZone = .current

    /// The same time on the clock in another time zone.
    nonisolated static func sameClock(_ date: Date, from: TimeZone, in to: TimeZone) -> Date {
        guard from != to else { return date }
        var there = Calendar(identifier: .gregorian), here = Calendar(identifier: .gregorian)
        there.timeZone = from
        here.timeZone = to
        return here.date(from: there.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)) ?? date
    }

    /// What an event goes by in Listy. The time is in it, so each date of one that repeats is a task of its own.
    nonisolated static func entryID(_ event: String, _ start: Date) -> String { "apple:\(event):\(Int(start.timeIntervalSince1970))" }

    /// When an event is, for Listy, and back again for the Mac's calendar.
    private func here(_ date: Date, allDay: Bool) -> Date { allDay ? Self.sameClock(date, from: .current, in: zone) : date }
    private func onTheMac(_ date: Date, allDay: Bool) -> Date { allDay ? Self.sameClock(date, from: zone, in: .current) : date }

    func requestAccess() async {
        do {
            _ = try await store.requestFullAccessToEvents()
        } catch {
            // Status below reflects the answer.
        }
        status = answer()
    }

    /// The calendar new events go to, as chosen in the Mac's Calendar app.
    var usual: String? { hasAccess ? store.defaultCalendarForNewEvents?.calendarIdentifier : nil }

    func calendars() -> [EKCalendar] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func entries(calendarIDs: [String], from: Date, to: Date, writable: Bool) -> [SourceEntry] {
        look()
        guard hasAccess else { return [] }
        let cals = calendars().filter { calendarIDs.isEmpty || calendarIDs.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return [] }
        let pred = store.predicateForEvents(withStart: from, end: to, calendars: cals)
        return store.events(matching: pred).map { ev in
            let start: Date = here(ev.startDate ?? from, allDay: ev.isAllDay)
            let evCal: EKCalendar? = ev.calendar
            var e = SourceEntry(id: Self.entryID(ev.calendarItemIdentifier, start),
                                source: .apple, title: ev.title ?? "(No title)", start: start)
            e.end = ev.endDate.map { here($0, allDay: ev.isAllDay) }
            e.allDay = ev.isAllDay
            e.detail = evCal?.title
            e.note = ev.notes
            e.calendarID = evCal?.calendarIdentifier
            e.externalID = ev.calendarItemIdentifier
            // (A birthday is there every year.)
            e.repeats = ev.hasRecurrenceRules || ev.isDetached || evCal?.type == .birthday
            e.writable = writable && (evCal?.allowsContentModifications ?? false)
            if evCal?.type == .birthday {
                e.kind = "Birthday"
            } else if Stations.saysExam(e.title) {
                e.kind = "Exam"
            }
            return e
        }
    }

    func findEvent(id: String, near date: Date?) -> EKEvent? {
        if let date {
            let pred = store.predicateForEvents(withStart: date.addingTimeInterval(-86_400),
                                                end: date.addingTimeInterval(86_400), calendars: nil)
            if let m = store.events(matching: pred).first(where: { ev in
                ev.calendarItemIdentifier == id && ev.startDate.map { here($0, allDay: ev.isAllDay) } == date
            }) {
                return m
            }
        }
        guard let ev = store.calendarItem(withIdentifier: id) as? EKEvent else { return nil }
        return Self.isTheOne(repeats: ev.hasRecurrenceRules || ev.isDetached, picked: date) ? ev : nil
    }

    /// Whether an event found by its id alone is the one you picked. A repeating one is found by its very first date, and
    /// that's never the one to change or delete when yours has gone.
    nonisolated static func isTheOne(repeats: Bool, picked: Date?) -> Bool { !repeats || picked == nil }

    /// Says what the event goes by in Listy from now on.
    @discardableResult
    func save(_ d: EventDraft) throws -> String {
        let ev: EKEvent
        if let id = d.externalID {
            guard let existing = findEvent(id: id, near: d.originalStart) else { throw AppError.other("That event no longer exists.") }
            ev = existing
        } else {
            guard let cal = store.calendar(withIdentifier: d.calendarID) else { throw AppError.other("Calendar not found.") }
            ev = EKEvent(eventStore: store)
            ev.calendar = cal
        }
        ev.title = d.title.isEmpty ? "(No title)" : d.title
        ev.isAllDay = d.allDay
        ev.startDate = onTheMac(d.start, allDay: d.allDay)
        ev.endDate = d.allDay ? onTheMac(max(d.end, d.start), allDay: true) : max(d.end, d.start.addingTimeInterval(300))
        ev.notes = d.notes.isEmpty ? nil : d.notes
        try store.save(ev, span: .thisEvent, commit: true)
        // (One for a whole day begins with the day, whatever time was still on it.)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return Self.entryID(ev.calendarItemIdentifier, d.allDay ? cal.startOfDay(for: d.start) : d.start)
    }

    func delete(id: String, near date: Date) throws {
        guard let ev = findEvent(id: id, near: date) else { throw AppError.other("That event no longer exists.") }
        try store.remove(ev, span: .thisEvent, commit: true)
    }

    static func openPrivacySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(u)
        }
    }
}

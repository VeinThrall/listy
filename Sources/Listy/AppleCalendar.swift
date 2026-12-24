import Foundation
import EventKit
import AppKit
import Combine

/// Where Listy's copies are changed: your Mac's calendars. (Tests have one that isn't real.)
protocol EventBox {
    func save(_ event: EKEvent, span: EKSpan, commit: Bool) throws
    func remove(_ event: EKEvent, span: EKSpan, commit: Bool) throws
    func commit() throws
    func reset()
}

extension EKEventStore: EventBox {}

/// Apple Calendar through EventKit. Includes every account added to macOS Calendar (iCloud, Exchange, subscriptions).
@MainActor
final class AppleCalendarService: ObservableObject {
    let store = EKEventStore()
    @Published private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)

    var hasAccess: Bool { status == .fullAccess }

    private var returns: AnyCancellable?

    init() {
        // (You can change your answer in System Settings at any time.)
        returns = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    /// Whether Listy may read your calendar now.
    func look() {
        let now = EKEventStore.authorizationStatus(for: .event)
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

    /// When an event is, for Listy, and back again for the Mac's calendar.
    private func here(_ date: Date, allDay: Bool) -> Date { allDay ? Self.sameClock(date, from: .current, in: zone) : date }
    private func onTheMac(_ date: Date, allDay: Bool) -> Date { allDay ? Self.sameClock(date, from: zone, in: .current) : date }

    func requestAccess() async {
        do {
            _ = try await store.requestFullAccessToEvents()
        } catch {
            // Status below reflects the answer.
        }
        status = EKEventStore.authorizationStatus(for: .event)
    }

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
            var e = SourceEntry(id: "apple:\(ev.calendarItemIdentifier):\(Int(start.timeIntervalSince1970))",
                                source: .apple, title: ev.title ?? "(No title)", start: start)
            e.end = ev.endDate.map { here($0, allDay: ev.isAllDay) }
            e.allDay = ev.isAllDay
            e.detail = evCal?.title
            e.note = ev.notes
            e.calendarID = evCal?.calendarIdentifier
            e.externalID = ev.calendarItemIdentifier
            let marker = CanvasCopy.appleMarker(in: ev.notes)
            e.mirrorKey = marker
            if marker != nil { e.canvasURL = ev.url }
            e.writable = writable && (evCal?.allowsContentModifications ?? false) && marker == nil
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

    func save(_ d: EventDraft) throws {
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
    }

    func delete(id: String, near date: Date) throws {
        guard let ev = findEvent(id: id, near: date) else { throw AppError.other("That event no longer exists.") }
        try store.remove(ev, span: .thisEvent, commit: true)
    }

    /// Keeps copies of Canvas deadlines in one calendar. Only events carrying this app's marker are changed or removed.
    func mirror(items: [SourceEntry], calendarID: String, from: Date, to: Date) -> String? {
        guard hasAccess, let cal = store.calendar(withIdentifier: calendarID), cal.allowsContentModifications else {
            return "The Apple calendar chosen for Canvas copies is missing or read-only."
        }
        let existing = store.events(matching: store.predicateForEvents(withStart: from.addingTimeInterval(-CanvasCopy.reach), end: to,
                                                                       calendars: [cal]))
        return mirror(items: items, over: existing, in: cal, of: store)
    }

    func mirror(items: [SourceEntry], over existing: [EKEvent], in cal: EKCalendar?, of box: EventBox) -> String? {
        var found: [(key: String, copy: EKEvent)] = []
        for ev in existing {
            if let key = CanvasCopy.appleMarker(in: ev.notes) { found.append((key: key, copy: ev)) }
        }
        let (byKey, twice) = CanvasCopy.sorted(found)
        var seen = Set<String>()
        do {
            for ev in twice { try box.remove(ev, span: .thisEvent, commit: false) }
            for item in items {
                let key = CanvasCopy.key(item)
                seen.insert(key)
                let title = CanvasCopy.title(item)
                let start = onTheMac(item.start, allDay: item.allDay)
                let end = item.allDay ? start : start.addingTimeInterval(15 * 60)
                if let ex = byKey[key], ex.title == title, ex.startDate == start, ex.isAllDay == item.allDay { continue }
                let ev = byKey[key] ?? EKEvent(eventStore: store)
                ev.calendar = cal
                ev.title = title
                ev.isAllDay = item.allDay
                ev.startDate = start
                ev.endDate = end
                ev.url = item.canvasURL
                ev.notes = CanvasCopy.appleNotes(key)
                try box.save(ev, span: .thisEvent, commit: false)
            }
            let now = Date()
            for (k, ev) in byKey where !seen.contains(k) && (ev.startDate ?? .distantPast) > now {
                try box.remove(ev, span: .thisEvent, commit: false)
            }
            try box.commit()
            return nil
        } catch {
            box.reset()
            return "Couldn't update Canvas copies in Apple Calendar: \(error.localizedDescription)"
        }
    }

    static func openPrivacySettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(u)
        }
    }
}

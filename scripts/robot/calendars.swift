// Calendars for the test copy of Listy to read, on GitHub's Macs. Runs inside a little app of its own, because macOS only lets
// an app with a reason ask.   Results go to the file named first.
//   make             two calendars, "Robot school" and "Robot home", with an event on each, today and tomorrow
//   list             every event from yesterday to thirty days on: calendar | title | start | end | all day | notes
//   term CLASSES     a school term in "Robot school": that many classes, twice a week each for eighteen weeks, something due on
//                    most days, and a few whole days
//   time             how long the questions take that Listy asks, in ms: five times, on this thread and on another
import AppKit
import EventKit

let a = CommandLine.arguments
let out = URL(fileURLWithPath: a[1])
var said = ""
let store = EKEventStore()
let group = DispatchGroup()
group.enter()
store.requestFullAccessToEvents { ok, e in
    said += "allowed: \(ok) \(e?.localizedDescription ?? "")\n"
    group.leave()
}
while group.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
if a[2] == "make" {
    let source = store.sources.first { $0.sourceType == .local } ?? store.sources.first
    for (i, name) in ["Robot school", "Robot home"].enumerated() where !store.calendars(for: .event).contains(where: { $0.title == name }) {
        let c = EKCalendar(for: .event, eventStore: store)
        c.title = name
        c.source = source
        do {
            try store.saveCalendar(c, commit: true)
            let e = EKEvent(eventStore: store)
            e.calendar = c
            e.title = i == 0 ? "Quiz 7 robots" : "Dentist robots"
            e.notes = "Bring a pencil"
            e.startDate = Date().addingTimeInterval(i == 0 ? 7200 : 86_400)
            e.endDate = e.startDate.addingTimeInterval(3600)
            try store.save(e, span: .thisEvent, commit: true)
        } catch { said += "couldn't: \(error)\n" }
    }
}
if a[2] == "term" {
    let source = store.sources.first { $0.sourceType == .local } ?? store.sources.first
    do {
        let c = EKCalendar(for: .event, eventStore: store)
        c.title = "Robot school"
        c.source = source
        try store.saveCalendar(c, commit: true)
        let cal = Calendar.current
        let monday = cal.date(byAdding: .day, value: -55, to: cal.dateInterval(of: .weekOfYear, for: Date())!.start)!
        func add(_ title: String, _ day: Int, _ hour: Int, _ minute: Int, hours: Double, whole: Bool = false, weekly: Int? = nil) throws {
            let e = EKEvent(eventStore: store)
            e.calendar = c
            e.title = title
            e.location = "Room 3\(day % 100)"
            e.notes = "Robot notes for \(title): the link to the room, what to read before, and who to ask when something's not clear."
            let on = cal.date(byAdding: .day, value: day, to: monday)!
            e.isAllDay = whole
            e.startDate = cal.date(bySettingHour: hour, minute: minute, second: 0, of: on)!
            e.endDate = e.startDate.addingTimeInterval(hours * 3600)
            if let times = weekly {
                let days = [day % 7, (day + 2) % 7].map { EKRecurrenceDayOfWeek(EKWeekday(rawValue: ($0 + 1) % 7 + 1)!) }
                e.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil,
                                                     weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: EKRecurrenceEnd(occurrenceCount: times)))
            }
            try store.save(e, span: .futureEvents, commit: false)
        }
        for n in 0..<(Int(a.last ?? "") ?? 6) { try add("Robotics \(101 + n) class", n % 5, 8 + n % 9, 0, hours: 1.5, weekly: 36) }
        let kinds = ["Quiz", "Essay", "Lab report", "Problem set", "Exam", "Reading"]
        for n in 0..<110 { try add("\(kinds[n % 6]) \(n) robots", n + 5, n % 3 == 0 ? 23 : 9 + n % 8, n % 3 == 0 ? 59 : 30, hours: n % 3 == 0 ? 0 : 1) }
        for n in 0..<9 { try add("Robot holiday \(n)", n * 13, 0, 0, hours: 24, whole: true) }
        try store.commit()
    } catch { said += "couldn't: \(error)\n" }
}
if a[2] == "time" {
    // The same questions and the same work as in AppleCalendar.swift.
    func read(_ from: Double, _ to: Double) -> Int {
        let there = store.calendars(for: .event)
        let events = store.events(matching: store.predicateForEvents(withStart: Date().addingTimeInterval(from * 86_400), end: Date().addingTimeInterval(to * 86_400), calendars: there))
        var length = 0
        for ev in events {
            let on: EKCalendar? = ev.calendar
            length += ev.calendarItemIdentifier.count + (ev.title ?? "").count + (ev.notes ?? "").count + (on?.title ?? "").count + (on?.calendarIdentifier ?? "").count
            length += (ev.calendarItemExternalIdentifier ?? "").count + (ev.isAllDay || ev.hasRecurrenceRules || ev.isDetached || on?.allowsContentModifications == true ? 1 : 0)
            length += Int((ev.startDate ?? Date()).timeIntervalSince1970) % 2 + Int((ev.endDate ?? Date()).timeIntervalSince1970) % 2
        }
        return length < 0 ? 0 : events.count
    }
    func time(_ what: String, _ work: () -> Int) {
        let from = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let n = work()
        said += String(format: "%@ %.1f ms (%d)   ", what, Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - from) / 1_000_000, n)
    }
    func round() {
        time("which calendars") { store.calendars(for: .event).count }
        time("the usual one") { store.defaultCalendarForNewEvents == nil ? 0 : 1 }
        time("what Listy reads") { read(-14, 46) }
        time("a far week") { read(60, 67) }
        time("a far month") { read(60, 102) }
        time("the whole term") { read(-60, 80) }
        said += "\n"
    }
    for _ in 1...5 { round() }
    said += "on another thread:\n"
    let done = DispatchSemaphore(value: 0)
    Thread { round(); round(); done.signal() }.start()
    done.wait()
}
let all = store.predicateForEvents(withStart: Date().addingTimeInterval(-86_400), end: Date().addingTimeInterval(30 * 86_400), calendars: nil)
for e in store.events(matching: all) where a[2] != "time" {
    said += "\(e.calendar.title) | \(e.title ?? "") | \(e.startDate!) | \(e.endDate!) | \(e.isAllDay) | \(e.notes ?? "")\n"
}
try? said.write(to: out, atomically: true, encoding: .utf8)

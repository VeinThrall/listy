// Calendars for the test copy of Listy to read, on GitHub's Macs. Runs inside a little app of its own, because macOS only lets
// an app with a reason ask.   Results go to the file named first.
//   make             two calendars, "Robot school" and "Robot home", with an event on each, today and tomorrow (this week)
//   add              one more event on "Robot school", later today
//   travel           on "Robot school": an exam for a whole day in three days, one at nine tomorrow, and one every week at seven
//   paper            on "Robot school": an exam at nine in five days, and it says what it covers
//   later            the one at nine tomorrow is a day later
//   drop             the one for a whole day is deleted
//   list             every event from yesterday to thirty days on: calendar | title | start | end | all day | notes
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
            // (In the week Listy's calendar opens with, also on a Saturday: that one is Manila's, from Sunday on.)
            var manila = Calendar(identifier: .gregorian)
            manila.timeZone = TimeZone(identifier: "Asia/Manila")!
            let times = (i == 0 ? [7200, 1200] : [86_400, 10_800, 1800]).map { Date().addingTimeInterval($0) }
            e.startDate = times.first { manila.isDate($0, equalTo: Date(), toGranularity: .weekOfYear) } ?? times[0]
            e.endDate = e.startDate.addingTimeInterval(3600)
            try store.save(e, span: .thisEvent, commit: true)
        } catch { said += "couldn't: \(error)\n" }
    }
}
if a[2] == "add", let c = store.calendars(for: .event).first(where: { $0.title == "Robot school" }) {
    let e = EKEvent(eventStore: store)
    e.calendar = c
    e.title = "Swimming robots"
    e.startDate = Date().addingTimeInterval(9000)
    e.endDate = e.startDate.addingTimeInterval(3600)
    do { try store.save(e, span: .thisEvent, commit: true) } catch { said += "couldn't: \(error)\n" }
}
let school = store.calendars(for: .event).first { $0.title == "Robot school" }
/// The next one with that name.
func find(_ title: String) -> EKEvent? {
    store.events(matching: store.predicateForEvents(withStart: Date(), end: Date().addingTimeInterval(20 * 86_400), calendars: nil)).first { $0.title == title }
}
if a[2] == "travel", let school {
    let cal = Calendar.current, today = cal.startOfDay(for: Date())
    for (name, day, hour) in [("Final exam robots", 3, nil), ("Midterm robots", 1, 9), ("Weekly exam robots", 2, 19)] as [(String, Int, Int?)] {
        let e = EKEvent(eventStore: store), on = cal.date(byAdding: .day, value: day, to: today)!
        e.calendar = school
        e.title = name
        e.isAllDay = hour == nil
        e.startDate = hour.flatMap { cal.date(bySettingHour: $0, minute: 0, second: 0, of: on) } ?? on
        e.endDate = hour == nil ? on : e.startDate.addingTimeInterval(3600)
        if day == 2 { e.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)) }
        do { try store.save(e, span: .futureEvents, commit: true) } catch { said += "couldn't: \(error)\n" }
    }
}
if a[2] == "paper", let school {
    let cal = Calendar.current, on = cal.date(byAdding: .day, value: 5, to: cal.startOfDay(for: Date()))!
    let e = EKEvent(eventStore: store)
    e.calendar = school
    e.title = "Paper exam robots"
    e.notes = "It covers Chapters 1 to 3, with the exercises."
    e.startDate = cal.date(bySettingHour: 9, minute: 0, second: 0, of: on)!
    e.endDate = e.startDate.addingTimeInterval(3600)
    do { try store.save(e, span: .thisEvent, commit: true) } catch { said += "couldn't: \(error)\n" }
}
if a[2] == "later", let e = find("Midterm robots") {
    e.startDate = e.startDate.addingTimeInterval(86_400)
    e.endDate = e.endDate.addingTimeInterval(86_400)
    do { try store.save(e, span: .thisEvent, commit: true) } catch { said += "couldn't: \(error)\n" }
}
if a[2] == "drop", let e = find("Final exam robots") {
    do { try store.remove(e, span: .thisEvent, commit: true) } catch { said += "couldn't: \(error)\n" }
}
let all = store.predicateForEvents(withStart: Date().addingTimeInterval(-86_400), end: Date().addingTimeInterval(30 * 86_400), calendars: nil)
for e in store.events(matching: all) {
    said += "\(e.calendar.title) | \(e.title ?? "") | \(e.startDate!) | \(e.endDate!) | \(e.isAllDay) | \(e.notes ?? "")\n"
}
try? said.write(to: out, atomically: true, encoding: .utf8)

// Calendars for the test copy of Listy to read, on GitHub's Macs. Runs inside a little app of its own, because macOS only lets
// an app with a reason ask.   Results go to the file named first.
//   make             two calendars, "Robot school" and "Robot home", with an event on each, today and tomorrow
//   add              one more event on "Robot school", later today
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
            e.startDate = Date().addingTimeInterval(i == 0 ? 7200 : 86_400)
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
let all = store.predicateForEvents(withStart: Date().addingTimeInterval(-86_400), end: Date().addingTimeInterval(30 * 86_400), calendars: nil)
for e in store.events(matching: all) {
    said += "\(e.calendar.title) | \(e.title ?? "") | \(e.startDate!) | \(e.endDate!) | \(e.isAllDay) | \(e.notes ?? "")\n"
}
try? said.write(to: out, atomically: true, encoding: .utf8)

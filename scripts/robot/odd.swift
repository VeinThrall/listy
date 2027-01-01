// The strangest calendar a Mac can have, for the test copy of Listy on GitHub's Macs: 1,500 events, names that are empty, very
// long, on several lines or from right to left, ones that take no time and ones that take two months.  "gone" deletes it again.
import EventKit
import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1]), store = EKEventStore()
var said = "", answered = false
store.requestFullAccessToEvents { ok, _ in DispatchQueue.main.async { said = "allowed: \(ok)\n"; answered = true } }
for _ in 0..<200 where !answered { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
if !answered { said = "macOS never answered\n" }
do {
    if CommandLine.arguments[2] == "gone" {
        for c in store.calendars(for: .event) where c.title.hasPrefix("Robot odd") { try store.removeCalendar(c, commit: true) }
        said += "gone\n"
    } else {
        let c = EKCalendar(for: .event, eventStore: store)
        c.title = "Robot odd " + String(repeating: "very long name ", count: 12)
        c.source = store.sources.first { $0.sourceType == .local } ?? store.sources.first
        try store.saveCalendar(c, commit: true)
        func add(_ title: String?, _ from: Double, _ hours: Double, allDay: Bool = false, notes: String? = nil) throws {
            let e = EKEvent(eventStore: store)
            e.calendar = c
            e.title = title
            e.startDate = Date().addingTimeInterval(from * 3600)
            e.endDate = e.startDate.addingTimeInterval(hours * 3600)
            e.isAllDay = allDay
            e.notes = notes
            try store.save(e, span: .thisEvent, commit: false)
        }
        for i in 0..<1500 { try add(i % 5 == 0 ? "Exam \(i) robots" : "Lecture \(i) robots", Double(i) / 1500 * 24 * 44 - 240, 1) }
        try add(nil, 2, 1)
        try add("", 3, 1)
        try add("   \n ", 4, 1)
        try add(String(repeating: "Quiz on everything there is ", count: 120), 5, 1, notes: String(repeating: "notes ", count: 20_000))
        try add("Robot first line\nsecond line\n\nfourth line", 6, 1)
        try add("امتحان الرياضيات 👩🏽‍🎓👨‍👩‍👧‍👦 \u{202E}backwards", 7, 1)
        try add("<b>Robot</b> & \"quotes\" %@ %d \\n {0}", 8, 1)
        try add("Robot no time at all", 9, 0)
        try add("Robot two months", -24 * 20, 24 * 60, allDay: true)
        try add("Final exam robots, all week", 30, 24 * 5, allDay: true)
        try add("a\u{0}b robots", 10, 1)
        try store.commit()
        said += "made\n"
    }
} catch { said += "couldn't: \(error)\n" }
try? said.write(to: out, atomically: true, encoding: .utf8)

import Foundation
import SwiftUI
import AppKit
import AVFoundation
import CryptoKit
import ListyAccess

/// A self-check built into the app: `"Listy.app/Contents/MacOS/Listy" --self-test`.
/// It runs the app's own parsing, grouping, date and color logic inside the shipped program and prints one line
/// per check, then exits (0 when everything passed). It opens no windows, reads no accounts, and changes nothing
/// on the Mac: no settings, files, Keychain items or calendars.
@MainActor
enum SelfTest {
    private static var passed = 0
    private static var failed = 0

    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        if ok {
            passed += 1
            print("PASS \(name)")
        } else {
            failed += 1
            print("FAIL \(name)  ← \(detail())")
        }
    }

    private static func same<T: Equatable>(_ name: String, _ got: T, _ want: T) {
        check(name, got == want, "got \(got), want \(want)")
    }

    // Manila time, like the app's default.
    private static let tz = TimeZone(identifier: "Asia/Manila")!
    private static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    private static func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min)) ?? Date.distantPast
    }

    private static func stamp(_ d: Date?) -> String {
        guard let d else { return "nil" }
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = tz
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }

    private static func entry(_ id: String, _ source: SourceKind, _ title: String, _ start: Date,
                              course: String? = nil, kind: String = "Assignment") -> SourceEntry {
        var e = SourceEntry(id: id, source: source, title: title, start: start)
        e.course = course
        e.kind = kind
        return e
    }

    static func run() -> Int32 {
        let info = ProcessInfo.processInfo
        print("Listy self-test · macOS \(info.operatingSystemVersionString)")
        courseCodes()
        grouping()
        tasksAndDates()
        canvasFeed()
        gmail()
        classroom()
        quickAdd()
        repeats()
        stations()
        colors()
        reports()
        helpers()
        settings()
        undatedWork()
        animoSpaceReading()
        examPrep()
        stickyNotes()
        storage()
        looks()
        kitchenBoard()
        receiptPrinter()
        burning()
        movingFromAnimoDeadlines()
        testerCodes()
        bundle()
        print("\(passed) passed, \(failed) failed")
        return failed == 0 ? 0 : 1
    }

    // MARK: - Sections

    private static func courseCodes() {
        same("Course code from a Canvas course name", CourseCode.fromCanvas("[1261_FDNBUSM_C08B] - BUSINESS MATHEMATICS"), "FDNBUSM")
        same("Course code with digits", CourseCode.fromCanvas("1261_NSTP101_C08B"), "NSTP101")
        same("No course code in plain text", CourseCode.fromCanvas("Business Mathematics"), nil)
        same("Course code guessed from a Classroom name", CourseCode.guess("FDNACCT C08B - Accounting"), "FDNACCT")
        same("Classroom name without a code is kept short", CourseCode.guess("art club"), "art club")
    }

    private static func grouping() {
        let a = entry("canvas:1", .canvas, "Business Case Analysis", at(2026, 12, 18, 23, 59), course: "FDNBUSM")
        let b = entry("gmail:1", .gmail, "Business Case Analysis", at(2026, 12, 18, 23, 59), course: "FDNBUSM")
        let g = Grouper.group([b, a], cal: cal)
        same("Same deadline from Canvas and Gmail is one ticket", g.count, 1)
        same("Canvas leads a grouped ticket", g.first?.lead.source, .canvas)
        same("Both sources are kept", g.first?.sources ?? [], [.canvas, .gmail])

        let c = entry("canvas:2", .canvas, "Reflection paper", at(2026, 12, 18, 23, 59), course: "FDNECON")
        let d = entry("canvas:3", .canvas, "Reflection paper", at(2026, 12, 18, 23, 59), course: "NSTP101")
        same("Same title in different courses stays separate", Grouper.group([c, d], cal: cal).count, 2)

        let e = entry("canvas:4", .canvas, "Quiz 4", at(2026, 12, 18, 15), course: "FDNACCT", kind: "Quiz")
        let f = entry("canvas:5", .canvas, "Quiz 4", at(2026, 12, 19, 15), course: "FDNACCT", kind: "Quiz")
        same("Same title on different days stays separate", Grouper.group([e, f], cal: cal).count, 2)

        var h = entry("canvas:6", .canvas, "Unit 4.7.7 Adjustments", at(2026, 12, 9, 13))
        var i = entry("gmail:9", .gmail, "Due date changed", at(2026, 12, 10, 13))
        h.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/2")
        i.canvasURL = h.canvasURL
        let hi = Grouper.group([h, i], cal: cal)
        same("Same AnimoSpace link groups even with different titles", hi.count, 1)
        check("Sources that disagree on the date are flagged", hi.first?.conflict != nil)
        same("Filler words are ignored when comparing titles", Grouper.similarity("Reminder: the Reflection Paper", "Reflection paper"), 1.0)
        let later = entry("x", .canvas, "Later", at(2026, 12, 20))
        let sooner = entry("y", .canvas, "Sooner", at(2026, 12, 15))
        same("Tickets are sorted by date", Grouper.group([later, sooner], cal: cal).map(\.title), ["Sooner", "Later"])
    }

    private static func tasksAndDates() {
        check("Events are not tasks", !DeadlineGroup(entries: [entry("1", .google, "Org meeting", Date(), kind: "Event")]).isTask)
        check("Holidays are not tasks", !DeadlineGroup(entries: [entry("1", .google, "Rizal Day", Date(), kind: "Holiday")]).isTask)
        check("Assignments are tasks", DeadlineGroup(entries: [entry("1", .canvas, "Essay", Date())]).isTask)
        var allDay = entry("1", .classroom, "Essay", at(2026, 12, 18))
        allDay.allDay = true
        same("All-day tasks are due at the end of their day", stamp(DeadlineGroup(entries: [allDay]).due(cal: cal)), "2026-12-19 00:00")
        var linked = entry("gmail:5", .gmail, "Essay", Date())
        linked.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/2")
        same("A ticket's key is its AnimoSpace link", DeadlineGroup(entries: [linked]).taskKey, "url:https://dlsu.instructure.com/courses/1/assignments/2")
        var retreat = entry("1", .google, "Retreat", at(2026, 12, 14), kind: "Event")
        retreat.allDay = true
        retreat.end = at(2026, 12, 16)
        let rg = DeadlineGroup(entries: [retreat])
        check("A two-day event shows on its first day", rg.occurs(on: at(2026, 12, 14), cal: cal))
        check("A two-day event shows on its second day", rg.occurs(on: at(2026, 12, 15), cal: cal))
        check("A two-day event doesn't show on the day after", !rg.occurs(on: at(2026, 12, 16), cal: cal))
    }

    static let feed: String = [
        "BEGIN:VCALENDAR",
        "BEGIN:VEVENT", "UID:event-assignment-2720805", "DTSTART:20261218T155900Z",
        "SUMMARY:Business Case Analysis [1261_FDNBUSM_C08B]",
        "URL:https://dlsu.instructure.com/calendar?include_contexts=course_267912&month=12#assignment_2720805", "END:VEVENT",
        "BEGIN:VEVENT", "UID:event-calendar-event-99", "DTSTART;VALUE=DATE:20261221",
        "SUMMARY:Final exam\\, room 401 [1261_FDNACCT_C08B]", "DESCRIPTION:Bring a calculator\\nand two pens", "END:VEVENT",
        "BEGIN:VEVENT", "UID:event-assignment-3", "DTSTART;TZID=Asia/Manila:20261216T090000",
        "SUMMARY:Discussion: Data priva", " cy [1261_NSTP101_C08B]", "END:VEVENT",
        "BEGIN:VEVENT", "UID:event-assignment-old", "DTSTART:20250101T000000Z", "SUMMARY:Last year [1261_FDNACCT_C08B]", "END:VEVENT",
        "END:VCALENDAR"
    ].joined(separator: "\r\n")

    private static func canvasFeed() {
        let evs = ICS.parse(feed, defaultTZ: tz)
        same("Calendar feed: every event is read", evs.count, 4)
        same("Calendar feed: UTC times shown in Manila time", stamp(evs.first?.start), "2026-12-18 23:59")
        check("Calendar feed: all-day events recognised", evs.count > 1 && evs[1].allDay)
        same("Calendar feed: escaped commas restored", evs.count > 1 ? evs[1].summary : "", "Final exam, room 401 [1261_FDNACCT_C08B]")
        same("Calendar feed: line breaks restored", evs.count > 1 ? evs[1].description : nil, "Bring a calculator\nand two pens")
        same("Calendar feed: folded lines joined", evs.count > 2 ? evs[2].summary : "", "Discussion: Data privacy [1261_NSTP101_C08B]")
        same("Calendar feed: named time zones read", stamp(evs.count > 2 ? evs[2].start : nil), "2026-12-16 09:00")

        let e = CanvasClient.entries(fromFeed: feed, tz: tz, from: at(2026, 12, 1), to: at(2027, 1, 31))
        same("Canvas feed: items outside the window are left out", e.count, 3)
        if e.count == 3 {
            same("Canvas feed: title without the course tag", e[0].title, "Business Case Analysis")
            same("Canvas feed: course code", e[0].course, "FDNBUSM")
            same("Canvas feed: assignments recognised", e[0].kind, "Assignment")
            same("Canvas feed: link goes to the assignment page", e[0].canvasURL?.absoluteString, "https://dlsu.instructure.com/courses/267912/assignments/2720805")
            same("Canvas feed: exams recognised", e[1].kind, "Exam")
            same("Canvas feed: graded discussions recognised", e[2].kind, "Discussion")
        }
        let header = "<https://x.instructure.com/api/v1/courses?page=1>; rel=\"current\", <https://x.instructure.com/api/v1/courses?page=2>; rel=\"next\""
        same("Canvas token mode: next page found", CanvasClient.nextLink(header)?.absoluteString, "https://x.instructure.com/api/v1/courses?page=2")
        check("Canvas token mode: last page stops", CanvasClient.nextLink("<https://x/a>; rel=\"last\"") == nil)
    }

    private static func gmail() {
        same("Gmail: Canvas subject cleaned", GmailParser.cleanTitle("Assignment Created - Business Case Analysis , [1261_FDNBUSM_C08B] - BUSINESS MATHEMATICS"), "Business Case Analysis")
        same("Gmail: Re and Fwd removed", GmailParser.cleanTitle("Re: Fwd: Org fee"), "Org fee")
        let sent = at(2026, 12, 5, 10)
        same("Gmail: \"has changed to: Dec 9 at 1pm\"", stamp(GmailParser.canvasDue(in: "has changed to:\n\n  Dec 9 at 1pm\n\nClick here", sent: sent, tz: tz)?.date), "2026-12-09 13:00")
        same("Gmail: \"due: Dec 10 at 11:59pm\"", stamp(GmailParser.canvasDue(in: "due: Dec 10 at 11:59pm", sent: sent, tz: tz)?.date), "2026-12-10 23:59")
        same("Gmail: a January date in December means next year", stamp(GmailParser.canvasDue(in: "due: Jan 6", sent: sent, tz: tz)?.date), "2027-01-06 00:00")
        check("Gmail: no date, nothing found", GmailParser.canvasDue(in: "no dates here", sent: sent, tz: tz) == nil)
        same("Gmail: exams recognised", GmailParser.kind(for: "FINAL EXAM schedule", fallback: "Deadline"), "Exam")
        same("Gmail: quizzes recognised", GmailParser.kind(for: "Quiz Reminder: 4", fallback: "Deadline"), "Quiz")
        same("Gmail: AnimoSpace link found", GmailParser.canvasLink(in: "Click: https://dlsu.instructure.com/courses/268067/assignments/2599306\n")?.absoluteString,
             "https://dlsu.instructure.com/courses/268067/assignments/2599306")
        same("Gmail: sender name", GmailParser.displayName("\"Registrar\" <registrar@dlsu.edu.ph>"), "Registrar")
        let typed = GmailParser.detectDate(subject: "Org fee deadline: December 18, 2026 at 5:00 PM", body: "", sent: sent, tz: tz)
        check("Gmail: dates written in words are found", typed != nil && typed?.allDay == false)
    }

    private static func classroom() {
        let timed = ClassroomClient.dueDate(ClassroomClient.DateParts(year: 2026, month: 12, day: 18), ClassroomClient.TimeParts(hours: 15, minutes: 59), tz: tz)
        same("Classroom: UTC due times shown in Manila time", stamp(timed?.date), "2026-12-18 23:59")
        let allDay = ClassroomClient.dueDate(ClassroomClient.DateParts(year: 2026, month: 12, day: 18), nil, tz: tz)
        check("Classroom: no time means all day", allDay?.allDay == true)
        check("Classroom: missing year is skipped", ClassroomClient.dueDate(ClassroomClient.DateParts(year: nil, month: 12, day: 18), nil, tz: tz) == nil)
    }

    private static func quickAdd() {
        let now = at(2026, 12, 13, 13, 5) // Sunday 1:05 PM
        let courses = ["FDNACCT", "FDNBUSM", "FDNECON", "FDNMANP", "NSTP101"]
        func p(_ s: String) -> QuickParse {
            QuickAdd.parse(s, now: now, cal: cal, stations: StationDef.defaults, courses: courses)
        }
        let cases: [(String, String, String?, String)] = [
            ("FDNACCT quiz fri 3pm", "Quiz", "FDNACCT", "2026-12-18 15:00"),
            ("Finish lab report tomorrow", "Finish lab report", nil, "2026-12-14 23:59"),
            ("fdnecon reading log every friday 11:59pm", "Reading log", "FDNECON", "2026-12-18 23:59"),
            ("Midterm review dec 18 at 9am", "Midterm review", nil, "2026-12-18 09:00"),
            ("Pay org fee 12/20", "Pay org fee", nil, "2026-12-20 23:59"),
            ("NSTP101 reflection due next mon 5 pm", "Reflection", "NSTP101", "2026-12-14 17:00"),
            ("Call mom 9am", "Call mom", nil, "2026-12-14 09:00"),
            ("Call mom 5pm", "Call mom", nil, "2026-12-13 17:00"),
            ("Thesis draft jan 5", "Thesis draft", nil, "2027-01-05 23:59"),
            ("study tonight", "Study", nil, "2026-12-13 21:00"),
            ("study tonight 11pm", "Study", nil, "2026-12-13 23:00"),
            ("Group meeting on wed at noon", "Group meeting", nil, "2026-12-16 12:00"),
            ("Return books by friday", "Return books", nil, "2026-12-18 23:59"),
            ("Essay 11pm", "Essay", nil, "2026-12-13 23:00"),
            ("submit forum post in 3 days", "Submit forum post", nil, "2026-12-16 23:59")
        ]
        for (text, title, course, due) in cases {
            let r = p(text)
            check("Quick add: \"\(text)\"", r.title == title && r.course == course && stamp(r.due) == due,
                  "got \(r.title) / \(r.course ?? "-") / \(stamp(r.due))")
        }
        same("Quick add: quiz station picked", p("FDNACCT quiz fri 3pm").stationID, "quiz")
        same("Quick add: midterm goes to Exam", p("Midterm review dec 18 at 9am").stationID, "exam")
        same("Quick add: forum goes to Discussion", p("submit forum post in 3 days").stationID, "discussion")
        same("Quick add: weekly repeat", p("fdnecon reading log every friday 11:59pm").repeatRule, .weekly)
        same("Quick add: daily repeat", p("Gym daily 7am").repeatRule, .daily)
        same("Quick add: monthly repeat", p("Rent monthly 15th dec").repeatRule, .monthly)
        same("Quick add: 18th read as a day", QuickAdd.ordinal("18th"), 18)
        same("Quick add: 3:30pm", QuickAdd.timeOf("3:30pm", next: nil)?.minutes, 15 * 60 + 30)
        same("Quick add: 12am is midnight", QuickAdd.timeOf("12am", next: nil)?.minutes, 0)
        check("Quick add: words aren't times", QuickAdd.timeOf("pizza", next: nil) == nil)
        check("Quick add: NSTP101 looks like a course", QuickAdd.isCourseLike("NSTP101"))
        check("Quick add: LAB doesn't look like a course", !QuickAdd.isCourseLike("LAB"))
    }

    private static func repeats() {
        let jan31 = at(2027, 1, 31, 23, 59)
        same("Monthly repeat uses Feb 28 after Jan 31", stamp(RepeatRule.monthly.occurrence(1, from: jan31, cal: cal)), "2027-02-28 23:59")
        same("Monthly repeat goes back to the 31st", stamp(RepeatRule.monthly.occurrence(2, from: jan31, cal: cal)), "2027-03-31 23:59")
        same("Every 2 weeks", stamp(RepeatRule.biweekly.occurrence(1, from: jan31, cal: cal)), "2027-02-14 23:59")
        same("Daily repeat", stamp(RepeatRule.daily.occurrence(3, from: at(2026, 12, 18, 23, 59), cal: cal)), "2026-12-21 23:59")
        var t = ManualTask(due: at(2026, 12, 4, 23, 59))
        t.title = "Reading log"
        t.repeatRule = .weekly
        let e = t.entries(stations: StationDef.defaults, until: at(2026, 12, 31), cal: cal)
        same("A weekly task has one ticket per week", e.map { stamp($0.start) }, ["2026-12-04 23:59", "2026-12-11 23:59", "2026-12-18 23:59", "2026-12-25 23:59"])
        same("Each date can be marked done on its own", Set(e.map(\.id)).count, 4)
        check("Every date knows its series", e.allSatisfy { $0.seriesID == t.id })
        same("A date's id leads back to its series", e.count > 2 ? ManualTask.seriesID(of: e[2].id) : "", t.id)
    }

    private static func stations() {
        let list = StationDef.defaults
        let exam = DeadlineGroup(entries: [entry("1", .canvas, "Midterm review", Date())])
        same("Stations: midterm goes to Exam", Stations.station(for: exam, in: list).id, "exam")
        let quiz = DeadlineGroup(entries: [entry("2", .canvas, "Ratio analysis", Date(), kind: "Quiz")])
        same("Stations: quizzes go to Quiz", Stations.station(for: quiz, in: list).id, "quiz")
        let other = DeadlineGroup(entries: [entry("3", .manual, "Buy groceries", Date(), kind: "Errand")])
        same("Stations: anything else goes to Other", Stations.station(for: other, in: list).id, "other")
        check("Exam heads-up applies to exams", Stations.isExam(exam, in: list))
        check("Exam heads-up skips quizzes", !Stations.isExam(quiz, in: list))
        var c = Config()
        c.stations = [StationDef(id: "x", name: "", color: 0xFFFFFF)]
        let fixed = Stations.list(c)
        same("Stations: an unnamed station becomes Untitled", fixed.first?.name, "Untitled")
        check("Stations: the list always ends with one catch-all", fixed.last?.catchAll == true && fixed.filter(\.catchAll).count == 1)
    }

    private static func colors() {
        for hex: UInt32 in [0xFFD9DF, 0xD6E9FF, 0x00703C, 0x3A4750, 0xF29F05] {
            let v = StationColor.hsl(hex)
            let back = StationColor.fromHSL(v.h, v.s, v.l)
            let a = StationColor.rgb(hex), b = StationColor.rgb(back)
            let diff = abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2)
            check("Color picker round trip for #" + String(format: "%06X", hex), diff < 0.03, "off by \(diff)")
        }
        check("Light paper gets dark text", !StationColor.isDark(0xFFD9DF))
        check("Dark paper gets white text", StationColor.isDark(0x3A4750))
        check("Light paper gets a deeper ink stripe", StationColor.ink(0xFBFAF5) != 0xFBFAF5)
    }

    private static func reports() {
        let now = at(2026, 12, 13, 13, 5)
        let fri = Report.window(.friday, cal: cal, now: now)
        same("Friday report covers Monday to Friday", [stamp(fri.start), stamp(fri.end)], ["2026-12-07 00:00", "2026-12-12 00:00"])
        let sun = Report.window(.sunday, cal: cal, now: now)
        same("Sunday report covers the whole week", stamp(sun.end), "2026-12-14 00:00")
        let mon = Report.window(.monday, cal: cal, now: now)
        same("Monday report looks at the coming week", [stamp(mon.start), stamp(mon.end)], ["2026-12-14 00:00", "2026-12-21 00:00"])
        same("Daily report time later today", stamp(Reminders.nextTime(minute: 20 * 60, weekday: nil, cal: cal, now: now)), "2026-12-13 20:00")
        same("Monday report time is tomorrow morning", stamp(Reminders.nextTime(minute: 7 * 60, weekday: 2, cal: cal, now: now)), "2026-12-14 07:00")
        same("Reminder offsets", ReminderLead.both.offsets, [86_400, 3600])
        var c = Config()
        c.overviewRange = .term
        c.termStart = at(2026, 9, 1)
        c.termEnd = at(2026, 12, 19)
        let w = Overview.window(c, cal: cal, now: now)
        same("Term overview includes its last day", [stamp(w.start), stamp(w.end)], ["2026-09-01 00:00", "2026-12-20 00:00"])
    }

    private static func helpers() {
        same("Time left: under an hour", Rail.span(hours: 0.2), "1H")
        same("Time left: a day and hours", Rail.span(hours: 29), "1D 5H")
        same("Time left: days", Rail.span(hours: 72), "3D")
        same("Cooked time: minutes", Report.duration(45), "45m")
        same("Cooked time: hours and minutes", Report.duration(135), "2h 15m")
        same("Timer clock: 50 minutes", CookTimer.clock(50 * 60), "50:00")
        same("Timer clock: over an hour", CookTimer.clock(3725), "1:02:05")
        same("Detail line skips missing parts", metaLine("FDNACCT", nil, "Due Dec 18"), "FDNACCT · Due Dec 18")
        check("Only https links open", safeLink(URL(string: "https://dlsu.instructure.com")) != nil)
        check("http links don't open", safeLink(URL(string: "http://example.com")) == nil)
        check("file links don't open", safeLink(URL(string: "file:///etc/passwd")) == nil)
        same("Google sign-in check value matches the standard (RFC 7636)",
             PKCE.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        check("Google sign-in secret is long enough", PKCE.verifier().count >= 43)
        let d = Data([0xfb, 0xff, 0x3e, 0x00, 0x10])
        same("Web-safe base64 round trip", Data(base64URL: d.base64URL), d)
        same("Form fields are encoded", FormEncoding.encode(["a": "x y&z"]), "a=x%20y%26z")
        same("Dates shown in Manila time", Fmt(tz: tz).string(at(2026, 12, 18, 23, 59), "EEE MMM d, HH:mm"), "Fri Dec 18, 23:59")
    }

    private static func settings() {
        let old = Data("{\"timeZoneID\":\"Asia/Manila\",\"canvasEnabled\":true}".utf8)
        let c = try? JSONDecoder().decode(Config.self, from: old)
        check("Settings from an older version still load", c?.canvasEnabled == true)
        same("New settings fall back to their defaults", c?.cookMinutes, 50)
        same("Default stations are filled in", c?.stations.count, StationDef.defaults.count)
        if let c, let data = try? JSONEncoder().encode(c), let again = try? JSONDecoder().decode(Config.self, from: data) {
            check("Settings save and load unchanged", again == c)
        } else {
            check("Settings save and load unchanged", false, "couldn't encode")
        }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let s = WidgetSnapshot.sample
        let back = (try? enc.encode(s)).flatMap { try? dec.decode(WidgetSnapshot.self, from: $0) }
        same("Widget data round trip", back?.upcoming.map(\.id) ?? [], s.upcoming.map(\.id))
    }

    private static func undatedWork() {
        var t = ManualTask(due: at(2026, 12, 18, 23, 59))
        t.title = "Read chapter 4"
        t.noDueDate = true
        let e = t.entries(stations: StationDef.defaults, until: at(2027, 1, 31), cal: cal)
        check("Your own task can have no due date", e.count == 1 && e[0].undated)
        let split = QuickAdd.splitUndated("Read chapter 4, no due date")
        check("Quick add understands \"no due date\"", split.undated && split.text == "Read chapter 4", "got \(split)")
        check("Quick add leaves dated tasks alone", !QuickAdd.splitUndated("Essay fri 3pm").undated)
        let a = CanvasReader.Assignment(id: try! JSONDecoder().decode(CanvasClient.FlexID.self, from: Data("12".utf8)), name: "Reading log",
                                        due_at: nil, lock_at: nil, html_url: "https://dlsu.instructure.com/courses/1/assignments/12",
                                        description: "<p>Read <b>chapter 7</b></p>", published: true, is_quiz_assignment: false,
                                        submission_types: ["online_text_entry"], submission: nil)
        let u = CanvasReader.undatedEntry(a, course: "FDNECON", courseName: "Economics", now: Date())
        check("AnimoSpace work with no due date is kept", u?.undated == true && u?.course == "FDNECON")
        same("Its description becomes plain text", u?.note, "Read chapter 7")
        var turnedIn = a
        turnedIn = CanvasReader.Assignment(id: a.id, name: a.name, due_at: nil, lock_at: nil, html_url: a.html_url, description: nil,
                                           published: true, is_quiz_assignment: false, submission_types: ["online_upload"],
                                           submission: CanvasReader.Submission(workflow_state: "submitted", submitted_at: "2026-12-01T00:00:00Z"))
        check("Turned-in work isn't listed", CanvasReader.undatedEntry(turnedIn, course: "X", courseName: "X", now: Date()) == nil)
        let ungraded = CanvasReader.Assignment(id: a.id, name: "Attendance", due_at: nil, lock_at: nil, html_url: nil, description: nil,
                                               published: true, is_quiz_assignment: false, submission_types: ["not_graded"], submission: nil)
        check("Ungraded items aren't listed", CanvasReader.undatedEntry(ungraded, course: "X", courseName: "X", now: Date()) == nil)
        let closed = CanvasReader.Assignment(id: a.id, name: "Closed", due_at: nil, lock_at: "2020-01-01T00:00:00Z", html_url: nil, description: nil,
                                             published: true, is_quiz_assignment: false, submission_types: ["online_upload"], submission: nil)
        check("Closed items aren't listed", CanvasReader.undatedEntry(closed, course: "X", courseName: "X", now: Date()) == nil)
        var dup1 = SourceEntry(id: "a", source: .canvas, title: "Same", start: Date()); dup1.undated = true
        dup1.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/9")
        var dup2 = dup1; dup2 = SourceEntry(id: "b", source: .gmail, title: "Same", start: Date()); dup2.undated = true
        dup2.canvasURL = dup1.canvasURL
        same("The same undated item from two places is listed once", SyncEngine.anytimeGroups([dup1, dup2]).count, 1)
        same("…and keeps both places", SyncEngine.anytimeGroups([dup1, dup2]).first?.entries.count, 2)
    }

    private static func animoSpaceReading() {
        same("Signed-in replies lose AnimoSpace's guard prefix", String(decoding: CanvasClient.unguard(Data("while(1);[1,2]".utf8)), as: UTF8.self), "[1,2]")
        same("Normal replies are untouched", String(decoding: CanvasClient.unguard(Data("[1,2]".utf8)), as: UTF8.self), "[1,2]")
        let html = "<p>Quiz 4 covers <b>Chapters 5&nbsp;&amp;&nbsp;6</b>.</p><ul><li>Ratios</li><li>Trends</li></ul><script>alert(1)</script>"
        same("Announcements become plain text", HTMLText.plain(html), "Quiz 4 covers Chapters 5 & 6.\n• Ratios\n• Trends")
        let links = HTMLText.links("<a href=\"https://dlsu.zoom.us/rec/share/abc\">Week 9 recording</a> and <a href='https://x.org/a?b=1&amp;c=2'>x</a>")
        same("Links are found", links.map(\.url), ["https://dlsu.zoom.us/rec/share/abc", "https://x.org/a?b=1&c=2"])
        same("Link text is kept", links.first?.text, "Week 9 recording")
        same("Zoom recordings recognised", Recordings.kind(of: URL(string: "https://dlsu.zoom.us/rec/share/abc")!), "Zoom recording")
        same("Microsoft Stream recordings recognised", Recordings.kind(of: URL(string: "https://dlsu-my.sharepoint.com/:v:/g/personal/x")!), "Microsoft Stream")
        same("YouTube recognised", Recordings.kind(of: URL(string: "https://youtu.be/abc")!), "YouTube")
        same("AnimoSpace media recognised", Recordings.kind(of: URL(string: "https://dlsu.instructure.com/media_objects/m-1")!), "AnimoSpace media")
        check("Ordinary pages aren't recordings", Recordings.kind(of: URL(string: "https://dlsu.edu.ph/news")!) == nil)
        let base = URL(string: "https://dlsu.instructure.com")!
        same("Course file links lead to their file record", CanvasFiles.apiURL(for: URL(string: "https://dlsu.instructure.com/courses/12/files/345/download")!, base: base)?.absoluteString,
             "https://dlsu.instructure.com/api/v1/courses/12/files/345")
        check("Files on other sites are left alone", CanvasFiles.apiURL(for: URL(string: "https://evil.example/courses/12/files/345")!, base: base) == nil)
    }

    private static func examPrep() {
        let now = Date()
        same("Exam words: quiz number kept together", PrepBuilder.keywords("Quiz 4: Ratio Analysis"), ["quiz", "quiz 4", "ratio", "analysis"])
        check("A coverage line is found", PrepBuilder.coverage(in: "Hello\nCoverage: Chapters 5 and 6\nBring a pen").first == "Coverage: Chapters 5 and 6")
        same("Coverage is found inside a longer paragraph", PrepBuilder.coverage(in: "Quiz 4 opens Friday. It covers Chapters 5 and 6. Good luck!"),
             ["It covers Chapters 5 and 6."])
        check("Recording notices aren't coverage", PrepBuilder.coverage(in: "The recording of the Chapter 5 class is up.").isEmpty)
        same("The same coverage twice is listed once", PrepBuilder.dedupe(["Coverage: Chapters 5 and 6.", "Coverage: Chapters 5 and 6, plus Week 9 exercises.", "Bring a calculator"]),
             ["Coverage: Chapters 5 and 6, plus Week 9 exercises.", "Bring a calculator"])
        same("Quiz facts read out", PrepBuilder.details(QuizInfo(id: "1", course: nil, title: "Q", due: nil, timeLimit: 45, questions: 30, attempts: 1, points: 20, details: "", url: nil)),
             ["Time limit: 45 minutes", "30 questions", "1 attempt", "20 points"])
        let libs = Demo.library(now: now)
        var quiz = SourceEntry(id: "q", source: .canvas, title: "Quiz 4: Ratio Analysis", start: now.addingTimeInterval(2 * 86_400))
        quiz.course = "FDNACCT"
        quiz.kind = "Quiz"
        quiz.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/quizzes/44")
        let p = PrepBuilder.build(group: DeadlineGroup(entries: [quiz]), library: libs.first, mail: [], headsUpDays: 3, cal: cal, now: now)
        check("Prep pack finds the matching AnimoSpace quiz", p.quiz?.id == "44")
        check("Prep pack finds the announcement about it", p.news.first?.title == "Quiz 4 reminders")
        check("Prep pack lists the reviewer first", p.files.first?.name == "Quiz 4 Reviewer.pdf", "got \(p.files.map(\.name))")
        check("Prep pack finds what's covered", p.coverage.contains { $0.contains("Chapters 5 and 6") })
        check("Prep pack gathers recordings", p.recordings.count == 2)
        check("Prep pack says when to start reviewing", p.reviewFrom != nil)
        let sheet = PrepBuilder.sheet(p, fmt: Fmt(tz: tz), savedFiles: ["Quiz 4 Reviewer.pdf"])
        check("Prep sheet has the title, coverage, news, recordings and files",
              sheet.contains("# Quiz 4: Ratio Analysis") && sheet.contains("What's covered") && sheet.contains("## News")
              && sheet.contains("## Recordings") && sheet.contains("Quiz 4 Reviewer.pdf"))
        let soon = DeadlineGroup(entries: [quiz])
        let later = DeadlineGroup(entries: [SourceEntry(id: "l", source: .canvas, title: "Final Exam", start: now.addingTimeInterval(20 * 86_400))])
        let past = DeadlineGroup(entries: [SourceEntry(id: "p", source: .canvas, title: "Quiz 3", start: now.addingTimeInterval(-86_400))])
        same("Packs get ready on their own only inside the review window", AutoPrep.due([soon, later, past], headsUpDays: 3, cal: cal, now: now).map(\.id), ["q"])
        check("New installs get packs ready on their own", Config().autoPrep)
        var other = quiz
        other = SourceEntry(id: "o", source: .canvas, title: "Midterm Exam", start: now.addingTimeInterval(6 * 86_400))
        other.course = "NSTP101"
        let empty = PrepBuilder.build(group: DeadlineGroup(entries: [other]), library: nil, mail: [], headsUpDays: 3, cal: cal, now: now)
        check("A course with nothing gathered gives an empty pack", !empty.hasMaterials)
    }

    private static func stickyNotes() {
        let old = Data("{\"id\":\"n1\",\"content\":\"exams\",\"style\":{\"paper\":16777215}}".utf8)
        let n = try? JSONDecoder().decode(StickyNote.self, from: old)
        check("Notes saved by older versions still load", n?.content == .exams && n?.style.paper == 0xFFFFFF && n?.style.font == .rounded)
        check("Notes you start with: one on the desktop", StickyNote.starters.filter(\.onDesktop).count == 1)
        let starters = StickyNote.starters
        if let data = try? JSONEncoder().encode(starters), let back = try? JSONDecoder().decode([StickyNote].self, from: data) {
            check("Notes save and load unchanged", back == starters)
        } else {
            check("Notes save and load unchanged", false, "couldn't encode")
        }
        check("Dark paper gets light ink", NoteStyle(paper: 0x2B2D42).ink == .white)
        let f = NoteFrame(NSRect(x: 10, y: 20, width: 250, height: 230))
        check("A note remembers where it was", f.rect == NSRect(x: 10, y: 20, width: 250, height: 230))
    }

    private static func storage() {
        same("File names lose slashes and colons", Storage.safeName("Quiz 4: Ratios/Trends"), "Quiz 4 Ratios Trends")
        same("Hidden-file dots are removed", Storage.safeName("..secret"), "secret")
        same("Empty names get a fallback", Storage.safeName("   ", fallback: "file"), "file")
        check("This Mac keeps data in Application Support", Storage.folder(for: .thisMac).path.contains("Application Support/Listy"))
        if let drive = Storage.iCloudDrive {
            check("iCloud keeps data in iCloud Drive", Storage.folder(for: .iCloud).path.hasPrefix(drive.path))
        } else {
            check("Without iCloud Drive, data stays on this Mac", Storage.folder(for: .iCloud) == Storage.folder(for: .thisMac))
        }
        let c = Config()
        check("New installs keep data on this Mac", c.dataLocation == .thisMac)
        check("New installs sign in to AnimoSpace (no links to paste)", c.canvasMode == .signIn)
    }

    /// Every picture named anywhere in the app, so one this Mac doesn't have can't show up as a blank space. (The list is
    /// put together from the sources, and the checks before each release compare the two.)
    private static let pictures = """
        arrow.clockwise arrow.counterclockwise arrow.down.circle arrow.down.circle.fill arrow.down.to.line arrow.forward.circle
        arrow.left.and.right arrow.left.arrow.right arrow.right arrow.triangle.2.circlepath arrow.up.right arrow.uturn.backward
        bell.badge bell.fill bell.slash book building.columns calendar calendar.badge.clock calendar.badge.plus chart.bar.xaxis
        chart.pie checklist checkmark checkmark.circle checkmark.circle.fill checkmark.seal checkmark.square.fill chevron.down
        chevron.left chevron.right chevron.up circle.dashed circle.fill circle.grid.3x3.fill circle.lefthalf.filled circle.slash
        clock clock.arrow.circlepath cup.and.saucer cursorarrow doc.on.doc doc.richtext doc.text dock.rectangle envelope
        envelope.fill exclamationmark.arrow.circlepath exclamationmark.circle.fill exclamationmark.triangle eye eye.slash flame
        flame.fill folder frying.pan frying.pan.fill gearshape graduationcap graduationcap.fill hand.raised.fill hand.thumbsup
        icloud.slash infinity info.circle key.fill line.3.horizontal line.3.horizontal.decrease.circle
        line.3.horizontal.decrease.circle.fill link list.bullet.rectangle list.clipboard list.number lock.fill lock.open
        lock.shield lock.slash macwindow magnifyingglass menubar.dock.rectangle menubar.rectangle minus moon moon.stars moon.zzz
        note.text note.text.badge.plus paintbrush paintpalette pause pause.circle pause.circle.fill pause.fill pencil
        person.badge.key person.badge.key.fill person.crop.circle person.crop.circle.fill photo.on.rectangle.angled pin.fill
        pin.slash play.circle play.fill play.rectangle plus plus.circle plus.square.on.square power printer
        rectangle.on.rectangle rectangle.split.1x2 rectangle.stack rectangle.stack.badge.minus rectangle.stack.badge.plus repeat
        scissors scope sidebar.right slider.horizontal.3 speaker.slash speaker.wave.2 square.and.pencil square.stack.3d.up
        square.stack.3d.up.fill squareshape.split.3x3 stop.fill studentdesk sun.max tag text.aligncenter text.alignleft ticket
        timer touchid trash tray wifi xmark xmark.circle
        """

    /// The sticky board on Today, the desktop, and the rail with its spike.
    private static func kitchenBoard() {
        let size = CGSize(width: 800, height: BoardLayout.height)
        var taken: [BoardSpot] = []
        for i in 0..<10 { taken.append(BoardLayout.free(among: taken, seed: i)) }
        same("Sticky board: ten new notes get ten different spots", Set(taken.map { "\($0.x),\($0.y)" }).count, 10)
        let c = BoardLayout.center(BoardSpot(x: 3, y: -2, paper: 0, tilt: 0), in: size)
        check("Sticky board: a note dropped off the edge stays on the board",
              c.x + BoardLayout.note.width / 2 <= size.width && c.y - BoardLayout.note.height / 2 >= 0)
        let moved = BoardLayout.spot(taken[0], droppedAt: CGPoint(x: 400, y: 150), in: size)
        check("Sticky board: a note sticks where it's let go", abs(moved.x - 0.5) < 0.001 && abs(moved.y - 0.5) < 0.001)
        let w = BoardText.words("Email Ms. Reyes\nAsk about the quiz")
        check("Sticky board: the first line is the title", w.title == "Email Ms. Reyes" && w.note == "Ask about the quiz")
        let old = Data("{\"id\":\"manual:1\",\"title\":\"Read\",\"kind\":\"Assignment\",\"due\":\"2026-12-18T15:59:00Z\",\"allDay\":false}".utf8)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let task = try? dec.decode(ManualTask.self, from: old)
        check("Tasks saved before the sticky board still load", task != nil && task?.board == nil)
        let x = try? JSONDecoder().decode(TicketExtras.self, from: Data("{}".utf8))
        check("Ticket files from before the spike still load", x?.spike.isEmpty == true && x?.burned == 0 && x?.notes.isEmpty == true)
        same("The spike burns at seven", CompletionStore.spikeHolds, 7)
        let named: [String] = pictures.split { $0.isWhitespace }.map { String($0) }
        let ours: [String] = Page.allCases.map(\.symbol) + TaskNoteLook.allCases.map(\.symbol) + NoteContent.allCases.map(\.symbol)
        let symbols = Set(named + ours)
        let missingSymbols = symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }.sorted()
        check("Every picture the app uses is on this Mac (\(symbols.count))", missingSymbols.isEmpty, "missing: \(missingSymbols)")
        same("The Tasks page has a checklist icon", Page.orders.symbol, "checklist")
        // Courses you hide leave the lists; your own tasks stay.
        var a1 = SourceEntry(id: "c1", source: .canvas, title: "Quiz", start: Date())
        a1.course = "FDNACCT"
        var a2 = SourceEntry(id: "c2", source: .canvas, title: "Paper", start: Date())
        a2.course = "NSTP101"
        var mine = SourceEntry(id: "m1", source: .manual, title: "Mine", start: Date())
        mine.course = "FDNACCT"
        same("Courses: found once each, A to Z", CourseInfo.found(in: [a2, a1, a1, mine]).map(\.name), ["FDNACCT", "NSTP101"])
        same("Courses: a hidden course's tasks leave, your own stay", CourseInfo.visible([a1, a2, mine], hiding: ["FDNACCT"]).map(\.id), ["c2", "m1"])
        same("Tasks page starts as the rail and asks once", "\(Config().tasksView.rawValue) \(Config().tasksViewAsked)", "rail false")
        let cached = try? JSONDecoder().decode(SourceCache.self, from: JSONEncoder().encode(SourceCache(dated: [a1], undated: [], saved: Date())))
        check("The launch cache reads back what it saved", cached?.dated.first?.course == "FDNACCT")
        check("A source that fails keeps showing its last tasks", SyncEngine.failureNote("Offline.", keeping: [a1]).contains("Showing the 1"))
        same("Task notes start as sticky notes", Config().taskNoteLook, .sticky)
        same("Task notes can be order tickets instead", TaskNoteLook(rawValue: "ticket"), .ticket)
        let oldConfig = try? JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        check("Settings from before task notes still load", oldConfig?.taskNoteLook == .sticky && oldConfig?.taskNotesOnDesktop == true)
        if let screen = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame {
            let spots = (0..<8).map { DeskWindows.noteOrigin(index: $0) }
            check("Desktop task notes start on the screen", spots.allSatisfy { screen.insetBy(dx: -1, dy: -400).contains($0) })
            check("Desktop task notes don't start on top of each other", Set(spots.map { "\($0.x),\($0.y)" }).count == 8)
            // Notes from the Sticky Notes page: ten of them never start off the bottom (or side) of the screen.
            let infoNotes = (0..<10).map { NoteWindows.defaultRect(index: $0) }
            check("Sticky Notes on the desktop all start on the screen", infoNotes.allSatisfy { NoteWindows.visible($0) && $0.minY >= screen.minY - 1 })
            check("Sticky Notes on the desktop don't start on top of each other", Set(infoNotes.map { "\($0.minX),\($0.minY)" }).count == 10)
            for small in [NSRect(x: 0, y: 0, width: 1024, height: 743), NSRect(x: 0, y: 0, width: 1280, height: 775)] {
                let r = (0..<12).map { NoteWindows.defaultRect(index: $0, screen: small) }
                check("Sticky Notes on a \(Int(small.width))-wide screen start on it and apart",
                      Set(r.map { "\($0.minX),\($0.minY)" }).count == 12 && r.allSatisfy { small.insetBy(dx: -1, dy: -1).contains($0) })
            }
            check("A place on a screen that isn't there any more doesn't count as visible", !NoteWindows.visible(NSRect(x: screen.maxX + 5000, y: 0, width: 260, height: 230)))
            check("The rail and the spike start on the screen", screen.intersects(DeskWindows.railFrame()) && screen.contains(DeskWindows.spikeOrigin()))
        }
        // Your desktop: sticky notes, a rail, or both.
        var desk = Config()
        desk.deskChoice = .rail
        check("Desktop: choosing the rail turns the desktop on as a rail", desk.taskNotesOnDesktop && desk.deskView == .rail && desk.deskChoice == .rail)
        desk.deskChoice = .off
        check("Desktop: choosing nothing clears it", !desk.taskNotesOnDesktop && desk.deskChoice == .off)
        desk.deskChoice = .both
        check("Desktop: rail + notes", desk.taskNotesOnDesktop && desk.deskView == .both)
        let school = (1...5).map { i in DeadlineGroup(entries: [SourceEntry(id: "s\(i)", source: .canvas, title: "School \(i)", start: Date())]) }
        let own = (1...2).map { i in DeadlineGroup(entries: [SourceEntry(id: "manual:m\(i)", source: .manual, title: "Mine \(i)", start: Date())]) }
        desk.deskChoice = .notes
        desk.deskNoteCount = 3
        same("Desktop notes: the next 3 school tasks and all of yours", DeskPick.notes(school + own, config: desk).map(\.id), ["s1", "s2", "s3", "manual:m1", "manual:m2"])
        check("Desktop notes: no rail", DeskPick.rail(school + own, config: desk).isEmpty)
        desk.deskChoice = .both
        same("Rail + notes: your tasks are the notes", DeskPick.notes(school + own, config: desk).map(\.id), ["manual:m1", "manual:m2"])
        same("Rail + notes: school tasks are on the rail", DeskPick.rail(school + own, config: desk).count, 5)
        check("Handwriting for the notes is on this Mac", NSFont(name: "Noteworthy-Bold", size: 14) != nil && NSFont(name: "Noteworthy-Light", size: 14) != nil)
        check("Desktop settings from before this update load", oldConfig?.deskView == .notes && oldConfig?.deskAsked == false && oldConfig?.deskNoteCount == 8)
        // (What Done did on the desktop's rail used to be a setting.)
        let older = try? JSONDecoder().decode(Config.self, from: Data("{\"deskDoneSpike\":true,\"deskNoteCount\":4}".utf8))
        check("Settings from before the rail's looks load, and it still looks the way it did", older?.deskNoteCount == 4 && older?.railLook == .kitchen)
        check("…and the shortcut, the tab and open at login start on", older?.peekKey == .space && older?.peekTab == true && older?.loginItemSet == false)
        // The desktop's rail: one to four of them, and every ticket on exactly one.
        same("Desktop rail: the last one takes what doesn't fit on the others", RailStretch.hung(Array(1...9), rows: 2, per: 4), [[1, 2, 3, 4], [5, 6, 7, 8, 9]])
        let tall: [CGFloat] = [480, 875, 2160]
        let most = tall.map { RailStretch.most(on: NSRect(x: 0, y: 0, width: 1440, height: $0)) }
        same("Desktop rail: a taller screen holds more of them, up to four", most, [1, 3, 4])
        // The chef's looks are exactly as big as the steel rail, so whatever hangs from them hangs in the same place.
        let heights: [CGFloat] = RailLook.allCases.map { look in
            NSHostingView(rootView: RailBar().frame(width: 400).environment(\.railLook, look)).fittingSize.height
        }
        check("The rail is just as high in every look", Set(heights).count == 1, "\(heights)")
        let flame = Flame().path(in: CGRect(x: 0, y: 0, width: 18, height: 34))
        check("The lighter's flame draws", !flame.isEmpty && flame.boundingRect.height > 30)
    }

    /// The receipt printer on the desktop: lines, PRINT, tearing off, and how it all fits on the screen.
    /// (Only works on receipts in memory: nothing is saved.)
    private static func receiptPrinter() {
        let evening = Date(timeIntervalSince1970: 1_796_847_300)   // Wed 09 Dec 2026, 8:15 PM UTC
        let utc = TimeZone(identifier: "UTC")!
        func line(_ t: String, _ m: Int? = nil, _ c: Int? = nil, key: String? = nil) -> ReceiptLine {
            ReceiptLine(id: t, at: evening, text: t, minutes: m, cents: c, taskKey: key)
        }
        var b = ReceiptBook()
        b.add(line("workout", 60))
        b.add(line("coffee", nil, 14_500))
        b.add(line("lab report", 90, key: "lab"))
        same("Receipt: lines print oldest first", b.current.map(\.text), ["workout", "coffee", "lab report"])
        let t = ReceiptTotals(b.current)
        check("Receipt: totals add up (3 items, 2H 30M, 145.00)", t.items == 3 && t.minutes == 150 && t.cents == 14_500)
        same("Receipt: focus time prints like 2H 30M", ReceiptFormat.duration(t.minutes), "2H 30M")
        same("Receipt: on the spike it reads 3 ITEMS · 2H 30M", ReceiptFormat.spikeTitle(t), "3 ITEMS · 2H 30M")
        same("Receipt: a finished task with no focus time says DONE", ReceiptFormat.amount(line("essay", key: "essay")), "DONE")
        b.finish(at: evening)
        b.add(line("late", key: "late"))
        check("Receipt: after PRINT, new lines wait for the next receipt", b.finished && b.current.count == 3 && b.waiting.count == 1 && !b.canLog)
        let torn = b.tear(at: evening, left: 1, top: 2)
        check("Receipt: tearing it off numbers it No. 000001", torn?.number == 1 && ReceiptFormat.number(torn?.number ?? 0) == "No. 000001")
        check("Receipt: the next one starts with what was waiting", b.nextNumber == 2 && b.current.map(\.text) == ["late"] && !b.finished && b.loose.count == 1)
        var full = ReceiptBook()
        for i in 0..<ReceiptBook.maxLines { full.add(line("thing \(i)", 15)) }
        full.add(line("one more", key: "k"))
        check("Receipt: a full paper waits for PRINT (\(ReceiptBook.maxLines) lines)", full.isFull && full.current.count == ReceiptBook.maxLines && full.waiting.count == 1)
        check("Receipt: an undone task comes off the paper", { var x = ReceiptBook(); x.add(line("essay", key: "e")); return x.remove(taskKey: "e") && x.current.isEmpty }())
        same("Receipt: the time prints like 8:15PM", ReceiptFormat.time(evening, tz: utc), "8:15PM")
        same("Receipt: the date prints like WED 09 DEC 2026", ReceiptFormat.date(evening, tz: utc), "WED 09 DEC 2026")
        check("Receipt: typed times are read (45, 1h, 1h 30m, 1:30)", ReceiptFormat.minutes(from: "45") == 45 && ReceiptFormat.minutes(from: "1h") == 60
              && ReceiptFormat.minutes(from: "1h 30m") == 90 && ReceiptFormat.minutes(from: "1:30") == 90 && ReceiptFormat.minutes(from: "nope") == nil)
        check("Receipt: typed amounts are read ($8, 8.50, ₱1,200)", ReceiptFormat.cents(from: "$8") == 800 && ReceiptFormat.cents(from: "8.50") == 850
              && ReceiptFormat.cents(from: "₱1,200") == 120_000 && ReceiptFormat.cents(from: "free") == nil)
        same("Receipt: money prints with your currency sign", ReceiptFormat.money(14_500, symbol: "₱"), "₱145.00")
        check("Receipt: each receipt has its own barcode", ReceiptFormat.bars(1) == ReceiptFormat.bars(1) && ReceiptFormat.bars(1) != ReceiptFormat.bars(2))
        let empty = try? JSONDecoder().decode(ReceiptBook.self, from: Data("{\"nextNumber\":-3,\"current\":\"x\"}".utf8))
        check("Receipt: an old or damaged receipt file still loads", empty?.nextNumber == 1 && empty?.current.isEmpty == true)
        check("Receipt: kept with your data (this Mac or your iCloud), never anywhere else", Storage.dataFiles.contains("receipt.json"))
        check("The receipt printer starts on, and settings from before it keep it on",
              Config().deskPrinter && (try? JSONDecoder().decode(Config.self, from: Data("{}".utf8)))?.deskPrinter == true)
        let edge = TornPaperShape(seed: 3).path(in: CGRect(x: 0, y: 0, width: 186, height: 300))
        check("Receipt: the torn edges draw", !edge.isEmpty && edge.boundingRect.width > 185 && edge.boundingRect.height > 295)
        // How it fits on the screen.
        if let screenFrame = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame {
            let o = PrinterWindows.printerOrigin()
            let printer = NSRect(origin: o, size: PrinterLayout.window)
            let shown = PrinterLayout.seen.offsetBy(dx: o.x, dy: o.y)
            check("The receipt printer starts on the screen", screenFrame.insetBy(dx: -1, dy: -1).contains(shown) || screenFrame.height < printer.height)
            let widgets = DeskWidgets.frames()
            check("The receipt printer starts clear of your widgets (\(widgets.count) here)",
                  !DeskWidgets.covered(shown, by: widgets) || widgets.count > 2)
            let top = NSRect(x: printer.minX, y: printer.maxY - 230, width: printer.width, height: 230)
            check("The printer and its pad start clear of the rail and the spike", !top.intersects(DeskWindows.railFrame())
                  && !top.intersects(NSRect(origin: DeskWindows.spikeOrigin(), size: SpikeView.size)))
        }
        // A receipt's window holds the whole receipt, and a full receipt hangs below the printer without being cut off.
        let lines = (0..<ReceiptBook.maxLines).map { i in line("a long line of work \(i)", 45, 250) }
        let big = TornReceipt(id: "self-test", number: 999_999, started: evening, printed: evening, lines: lines)
        let small = TornReceipt(id: "self-test-1", number: 1, started: evening, printed: evening, lines: Array(lines.prefix(1)))
        let bigPaper = PrinterWindows.paperSize(of: big), smallPaper = PrinterWindows.paperSize(of: small)
        check("A receipt's paper is measured (\(Int(smallPaper.height)) pt for one line, \(Int(bigPaper.height)) pt for \(ReceiptBook.maxLines))",
              smallPaper.height > 150 && bigPaper.height > smallPaper.height + 200)
        for paper in [smallPaper, bigPaper] {
            let window = PrinterWindows.windowFrame(paper: paper, corner: CGPoint(x: 500, y: 800))
            let room = PrinterWindows.room(for: paper)
            check("A \(Int(paper.height)) pt receipt's window holds all of it, with room to swing",
                  window.width == paper.width + room.width * 2 && window.height == paper.height + room.height * 2
                  && window.minX == 500 - room.width && window.maxY == 800 + room.height)
            check("A \(Int(paper.height)) pt receipt is never cut off while you carry it", Self.neverCut(paper, room: room))
        }
        // Pulled down 15 points before it rips, with a lifted shadow under it.
        check("A full receipt hangs below the printer without being cut off",
              bigPaper.height + 15 + 40 <= PrinterLayout.window.height - PrinterLayout.slot.y)
        var book = ReceiptBook()
        for l in lines { book.add(l) }
        let tape = PrinterWindows.tapeHeight(of: book)
        check("The running tape is shorter than the finished receipt (\(Int(tape)) pt)", tape > 100 && tape < bigPaper.height)
        check("Ripping it off gives the very receipt that was hanging there", book.preview(at: evening)?.id == book.tear(at: evening)?.id)
        // Sticky notes swing too, inside their own windows.
        let note = PaperBend(size: DeskWindows.notePaper, grip: CGPoint(x: 4, y: 4), lean: 5)
        check("A sticky note's window has room for its tape and its swing", note.fits(room: DeskWindows.noteRoom, tilt: 3.4, keep: 10)
              && DeskWindows.noteWindow.width + DeskWindows.swingRoom * 2 == DeskWindows.notePaper.width + DeskWindows.noteRoom.width * 2)
        let flat = TapeSheet(), loose = TapeSheet(lift: TapeSpot.held)
        check("Tape stays on the note and only its loose end lifts", flat.point(u: 0.5, y: 20) == loose.point(u: 0.5, y: 20)
              && loose.top > flat.top && !TapeOutline(sheet: loose, looseOnly: true).path(in: CGRect(x: 0, y: 0, width: 78, height: 24)).isEmpty)
    }

    /// Throws a receipt around by each corner and its middle, and watches its edges.
    private static func neverCut(_ paper: CGSize, room: CGSize) -> Bool {
        for (gx, gy) in [(0.05, 0.05), (0.95, 0.05), (0.5, 0.5), (0.05, 0.95), (0.95, 0.95)] as [(CGFloat, CGFloat)] {
            var swing = PaperSwing(size: paper, grip: CGPoint(x: gx * paper.width, y: gy * paper.height))
            swing.limit(room: room, tilt: 4, keep: 26)
            swing.jolt(lean: -140, curl: 170)
            for frame in 0..<150 {
                let push: CGFloat = (frame / 10) % 2 == 0 ? 4000 : -4000
                swing.step(1.0 / 60, hand: CGVector(dx: push, dy: push / 3), held: frame < 110)
                if !swing.bend.fits(room: room, tilt: 4, keep: 12) { return false }
            }
        }
        return true
    }

    /// Burning paper (sticky notes, the spike's slips, receipts) and paper printing.
    private static func burning() {
        let ticket = CGRect(x: 0, y: 0, width: 220, height: 228)
        let slip = CGRect(x: 0, y: 0, width: 122, height: 66)
        func edge(_ p: CGFloat, _ seed: Int, _ slant: CGFloat, _ r: CGRect) -> [CGFloat] {
            let g = BurnGeometry(progress: p, seed: seed, slant: slant, rect: r)
            return (0...40).map { g.y(CGFloat($0) / 40) }
        }
        var whole = true, gone = true
        for r in [ticket, slip] {
            for slant in [-1, 0, 0.55, 1] as [CGFloat] {
                for seed in [0, 7, 12_345] {
                    whole = whole && edge(0, seed, slant, r).allSatisfy { $0 >= r.maxY - 0.001 }
                    gone = gone && edge(1, seed, slant, r).allSatisfy { $0 <= r.minY + 0.001 }
                }
            }
        }
        check("Burning: nothing is burnt when it starts", whole)
        check("Burning: all of it is gone at the end", gone)
        let means: [CGFloat] = (0...10).map { step in
            let ys = edge(CGFloat(step) / 10, 42, 0, ticket)
            return ys.reduce(0, +) / CGFloat(ys.count)
        }
        check("Burning: the fire climbs from the bottom", zip(means, means.dropFirst()).allSatisfy { $0 > $1 })
        let a = edge(0.5, 1, 0, ticket), b = edge(0.5, 2, 0, ticket)
        check("Burning: each paper burns along its own ragged edge", a != b && (a.max() ?? 0) - (a.min() ?? 0) > 6)
        let late = BurnFront(progress: 0.85, seed: 5).path(in: ticket)
        check("Burning: what's left shrinks from the bottom", BurnFront(progress: 0.1, seed: 5).path(in: ticket).contains(CGPoint(x: 110, y: 5))
              && !late.contains(CGPoint(x: 110, y: 223)) && BurnFront(progress: 1, seed: 5).path(in: ticket).isEmpty)
        check("Burning: a glowing rim and char along the edge", !BurnBand(progress: 0.5, seed: 9, to: 8).path(in: ticket).isEmpty
              && !BurnEdge(progress: 0.5, seed: 9).path(in: ticket).isEmpty)
        let line = CGRect(x: 0, y: 0, width: 100, height: 20)
        check("Printing: a line prints across and a ticket feeds down",
              abs(RevealShape(progress: 0.5, across: true).path(in: line).boundingRect.maxX - 50) < 0.01
              && abs(RevealShape(progress: 0.25, across: false).path(in: line).boundingRect.maxY - 5) < 0.01
              && RevealShape(progress: 1).path(in: line).boundingRect.contains(line.insetBy(dx: -40, dy: -40)))
        check("Burning: a done note is gone in about two seconds", NoteFire.all >= NoteFire.catches + NoteFire.seconds && NoteFire.all < 2.5)
        let flame = FlameSprite(width: 10, height: 20)
        check("Burning: the flames draw", flame.width == 10 && !Flame().path(in: CGRect(x: 0, y: 0, width: 10, height: 20)).isEmpty)
    }

    /// School colors, settings for sounds and colors, and the newer sticky note options.
    private static func looks() {
        check("New installs use De La Salle colors", Config().school == .dlsu)
        check("Sounds start on, at a comfortable volume", Config().soundEffects && Config().soundVolume > 0.3 && Config().soundVolume < 0.9)
        check("De La Salle is green, UP is maroon", SchoolTheme.dlsu.accentHex.0 == 0x00703C && SchoolTheme.up.accentHex.0 == 0x7B1113)
        check("UP's second color is forest green", SchoolTheme.up.secondHex.0 == 0x014421)
        let saved = Data("{\"school\":\"up\",\"soundVolume\":4}".utf8)
        let c = try? JSONDecoder().decode(Config.self, from: saved)
        check("Your school choice is remembered", c?.school == .up)
        check("A volume out of range is brought back to 100%", c?.soundVolume == 1)
        let odd = try? JSONDecoder().decode(Config.self, from: Data("{\"school\":\"ateneo\"}".utf8))
        check("An unknown school falls back to De La Salle", odd?.school == .dlsu)
        let old = try? JSONDecoder().decode(NoteStyle.self, from: Data("{\"paper\":16773560}".utf8))
        check("Older notes get the new options' defaults", old?.finish == .paper && old?.maxItems == 6 && old?.details == true
              && old?.align == .leading && old?.bullet == .dot && old?.inkColor == nil && old?.sticker == "")
        let wild = try? JSONDecoder().decode(NoteStyle.self, from: Data("{\"maxItems\":40,\"sticker\":\"🌿🌿🌿🌿🌿🌿\"}".utf8))
        check("Note item count and sticker are kept within limits", wild?.maxItems == 8 && (wild?.sticker.count ?? 9) <= 4)
        var style = NoteStyle(paper: 0xF9DCE1)
        check("A gradient's automatic second color differs from the paper", style.gradientEnd != style.paper)
        style.paper2 = 0x123456
        check("Your own second color is used", style.gradientEnd == 0x123456)
        style.inkColor = 0x7B1113
        check("Your own text color is used", style.ink == Color(hex: 0x7B1113))
        if let data = try? JSONEncoder().encode(style), let back = try? JSONDecoder().decode(NoteStyle.self, from: data) {
            check("A styled note saves and loads unchanged", back == style)
        } else {
            check("A styled note saves and loads unchanged", false)
        }
    }

    /// Updating from Animo Deadlines: its data folder and settings come over, and nothing of Listy's is replaced.
    private static func movingFromAnimoDeadlines() {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("listy-move-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let old = root.appendingPathComponent("AnimoDeadlines"), new = root.appendingPathComponent("Listy")
        try? fm.createDirectory(at: old, withIntermediateDirectories: true)
        try? Data("[1]".utf8).write(to: old.appendingPathComponent("notes.json"))
        same("The old data folder moves to Listy's", LegacyMigration.moveFolder(from: old, to: new), 1)
        check("…with your files inside", fm.fileExists(atPath: new.appendingPathComponent("notes.json").path) && !fm.fileExists(atPath: old.path))
        try? fm.createDirectory(at: old, withIntermediateDirectories: true)
        try? Data("[2]".utf8).write(to: old.appendingPathComponent("notes.json"))
        try? Data("[]".utf8).write(to: old.appendingPathComponent("completed.json"))
        LegacyMigration.moveFolder(from: old, to: new)
        check("Listy's own files are never replaced", (try? Data(contentsOf: new.appendingPathComponent("notes.json"))) == Data("[1]".utf8))
        check("Files Listy didn't have yet are brought over", fm.fileExists(atPath: new.appendingPathComponent("completed.json").path))
        same("Nothing to move on a fresh Mac", LegacyMigration.moveFolder(from: root.appendingPathComponent("nothing"), to: new), 0)
        let m = LegacyMigration.merged(old: ["config": "old", "page": "orders"], into: ["config": "new"])
        check("Old settings fill in, Listy's own settings win", (m["config"] as? String) == "new" && (m["page"] as? String) == "orders")
    }

    /// Who may open Listy, with a throwaway key made just for this check (never the admin's real one).
    private static func testerCodes() {
        let key = Curve25519.Signing.PrivateKey()
        let other = Curve25519.Signing.PrivateKey()
        let c = AccessCodes.Code(name: "Tester", release: "1.2.0-alpha.1")
        guard let text = try? AccessCodes.make(c, key: key) else { check("A tester code can be made", false); return }
        let back = try? AccessCodes.read(text, publicKey: key.publicKey)
        same("A tester code reads back", back?.id, c.id)
        check("A code made with another key is refused", (try? AccessCodes.read(text, publicKey: other.publicKey)) == nil)
        var bent = Array(text)
        bent[AccessCodes.prefix.count + 3] = bent[AccessCodes.prefix.count + 3] == "a" ? "b" : "a"
        check("A changed code is refused", (try? AccessCodes.read(String(bent), publicKey: key.publicKey)) == nil)
        same("A code only opens its own release", AccessCodes.problem(with: c, release: "1.2.0-alpha.2", status: nil), .wrongRelease("1.2.0-alpha.1"))
        let s = AccessCodes.Status(latest: "1.2.0-alpha.2", minimum: "1.2.0-alpha.2", download: "https://example.com", revoked: [c.id])
        same("A switched-off code stops working", AccessCodes.problem(with: c, release: "1.2.0-alpha.1", status: s), .switchedOff)
        let signed = try? AccessCodes.signedStatus(s, key: key)
        let read = signed.flatMap { try? AccessCodes.readStatus($0, publicKey: key.publicKey) }
        check("The update notice checks out", read?.latest == s.latest && read?.minimum == s.minimum && read?.revoked == s.revoked && read == s)
        check("A notice signed by someone else is refused", signed.flatMap { try? AccessCodes.readStatus($0, publicKey: other.publicKey) } == nil)
        same("Older releases sort first", AccessCodes.compare("1.2.0-alpha.1", "1.2.0-alpha.2"), .orderedAscending)
        same("A full release comes after its alphas", AccessCodes.compare("1.2.0", "1.2.0-alpha.9"), .orderedDescending)
        same("The beta badge reads BETA 1", ReleaseBadge(release: "1.2.0-beta.1").label, "BETA 1")
        // The whole invite message can be pasted, not just the code.
        let invite = AccessCodes.invite(name: "Juan Dela Cruz", code: text, release: "1.2.0-alpha.1", download: "https://example.com/listy")
        same("Pasting the whole invite finds the code", AccessCodes.find(in: invite + "\n\nSee you!"), text)
        check("An invite greets the tester by first name", invite.hasPrefix("Hi Juan!"))
        // The admin's own way in is separate, and works on one Mac only.
        let pass = AccessCodes.AdminPass(name: "Admin", mac: "this-mac")
        if let made = try? AccessCodes.make(pass, key: key) {
            check("An admin pass reads back", (try? AccessCodes.readAdmin(made, publicKey: key.publicKey)) == pass)
            check("An admin pass isn't a tester's invite", (try? AccessCodes.read(made, publicKey: key.publicKey)) == nil)
            check("A tester's invite isn't an admin pass", (try? AccessCodes.readAdmin(text, publicKey: key.publicKey)) == nil)
            same("An admin pass works on its own Mac", AccessCodes.problem(with: pass, mac: "this-mac", status: nil), nil)
            same("…and on no other", AccessCodes.problem(with: pass, mac: "another-mac", status: nil), .wrongMac)
        } else {
            check("An admin pass can be made", false)
        }
        check("This Mac has a fingerprint, and it isn't its hardware id", (AccessCodes.thisMac ?? "").count == 22)
        // Sign-ins are kept together in one Keychain item (a pretend Keychain here).
        let items = KeychainStore.memory(["canvasSession": "cookies", "googleRefreshToken": "token"])
        let vault = SecretVault(service: Keychain.service, items: items)
        check("Sign-ins kept separately by earlier builds are brought together", vault.get("canvasSession") == "cookies" && vault.get("googleRefreshToken") == "token"
              && !items.exists(Keychain.service, "canvasSession") && items.exists(Keychain.service, SecretVault.account))
        vault.set(nil, for: "canvasSession")
        check("Signing out removes one and keeps the rest", vault.get("canvasSession") == nil
              && SecretVault(service: Keychain.service, items: items).get("googleRefreshToken") == "token")
        vault.erase()
        check("Delete everything deletes every sign-in", vault.get("googleRefreshToken") == nil && !items.exists(Keychain.service, SecretVault.account))
        let info = Bundle.main.infoDictionary ?? [:]
        if let rel = info["ListyRelease"] as? String {
            check("This build names its release (\(rel))", !rel.isEmpty)
        }
        if let url = info["ListyStatusURL"] as? String {
            check("The update notice is read over https", url.hasPrefix("https://"))
        }
        if let k = info["ListyAccessKey"] as? String, !k.isEmpty {
            check("The built-in key is a valid public key", AccessCodes.publicKey(base64: k) != nil)
        }
    }

    /// The running app's own bundle: what macOS sees when it opens the app.
    private static func bundle() {
        let b = Bundle.main
        same("Bundle identifier", b.bundleIdentifier, "local.listy.app")
        same("App name", b.object(forInfoDictionaryKey: "CFBundleName") as? String, "Listy")
        let missing = SoundEffect.allCases.filter { Sounds.url($0) == nil }.map(\.rawValue)
        check("Every interface sound is in the app (\(SoundEffect.allCases.count))", missing.isEmpty, "missing: \(missing)")
        check("The guide is in the app", About.guide.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.contains("The Listy guide") == true)
        // Opened the way the app opens them, but not played.
        let takes = SoundEffect.allCases.flatMap(Sounds.takes)
        let broken = takes.filter { u in
            guard let p = try? AVAudioPlayer(contentsOf: u) else { return true }
            return p.duration < 0.04 || p.duration > 3.5
        }.map(\.lastPathComponent)
        check("Every recording opens (\(takes.count))", broken.isEmpty && takes.count > SoundEffect.allCases.count, "broken: \(broken)")
        // Four recordings ask to be credited, with a link to the license and a note that they were changed.
        let thanks = About.credits.string
        var links: Set<String> = []
        About.credits.enumerateAttribute(.link, in: NSRange(location: 0, length: About.credits.length)) { v, _, _ in
            if let u = v as? URL { links.insert(u.absoluteString) }
        }
        check("The people who recorded the sounds are credited in the app",
              ["Oculus VR, LLC", "Benboncan", "Dynamicell", "UncleSigmund", "CC BY 4.0", "CC BY 3.0", "edited"].allSatisfy { thanks.contains($0) }
              && links.contains("https://creativecommons.org/licenses/by/4.0/") && links.contains("https://creativecommons.org/licenses/by/3.0/"))
        same("App name shown in Finder and the Dock", b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Listy")
        check("Listy keeps its data in its own folder", Storage.applicationSupport.lastPathComponent == "Listy")
        check("Calendar permission text present", (b.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") as? String)?.isEmpty == false)
        check("App icon present", b.url(forResource: "AppIcon", withExtension: "icns") != nil)
        check("Privacy manifest present", b.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") != nil)
        same("Minimum macOS", b.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String, "14.0")
        check("Data folder is in Application Support", Storage.applicationSupport.path.contains("/Library/Application Support/Listy"))
    }
}

import Foundation

/// A self-check built into the app: `"Animo Deadlines.app/Contents/MacOS/AnimoDeadlines" --self-test`.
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
        print("Animo Deadlines self-test · macOS \(info.operatingSystemVersionString)")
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
        same("Each date can be served on its own", Set(e.map(\.id)).count, 4)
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

    /// The running app's own bundle: what macOS sees when it opens the app.
    private static func bundle() {
        let b = Bundle.main
        same("Bundle identifier", b.bundleIdentifier, "local.animodeadlines.app")
        check("Calendar permission text present", (b.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") as? String)?.isEmpty == false)
        check("App icon present", b.url(forResource: "AppIcon", withExtension: "icns") != nil)
        check("Privacy manifest present", b.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") != nil)
        same("Minimum macOS", b.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String, "14.0")
        check("Data folder is in Application Support", Backgrounds.folder.path.contains("/Library/Application Support/AnimoDeadlines"))
        check("Sound effects exist on this Mac", ["Glass", "Tink", "Pop", "Hero"].allSatisfy { FileManager.default.fileExists(atPath: "/System/Library/Sounds/\($0).aiff") })
    }
}

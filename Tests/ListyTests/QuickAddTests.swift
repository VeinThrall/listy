import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The same examples the preview's parser is tested with. "Now" is Sunday, Dec 13, 2026, 1:05 PM in Manila.
    @MainActor
    struct QuickAddTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }
        var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 13, minute: 5))! }
        let courses = ["FDNACCT", "FDNBUSM", "FDNECON", "FDNMANP", "NSTP101"]

        func parse(_ s: String) -> QuickParse {
            QuickAdd.parse(s, now: now, cal: cal, stations: StationDef.defaults, courses: courses)
        }

        func day(_ d: Date) -> String {
            let f = DateFormatter()
            f.calendar = cal
            f.timeZone = tz
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: d)
        }

        func clock(_ d: Date) -> String {
            String(format: "%02d:%02d", cal.component(.hour, from: d), cal.component(.minute, from: d))
        }

        @Test func testExamples() {
            do {
                let p = parse("FDNACCT quiz fri 3pm")
                #expect(p.title == "Quiz", "FDNACCT quiz fri 3pm")
                #expect(p.course == "FDNACCT", "FDNACCT quiz fri 3pm")
                #expect(p.stationID == "quiz", "FDNACCT quiz fri 3pm")
                #expect(day(p.due) == "2026-12-18", "FDNACCT quiz fri 3pm")
                #expect(clock(p.due) == "15:00", "FDNACCT quiz fri 3pm")
            }
            do {
                let p = parse("Finish lab report tomorrow")
                #expect(p.title == "Finish lab report", "Finish lab report tomorrow")
                #expect(day(p.due) == "2026-12-14", "Finish lab report tomorrow")
                #expect(clock(p.due) == "23:59", "Finish lab report tomorrow")
                #expect(p.course == nil, "Finish lab report tomorrow")
            }
            do {
                let p = parse("fdnecon reading log every friday 11:59pm")
                #expect(p.title == "Reading log", "fdnecon reading log every friday 11:59pm")
                #expect(p.course == "FDNECON", "fdnecon reading log every friday 11:59pm")
                #expect(day(p.due) == "2026-12-18", "fdnecon reading log every friday 11:59pm")
                #expect(clock(p.due) == "23:59", "fdnecon reading log every friday 11:59pm")
                #expect(p.repeatRule == .weekly, "fdnecon reading log every friday 11:59pm")
            }
            do {
                let p = parse("Midterm review dec 18 at 9am")
                #expect(p.title == "Midterm review", "Midterm review dec 18 at 9am")
                #expect(p.stationID == "exam", "Midterm review dec 18 at 9am")
                #expect(day(p.due) == "2026-12-18", "Midterm review dec 18 at 9am")
                #expect(clock(p.due) == "09:00", "Midterm review dec 18 at 9am")
            }
            do {
                let p = parse("Pay org fee 12/20")
                #expect(p.title == "Pay org fee", "Pay org fee 12/20")
                #expect(day(p.due) == "2026-12-20", "Pay org fee 12/20")
                #expect(clock(p.due) == "23:59", "Pay org fee 12/20")
            }
            do {
                let p = parse("NSTP101 reflection due next mon 5 pm")
                #expect(p.title == "Reflection", "NSTP101 reflection due next mon 5 pm")
                #expect(p.course == "NSTP101", "NSTP101 reflection due next mon 5 pm")
                #expect(day(p.due) == "2026-12-14", "NSTP101 reflection due next mon 5 pm")
                #expect(clock(p.due) == "17:00", "NSTP101 reflection due next mon 5 pm")
            }
            do {
                let p = parse("Call mom 9am")
                #expect(p.title == "Call mom", "Call mom 9am")
                #expect(day(p.due) == "2026-12-14", "Call mom 9am")
                #expect(clock(p.due) == "09:00", "Call mom 9am")
            }
            do {
                let p = parse("Call mom 5pm")
                #expect(p.title == "Call mom", "Call mom 5pm")
                #expect(day(p.due) == "2026-12-13", "Call mom 5pm")
                #expect(clock(p.due) == "17:00", "Call mom 5pm")
            }
            do {
                let p = parse("Gym daily 7am")
                #expect(p.title == "Gym", "Gym daily 7am")
                #expect(p.repeatRule == .daily, "Gym daily 7am")
                #expect(clock(p.due) == "07:00", "Gym daily 7am")
            }
            do {
                let p = parse("submit forum post in 3 days")
                #expect(p.title == "Submit forum post", "submit forum post in 3 days")
                #expect(p.stationID == "discussion", "submit forum post in 3 days")
                #expect(day(p.due) == "2026-12-16", "submit forum post in 3 days")
            }
            do {
                let p = parse("Thesis draft jan 5")
                #expect(p.title == "Thesis draft", "Thesis draft jan 5")
                #expect(day(p.due) == "2027-01-05", "Thesis draft jan 5")
            }
            do {
                let p = parse("study tonight")
                #expect(p.title == "Study", "study tonight")
                #expect(day(p.due) == "2026-12-13", "study tonight")
                #expect(clock(p.due) == "21:00", "study tonight")
            }
            do {
                let p = parse("study tonight 11pm")
                #expect(p.title == "Study", "study tonight 11pm")
                #expect(day(p.due) == "2026-12-13", "study tonight 11pm")
                #expect(clock(p.due) == "23:00", "study tonight 11pm")
            }
            do {
                let p = parse("Group meeting on wed at noon")
                #expect(p.title == "Group meeting", "Group meeting on wed at noon")
                #expect(day(p.due) == "2026-12-16", "Group meeting on wed at noon")
                #expect(clock(p.due) == "12:00", "Group meeting on wed at noon")
            }
            do {
                let p = parse("Rent monthly 15th dec")
                #expect(p.title == "Rent", "Rent monthly 15th dec")
                #expect(p.repeatRule == .monthly, "Rent monthly 15th dec")
                #expect(day(p.due) == "2026-12-15", "Rent monthly 15th dec")
            }
            do {
                let p = parse("Return books by friday")
                #expect(p.title == "Return books", "Return books by friday")
                #expect(day(p.due) == "2026-12-18", "Return books by friday")
            }
            do {
                let p = parse("exam 13:30 dec 21")
                #expect(p.stationID == "exam", "exam 13:30 dec 21")
                #expect(clock(p.due) == "13:30", "exam 13:30 dec 21")
                #expect(day(p.due) == "2026-12-21", "exam 13:30 dec 21")
            }
            do {
                let p = parse("Essay 11pm")
                #expect(p.title == "Essay", "Essay 11pm")
                #expect(day(p.due) == "2026-12-13", "Essay 11pm")
                #expect(clock(p.due) == "23:00", "Essay 11pm")
            }
            do {
                let p = parse("FDNACCT Quiz 4 next week")
                #expect(p.title == "Quiz 4", "FDNACCT Quiz 4 next week")
                #expect(p.course == "FDNACCT", "FDNACCT Quiz 4 next week")
                #expect(p.stationID == "quiz", "FDNACCT Quiz 4 next week")
                #expect(day(p.due) == "2026-12-20", "FDNACCT Quiz 4 next week")
            }
            do {
                let p = parse("Agenda map 3p")
                #expect(p.title == "Agenda map", "Agenda map 3p")
                #expect(clock(p.due) == "15:00", "Agenda map 3p")
            }
        }

        @Test func testMonthlyRepeatUsesLastDayOfShortMonths() {
            let jan31 = cal.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 23, minute: 59))!
            #expect(day(RepeatRule.monthly.occurrence(1, from: jan31, cal: cal)!) == "2027-02-28")
            #expect(day(RepeatRule.monthly.occurrence(2, from: jan31, cal: cal)!) == "2027-03-31")
            #expect(day(RepeatRule.biweekly.occurrence(1, from: jan31, cal: cal)!) == "2027-02-14")
        }

        @Test func testTimesWithDots() {
            for (typed, hour) in [("quiz fri 3:30 p.m.", "15:30"), ("quiz fri 11:59 P.M.", "23:59"), ("quiz fri 3 p.m.", "15:00"),
                                  ("quiz fri 3p.m.", "15:00"), ("quiz fri 8:15 a.m.", "08:15"), ("quiz fri 3p", "15:00")] {
                let p = parse(typed)
                #expect(p.title == "Quiz", "\(typed)")
                #expect(clock(p.due) == hour, "\(typed)")
                #expect(day(p.due) == "2026-12-18", "\(typed)")
            }
        }

        /// "2A" is a part of something, not two in the morning.
        @Test func testANumberWithALetterIsNoTime() {
            for typed in ["Lab 2A fri", "Problem set 1A dec 18"] {
                let p = parse(typed)
                #expect(p.title == (typed.hasPrefix("Lab") ? "Lab 2A" : "Problem set 1A"))
                #expect(clock(p.due) == "23:59")
                #expect(day(p.due) == "2026-12-18")
            }
        }

        @Test func testDatesWithAYear() {
            for typed in ["Essay 1/5/2027", "Essay 2027-01-05", "Essay 1/5"] {
                #expect(parse(typed).title == "Essay", "\(typed)")
                #expect(day(parse(typed).due) == "2027-01-05", "\(typed)")
            }
            #expect(parse("Essay 2/30/2027").title == "Essay 2/30/2027", "there's no such day")
        }

        @Test func testRepeatingTaskEntries() {
            var t = ManualTask(due: cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 23, minute: 59))!)
            t.title = "Reading log"
            t.repeatRule = .weekly
            let until = cal.date(from: DateComponents(year: 2026, month: 12, day: 31))!
            let e = t.entries(stations: StationDef.defaults, until: until, cal: cal)
            #expect(e.map { day($0.start) } == ["2026-12-04", "2026-12-11", "2026-12-18", "2026-12-25"])
            #expect(Set(e.map(\.id)).count == 4, "each date has its own id, so each is served on its own")
            #expect(e.allSatisfy { $0.seriesID == t.id && $0.externalID == t.id })
            #expect(ManualTask.seriesID(of: e[2].id) == t.id)
        }

        @Test func testReportWindows() {
            // Sunday Dec 13: Friday and Sunday look back on Mon Dec 7; Monday looks at the coming Mon Dec 14.
            let fri = Report.window(.friday, cal: cal, now: now)
            #expect(day(fri.start) == "2026-12-07")
            #expect(day(fri.end) == "2026-12-12")
            let sun = Report.window(.sunday, cal: cal, now: now)
            #expect(day(sun.end) == "2026-12-14")
            let mon = Report.window(.monday, cal: cal, now: now)
            #expect(day(mon.start) == "2026-12-14")
            #expect(day(mon.end) == "2026-12-21")
        }

        @Test func testNextReportTime() {
            // Daily at 8:00 PM: later today. Weekly Monday 7:00 AM: tomorrow.
            #expect(clock(Reminders.nextTime(minute: 20 * 60, weekday: nil, cal: cal, now: now)!) == "20:00")
            #expect(day(Reminders.nextTime(minute: 7 * 60, weekday: 2, cal: cal, now: now)!) == "2026-12-14")
            // Sunday 7:00 PM is still ahead today.
            #expect(day(Reminders.nextTime(minute: 19 * 60, weekday: 1, cal: cal, now: now)!) == "2026-12-13")
        }

        @Test func testStationColors() {
            #expect(!StationColor.isDark(0xFFD9DF))
            #expect(StationColor.isDark(0x3A4750))
            #expect(StationColor.ink(0x3A4750) == 0x3A4750, "dark paper keeps its own color as ink")
        }
    }
}

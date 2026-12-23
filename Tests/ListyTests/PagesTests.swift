import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The pages of the main window: their names and keys, what needs you, what Today puts first, and that nothing on it
    /// is there twice. Nothing here opens a window or reads your data.
    @MainActor
    struct PagesTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }
        /// Tuesday, Dec 22, 2026, 2:00 PM in Manila.
        var now: Date { at(22, 14) }

        /// A time in December 2026.
        func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }

        func task(_ id: String, _ start: Date, title: String = "Task", allDay: Bool = false) -> DeadlineGroup {
            var e = SourceEntry(id: id, source: .manual, title: title, start: start)
            e.kind = "Assignment"
            e.allDay = allDay
            return DeadlineGroup(entries: [e])
        }

        func plan(next: DeadlineGroup? = nil, missed: [DeadlineGroup] = [], today: [DeadlineGroup] = [], tomorrow: [DeadlineGroup] = [],
                  anytime: [DeadlineGroup] = [], exams: [DeadlineGroup] = [], pinned: Set<String> = []) -> TodayPlan {
            TodayPlan(next: next, missed: missed, today: today, tomorrow: tomorrow, anytime: anytime, exams: exams, pinned: pinned)
        }

        // MARK: The rail of symbols

        @Test func testEveryPageHasItsOwnNameSymbolAndKeys() {
            let all = Page.allCases
            #expect(Set(all.map { $0.title }).count == all.count)
            #expect(Set(all.map { $0.short }).count == all.count)
            #expect(Set(all.map { $0.symbol }).count == all.count)
            #expect(all.map { $0.keys } == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6", "⌘7"])
        }

        @Test func testTheEverydayPagesAreCommandOneToSix() {
            #expect(Page.everyday.map { $0.number } == [1, 2, 3, 4, 5, 6])
            #expect(!Page.everyday.contains(.connections))
        }

        @Test func testShortNamesFitUnderASymbol() {
            for p in Page.allCases { #expect(p.short.count <= 8, "\(p.short)") }
        }

        @Test func testTheArrowKeysStopAtTheEnds() {
            #expect(Page.today.along(-1) == .today)
            #expect(Page.today.along(1) == .orders)
            #expect(Page.report.along(1) == .connections)
            #expect(Page.connections.along(1) == .connections)
            #expect(Page.connections.along(-1) == .report)
        }

        /// On a slow start the main window is asked for just before you open Settings, and it used to cover them.
        @Test func testSettingsStayInFrontOnceYouOpenThem() {
            func again(open: Bool = true, isKey: Bool = false, settings: Bool = false, before: Bool = false) -> Bool {
                OwnWindows.comesForwardAgain(open: open, isKey: isKey, settingsIsKey: settings, settingsWasKey: before)
            }
            #expect(!again(settings: true), "Settings were opened after it")
            #expect(again(), "another app took the keyboard while the Dock icon arrived")
            #expect(again(settings: true, before: true), "asked for from Settings")
            #expect(!again(isKey: true), "it's in front already")
            #expect(!again(open: false), "it was closed meanwhile")
        }

        @Test func testOnlyWhatNeedsYouHasANumber() {
            #expect(PageBadge.on(.today, dueToday: 3, late: 2) == PageBadge(count: 3, late: false))
            #expect(PageBadge.on(.orders, dueToday: 3, late: 2) == PageBadge(count: 2, late: true))
            for p in Page.allCases { #expect(PageBadge.on(p, dueToday: 0, late: 0) == nil, "\(p)") }
            for p in Page.allCases where p != .today && p != .orders { #expect(PageBadge.on(p, dueToday: 3, late: 2) == nil, "\(p)") }
            #expect(PageBadge(count: 2, late: true).words == "2 late")
            #expect(PageBadge(count: 1, late: false).words == "1 due today")
        }

        @Test func testWhatsPassedTodayIsLateNotDue() {
            let today = [task("a", at(22, 9)), task("b", at(22, 23, 59)), task("c", at(22), allDay: true)]
            #expect(PageBadge.dueToday(today, cal: cal, now: now) == 2, "the one at 9 has passed; an all-day one has until midnight")
        }

        @Test func testConnectionsSayWhatNeedsYouFirst() {
            #expect(ConnectionState.of(expired: true, failing: true, connected: 2) == .trouble("sign in to AnimoSpace again"))
            #expect(ConnectionState.of(expired: false, failing: true, connected: 2) == .trouble("something needs a look"))
            #expect(ConnectionState.of(expired: false, failing: false, connected: 0) == .nothing)
            #expect(ConnectionState.of(expired: false, failing: false, connected: 2) == .fine(2))
        }

        // MARK: Today

        @Test func testTodayPutsWhatsNextFirst() {
            let next = task("next", at(22, 18)), old = task("old", at(21, 9))
            #expect(plan(next: next, missed: [old]).first == next)
            #expect(plan(missed: [old]).first == old, "with nothing coming, the last thing you missed")
            #expect(plan().first == nil)
        }

        @Test func testNothingIsOnTodayTwice() {
            let next = task("next", at(22, 18)), later = task("later", at(22, 21)), quiz = task("quiz", at(24, 9))
            let p = plan(next: next, today: [next, later], tomorrow: [quiz], exams: [next, quiz])
            #expect(p.today == [later])
            #expect(p.tomorrow == [quiz])
            #expect(p.exams == [quiz])
            let pinned = task("manual:pinned", now), loose = task("manual:loose", now)
            #expect(plan(anytime: [pinned, loose], pinned: ["manual:pinned"]).anytime == [loose], "a note on the board isn't listed as well")
        }

        @Test func testWhatTheFrontTicketSays() {
            let g = task("next", at(22, 18))
            #expect(TodayFirst.of(g, nothingSetUp: true, syncing: true, everRead: false, problem: "Offline") == .task(g), "a task always wins")
            #expect(TodayFirst.of(nil, nothingSetUp: true, syncing: false, everRead: true, problem: nil) == .setUp)
            #expect(TodayFirst.of(nil, nothingSetUp: false, syncing: true, everRead: false, problem: nil) == .reading)
            #expect(TodayFirst.of(nil, nothingSetUp: false, syncing: true, everRead: true, problem: "Offline") == .trouble("Offline"))
            #expect(TodayFirst.of(nil, nothingSetUp: false, syncing: true, everRead: true, problem: nil) == .clear)
        }

        @Test func testTheWeekAheadIsSevenDaysFromToday() {
            let done = task("done", at(22, 9)), open = task("open", at(22, 20)), exam = task("exam", at(24, 9), title: "Midterm Exam"), far = task("far", at(29, 9))
            let week = GlanceDay.week(from: now, cal: cal, tasks: [done, open, exam, far], isDone: { $0.id == "done" }, isExam: { $0.id == "exam" })
            #expect(week.map { cal.component(.day, from: $0.date) } == [22, 23, 24, 25, 26, 27, 28])
            #expect(week.map { $0.count } == [2, 0, 1, 0, 0, 0, 0])
            #expect(week.map { $0.done } == [1, 0, 0, 0, 0, 0, 0])
            #expect(week.map { $0.exam } == [false, false, true, false, false, false, false])
        }

        @Test func testADaySaysWhatsDue() {
            let fmt = Fmt(tz: tz)
            let long = String(repeating: "Very long title ", count: 6)
            let day = GlanceDay(date: at(24), open: [task("a", at(24, 9), title: "Midterm Exam"), task("b", at(24, 12), title: long)], done: 1, exam: true)
            let lines = day.words(fmt).components(separatedBy: "\n")
            #expect(lines.first == "Thu Dec 24, 2 due")
            #expect(lines.count == 3)
            #expect(lines.allSatisfy { $0.count <= 44 }, "no line runs off")
            #expect(day.words(fmt, most: 1).hasSuffix("+1"))
            #expect(GlanceDay(date: at(25), open: [], done: 0, exam: false).words(fmt) == "Fri Dec 25, nothing due")
            #expect(GlanceDay(date: at(25), open: [], done: 2, exam: false).words(fmt) == "Fri Dec 25, all done")
        }

        // MARK: Calendar

        @Test func testTheCalendarShowsWholeWeeks() {
            let week = CalDays.week(of: now, cal: cal)
            #expect(week.count == 7)
            #expect(week.contains(cal.startOfDay(for: now)))
            let month = CalDays.month(of: now, cal: cal)
            #expect(month.count % 7 == 0)
            for d in 1...31 { #expect(month.contains(at(d)), "Dec \(d)") }
            let february = CalDays.month(of: cal.date(from: DateComponents(year: 2026, month: 2, day: 10))!, cal: cal)
            #expect(february.count == 28, "February 2026 starts on a Sunday: four weeks are enough")
        }

        @Test func testTheTodayButtonIsOnlyThereWhenYouveMovedAway() {
            #expect(CalDays.showsToday(at(20), mode: .week, cal: cal, now: now))
            #expect(!CalDays.showsToday(at(29), mode: .week, cal: cal, now: now))
            #expect(CalDays.showsToday(at(1), mode: .month, cal: cal, now: now))
        }

        // MARK: Names

        @Test func testANameStaysWholeOnTheScreen() {
            let screen = NSRect(x: 0, y: 0, width: 1000, height: 700), size = NSSize(width: 160, height: 24)
            for r in [NSRect(x: 4, y: 4, width: 32, height: 32), NSRect(x: 964, y: 660, width: 32, height: 32), NSRect(x: 480, y: 340, width: 32, height: 32)] {
                for side in NameSide.allCases {
                    let label = NSRect(origin: NamePlace.corner(size, beside: r, side: side, screen: screen), size: size)
                    #expect(screen.contains(label), "\(side) of \(r)")
                }
            }
        }

        @Test func testANameSwapsSidesWhereTheresNoRoom() {
            let screen = NSRect(x: 0, y: 0, width: 1000, height: 700), size = NSSize(width: 160, height: 24)
            let middle = NSRect(x: 480, y: 340, width: 32, height: 32)
            #expect(NamePlace.corner(size, beside: middle, side: .below, screen: screen).y == 340 - NamePlace.gap - 24)
            #expect(NamePlace.corner(size, beside: middle, side: .right, screen: screen).x == 512 + NamePlace.gap)
            let low = NSRect(x: 480, y: 10, width: 32, height: 32)
            #expect(NamePlace.corner(size, beside: low, side: .below, screen: screen).y == 42 + NamePlace.gap, "above instead")
            let far = NSRect(x: 900, y: 340, width: 32, height: 32)
            #expect(NamePlace.corner(size, beside: far, side: .right, screen: screen).x == 900 - NamePlace.gap - 160, "to its left instead")
        }

        @Test func testEveryColorOfferedHasItsOwnName() {
            for set in [NoteStyle.papers, StationDef.swatches, NoteStyle.inks] {
                #expect(Set(set.map { StationColor.name($0) }).count == set.count)
            }
            #expect(StationColor.name(0xFF0000) == "Red")
            #expect(StationColor.name(0x2050E0) == "Blue")
            #expect(StationColor.name(0x103018) == "Dark green")
        }

        @Test func testFactsAboutAQuizGetASymbol() {
            #expect(PrepFact.look("Time limit: 45 minutes").text == "45 minutes")
            let symbols = ["Time limit: 45 minutes", "30 questions", "1 attempt", "20 points"].map { PrepFact.look($0).symbol }
            #expect(Set(symbols).count == 4)
        }

        @Test func testEachWeekOnTheReportHasItsOwnName() {
            #expect(Set(ReportDay.allCases.map { $0.span }).count == ReportDay.allCases.count)
        }

        // MARK: Nothing there

        @Test func testExamPrepSaysWhyItsEmpty() {
            func why(_ tasks: EmptyReason = .clear, signedOut: Bool = false, gathering: Bool = false, read: Bool = false,
                     problem: String? = nil) -> EmptyReason {
                PrepEmpty.why(tasks: tasks, signedOut: signedOut, gathering: gathering, read: read, problem: problem)
            }
            #expect(why(.trouble("Offline"), signedOut: true) == .trouble("Offline"), "what keeps your tasks away comes first")
            #expect(why(.signIn, gathering: true) == .signIn)
            #expect(why(signedOut: true, gathering: true) == .signIn)
            #expect(why(gathering: true, problem: "Offline") == .reading)
            #expect(why(problem: "Offline") == .trouble("Offline"))
            #expect(why(read: true, problem: "One course didn't load") == .clear, "the rest was read, and there was no exam in it")
            #expect(why(read: true) == .clear)
        }

        @Test func testOnlyWhatYouCanFixHasAButton() {
            #expect(EmptyFix.name(.clear) == nil)
            #expect(EmptyFix.name(.reading) == nil)
            #expect(EmptyFix.name(.signIn) == "Sign in")
            #expect(EmptyFix.name(.trouble("Offline")) == "Try again")
        }

        @Test func testAWeekWithNothingOnItIsBare() {
            let week = CalDays.week(of: now, cal: cal)
            #expect(CalDays.areBare(week, [], cal: cal))
            #expect(CalDays.areBare(week, [task("far", at(29, 9))], cal: cal), "next week's doesn't count")
            #expect(!CalDays.areBare(week, [task("far", at(29, 9)), task("near", at(24, 9))], cal: cal))
        }

        // MARK: The details of a task

        @Test func testYourOwnCopyOfASchoolTaskCanBeChanged() {
            let mine = task("manual:essay", at(24, 9), title: "Essay")
            #expect(DetailSheet.sourceCards(mine).isEmpty, "it's all on the sheet already")
            var school = SourceEntry(id: "canvas:essay", source: .canvas, title: "Essay", start: at(24, 9))
            school.kind = "Assignment"
            let both = DeadlineGroup(entries: [school] + mine.entries)
            #expect(DetailSheet.sourceCards(both) == both.entries, "yours is there too, with its own Edit and Delete")
        }

        // MARK: Reading it

        /// How well two colors tell apart, from 1 to 21.
        func contrast(_ a: Color, _ b: Color, dark: Bool) -> Double {
            func light(_ c: Color) -> Double {
                var out = 0.0
                NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                    guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
                    func part(_ v: CGFloat) -> Double {
                        let x = Double(v)
                        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
                    }
                    out = 0.2126 * part(n.redComponent) + 0.7152 * part(n.greenComponent) + 0.0722 * part(n.blueComponent)
                }
                return out
            }
            let x = light(a), y = light(b)
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }

        @Test func testSmallWordsCanBeReadInBothModes() {
            let before = Theme.school
            defer { Theme.school = before }
            for school in SchoolTheme.allCases {
                Theme.school = school
                let words: [(String, Color)] = [("quiet", Theme.quiet), ("late", Theme.late), ("soon", Theme.soon), ("gold", Theme.gold),
                                                ("blue", Theme.blue), ("ink", Theme.ink), ("second", Theme.second)]
                for dark in [false, true] {
                    for (name, color) in words {
                        #expect(contrast(color, Theme.card, dark: dark) >= 4.5, "\(name) on a card, dark: \(dark), \(school)")
                        #expect(contrast(color, Theme.page, dark: dark) >= 4.5, "\(name) on the page, dark: \(dark), \(school)")
                    }
                    for (name, fill) in [("accent", Theme.accent), ("late", Theme.lateFill), ("soon", Theme.soonFill)] {
                        #expect(contrast(Color.white, fill, dark: dark) >= 4.5, "white on \(name), dark: \(dark), \(school)")
                    }
                }
            }
        }
    }
}

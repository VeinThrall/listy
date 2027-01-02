import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// What words mean: the line you type a task on, titles and instructions. "Now" is Sunday, Dec 13, 2026, 1:05 PM
    /// in Manila.
    @MainActor
    struct WordsTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }

        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }

        var now: Date { at(2026, 12, 13, 13, 5) }

        func parse(_ s: String, courses: [String] = ["FDNACCT", "NSTP101"]) -> QuickParse {
            QuickAdd.parse(s, now: now, cal: cal, stations: StationDef.defaults, courses: courses)
        }

        // MARK: The line you type a task on

        @Test func testANumberStaysWithWhatItCounts() {
            let quiz = parse("Quiz 3 jan 15"), lab = parse("Lab 2 dec 20")
            #expect(quiz.title == "Quiz 3")
            #expect(quiz.due == at(2027, 1, 15, 23, 59))
            #expect(lab.title == "Lab 2")
            #expect(lab.due == at(2026, 12, 20, 23, 59))
            // Said the other way around, the number is the day.
            #expect(parse("Essay on 3 jan").due == at(2027, 1, 3, 23, 59))
            #expect(parse("Essay 3 jan 5pm").due == at(2027, 1, 3, 17))
        }

        @Test func testAYearAfterTheDateIsItsYear() {
            let p = parse("Thesis jan 5 2028")
            #expect(p.title == "Thesis")
            #expect(p.due == at(2028, 1, 5, 23, 59))
            #expect(parse("Thesis 5 jan 2028 3pm").due == at(2028, 1, 5, 15))
        }

        // MARK: A new note

        private func written(_ text: String, on t: ManualTask? = nil) -> ManualTask? {
            var blank = ManualTask.blank(cal: cal, now: now)
            blank.title = "New note"
            blank.noDueDate = true
            blank.kind = "To-do"
            return TaskNotes.written(text, on: t ?? blank, now: now, cal: cal, stations: StationDef.defaults, courses: ["FDNACCT"])
        }

        /// Refused the keyboard when it comes up, a note asks again. Later on, or with something written, it's kept.
        @Test func testANewNoteWaitsForTheKeyboard() {
            #expect(NoteTextEditor.asksAgain(after: 0.06, written: false))
            #expect(!NoteTextEditor.asksAgain(after: 0.06, written: true))
            #expect(!NoteTextEditor.asksAgain(after: 1.2, written: false))
        }

        @Test func testANewNoteUnderstandsWhenItsDue() throws {
            let essay = try #require(written("Essay outline FDNACCT jan 8 5pm\nThree sources"))
            #expect(essay.title == "Essay outline")
            #expect(essay.note == "Three sources")
            #expect(essay.course == "FDNACCT")
            #expect(essay.due == at(2027, 1, 8, 17))
            #expect(!essay.isUndated)
            let gym = try #require(written("Gym every friday 9am"))
            #expect(gym.repeatRule == .weekly)
            #expect(!gym.isUndated)
        }

        /// Words that say nothing about when stay just as they were written, and so does the task: no due date.
        @Test func testANoteWithoutADayStaysAsItsWritten() throws {
            let note = try #require(written("print the NSTP101 waiver"))
            #expect(note.title == "print the NSTP101 waiver")
            #expect(note.course == nil)
            #expect(note.isUndated)
            #expect(note.kind == "To-do")
            #expect(written("  \n ") == nil)
        }

        /// Only a new note is read. One you change keeps its day, whatever its new words are.
        @Test func testAnOldNoteKeepsItsDayWhenItsWordsChange() throws {
            var old = ManualTask(due: at(2026, 12, 20, 18))
            old.title = "Call the org"
            let changed = try #require(written("Call the org about friday", on: old))
            #expect(changed.title == "Call the org about friday")
            #expect(changed.due == at(2026, 12, 20, 18))
        }

        /// Sunday at 9 AM is over on Sunday at 1 PM.
        @Test func testTodaysNameWithATimeThatsPastIsNextWeek() {
            #expect(parse("Run sunday 9am").due == at(2026, 12, 20, 9))
            #expect(parse("Run sunday 5pm").due == at(2026, 12, 13, 17))
            let gym = parse("Gym every sunday 9am")
            #expect(gym.due == at(2026, 12, 20, 9))
            #expect(gym.repeatRule == .weekly)
        }

        @Test func testEveryOtherMonday() {
            let p = parse("Org meeting every other monday 5pm")
            #expect(p.title == "Org meeting")
            #expect(p.repeatRule == .biweekly)
            #expect(p.due == at(2026, 12, 14, 17))
        }

        @Test func testADayInTheTitleStaysThere() {
            let p = parse("Review monday lecture by friday")
            #expect(p.title == "Review monday lecture")
            #expect(p.due == at(2026, 12, 18, 23, 59))
        }

        /// Next week starts next Monday, whichever way it's said.
        @Test func testADayNextWeek() {
            for line in ["Essay fri next week", "Essay next week fri"] {
                #expect(parse(line).due == at(2026, 12, 18, 23, 59), "\(line)")
                #expect(parse(line).title == "Essay", "\(line)")
            }
            let friday = QuickAdd.parse("Essay fri next week", now: at(2026, 12, 16, 9), cal: cal, stations: StationDef.defaults, courses: [])
            #expect(friday.due == at(2026, 12, 25, 23, 59), "not this week's")
        }

        @Test func testADateSaysMoreThanADay() {
            #expect(parse("Essay fri jan 15").due == at(2027, 1, 15, 23, 59))
            #expect(parse("Essay fri jan 15").title == "Essay")
        }

        @Test func testSmallWordsBeforeTheDayGo() {
            #expect(parse("Pay org fee due by friday").title == "Pay org fee")
            #expect(parse("Submit form this friday").title == "Submit form")
            #expect(parse("Essay - fri").title == "Essay")
            #expect(parse("Essay @ 3pm").title == "Essay")
        }

        @Test func testATimeWithoutAMOrPM() {
            #expect(parse("Essay fri 3:30").due == at(2026, 12, 18, 15, 30))
            #expect(parse("Essay 11:59").due == at(2026, 12, 13, 23, 59))
            #expect(parse("Essay fri 03:30").due == at(2026, 12, 18, 3, 30))
            #expect(parse("Essay fri 15:00").due == at(2026, 12, 18, 15))
            #expect(parse("Essay fri 9:30").due == at(2026, 12, 18, 9, 30))
        }

        @Test func testAnHourByItself() {
            let lines: [(String, String, Date)] = [
                ("Call mom at 8", "Call mom", at(2026, 12, 13, 20)), ("Call mom at 3", "Call mom", at(2026, 12, 13, 15)),
                ("Call mom today at 8", "Call mom", at(2026, 12, 13, 20)), ("Call mom 8:30", "Call mom", at(2026, 12, 13, 20, 30)),
                ("Call mom tomorrow at 8", "Call mom", at(2026, 12, 14, 8)), ("Call mom at 8 tomorrow", "Call mom", at(2026, 12, 14, 8)),
                ("Call mom at 9 am", "Call mom", at(2026, 12, 14, 9)), ("Lunch at 12", "Lunch", at(2026, 12, 14, 12)),
                ("Essay due fri by 5", "Essay", at(2026, 12, 18, 17)), ("Essay by 5 jan", "Essay", at(2027, 1, 5, 23, 59)),
                ("Meet Ana at 9 dec 18", "Meet Ana", at(2026, 12, 18, 9)),
                ("Study tonight at 8", "Study", at(2026, 12, 13, 20)), ("Study tonight 8:30", "Study", at(2026, 12, 13, 20, 30)),
                ("Meet Ana @ 5 on wed", "Meet Ana", at(2026, 12, 16, 17)), ("Meet Ana @5 wed", "Meet Ana", at(2026, 12, 16, 17)),
                ("Meet Ana at 8 o'clock fri", "Meet Ana", at(2026, 12, 18, 8)), ("Meet Ana at 5 for lunch", "Meet Ana for lunch", at(2026, 12, 13, 17)),
                ("Gym daily at 7", "Gym", at(2026, 12, 14, 7))
            ]
            for (line, title, due) in lines {
                let p = parse(line)
                #expect(p.due == due, "\(line): \(p.due)")
                #expect(p.title == title, "\(line): \(p.title)")
            }
            for line in ["Look at 3 examples", "Increase by 5 points", "Read chapter 8", "Quiz 3"] {
                #expect(!parse(line).saysWhen, "\(line)")
                #expect(parse(line).title == line)
            }
        }

        @Test func testFromOneTimeToAnother() {
            let lines: [(String, String, Int, Int)] = [
                ("Class fri 1-3pm", "Class", 13, 0), ("Class fri 1–3 pm", "Class", 13, 0), ("Class fri 11-1pm", "Class", 11, 0),
                ("Class fri 10-12pm", "Class", 10, 0), ("Class fri 7:30-9am", "Class", 7, 30), ("Class fri 10:00-11:30", "Class", 10, 0),
                ("Class fri 1:00-2:30", "Class", 13, 0), ("Class fri 1 to 3 pm", "Class", 13, 0), ("Class fri 1pm - 3pm", "Class", 13, 0),
                ("Class fri 1 p.m. to 3 p.m.", "Class", 13, 0), ("Class fri from 9:00 – 17:00", "Class", 9, 0), ("Class 1-3pm fri", "Class", 13, 0),
                ("Chapter 2 - 3pm fri", "Chapter 2", 15, 0), ("Read pages 1-3 fri", "Read pages 1-3", 23, 59)
            ]
            for (line, title, hour, minute) in lines {
                let p = parse(line)
                #expect(p.due == at(2026, 12, 18, hour, minute), "\(line): \(p.due)")
                #expect(p.title == title, "\(line): \(p.title)")
            }
        }

        @Test func testADayOfTheMonth() {
            let lines: [(String, String, Date)] = [
                ("Pay fees on the 15th", "Pay fees", at(2026, 12, 15, 23, 59)), ("Pay fees by the 3rd", "Pay fees", at(2027, 1, 3, 23, 59)),
                ("Pay fees on the 13th", "Pay fees", at(2026, 12, 13, 23, 59)), ("Pay fees due on the 31st, 9am", "Pay fees", at(2026, 12, 31, 9)),
                ("Pay fees on the 15th of january at 9am", "Pay fees", at(2027, 1, 15, 9)), ("Pay fees fri the 18th", "Pay fees", at(2026, 12, 18, 23, 59)),
                ("Review monday lecture by the 18th", "Review monday lecture", at(2026, 12, 18, 23, 59)),
                ("Meet on the 3rd floor fri", "Meet on the 3rd floor", at(2026, 12, 18, 23, 59))
            ]
            for (line, title, due) in lines {
                let p = parse(line)
                #expect(p.due == due, "\(line): \(p.due)")
                #expect(p.title == title, "\(line): \(p.title)")
            }
            let rent = parse("Rent monthly on the 1st")
            #expect(rent.due == at(2027, 1, 1, 23, 59) && rent.repeatRule == .monthly && rent.title == "Rent")
            #expect(!parse("Read the 2nd chapter").saysWhen)
            let february = QuickAdd.parse("Pay fees on the 31st", now: at(2027, 2, 1, 9), cal: cal, stations: StationDef.defaults, courses: [])
            #expect(february.due == at(2027, 3, 31, 23, 59), "the next month that has one")
        }

        @Test func testAWordInCapitalsIsntAlwaysAClass() {
            for courses in [["FDNACCT"], []] {
                let p = parse("MIDTERM FDNACCT fri 3pm", courses: courses)
                #expect(p.course == "FDNACCT")
                #expect(p.stationID == "exam")
                #expect(p.title == "MIDTERM")
            }
            #expect(parse("SUBMIT PAPERS FRIDAY").course == nil)
            #expect(parse("SUBMIT PAPERS FRIDAY").title == "SUBMIT PAPERS")
            #expect(parse("NSTP101 ESSAY FRIDAY", courses: []).course == "NSTP101", "a code with a number is one")
        }

        @Test func testTheNextDateOfSomethingThatRepeats() {
            let start = at(2026, 1, 31, 9)
            #expect(RepeatRule.weekly.next(after: at(2026, 12, 13), from: at(2026, 12, 4, 9), cal: cal) == at(2026, 12, 18, 9))
            #expect(RepeatRule.daily.next(after: at(2026, 12, 13, 9), from: at(2026, 1, 1, 9), cal: cal) == at(2026, 12, 14, 9))
            #expect(RepeatRule.monthly.next(after: at(2026, 2, 1), from: start, cal: cal) == at(2026, 2, 28, 9))
            #expect(RepeatRule.weekly.next(after: at(2026, 1, 1), from: start, cal: cal) == start, "it hasn't begun")
        }

        @Test func testADateInAnotherYearSaysWhich() {
            #expect(NewTask.when(ManualTask(due: at(2028, 1, 5, 15)), cal: cal, now: now).contains("2028"))
            #expect(!NewTask.when(ManualTask(due: at(2026, 12, 25, 15)), cal: cal, now: now).contains("2026"))
        }

        // MARK: The form that's filled in as you type

        /// What you picked by hand stays when you go on typing.
        @Test func testTheFormKeepsWhatYouPicked() throws {
            func read(_ s: String) throws -> ManualTask {
                try #require(NewTask.task(s, now: now, cal: cal, stations: StationDef.defaults, courses: []))
            }
            let blank = ManualTask.blank(cal: cal, now: now)
            let first = try read("Essay"), second = try read("Essay draft"), third = try read("Essay draft fri")
            var form = NewTaskSheet.filled(blank, from: first, before: blank)
            #expect(form.title == "Essay")
            form.due = at(2026, 12, 20, 9)
            form.note = "Two pages"
            form = NewTaskSheet.filled(form, from: second, before: first)
            #expect(form.title == "Essay draft")
            #expect(form.due == at(2026, 12, 20, 9))
            #expect(form.note == "Two pages")
            form = NewTaskSheet.filled(form, from: third, before: second)
            #expect(form.due == at(2026, 12, 18, 23, 59), "now the words say when")
            let none = try read("Essay draft, no due date")
            form = NewTaskSheet.filled(form, from: none, before: third)
            #expect(form.isUndated)
            #expect(form.title == "Essay draft")
            #expect(NewTaskSheet.filled(form, from: blank, before: none).title == "", "the line is empty again")
        }

        /// "Give it a due date" offers tonight. The day a task without one has inside is when it was made, and that's over.
        @Test func testATaskWithoutADateIsOfferedTonight() {
            let tonight = ManualTask.blank(cal: cal, now: now).due
            var old = ManualTask(due: at(2026, 11, 2, 0, 31))
            old.noDueDate = true
            let given = NewTaskSheet.dated(old, opened: old, cal: cal, now: now)
            #expect(!given.isUndated)
            #expect(given.due == tonight)
            // One that had a date gets that one back.
            let dated = ManualTask(due: at(2026, 12, 20, 9))
            var off = dated
            off.noDueDate = true
            #expect(NewTaskSheet.dated(off, opened: dated, cal: cal, now: now).due == dated.due)
        }

        /// The slip after the New task form says when it's due, and for one that's far off from when it's on your list.
        @Test func testTheSlipSaysWhereTheNewTaskIs() {
            var exam = ManualTask(due: at(2027, 4, 14, 9))
            exam.title = "Algebra exam"
            let far = SaysAdded.words(exam, daysAhead: 30, cal: cal, now: now)
            #expect(far.hasPrefix("Algebra exam. Wed Apr 14, 2027, 9:00"))
            #expect(far.contains("On your list from Mar 16"))
            exam.due = at(2026, 12, 20, 9)
            #expect(!SaysAdded.words(exam, daysAhead: 30, cal: cal, now: now).contains("On your list"))
            exam.noDueDate = true
            #expect(SaysAdded.words(exam, daysAhead: 30, cal: cal, now: now) == "Algebra exam. Anytime")
            exam.title = "Read chapters nine to fourteen of the big book"
            #expect(SaysAdded.words(exam, daysAhead: 30, cal: cal, now: now) == "Read chapters nine to fourteen… Anytime")
            #expect(UndoSlip.words(exam.title, nil) == exam.title, "with nothing after it, it isn't cut")
            #expect(CookTimer.words(1) == "1 minute")
            #expect(CookTimer.words(50) == "50 minutes")
        }

        // MARK: An exam

        /// "Accounting Midterm" in your calendar says nothing of an exam, and it's one all the same: it gets a ticket, and its
        /// reminders and prep pack with it.
        @Test func testAMidtermInYourCalendarIsAnExam() {
            for yes in ["Accounting Midterm", "FDNACCT MIDTERMS", "Mid-term: Law", "Finals", "Finals week", "Final test, Math", "Final Exam"] {
                #expect(Stations.isExam(event: yes), "\(yes)")
            }
            for no in ["Midterm break", "Midterm elections", "Basketball semifinals", "Ask Sam about the midterm", "Dentist", "Final fitting"] {
                #expect(!Stations.isExam(event: no), "\(no)")
            }
        }

        @Test func testAnExampleIsNoExam() {
            for yes in ["Final Exam", "exams", "Midterm examination", "Pre-exam review", "(exam)"] { #expect(Stations.saysExam(yes), "\(yes)") }
            for no in ["Example problems", "Examine the case", "Hexameter essay", "Worked examples", ""] { #expect(!Stations.saysExam(no), "\(no)") }
            #expect(Stations.says("exam", in: "chapter 3 examples") == false)
            #expect(Stations.says("long test", in: "long test 2"))
            #expect(!Stations.says("  ", in: "anything"))
            #expect(parse("Read examples fri").stationID != "exam")
            // Writing to someone about one isn't one either.
            for s in ["Email Ms. Reyes about the quiz fri", "Message Sam about exam seats fri", "Ask about the midterm fri"] {
                #expect(!["quiz", "exam"].contains(parse(s).stationID ?? ""), "\(s)")
                let e = SourceEntry(id: "manual:w", source: .manual, title: s, start: now)
                #expect(Stations.station(for: DeadlineGroup(entries: [e]), in: StationDef.defaults).id == "other", "\(s)")
                #expect(!Stations.isExam(DeadlineGroup(entries: [e]), in: StationDef.defaults), "\(s)")
            }
            #expect(parse("Quiz about cells fri").stationID == "quiz")
            #expect(parse("Study about the exam fri").stationID == "exam")
            #expect(parse("Text analysis quiz fri").stationID == "quiz")
            #expect(parse("Ask about the forum fri").stationID == "discussion")
        }

        // MARK: Very long words

        @Test func testLongWordsDontFreezeListy() {
            let began = Date()
            let n = 40_000
            #expect(Recordings.found(in: String(repeating: "[", count: n)).isEmpty)
            #expect(Recordings.found(in: "https://a.example/" + String(repeating: "!", count: n) + "a").isEmpty)
            #expect(Grouper.numbers(String(repeating: "a", count: n)).isEmpty)
            #expect(Grouper.numbers(String(repeating: "a", count: n) + " 4").count == 1)
            #expect(Date().timeIntervalSince(began) < 20)
            #expect(Recordings.found(in: "[Week 9 class] (https://dlsu.zoom.us/rec/share/abc)!?.").map(\.url.absoluteString) == ["https://dlsu.zoom.us/rec/share/abc"])
            #expect(Recordings.found(in: "Watch https://youtu.be/xyz...").map(\.url.absoluteString) == ["https://youtu.be/xyz"])
        }

        /// Several lines pasted where there's only one.
        @Test func testPastedLinesBecomeOne() {
            #expect("Robot title\nin two lines".oneLine == "Robot title in two lines")
            #expect("  Essay \r\n\n\t draft  \n".oneLine == "Essay draft")
            #expect("\n \u{2028} ".oneLine.isEmpty)
            #expect("Ms. Reyes  (two spaces)".oneLine == "Ms. Reyes  (two spaces)")
            let t = NewTask.task("Read chapter 4\nand 5", now: at(2026, 12, 13, 13, 5), cal: cal, stations: [], courses: [])
            #expect(t?.title.contains("\n") == false)
        }

        // MARK: The printer's pad

        /// A time the way people type it. One without end doesn't stop Listy.
        @Test func testTypedTimes() {
            func minutes(_ typed: String) -> Int? { ReceiptFormat.minutes(from: typed) }
            #expect(minutes("30 min") == 30)
            #expect(minutes("1.5h") == 90)
            #expect(minutes("1 hr 30 mins") == 90)
            #expect(minutes("2 hours") == 120)
            #expect(minutes("999999999999999999h") == nil)
            #expect(minutes("99999999999999999999") == nil)
            #expect(minutes("30:00") == nil, "more than a day")
            #expect(minutes("25.5h") == nil)
            #expect(minutes("half an hour") == nil)
        }
    }
}

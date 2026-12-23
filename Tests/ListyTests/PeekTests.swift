import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Everything in front with one press: which keys do it, what the quick bar lists, and where the paper tab sits.
    /// "Now" is Sunday, Dec 13, 2026, 1:05 PM in Manila.
    @MainActor
    struct PeekTests {
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: "Asia/Manila")!
            return c
        }
        var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 13, minute: 5))! }
        let stations = StationDef.defaults
        let courses = ["FDNACCT", "FDNECON", "NSTP101"]

        func task(_ id: String, _ title: String, _ course: String? = nil, _ kind: String = "Assignment", hours: Double = 24) -> DeadlineGroup {
            var e = SourceEntry(id: id, source: .canvas, title: title, start: now.addingTimeInterval(hours * 3600))
            e.course = course
            e.kind = kind
            return DeadlineGroup(entries: [e])
        }

        // MARK: The shortcut

        let input = KeyCombo(key: kVK_Space, modifiers: controlKey | optionKey)
        let spotlight = KeyCombo(key: kVK_Space, modifiers: cmdKey)

        @Test func testYourKeysComeFirst() {
            for key in PeekKey.allCases where key != .off {
                let free = PeekKey.usable(key, taken: [spotlight], voiceOver: false)
                #expect(free.first == key)
                #expect(free.count == 3, "the others are there if macOS won't have yours")
                #expect(!free.contains(.off))
            }
        }

        @Test func testKeysMacOSUsesAreLeftOut() {
            #expect(PeekKey.usable(.space, taken: [input], voiceOver: false) == [.letter, .shiftSpace])
            #expect(PeekKey.usable(.letter, taken: [input], voiceOver: false) == [.letter, .shiftSpace])
            let all = Set(PeekKey.allCases.compactMap { $0.combo })
            #expect(all.count == 3, "three different shortcuts")
            #expect(PeekKey.usable(.space, taken: all, voiceOver: false).isEmpty)
        }

        @Test func testVoiceOverKeepsControlOptionForItself() {
            #expect(PeekKey.usable(.space, taken: [], voiceOver: true) == [.shiftSpace])
            #expect(PeekKey.usable(.shiftSpace, taken: [], voiceOver: true) == [.shiftSpace])
            let shift = KeyCombo(key: kVK_Space, modifiers: shiftKey | optionKey)
            #expect(PeekKey.usable(.letter, taken: [shift], voiceOver: true).isEmpty)
        }

        @Test func testOffStaysOff() {
            #expect(PeekKey.usable(.off, taken: [], voiceOver: false).isEmpty)
            #expect(PeekKey.off.combo == nil)
        }

        // MARK: What the quick bar lists

        @Test func testNextIsWhatsComingThenWhatYouMissed() {
            let old = task("old", "Essay", hours: -200), late = task("late", "Lab report", hours: -3)
            let soon = task("soon", "Quiz 4", hours: 2), later = task("later", "Exam", hours: 90)
            let some = task("some", "Read chapter 7")
            let all = PeekList.next(open: [old, late, soon, later], anytime: [some], now: now, cal: cal)
            #expect(all.map { $0.id } == ["soon", "later", "late", "old", "some"])
            let two = PeekList.next(open: [old, late, soon, later], anytime: [some], now: now, cal: cal, limit: 2)
            #expect(two.map { $0.id } == ["soon", "later"])
            #expect(PeekList.next(open: [], anytime: [], now: now, cal: cal).isEmpty)
            let many = (0..<9).map { task("t\($0)", "Task \($0)", hours: Double($0 + 1)) }
            #expect(PeekList.next(open: many, anytime: [], now: now, cal: cal).count == 5)
        }

        @Test func testTypingFindsTasksByTitleClassAndKind() {
            let quiz = task("quiz", "Quiz 4: Ratio Analysis", "FDNACCT", "Quiz")
            let log = task("log", "Reading log", "FDNECON", "Assignment")
            let midterm = task("mid", "Midterm coverage", "FDNACCT", "Exam")
            let all = [quiz, log, midterm]
            func found(_ s: String) -> [String] { PeekList.matching(s, in: all, stations: stations).map { $0.id } }
            #expect(found("ratio") == ["quiz"])
            #expect(found("RAT") == ["quiz"], "capitals don't matter")
            #expect(found("acct") == ["quiz", "mid"], "the end of a class code will do")
            #expect(found("fdnacct quiz") == ["quiz"], "every word has to fit")
            #expect(found("exam") == ["mid"], "its kind")
            #expect(found("r") == ["quiz", "log"], "one letter only starts a word")
            #expect(found("quiz 5").isEmpty)
            #expect(found("  ").isEmpty)
            #expect(found("log!") == ["log"])
        }

        @Test func testAccentsDontMatter() {
            let all = [task("a", "Résumé for Ms. Peña")]
            #expect(PeekList.matching("resume pena", in: all, stations: stations).count == 1)
        }

        @Test func testTheDayAndTimeArentSearchedFor() {
            func subject(_ s: String) -> String { PeekList.subject(s, now: now, cal: cal, stations: stations, courses: courses) }
            #expect(PeekList.words(subject("quiz 4 fdnacct fri 3pm")) == ["fdnacct", "quiz", "4"])
            #expect(PeekList.words(subject("reading log every friday 11:59pm")) == ["reading", "log"])
            #expect(subject("   ").isEmpty)
        }

        @Test func testUpAndDownStayOnTheList() {
            #expect(PeekList.step(nil, by: 1, of: 3) == 0)
            #expect(PeekList.step(0, by: 1, of: 3) == 1)
            #expect(PeekList.step(2, by: 1, of: 3) == 2, "it stops at the last one")
            #expect(PeekList.step(0, by: -1, of: 3) == nil, "above the first is the line")
            #expect(PeekList.step(nil, by: -1, of: 3) == nil)
            #expect(PeekList.step(4, by: 1, of: 2) == 1, "the list got shorter")
            #expect(PeekList.step(nil, by: 1, of: 0) == nil)
        }

        // MARK: Where the bar hangs

        @Test func testTheBarHangsUnderTheMenuBarOnAnyScreen() {
            let small = CGRect(x: 0, y: 0, width: 1024, height: 640)
            let big = CGRect(x: 1440, y: -300, width: 2560, height: 1440)
            for screen in [small, big] {
                let visible = CGRect(x: screen.minX, y: screen.minY + 70, width: screen.width, height: screen.height - 70 - 25)
                let bar = BarLayout.frame(screen: screen, visible: visible, notch: 0)
                #expect(screen.contains(bar), "\(screen)")
                #expect(bar.maxY <= visible.maxY, "\(screen)")
                #expect(abs(bar.midX - screen.midX) < 0.5, "\(screen)")
                #expect(bar.width >= BarLayout.ticket + 44, "\(screen)")
            }
            // Over a full-screen app there's no menu bar, but there's still the camera.
            let notched = CGRect(x: 0, y: 0, width: 1512, height: 982)
            #expect(BarLayout.frame(screen: notched, visible: notched, notch: 32).maxY <= 982 - 32)
        }

        /// Peek is for seeing your paper, so the bar doesn't hang over it.
        @Test func testTheBarStaysClearOfYourPaper() {
            let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
            let visible = CGRect(x: 0, y: 80, width: 1512, height: 864)
            func seen(_ paper: [CGRect]) -> CGRect {
                let w = BarLayout.frame(screen: screen, visible: visible, notch: 32, paper: paper)
                return CGRect(x: w.midX - BarLayout.seen.width / 2, y: w.maxY - BarLayout.seen.height,
                              width: BarLayout.seen.width, height: BarLayout.seen.height)
            }
            func note(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 206, height: 206) }
            let usual = seen([])
            #expect(abs(usual.midX - screen.midX) < 0.5)
            // Four notes along the top right, the rail along the bottom and the spike in its corner, where they go at first.
            let four = [note(1260, 720), note(1006, 712), note(752, 728), note(498, 716)]
            let rail = CGRect(x: 160, y: 150, width: 1040, height: 200), spike = CGRect(x: 1290, y: 84, width: 200, height: 282)
            let paper = four + [rail, spike]
            #expect(paper.contains { $0.intersects(usual) })
            let bar = seen(paper)
            #expect(!paper.contains { $0.intersects(bar) }, "\(bar)")
            #expect(visible.contains(bar), "\(bar)")
            // Only one in the way: it moves aside no further than it has to.
            #expect(abs(seen([note(1000, 720)]).midX - usual.midX) < 120)
            #expect(seen([note(1290, 720)]) == usual, "nothing's in the way")
            // Another screen's paper isn't.
            #expect(seen([note(1512 + 700, 720)]) == usual)
            // Paper everywhere: still on the screen, over as little of it as can be.
            let wall = (0..<8).flatMap { x in (0..<5).map { y in note(CGFloat(x) * 190, 80 + CGFloat(y) * 180) } }
            #expect(visible.contains(seen(wall)))
        }

        // MARK: The tab

        let desk = CGRect(x: 0, y: 70, width: 1440, height: 805)

        @Test func testTheTabSticksOutAThirdOfTheWayDown() {
            let spot = TabLayout.usual(screen: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: desk)
            #expect(spot.side == .right)
            let window = TabLayout.frame(spot, on: desk)
            let shows = TabLayout.hot(out: false, side: .right).offsetBy(dx: window.minX, dy: window.minY)
            #expect(shows.maxX == desk.maxX, "flush with the edge")
            #expect(shows.width >= 24, "easy to catch")
            #expect(TabLayout.shows <= 16)
            let part = (desk.maxY - window.midY) / desk.height
            #expect(part > 0.28 && part < 0.42, "\(part)")
            // With the Dock on the right it starts on the left.
            #expect(TabLayout.usual(screen: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 0, y: 0, width: 1370, height: 875)).side == .left)
        }

        @Test func testTheTabSlidesOutFromEitherEdge() {
            for side in [TabSpot.Side.left, .right] {
                let window = TabLayout.frame(TabSpot(side: side), on: desk)
                let slip = TabLayout.hot(out: true, side: side).offsetBy(dx: window.minX, dy: window.minY)
                #expect(slip.width == TabLayout.slip.width)
                #expect(side == .right ? slip.maxX == desk.maxX : slip.minX == desk.minX)
                #expect(desk.contains(slip))
            }
        }

        @Test func testTheTabNeverLeavesTheScreen() {
            for down in [-2.0, 0, 0.5, 1, 7] {
                let window = TabLayout.frame(TabSpot(side: .left, down: down), on: desk)
                #expect(window.minY >= desk.minY - 0.5 && window.maxY <= desk.maxY + 0.5, "\(down)")
            }
        }

        @Test func testTheTabLandsAtTheNearerEdgeWhereYouDropIt() {
            let start = TabLayout.frame(TabSpot(), on: desk)
            let lower = TabLayout.landing(start.offsetBy(dx: -30, dy: -200), on: desk, name: "Desk")
            #expect(lower.side == .right)
            #expect(lower.screen == "Desk")
            let there = TabLayout.frame(lower, on: desk)
            #expect(abs(there.minY - (start.minY - 200)) < 0.5, "as far down as it was dropped")
            #expect(there.minX == start.minX, "back against the edge")
            #expect(TabLayout.landing(start.offsetBy(dx: -900, dy: 0), on: desk, name: nil).side == .left)
            #expect(TabLayout.landing(start.offsetBy(dx: 0, dy: 5000), on: desk, name: nil).down == 0)
            #expect(TabLayout.landing(start.offsetBy(dx: 0, dy: -5000), on: desk, name: nil).down == 1)
        }

        /// Between two points macOS makes its window a point bigger, and blurs its edges.
        @Test func testTheTabSitsOnWholePoints() {
            for tall in [800.0, 805, 973, 1050] {
                for down in [0.0, 0.33, 0.5, 0.71, 1] {
                    let window = TabLayout.frame(TabSpot(down: down), on: CGRect(x: 0, y: 70, width: 1440, height: tall))
                    #expect(window == window.integral, "\(tall) \(down)")
                    #expect(window.size == TabLayout.window)
                }
            }
        }

        @Test func testTheTabsPlaceIsKept() throws {
            let spot = TabSpot(side: .left, down: 0.71, screen: "Built-in Display")
            let back = try JSONDecoder().decode(TabSpot.self, from: JSONEncoder().encode(spot))
            #expect(back == spot)
        }

        @Test func testAFilmFillsTheScreenAndABigWindowDoesnt() {
            let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
            #expect(TabLayout.fills(screen, screen, notch: 32))
            #expect(TabLayout.fills(CGRect(x: 0, y: 0, width: 1512, height: 950), screen, notch: 32), "beside the camera")
            #expect(!TabLayout.fills(CGRect(x: 0, y: 0, width: 1512, height: 944), screen, notch: 32), "under the menu bar")
            #expect(!TabLayout.fills(CGRect(x: 0, y: 0, width: 756, height: 982), screen, notch: 32))
        }

        /// scripts/verify-mac.sh tells the windows on the desktop apart by size: the tab must not count as one of them.
        @Test func testTheMacChecksDontMistakeTheTabForPaper() {
            let w = TabLayout.window
            #expect(w.width == TabLayout.slip.width + TabLayout.room.width * 2)
            #expect(w.height == TabLayout.slip.height + TabLayout.room.height * 2)
            #expect(w.height >= 110 && w.height < 120)
        }

        // MARK: Paper in front

        @Test func testPaperComesInFrontOfAppsButStaysUnderMenus() {
            #expect(Peek.front.rawValue > NSWindow.Level.statusBar.rawValue)
            #expect(Peek.front.rawValue + 2 < NSWindow.Level.popUpMenu.rawValue)
            #expect(NoteWindows.desktopLevel == NoteWindows.behind, "nothing is up")
            #expect(NoteWindows.behind.rawValue < NSWindow.Level.normal.rawValue)
        }

        @Test func testAPanelKeepsTheLevelItWasGiven() {
            let p = NotePanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
            p.isReleasedWhenClosed = false
            p.level = .floating
            #expect(p.level == .floating)
            p.level = NoteWindows.desktopLevel
            #expect(p.level == NoteWindows.behind)
            // (Given the level paper has while it's up, it belongs on the desktop.)
            p.level = Peek.front
            #expect(p.level == NoteWindows.behind)
            #expect(NotePanel.all.contains { $0 === p })
            #expect(p.allowsToolTipsWhenApplicationIsInactive)
        }

        // MARK: A task from words

        func made(_ s: String) -> ManualTask? { NewTask.task(s, now: now, cal: cal, stations: stations, courses: courses) }

        @Test func testATaskFromOneLine() throws {
            let t = try #require(made("Quiz 3 FDNACCT fri 3pm"))
            #expect(t.title == "Quiz 3")
            #expect(t.course == "FDNACCT")
            #expect(t.kind == "Quiz")
            #expect(t.stationID == "quiz")
            #expect(NewTask.when(t, cal: cal, now: now) == "Fri Dec 18, " + Fmt(tz: cal.timeZone).time(t.due))
            #expect(cal.component(.hour, from: t.due) == 15)
            #expect(!t.isUndated)
        }

        @Test func testNoDueDateAndRepeats() throws {
            let read = try #require(made("Read chapter 4, no due date"))
            #expect(read.title == "Read chapter 4")
            #expect(read.isUndated)
            #expect(read.repeatRule == nil)
            #expect(NewTask.when(read, cal: cal, now: now) == "Anytime")
            let log = try #require(made("fdnecon reading log every friday 11:59pm"))
            #expect(log.repeatRule == .weekly)
            #expect(log.course == "FDNECON")
        }

        @Test func testWhenItsDueInAFewWords() throws {
            let today = try #require(made("Call home 9pm")), tomorrow = try #require(made("Call home tomorrow 9am"))
            #expect(NewTask.when(today, cal: cal, now: now).hasPrefix("Today, "))
            #expect(NewTask.when(tomorrow, cal: cal, now: now).hasPrefix("Tomorrow, "))
            var whole = tomorrow
            whole.allDay = true
            #expect(NewTask.when(whole, cal: cal, now: now) == "Tomorrow")
        }

        @Test func testNothingTypedAddsNothingAndEveryTaskHasAName() {
            #expect(made("") == nil)
            #expect(made("   ") == nil)
            for words in ["anytime", "fri 3pm", "FDNACCT", "no due date", "every day"] {
                let t = made(words)
                #expect(t != nil, "\(words)")
                #expect(t?.title.isEmpty == false, "\(words)")
            }
        }

        @Test func testAddingATaskFromTextPutsItWithYourOwn() throws {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("listy-quick-line-\(UUID().uuidString)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? fm.removeItem(at: dir)
            }
            let store = ConfigStore(demo: true, initial: { var c = Config(); c.soundEffects = false; return c }())
            let engine = SyncEngine(config: store, google: GoogleAuth(config: store), apple: AppleCalendarService(),
                                    session: CanvasSession(store: store, demo: true), library: LibraryStore(), demo: true)
            let none = NewTask.add("  ", engine: engine, store: store, now: now)
            #expect(none == nil)
            #expect(engine.manualTasks.isEmpty)
            let t = try #require(NewTask.add("Print NSTP waiver tomorrow", engine: engine, store: store))
            #expect(engine.manualTasks.map { $0.id } == [t.id])
            #expect(engine.manualTasks.first?.title == "Print NSTP waiver")
            let same = try #require(NewTask.read("Print NSTP waiver tomorrow", engine: engine, store: store))
            #expect(same.title == t.title && same.due == t.due, "looking doesn't add")
            #expect(engine.manualTasks.count == 1)
        }
    }
}

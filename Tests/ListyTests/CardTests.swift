import AppKit
import Combine
import Foundation
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The card of one task: where it comes up, which task it finds, how a date moves, and which symbols are on it.
    /// "Now" is Sunday, Dec 13, 2026, 1:05 PM in Manila.
    @MainActor
    struct CardTests {
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: "Asia/Manila")!
            return c
        }
        var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 13, minute: 5))! }
        let stations = StationDef.defaults
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: CardPlace.width, height: 320)

        func school(_ id: String, _ title: String = "Quiz") -> SourceEntry {
            SourceEntry(id: id, source: .apple, title: title, start: now.addingTimeInterval(86_400))
        }

        // MARK: Where it comes up

        @Test func testItComesUpBesideThePointer() {
            let r = CardPlace.frame(size, pointer: NSPoint(x: 400, y: 600), screen: screen)
            #expect(r.minX == 400 + CardPlace.gap, "to its right")
            #expect(r.maxY == 600 + CardPlace.reach, "with the pointer near its top")
            #expect(r.size == NSSize(width: size.width, height: size.height))
        }

        @Test func testItGoesLeftWhereTheresNoRoom() {
            let r = CardPlace.frame(size, pointer: NSPoint(x: 1400, y: 600), screen: screen)
            #expect(r.maxX == 1400 - CardPlace.gap)
        }

        @Test func testAllOfItIsOnTheScreenWhereverYouClick() {
            let second = NSRect(x: -1280, y: 200, width: 1280, height: 700)
            for s in [screen, second] {
                let safe = s.insetBy(dx: CardPlace.edge, dy: CardPlace.edge)
                for x in [s.minX, s.midX, s.maxX] {
                    for y in [s.minY, s.midY, s.maxY] {
                        let r = CardPlace.frame(size, pointer: NSPoint(x: x, y: y), screen: s)
                        #expect(safe.contains(r), "clicked at \(x), \(y)")
                    }
                }
            }
        }

        @Test func testATooTallCardShowsItsTop() {
            let low = NSRect(x: 0, y: 0, width: 1024, height: 400)
            let r = CardPlace.frame(CGSize(width: CardPlace.width, height: 600), pointer: NSPoint(x: 100, y: 200), screen: low)
            #expect(r.maxY == low.maxY - CardPlace.edge)
        }

        @Test func testItsWindowHasRoomToGrowDownwards() {
            let ticket = NSRect(x: 300, y: 400, width: CardPlace.width, height: 280)
            let window = CardPlace.window(ticket)
            #expect(CardPlace.ticket(in: window, height: 280) == ticket, "the ticket is where it was asked to be")
            let grown = CardPlace.ticket(in: window, height: 500)
            #expect(grown.maxY == ticket.maxY, "taller, its top stays")
            #expect(window.contains(CardPlace.ticket(in: window, height: CardPlace.tallest)))
            let tall = NSRect(x: 300, y: 100, width: CardPlace.width, height: 873.4)
            #expect(CardPlace.window(tall).insetBy(dx: CardPlace.room - 0.5, dy: CardPlace.room - 0.5).contains(tall), "a taller one has room too, for its shadow as well")
            #expect(abs(CardPlace.ticket(in: CardPlace.window(tall), height: 873.4).maxY - tall.maxY) <= 0.5, "on whole points")
        }

        @Test func testThePointersScreen() {
            let left = NSRect(x: -1280, y: 0, width: 1280, height: 800)
            #expect(CardPlace.screen(NSPoint(x: -10, y: 100), among: [screen, left]) == 1)
            #expect(CardPlace.screen(NSPoint(x: 700, y: 100), among: [screen, left]) == 0)
            #expect(CardPlace.screen(NSPoint(x: 1440.5, y: 100), among: [screen, left]) == 0, "a hair outside is still that screen")
            #expect(CardPlace.screen(.zero, among: []) == nil)
        }

        /// A ticket with everything on it (a long title, many steps, a full note) is taller than most. All of it is in its window,
        /// and only Listy decides how big that is. SwiftUI used to make it bigger by itself, and every picture of the motion that
        /// Listy moved it with made it smaller again: up to 65 times, or until macOS gave up with an exception in the middle of
        /// laying it out. Listy stood still or crashed minutes later.
        @Test func testATallTicketIsAllThereAndItsWindowKeepsStill() async throws {
            let hunt = DeskHuntTests()
            var t = hunt.task(Array(repeating: "Finish the group report on market structures", count: 7).joined(separator: ", "))
            t.note = "Ana has the numbers."
            let desk = try DeskHuntTests.Desk(.off, tasks: [t])
            defer { desk.clear() }
            let app = AppModel.shared
            let was = (app.engine, app.completions, app.store)
            defer { (app.engine, app.completions, app.store) = was }
            (app.engine, app.completions, app.store) = (desk.engine, desk.done, desk.store)
            let g = try #require(desk.kitchen.open.first)
            for i in 1...20 { desk.done.addStep(g, "Part \(i) of the report") }
            /// How tall the ticket is with what's on it now, without any window.
            func tall() -> CGFloat {
                let ticket = TaskCardView(card: CardState(key: g.taskKey), still: true).fixedSize()
                return NSHostingView(rootView: desk.wrap(AnyView(ticket))).fittingSize.height - CardPlace.room * 2
            }
            TaskCard.shared.start(wrap: { desk.wrap($0) })
            defer { TaskCard.shared.stop() }
            let screen = DeskWindows.screen

            var changes = 0
            func opened(_ pointer: NSPoint) throws -> (NSWindow, AnyCancellable) {
                TaskCard.shared.open(g.taskKey, at: pointer)
                changes = 0
                let window = try #require(NSApp.windows.first { $0 is CardPanel && $0.isVisible })
                return (window, NotificationCenter.default.publisher(for: NSWindow.didResizeNotification, object: window).sink { _ in changes += 1 })
            }
            func check(_ window: NSWindow, _ when: Comment) {
                let height = tall(), f = window.frame
                #expect(height > CardPlace.tallest, when)
                #expect(f.width == CardPlace.width + CardPlace.room * 2, when)
                #expect(abs(f.height - height - CardPlace.room * 2) <= 1, when)
                #expect(f.minX == f.minX.rounded() && f.minY == f.minY.rounded(), when)
                #expect(changes <= 1, when)
            }

            // It has to grow while it's up.
            let (short, one) = try opened(NSPoint(x: screen.minX + 400, y: screen.midY))
            defer { one.cancel() }
            await hunt.wait(0.8)
            #expect(short.frame.height == CardPlace.tallest + CardPlace.room * 2)
            t = try #require(desk.engine.manualTask(for: g))
            t.note = Array(repeating: "Print two copies, bring the consent forms and ask Ana for the numbers of last year.", count: 9).joined(separator: "\n")
            desk.engine.saveManual(t)
            desk.kitchen.recompute()
            await hunt.wait(1)
            check(short, "a full note more")

            // And it's tall from the start, wherever you click.
            for y in [screen.maxY - 250.5, screen.midY + 0.25, screen.minY + 40.5] {
                let (window, two) = try opened(NSPoint(x: screen.minX + 400.5, y: y))
                await hunt.wait(0.6)
                check(window, "opened at \(y)")
                two.cancel()
            }
        }

        /// The same for forty cards with anything on them, opened anywhere and changed while they're up. (With macOS's Reduce Motion
        /// on, as on GitHub's Macs, windows don't take turns. They were a point too wide then, and didn't fit their ticket.)
        @Test func testWindowsOfAnyCardsKeepStill() async throws {
            struct Dice: RandomNumberGenerator {
                var state: UInt64 = 2027
                mutating func next() -> UInt64 {
                    state &+= 0x9E3779B97F4A7C15
                    var z = state
                    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
                    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
                    return z ^ (z >> 31)
                }
            }
            var dice = Dice()
            let hunt = DeskHuntTests()
            let desk = try DeskHuntTests.Desk(.off, tasks: (1...2).map { hunt.task(Array(repeating: "My task \($0)", count: $0 * 8).joined(separator: " ")) })
            defer { desk.clear() }
            let app = AppModel.shared
            let was = (app.engine, app.completions, app.store, app.cook)
            defer { (app.engine, app.completions, app.store, app.cook) = was }
            (app.engine, app.completions, app.store, app.cook) = (desk.engine, desk.done, desk.store, desk.cook)
            desk.engine.loadDemo(dated: (1...4).map { n in
                var e = SourceEntry(id: "x\(n)", source: .apple, title: Array(repeating: "Discussion: Market structures", count: n).joined(separator: ", "), start: Date().addingTimeInterval(Double(n) * 50_000))
                e.course = "FDNECON"
                e.kind = "Discussion"
                e.detail = n % 2 == 0 ? "School calendar" : "Economics and market structures, section B12, second term of the school year 2026 to 2027"
                if n > 2 { e.note = Array(repeating: "Read chapters 5 and 6 and bring a calculator.", count: n).joined(separator: " ") }
                return e
            })
            desk.kitchen.recompute()
            TaskCard.shared.start(wrap: { desk.wrap($0) })
            defer { TaskCard.shared.stop() }
            func change(_ g: DeadlineGroup) {
                switch Int.random(in: 0..<6, using: &dice) {
                case 0, 1: for i in 1...6 { desk.done.addStep(g, "Part \(i) of the report") }
                case 2: desk.done.setNote(g, String(repeating: "Print two copies, and ask Ana for the numbers of last year. ", count: Int.random(in: 0...8, using: &dice)))
                case 3: app.focus(on: g)
                case 4: desk.store.config.railLook = RailLook.allCases.randomElement(using: &dice)!
                default: desk.done.toggle(g, cal: desk.store.calendar)
                }
            }
            let screen = DeskWindows.screen
            var tallOnes = 0
            for n in 1...40 {
                let g = try #require(desk.engine.groups.randomElement(using: &dice))
                for _ in 0..<Int.random(in: 0...4, using: &dice) { change(g) }
                let at = NSPoint(x: CGFloat.random(in: screen.minX...screen.maxX, using: &dice), y: CGFloat.random(in: screen.minY...screen.maxY, using: &dice))
                TaskCard.shared.open(g.taskKey, at: at)
                let window = try #require(NSApp.windows.first { $0 is CardPanel && $0.isVisible })
                var sizes = 1
                let watch = NotificationCenter.default.publisher(for: NSWindow.didResizeNotification, object: window).sink { _ in sizes += 1 }
                await hunt.wait(0.15)
                change(g)
                await hunt.wait(0.5)
                watch.cancel()
                let ticket = TaskCardView(card: CardState(key: g.taskKey), still: true).fixedSize()
                let tall = NSHostingView(rootView: desk.wrap(AnyView(ticket))).fittingSize.height - CardPlace.room * 2
                if tall > CardPlace.tallest { tallOnes += 1 }
                let what: Comment = "card \(n), \(desk.store.config.railLook), ticket \(tall), window \(window.frame), \(sizes) sizes"
                #expect(window.frame.width == CardPlace.width + CardPlace.room * 2, what)
                #expect(abs(window.frame.height - max(tall, CardPlace.tallest) - CardPlace.room * 2) <= 1, what)
                #expect(sizes <= 4, what)
            }
            #expect(tallOnes >= 5, "some of them have to be tall ones: \(tallOnes)")
        }

        // MARK: Finding the task

        @Test func testATaskIsFoundByItsKeyOrOneItTookIn() {
            let mine = SourceEntry(id: "manual:a", source: .manual, title: "Quiz", start: now)
            let joined = DeadlineGroup(entries: [school("quiz-1"), mine])
            let other = DeadlineGroup(entries: [school("quiz-2")])
            #expect(TaskFind.group(joined.taskKey, in: [other, joined])?.id == joined.id)
            #expect(TaskFind.group("manual:a", in: [other, joined])?.id == joined.id, "a school task took it in")
            #expect(TaskFind.group("quiz-9", in: [other, joined]) == nil)
        }

        @Test func testARepeatingTaskGoesOnToItsNextOpenDate() {
            var t = ManualTask(id: "manual:gym", due: now)
            t.title = "Gym"
            t.repeatRule = .weekly
            let dates = t.entries(stations: stations, until: now.addingTimeInterval(21 * 86_400), cal: cal).map { DeadlineGroup(entries: [$0]) }
            #expect(dates.count == 4)
            let first = dates[0].id
            #expect(TaskFind.group("manual:gym@2020-01-01", in: dates) { $0.id != first }?.id == dates[1].id)
            #expect(TaskFind.group("manual:gym@2020-01-01", in: dates) { _ in false }?.id == first, "all done: the first one")
        }

        @Test func testATaskAsItIsNow() {
            let before = DeadlineGroup(entries: [SourceEntry(id: "manual:a", source: .manual, title: "Old title", start: now)])
            let after = DeadlineGroup(entries: [SourceEntry(id: "manual:a", source: .manual, title: "New title", start: now)])
            #expect(TaskFind.latest(before, in: [after]).title == "New title")
            #expect(TaskFind.latest(before, in: []).title == "Old title", "it has gone, so it's the one we had")
        }

        /// A double click on Done in a list is for one task, not for the next one that moves up under it.
        @Test func testASecondClickIsForNothing() {
            #expect(TaskListSheet.isSecondClick(.leftMouseUp, count: 2))
            #expect(!TaskListSheet.isSecondClick(.leftMouseUp, count: 1))
            #expect(!TaskListSheet.isSecondClick(.keyDown, count: 1))
            #expect(!TaskListSheet.isSecondClick(nil, count: 1))
        }

        // MARK: Moving it

        /// The second date's card gets another time: the first date is still there, and they all have the new time.
        @Test func testAnotherTimeKeepsEveryDate() {
            var t = ManualTask(id: "manual:gym", due: now)
            t.repeatRule = .weekly
            let second = now.addingTimeInterval(7 * 86_400)
            let later = second.addingTimeInterval(2 * 3600)
            let moved = TaskDates.moved(t, to: later, shown: second, cal: cal)
            #expect(moved.due == now.addingTimeInterval(2 * 3600), "it starts on the day it did")
            #expect(TaskDates.onlyTime(t, shown: second, to: later, cal: cal))
            let until = now.addingTimeInterval(22 * 86_400)
            let before = t.entries(stations: stations, until: until, cal: cal).map(\.id)
            let after = moved.entries(stations: stations, until: until, cal: cal).map(\.id)
            #expect(before.count == 4)
            #expect(after == before, "every date goes by the key it had")
        }

        @Test func testAnotherDayMovesThemAll() {
            var t = ManualTask(id: "manual:gym", due: now)
            t.repeatRule = .weekly
            let second = now.addingTimeInterval(7 * 86_400)
            let day = second.addingTimeInterval(86_400)
            #expect(!TaskDates.onlyTime(t, shown: second, to: day, cal: cal))
            #expect(TaskDates.moved(t, to: day, shown: second, cal: cal).due == day)
            #expect(!TaskDates.onlyTime(t, shown: second, to: nil, cal: cal))
            // One that doesn't repeat just has its new time.
            t.repeatRule = nil
            let later = now.addingTimeInterval(3600)
            #expect(!TaskDates.onlyTime(t, shown: now, to: later, cal: cal))
            #expect(TaskDates.moved(t, to: later, shown: now, cal: cal).due == later)
        }

        @Test func testTheTimerFollowsATaskToItsNewKey() {
            let timer = CookTimer()
            timer.pick(key: "manual:gym@2026-12-13", title: "Gym")
            timer.follow("manual:run@2026-12-13", to: "manual:run@2026-12-15")
            #expect(timer.ticketKey == "manual:gym@2026-12-13", "it's on another task")
            timer.follow("manual:gym@2026-12-13", to: "manual:gym@2026-12-15")
            #expect(timer.ticketKey == "manual:gym@2026-12-15")
            #expect(timer.ticketTitle == "Gym")
        }

        @Test func testAnotherDateAndNoDate() {
            var t = ManualTask(id: "manual:a", due: now)
            t.repeatRule = .weekly
            let later = now.addingTimeInterval(2 * 86_400)
            let moved = TaskDates.moved(t, to: later, cal: cal)
            #expect(moved.due == later)
            #expect(moved.repeatRule == .weekly, "it goes on repeating from there")
            let none = TaskDates.moved(t, to: nil, cal: cal)
            #expect(none.isUndated)
            #expect(none.repeatRule == nil)
            #expect(!TaskDates.moved(none, to: later, cal: cal).isUndated)
        }

        @Test func testAnAllDayTaskKeepsToWholeDays() {
            var t = ManualTask(id: "manual:a", due: now)
            t.allDay = true
            #expect(TaskDates.moved(t, to: now, cal: cal).due == cal.startOfDay(for: now))
        }

        @Test func testARepeatingTasksKeyHasItsDayInIt() {
            var t = ManualTask(id: "manual:a", due: now)
            #expect(TaskDates.key(t, stations: stations, cal: cal) == "manual:a")
            t.repeatRule = .weekly
            #expect(TaskDates.key(t, stations: stations, cal: cal) == "manual:a@2026-12-13")
        }

        // MARK: Its symbols

        @Test func testTheSymbolsFitTheTask() {
            #expect(TaskTool.row(.init(isTask: false)).isEmpty, "an event has nothing to finish")
            #expect(TaskTool.row(.init(done: true)) == [.undone])
            #expect(TaskTool.row(.init()) == [.done, .timer, .tomorrow, .start, .notForMe])
            #expect(TaskTool.row(.init(held: true, started: true, yours: true)) == [.done, .timer, .back, .stop, .trash])
            #expect(TaskTool.row(.init(dropped: true)) == [.done, .timer, .back, .start])
            #expect(TaskTool.row(.init(yours: true), editable: true).contains(.edit))
        }

        @Test func testEverySymbolHasANameAndAPicture() {
            #expect(Set(TaskTool.allCases.map(\.name)).count == TaskTool.allCases.count)
            for tool in TaskTool.allCases {
                #expect(NSImage(systemSymbolName: tool.symbol, accessibilityDescription: nil) != nil, "\(tool.symbol)")
            }
        }
    }
}

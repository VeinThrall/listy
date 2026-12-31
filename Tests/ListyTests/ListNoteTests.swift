import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Your sticky notes as one lined list, in place of a note for each task.
    @MainActor
    struct ListNoteTests {
        let dated = (1...5).map { i in
            DeadlineGroup(entries: [SourceEntry(id: "s\(i)", source: .apple, title: "Calendar \(i)", start: Date())])
        }
        let own = (1...2).map { i in
            DeadlineGroup(entries: [SourceEntry(id: "manual:m\(i)", source: .manual, title: "Mine \(i)", start: Date())])
        }

        func config(_ choice: DeskChoice, _ style: NotesStyle) -> Config {
            var c = Config()
            c.deskChoice = choice
            c.notesStyle = style
            return c
        }

        // MARK: The choice

        @Test func testANoteForEachTaskUntilYouPickTheList() throws {
            #expect(Config().notesStyle == .each)
            let old = try JSONDecoder().decode(Config.self, from: Data("{\"deskView\":\"notes\"}".utf8))
            #expect(old.notesStyle == .each)
            #expect(old.listPaper == PostIt.canary)
        }

        /// What's saved is these words, so they can never change; and one from a newer Listy never costs you the rest.
        @Test func testTheChoiceIsSaved() throws {
            #expect(NotesStyle.allCases.map(\.rawValue) == ["each", "list"])
            var c = Config()
            c.notesStyle = .list
            c.listPaper = PostIt.pink
            #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c)) == c)
            let newer = try JSONDecoder().decode(Config.self, from: Data("{\"notesStyle\":\"wheel\",\"listPaper\":\"red\",\"deskNoteCount\":3}".utf8))
            #expect(newer.notesStyle == .each)
            #expect(newer.listPaper == PostIt.canary)
            #expect(newer.deskNoteCount == 3)
        }

        @Test func testYouAreAskedOnlyWhereThereAreNotes() {
            var c = Config()
            c.paper = .rail
            #expect(!c.hasNotes)
            c.paper = .both
            #expect(c.hasNotes)
            c.paper = .notes
            c.taskNotesOnDesktop = false
            #expect(c.hasNotes, "on the Tasks page alone")
            c.tasksView = .rail
            #expect(!c.hasNotes, "notes on a desktop that's off don't show")
            c.taskNotesOnDesktop = true
            #expect(c.hasNotes, "on the desktop alone")
        }

        /// With one list there are no single notes on Today either. (With only a rail you aren't asked, so the board stays.)
        @Test func testTodaysBoardGoesWithTheNotes() {
            var c = Config()
            c.paper = .both
            #expect(c.hasBoard)
            c.notesStyle = .list
            #expect(!c.hasBoard)
            c.paper = .rail
            #expect(c.hasBoard)
        }

        // MARK: What's on it

        @Test func testTheListHasEveryTaskAndTheNotesGo() {
            let c = config(.notes, .list)
            #expect(DeskPick.list(dated + own, config: c).map(\.id) == (dated + own).map(\.id), "all of them, in the same order")
            #expect(DeskPick.notes(dated + own, config: c).isEmpty)
            #expect(DeskPick.rail(dated + own, config: c).isEmpty)
        }

        @Test func testBesideTheRailItHasOnlyYourOwn() {
            let c = config(.both, .list)
            #expect(DeskPick.list(dated + own, config: c).map(\.id) == ["manual:m1", "manual:m2"])
            #expect(DeskPick.notes(dated + own, config: c).isEmpty)
            #expect(DeskPick.rail(dated + own, config: c).count == 5, "every task is still somewhere, and only once")
        }

        @Test func testThereIsNoListWithoutIt() {
            for c in [config(.notes, .each), config(.both, .each), config(.rail, .list), config(.off, .list)] {
                #expect(!c.hasDeskList)
                #expect(DeskPick.list(dated + own, config: c).isEmpty)
            }
        }

        // MARK: Its size

        @Test func testItGrowsWithYourTasksUpToAPoint() {
            #expect(ListLayout.height(0) == ListLayout.height(3), "never a scrap of paper")
            #expect(ListLayout.height(5) - ListLayout.height(4) == ListLayout.row)
            #expect(ListLayout.height(40) == ListLayout.tallest)
        }

        @Test func testAClickFindsItsTask() {
            let top = ListLayout.heading
            #expect(ListLayout.picked(at: top - 1, top: top, count: 3) == nil, "the heading")
            #expect(ListLayout.picked(at: top, top: top, count: 3) == 0)
            #expect(ListLayout.picked(at: top + ListLayout.row, top: top, count: 3) == 1)
            #expect(ListLayout.picked(at: top + ListLayout.row * 3 - 1, top: top, count: 3) == 2)
            #expect(ListLayout.picked(at: top + ListLayout.row * 3, top: top, count: 3) == nil, "the line for a new one")
            #expect(ListLayout.picked(at: top + 1, top: top, count: 0) == nil)
        }

        /// A line that came out taller than it should would put your click on the wrong task.
        @Test func testALineIsExactlyAsHighAsAClickCounts() {
            var long = dated[0]
            long.entries[0].title = String(repeating: "A very long title ", count: 12)
            for g in [dated[0], long] {
                let line = ListLine(group: g, now: Date(), cal: Calendar.current, cooking: true, onTick: {}, onOpen: {})
                #expect(NSHostingView(rootView: line.frame(width: ListLayout.width)).fittingSize.height == ListLayout.row)
            }
        }

        @Test func testSheetsOnTheTasksPageHaveEveryTaskOnce() {
            let all = dated + own
            #expect(ListLayout.sheets(all, of: 3).map(\.count) == [3, 3, 1])
            #expect(ListLayout.sheets(all, of: 3).flatMap { $0 }.map(\.id) == all.map(\.id))
            #expect(ListLayout.sheets(all, of: 7).count == 1)
            #expect(ListLayout.sheets([], of: 3).isEmpty)
        }

        // MARK: Ticking

        /// The next box has to be where you saw it: nothing moves while you're still ticking.
        @Test func testLinesStayUntilYouHaveStoppedTicking() {
            func goes(_ after: TimeInterval, pointing: Bool = false, pressed: Bool = false) -> Bool {
                TickedLines.mayGo(after: after, pointing: pointing, pressed: pressed)
            }
            #expect(!goes(0.6), "the next tick comes about half a second later")
            #expect(goes(1.6))
            #expect(!goes(1.6, pointing: true), "you're about to tick the next one")
            #expect(goes(6.1, pointing: true), "but not forever")
            #expect(!goes(9, pressed: true), "never under a click")
        }

        /// A click right after the others have closed up, with the pointer still where it was, was meant for the one before.
        @Test func testAClickThatComesLateDoesNothing() {
            #expect(!TickedLines.settled(after: 0.4, moved: true), "they're still moving")
            #expect(TickedLines.settled(after: 0.5, moved: true))
            #expect(!TickedLines.settled(after: 0.7, moved: false))
            #expect(TickedLines.settled(after: 0.9, moved: false))
        }

        @Test func testWhatYouTickedGoesTogether() async throws {
            let lines = TickedLines(), all = own + dated
            var gone: [[String]] = []
            for g in all.prefix(3) { lines.tick(g) { gone.append($0.map(\.taskKey)) } }
            lines.tick(all[0]) { _ in }
            #expect(lines.crossed.map(\.taskKey) == all.prefix(3).map(\.taskKey))
            #expect(gone.isEmpty && !lines.closing)
            lines.uncross(all[1].taskKey)
            lines.goNow()
            lines.goNow()
            #expect(gone == [[all[0].taskKey, all[2].taskKey]], "once, without the one you took back")
            #expect(lines.closing, "a click while the lines move isn't for what comes under it")
            try await Task.sleep(nanoseconds: 1_500_000_000)
            #expect(!lines.closing && lines.crossed.isEmpty)
        }

        /// Nothing is drawn again under a press: the box you're on could lose that click.
        @Test func testATickWaitsUntilYouLetGo() async throws {
            var down = false, did: [String] = []
            whenLetGo(pressed: { down }) { did.append("nothing was pressed") }
            #expect(did == ["nothing was pressed"], "at once")
            down = true
            whenLetGo(pressed: { down }) { did.append("let go") }
            try await Task.sleep(nanoseconds: 300_000_000)
            #expect(did.count == 1, "not yet")
            down = false
            for _ in 0..<60 where did.count == 1 { try await Task.sleep(nanoseconds: 50_000_000) }
            #expect(did.last == "let go")
            down = true
            whenLetGo(within: 0.2, pressed: { down }) { did.append("held for long") }
            for _ in 0..<60 where did.count == 2 { try await Task.sleep(nanoseconds: 50_000_000) }
            #expect(did.last == "held for long", "not for ever")
        }

        @Test func testWhatYouTickedIsDoneWhenListyCloses() {
            let lines = TickedLines()
            var gone: [String] = []
            lines.tick(own[0]) { gone += $0.map(\.taskKey) }
            #expect(gone.isEmpty)
            lines.finish()
            #expect(gone == [own[0].taskKey], "at once")
            lines.tick(own[1], quietly: true) { gone += $0.map(\.taskKey) }
            #expect(gone == own.map(\.taskKey), "and a note that was still burning too")
        }

        /// On a rail, a done ticket's place stays free, and nothing slides under your pointer.
        @Test func testATicketsPlaceStaysFree() {
            let all = dated, keys = all.map(\.taskKey)
            func hung(_ left: [Int], free: [Int]) -> [String] {
                TickedLines.hung(left.map { all[$0] }, free: free.map { all[$0] }, order: keys).map(\.taskKey)
            }
            #expect(hung([0, 2, 4], free: [3, 1]) == keys)
            #expect(hung([0, 1], free: [2, 3, 4]) == keys, "at the end")
            #expect(hung([], free: [0]) == [keys[0]], "the last one")
            #expect(hung([0, 1, 2, 3, 4], free: [2]) == keys, "not twice, while it's still there")
            #expect(TickedLines.hung([own[0], all[0], all[2]], free: [all[1]], order: keys).map(\.taskKey) == [own[0].taskKey, keys[0], keys[1], keys[2]],
                    "with a new one in front")
        }

        @Test func testOnlyWhatIsStillOpenIsDone() {
            var renamed = own[0]
            renamed.entries[0].title = "Renamed"
            #expect(TaskFind.known(own, in: dated + [renamed]).map(\.title) == ["Renamed"], "the other was deleted meanwhile")
            #expect(UndoSlip.done([renamed]) == "Renamed")
            #expect(UndoSlip.done(own) == "2 tasks")
        }

        // MARK: Where it is

        @Test func testItsPlaceIsItsTopLeftCorner() {
            let spot = DeskSpot(x: 300, y: 700)
            let window = DeskWindows.listFrame(spot)
            #expect(DeskWindows.spot(ofList: window) == spot)
            // (scripts/verify-mac.sh finds it by this size.)
            #expect(window.size == NSSize(width: 446, height: 642))
        }

        @Test func testAPlaceOffEveryScreenIsNotUsed() {
            #expect(!DeskWindows.isOnScreen(list: DeskSpot(x: -9000, y: -9000)))
            guard let s = NSScreen.screens.first?.visibleFrame else { return }
            #expect(DeskWindows.isOnScreen(list: DeskSpot(x: Double(s.minX + 40), y: Double(s.maxY - 40))))
        }
    }
}

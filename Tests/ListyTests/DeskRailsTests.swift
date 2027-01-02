import AppKit
import SwiftUI
import Testing
@testable import Listy

// The desktop's rail with more than one rail: how many fit, where they sit, and which ticket hangs where.
extension ListyUnitTests {
    @MainActor
    struct DeskRailsTests {
        let screen = NSRect(x: 0, y: 25, width: 1440, height: 875)

        @Test func testATallScreenHoldsMoreRailsButNeverMoreThanFour() {
            #expect(RailStretch.most(on: NSRect(x: 0, y: 0, width: 1024, height: 500)) == 1)
            #expect(RailStretch.most(on: NSRect(x: 0, y: 0, width: 1280, height: 720)) == 2)
            #expect(RailStretch.most(on: screen) == 3)
            #expect(RailStretch.most(on: NSRect(x: 0, y: 0, width: 5120, height: 2880)) == RailStretch.mostEver)
        }

        @Test func testEveryTicketHangsSomewhereAndOnlyOnce() {
            let tickets = Array(1...11)
            for rows in 1...4 {
                for per in 1...6 {
                    let hung = RailStretch.hung(tickets, rows: rows, per: per)
                    #expect(hung.count == rows)
                    #expect(hung.flatMap { $0 } == tickets, "\(rows) rails of \(per)")
                    #expect(hung.dropLast().allSatisfy { $0.count <= per })
                }
            }
        }

        @Test func testTheLastRailTakesWhatIsLeft() {
            #expect(RailStretch.hung(Array(1...9), rows: 2, per: 4) == [[1, 2, 3, 4], [5, 6, 7, 8, 9]])
            #expect(RailStretch.hung(Array(1...3), rows: 3, per: 4) == [[1, 2, 3], [], []])
            #expect(RailStretch.hung([Int](), rows: 2, per: 4) == [[], []])
        }

        @Test func testAnotherRailKeepsTheTopOneWhereItIs() {
            // Hanging from the top of the screen there's room below.
            let high = NSRect(x: 100, y: screen.maxY - RailStretch.one, width: 1080, height: RailStretch.one)
            let two = RailStretch.stacked(high, rows: 2, screen: screen)
            #expect(two.maxY == high.maxY)
            #expect(two.height == RailStretch.height(rows: 2))
            #expect(two.minX == high.minX && two.width == high.width)
        }

        @Test func testRailsAtTheBottomMoveUpUntilTheLastOneShows() {
            let low = NSRect(x: 100, y: screen.minY + 8, width: 1080, height: RailStretch.one)
            for rows in 1...RailStretch.most(on: screen) {
                let f = RailStretch.stacked(low, rows: rows, screen: screen)
                let bottomOfLast = f.maxY - RailStretch.shown - CGFloat(rows - 1) * RailStretch.drop
                #expect(bottomOfLast >= screen.minY - 0.5, "\(rows) rails")
                #expect(f.maxY <= screen.maxY + 0.5, "\(rows) rails")
            }
        }

        /// Evening café's tickets are taller than the kitchen's, and one with steps and a note is taller still.
        @Test func testTallTicketsMoveThemUpFurther() {
            let start = RailStretch.stacked(NSRect(x: 40, y: screen.minY + 8, width: 900, height: RailStretch.one), rows: 2, screen: screen)
            let tall = RailStretch.stacked(start, rows: 2, screen: screen, down: 600)
            #expect(tall.maxY - 600 >= screen.minY, "the lowest one shows")
            #expect(tall.size == start.size && tall.minX == start.minX)
            #expect(RailStretch.stacked(start, rows: 2, screen: screen, down: 300) == start, "short ones don't pull it down")
            #expect(RailStretch.stacked(tall, rows: 2, screen: screen, down: 600) == tall, "it goes there once")
            #expect(RailStretch.stacked(start, rows: 2, screen: screen, down: 5000).maxY <= screen.maxY, "never past the top of the screen")
        }

        @Test func testOneRailIsLeftExactlyWhereItWas() {
            let f = NSRect(x: 40, y: 60, width: 900, height: RailStretch.one)
            #expect(RailStretch.stacked(f, rows: 1, screen: screen) == f)
        }

        @Test func testPuttingARailAwayAndBackEndsInTheSamePlace() {
            let start = RailStretch.stacked(NSRect(x: 40, y: 300, width: 900, height: RailStretch.one), rows: 1, screen: screen)
            let there = RailStretch.stacked(start, rows: 2, screen: screen)
            let back = RailStretch.stacked(there, rows: 1, screen: screen)
            #expect(back.maxY == there.maxY)
            #expect(back.height == start.height)
        }

        @Test func testTheEmptyPartBelowNeverCoversTheLastTickets() {
            for rows in 1...4 {
                let paper = RailStretch.height(rows: rows) - RailStretch.below(rows: rows)
                #expect(paper >= 230 + CGFloat(rows - 1) * RailStretch.drop)
                #expect(RailStretch.below(rows: rows) >= 100)
            }
        }

        // MARK: Within reach

        /// A screen with a menu bar of 39 points and a Dock of 70.
        let laptop = DeskReach.Place(whole: NSRect(x: 0, y: 0, width: 1800, height: 1169), free: NSRect(x: 0, y: 70, width: 1800, height: 1060))

        /// One rail whose window has its top edge here.
        func rail(top: CGFloat, x: CGFloat = 300, width: CGFloat = 1080) -> NSRect {
            NSRect(x: x, y: top - RailStretch.one, width: width, height: RailStretch.one)
        }

        /// Let go behind the menu bar or the Dock, the rail comes back to where you can catch it.
        @Test func testTheRailNeverEndsUpBehindTheMenuBar() {
            let bar = laptop.free.maxY
            for top in [bar + 10, bar + 25, bar + 39, bar + 300] {
                let back = DeskWindows.caught(rail: rail(top: top), on: [laptop])
                #expect(back.maxY - 8 <= bar, "its bar shows")
                #expect(back.maxY - 8 > bar - 1, "and it's no lower than it has to be")
                #expect(back.minX == 300 && back.size == rail(top: top).size)
            }
            for top in [laptop.free.minY + 20, 30, -40] as [CGFloat] {
                let back = DeskWindows.caught(rail: rail(top: top), on: [laptop])
                #expect(back.maxY - 32 >= laptop.free.minY, "above the Dock")
            }
        }

        /// Anywhere you can catch it, it stays exactly where you put it.
        @Test func testTheRailStaysWhereYouPutIt() {
            for top in [laptop.free.maxY, 800, 420, laptop.free.minY + 32] {
                for x in [-900, 0, 300, 1600] as [CGFloat] {
                    let f = rail(top: top, x: x)
                    #expect(DeskWindows.caught(rail: f, on: [laptop]) == f, "\(f)")
                }
            }
            #expect(DeskWindows.caught(rail: rail(top: 5000), on: []) == rail(top: 5000), "no screens at all: nowhere to go")
        }

        @Test func testTheRailComesBackFromTheSide() {
            let right = DeskWindows.caught(rail: rail(top: 800, x: 1790), on: [laptop])
            #expect(right.minX == 1800 - DeskReach.enough)
            let left = DeskWindows.caught(rail: rail(top: 800, x: -1079), on: [laptop])
            #expect(left.maxX == DeskReach.enough)
            #expect(left.maxY == 800)
        }

        /// With two screens it goes to the one it's on, and one that's nowhere goes to the nearest.
        @Test func testTheRailComesBackOnItsOwnScreen() {
            let beside = DeskReach.Place(whole: NSRect(x: 1800, y: 0, width: 1920, height: 1080), free: NSRect(x: 1800, y: 0, width: 1920, height: 1055))
            let there = DeskWindows.caught(rail: rail(top: 1080, x: 2100), on: [laptop, beside])
            #expect(there.minX == 2100)
            #expect(there.maxY - 8 == 1055)
            let far = DeskWindows.caught(rail: rail(top: 900, x: 5000), on: [laptop, beside])
            #expect(far.minX == 3720 - DeskReach.enough)
            #expect(far.maxY == 900)
        }

        /// The spike and the printer have a small part to hold them by, and that stays in reach too.
        @Test func testTheSpikeAndThePrinterStayInReach() {
            let size = NSSize(width: SpikeView.size.width + DeskWindows.spikeMargin * 2, height: SpikeView.size.height + DeskWindows.spikeMargin * 2)
            let behindTheDock = NSRect(origin: NSPoint(x: 900, y: 20), size: size)
            let spike = DeskWindows.caught(spike: behindTheDock, on: [laptop])
            #expect(spike.minY + DeskWindows.spikeBase.minY == laptop.free.minY)
            #expect(spike.minX == 900)
            let usual = NSRect(origin: NSPoint(x: 1500, y: laptop.free.minY + 4), size: size)
            #expect(DeskWindows.caught(spike: usual, on: [laptop]) == usual, "its usual place is fine")

            let printer = NSRect(origin: NSPoint(x: 40, y: 900), size: PrinterLayout.window)
            let back = PrinterLayout.caught(printer, on: [laptop])
            #expect(back.maxY - PrinterLayout.bodyOrigin.y == laptop.free.maxY)
            let hung = NSRect(origin: NSPoint(x: 12, y: laptop.free.maxY - PrinterLayout.window.height - 4), size: PrinterLayout.window)
            #expect(PrinterLayout.caught(hung, on: [laptop]) == hung)
        }

        @Test func testEveryLookSavesAndLoads() throws {
            #expect(RailLook.allCases == RailLook.bars + RailLook.rooms)
            #expect(Set(RailLook.allCases.map(\.title)).count == 7)
            for look in RailLook.allCases {
                var c = Config()
                c.railLook = look
                let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
                #expect(back.railLook == look)
            }
            let odd = try JSONDecoder().decode(Config.self, from: Data("{\"railLook\":\"marble\"}".utf8))
            #expect(odd.railLook == .kitchen, "a look from a newer version falls back to steel")
        }

        // MARK: Catching it

        /// The real rail with nine sample tickets, in a window that's never shown. Four of them fit.
        private func withRail(_ look: (NSWindow, NSView) throws -> Void) throws {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("listy-rail-\(UUID().uuidString)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                Sounds.enabled = true
                try? fm.removeItem(at: dir)
            }
            var c = Config()
            c.soundEffects = false
            c.deskChoice = .rail
            let store = ConfigStore(demo: true, initial: c)
            let engine = SyncEngine(config: store, apple: AppleCalendarService(), demo: true)
            let done = CompletionStore(demo: true)
            engine.loadDemoBoard(["Essay", "Lab report", "Quiz", "Poster", "Debate", "Case study", "Sketch", "Survey", "Song"].enumerated().map { i, title in
                var t = ManualTask(due: Date().addingTimeInterval(Double(i + 1) * 86_400))
                t.title = title
                return t
            })
            let kitchen = Kitchen(engine: engine, completions: done, store: store)
            try #require(DeskWindows.railGroups(kitchen: kitchen, config: store.config).count == 9)

            let size = NSSize(width: RailStretch.length(tickets: 4), height: RailStretch.one)
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false
            let ref = WindowRef()
            ref.window = w
            let host = DeskHosting(rootView: DeskRailView(window: ref)
                .environmentObject(store).environmentObject(engine)
                .environmentObject(done).environmentObject(kitchen).environmentObject(CookTimer()))
            w.contentView = host
            defer { w.contentView = nil }
            drawn(host)
            try look(w, host)
        }

        private func drawn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            host.layoutSubtreeIfNeeded()
        }

        /// Whether a line of tickets that slides takes a press this far from the left and from the top. Nil: nothing does.
        private func line(_ host: NSView, _ x: CGFloat, _ down: CGFloat) -> Bool? {
            guard let v = host.hitTest(NSPoint(x: x, y: host.frame.maxY - down)) else { return nil }
            return v is NSScrollView || v.enclosingScrollView != nil
        }

        /// The middle of the second ticket.
        private let ticket = RailStretch.ends / 2 + TicketView.width + RailStretch.gap + TicketView.width / 2

        /// The line of tickets slides in a scroll view that reaches up over the bar. It took every press on it, so the rail
        /// couldn't be moved: nothing but the few points above the bar was left to hold.
        @Test func testTheBarIsCaughtInFrontOfTheTickets() throws {
            try withRail { w, host in
                let gap = RailStretch.ends / 2 + TicketView.width + RailStretch.gap / 2
                #expect(line(host, ticket, 110) == true, "on a ticket, it's the line that slides")
                for down in [3, 10, 18, 26, RailStretch.grasp - 1] {
                    #expect(line(host, ticket, down) == false, "\(down) points down, over a ticket's clip")
                    #expect(line(host, gap, down) == false, "\(down) points down, between two tickets")
                    #expect(line(host, w.frame.width / 2, down) == false, "\(down) points down, on the grip plate")
                }
            }
        }

        /// A full rail held its window open, so with two rails pulling an end in did nothing (or moved them both along).
        @Test func testTwoRailsCanBeMadeShorter() throws {
            try withRail { w, host in
                w.setFrame(NSRect(x: 0, y: 0, width: w.frame.width, height: RailStretch.height(rows: 2)), display: true)
                NotificationCenter.default.post(name: .listyRailRows, object: nil, userInfo: ["rows": 2])
                drawn(host)
                #expect(line(host, ticket, 110) == false, "there are two: the first one is full, and doesn't slide")
                for n in [3, 2, 1, 3] {
                    let wide = RailStretch.length(tickets: n)
                    w.setFrame(NSRect(x: 0, y: 0, width: wide, height: w.frame.height), display: true)
                    drawn(host)
                    #expect(abs(w.frame.width - wide) < 1, "\(n) tickets: \(w.frame.width), not \(wide)")
                }
            }
        }
    }
}

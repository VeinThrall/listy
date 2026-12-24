import AppKit
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Pulling the desktop rail longer and shorter: the sums, without a window.
    @MainActor
    struct RailStretchTests {
        let screen = NSRect(x: 0, y: 40, width: 1800, height: 1090)
        var rail: NSRect { NSRect(x: 300, y: 48, width: RailStretch.length(tickets: 4), height: 410) }

        @Test func testLengthsAndTicketsAgree() {
            for n in 1...12 {
                let whole = RailStretch.length(tickets: n)
                #expect(RailStretch.fits(whole) == n, "\(n) tickets fit in their own length")
                #expect(RailStretch.fits(whole + 200) == n, "part of the next one doesn't count")
                #expect(RailStretch.fits(whole - 15) == n, "it still shows with a little less room after it")
                if n > 1 { #expect(RailStretch.fits(whole - 25) == n - 1) }
            }
            #expect(RailStretch.fits(10) == 1, "always at least one")
            #expect(RailStretch.length(tickets: 0) == RailStretch.least)
        }

        @Test func testPullingTheRightEndKeepsTheLeftEndStill() {
            let longer = RailStretch.pulled(rail, end: .right, by: 200, screen: screen)
            #expect(longer.minX == rail.minX)
            #expect(longer.width == rail.width + 200)
            #expect(longer.height == rail.height)
            let shorter = RailStretch.pulled(rail, end: .right, by: -200, screen: screen)
            #expect(shorter.minX == rail.minX)
            #expect(shorter.width == rail.width - 200)
        }

        @Test func testPullingTheLeftEndKeepsTheRightEndStill() {
            let longer = RailStretch.pulled(rail, end: .left, by: -200, screen: screen)
            #expect(longer.maxX == rail.maxX)
            #expect(longer.width == rail.width + 200)
            let shorter = RailStretch.pulled(rail, end: .left, by: 200, screen: screen)
            #expect(shorter.maxX == rail.maxX)
            #expect(shorter.width == rail.width - 200)
        }

        @Test func testItStopsAtTheScreenAndAtOneTicket() {
            let right = RailStretch.pulled(rail, end: .right, by: 9000, screen: screen)
            #expect(right.maxX == screen.maxX)
            let left = RailStretch.pulled(rail, end: .left, by: -9000, screen: screen)
            #expect(left.minX == screen.minX)
            #expect(left.maxX == rail.maxX)
            let small = RailStretch.pulled(rail, end: .right, by: -9000, screen: screen)
            #expect(small.width == RailStretch.least)
            #expect(small.minX == rail.minX)
            let smallLeft = RailStretch.pulled(rail, end: .left, by: 9000, screen: screen)
            #expect(smallLeft.width == RailStretch.least)
            #expect(smallLeft.maxX == rail.maxX)
        }

        @Test func testARailHangingOffTheScreenIsNotYankedBack() {
            // You left it half off the right edge: pulling that end in works, and it never jumps.
            var off = rail
            off.origin.x = 1300
            let same = RailStretch.pulled(off, end: .right, by: 0, screen: screen)
            #expect(same == off)
            let further = RailStretch.pulled(off, end: .right, by: 50, screen: screen)
            #expect(further == off, "no further off than it was")
        }

        @Test func testItSettlesOnWholeTickets() {
            var f = rail
            f.size.width = RailStretch.length(tickets: 5) - 20
            let right = RailStretch.settled(f, end: .right, screen: screen)
            #expect(right.width == RailStretch.length(tickets: 5))
            #expect(right.minX == f.minX)
            f.size.width = RailStretch.length(tickets: 3) + 20
            let left = RailStretch.settled(f, end: .left, screen: screen)
            #expect(left.width == RailStretch.length(tickets: 3))
            #expect(left.maxX == f.maxX)
            // Let go halfway between and it stays exactly where you left it.
            f.size.width = RailStretch.length(tickets: 3) + 120
            #expect(RailStretch.settled(f, end: .right, screen: screen) == f)
        }

        @Test func testDoubleClickGoesWholeAndBack() {
            let whole = RailStretch.toggled(rail, usual: rail, screen: screen)
            #expect(whole.minX == screen.minX)
            #expect(whole.width == screen.width)
            #expect(whole.minY == rail.minY)
            var usual = rail
            usual.origin.y = 500
            let back = RailStretch.toggled(whole, usual: usual, screen: screen)
            #expect(back.width == rail.width)
            #expect(back.minX == rail.minX)
            #expect(back.minY == whole.minY, "it stays at the height you hung it")
        }

        @Test func testItFitsASmallerScreen() {
            var f = rail
            f.size.width = 3000
            let laptop = NSRect(x: 0, y: 40, width: 1280, height: 760)
            let cut = RailStretch.within(f, screen: laptop)
            #expect(cut.width == laptop.width)
            #expect(cut.minX == laptop.minX)
            #expect(RailStretch.within(rail, screen: screen) == rail)
        }

        @Test func testYourHandPullsTheWindowAndItRemembers() {
            _ = NSApplication.shared
            let s = DeskWindows.screen
            let from = NSRect(x: s.minX + 20, y: s.minY + 20, width: RailStretch.length(tickets: 1), height: 410)
            let w = NSWindow(contentRect: from, styleMask: [.borderless], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false
            let puller = RailPuller()
            puller.slides = false
            var kept: [NSRect] = []
            puller.remember = { kept.append($0) }
            var hand = NSPoint(x: 400, y: 10)
            puller.pointer = { hand }

            puller.pull(.right, window: w)
            #expect(puller.held == .right)
            #expect(w.frame == from, "picking it up moves nothing")
            hand.x += 130
            puller.pull(.right, window: w)
            #expect(w.frame.width == from.width + 130)
            #expect(w.frame.minX == from.minX)
            hand.x += 110
            puller.pull(.right, window: w)
            puller.letGo(window: w)
            // 240 is within reach of a whole second ticket (252 more), so it settles there.
            #expect(w.frame.width == RailStretch.length(tickets: 2))
            #expect(puller.held == nil)
            #expect(kept == [w.frame])

            // The left end, back to one ticket: the right end stays put.
            let right = w.frame.maxX
            puller.pull(.left, window: w)
            hand.x += 900
            puller.pull(.left, window: w)
            puller.letGo(window: w)
            #expect(w.frame.width == RailStretch.least)
            #expect(w.frame.maxX == right)
            #expect(kept.count == 2)

            puller.toggle(window: w)
            #expect(w.frame.width == s.width)
            #expect(w.frame.minX == s.minX)
            puller.nudge(.right, by: -1, window: w)
            #expect(RailStretch.fits(w.frame.width) == max(1, RailStretch.fits(s.width) - 1))
        }

        /// Double-click an end on your second screen, twice: the rail is back to its usual length, on that screen.
        @Test func testTheUsualRailIsOnTheScreenItsOn() {
            let second = NSRect(x: 1800, y: 40, width: 1440, height: 860)
            let usual = DeskWindows.railFrame(on: second)
            #expect(second.minX <= usual.minX && usual.maxX <= second.maxX)
            let whole = NSRect(x: second.minX, y: 300, width: second.width, height: 410)
            let back = RailStretch.toggled(whole, usual: usual, screen: second)
            #expect(back == NSRect(x: usual.minX, y: 300, width: usual.width, height: 410))
        }

        @Test func testTheUsualRailShowsWholeTickets() {
            let usual = DeskWindows.railFrame()
            let n = RailStretch.fits(usual.width)
            #expect(n >= 1 && n <= 5)
            #expect(DeskWindows.screen.width < RailStretch.length(tickets: 3) || usual.width == RailStretch.length(tickets: n))
        }
    }

    /// The Tasks page's rails: how many tickets on each, and what hangs where.
    @MainActor
    struct RailRowsTests {
        func ticket(_ n: Int) -> DeadlineGroup {
            var t = ManualTask(due: Date(timeIntervalSince1970: 1_800_000_000 + Double(n) * 3600))
            t.title = "Task \(n)"
            return DeadlineGroup(entries: [t.entry(stations: StationDef.defaults, at: t.due, id: t.id)])
        }

        @Test func testAWiderWindowFitsMoreOnEachRail() {
            let one = Space.page * 2 + TicketView.width
            #expect(RailRows.fit(width: one).per == 1)
            #expect(RailRows.fit(width: 100).per == 1, "always at least one")
            #expect(RailRows.fit(width: one + RailRows.gap + TicketView.width).per == 2)
            var last = 0
            for w in stride(from: 400, through: 3000, by: 50) {
                let width = CGFloat(w)
                let fit = RailRows.fit(width: width)
                #expect(fit.per >= last)
                last = fit.per
                // Whatever the width, they fit with their gaps, and leave the spike alone when there's room to.
                #expect(fit.gap >= RailRows.gap)
                let tickets = CGFloat(fit.per) * TicketView.width
                let used = tickets + CGFloat(fit.per - 1) * fit.gap
                #expect(used <= width - Space.page * 2 + 0.01)
                let least = tickets + CGFloat(fit.per - 1) * RailRows.gap
                let beside = width - Space.page * 2 - RailRows.spike
                if least <= beside { #expect(used <= beside + 0.01, "clear of the spike at \(w)") }
            }
        }

        @Test func testEveryTicketHangsOnceInOrder() {
            let due = (0..<11).map { ticket($0) }
            let anytime = (20..<23).map { ticket($0) }
            for per in 1...6 {
                let rows = RailRows.hung(due: due, anytime: anytime, per: per)
                #expect(rows.flatMap(\.tickets).map(\.id) == (due + anytime).map(\.id))
                #expect(rows.allSatisfy { $0.tickets.count <= per && !$0.tickets.isEmpty })
                #expect(rows.map(\.order) == Array(rows.indices))
                #expect(Set(rows.map(\.id)).count == rows.count)
                // Tasks with no date start a rail of their own, and only that one has a plate.
                let plates = rows.filter { $0.label != nil }
                #expect(plates.count == 1)
                #expect(plates.first?.tickets.first?.id == anytime.first?.id)
            }
            #expect(RailRows.hung(due: [], anytime: [], per: 3).isEmpty)
        }
    }
}

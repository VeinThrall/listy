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
                if n > 1 { #expect(RailStretch.fits(whole - 1) == n - 1) }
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

        @Test func testTheUsualRailShowsWholeTickets() {
            let usual = DeskWindows.railFrame()
            let n = RailStretch.fits(usual.width)
            #expect(n >= 1 && n <= 5)
            #expect(DeskWindows.screen.width < RailStretch.length(tickets: 3) || usual.width == RailStretch.length(tickets: n))
        }
    }
}

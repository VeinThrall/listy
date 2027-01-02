import Testing
@testable import Listy

// Paper on the desktop whose own screen is unplugged: it waits on another one, and goes home when its screen is back.
extension ListyUnitTests {
    struct PaperAwayTests {
        /// What one paper does each time the screens change.
        func steps(_ away: inout PaperAway, _ id: String, _ changes: [(home: Bool?, seen: Bool)]) -> [PaperAway.Step] {
            var out: [PaperAway.Step] = []
            for c in changes { out.append(away.step(id, home: c.home, seen: c.seen)) }
            return out
        }

        @Test func testItWaitsOnAnotherScreenAndGoesHomeOnce() {
            var away = PaperAway()
            // Unplugged: neither its place nor its window is on a screen. Then its window is on another one.
            let gone = steps(&away, "rail", [(true, true), (false, false), (false, true)])
            #expect(gone == [.stay, .borrow, .stay])
            let waits = away.isAway("rail")
            #expect(waits)
            // Plugged in again.
            let back = steps(&away, "rail", [(true, true), (true, true)])
            #expect(back == [.home, .stay])
            let still = away.isAway("rail")
            #expect(!still)
        }

        /// macOS moves a window by itself before Listy hears that a screen went, and may leave it half off the other one: it
        /// gets a free place there, once.
        @Test func testMovedByMacOSItStillGoesHome() {
            var away = PaperAway()
            let all = steps(&away, "note:a", [(true, true), (false, true), (false, true), (true, true)])
            #expect(all == [.stay, .borrow, .stay, .home])
        }

        /// Listy opened while the other screen wasn't there.
        @Test func testItGoesHomeToAScreenThatComesLater() {
            var away = PaperAway()
            away.opens("printer", home: false)
            away.opens("spike", home: true)
            let printer = steps(&away, "printer", [(true, true)]), spike = steps(&away, "spike", [(true, true)])
            #expect(printer == [.home])
            #expect(spike == [.stay])
        }

        @Test func testPaperWithNoPlaceOfItsOwnOnlyHasToBeSeen() {
            var away = PaperAway()
            away.opens("rail", home: nil)
            let all = steps(&away, "rail", [(nil, false), (nil, true)])
            #expect(all == [.borrow, .stay])
            let waits = away.isAway("rail")
            #expect(!waits, "there's nowhere to go back to")
        }

        /// Its place is there, but its window isn't.
        @Test func testALostWindowGoesToItsPlace() {
            var away = PaperAway()
            let all = steps(&away, "a", [(true, false)])
            #expect(all == [.home])
        }

        @Test func testEachPaperIsOnItsOwn() {
            var away = PaperAway()
            let a = steps(&away, "a", [(false, false)]), b = steps(&away, "b", [(true, true)])
            #expect(a == [.borrow])
            #expect(b == [.stay])
            let waits = away.ids
            #expect(waits == ["a"])
        }
    }
}

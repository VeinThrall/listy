import AppKit
import Combine
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The focus timer runs for an hour at a time, so it costs your Mac as little as it can: only its clock changes every
    /// second, its ring stands still in between, and the flame is moved by macOS.
    @MainActor
    struct TimerTests {
        /// What shows the clock is drawn again every second, and everything else about the timer only when something happens.
        @Test func testOnlyTheClockChangesEverySecond() {
            let timer = CookTimer(minutes: 25)
            var at = Date(timeIntervalSince1970: 1_800_000_000)
            timer.now = { at }
            timer.begin(key: "a", title: "Case study")
            defer { timer.putAway() }
            var all = 0, clock = 0
            let watching = [timer.objectWillChange.sink { all += 1 }, timer.seconds.objectWillChange.sink { clock += 1 }]
            for _ in 0..<5 {
                at += 1
                timer.tick()
            }
            #expect(timer.left == 25 * 60 - 5)
            #expect(clock == 5)
            #expect(all == 0)
            timer.addMinutes(5)
            #expect(timer.left == 30 * 60 - 5)
            #expect(all > 0, "longer now")
            all = 0
            at += 30 * 60
            timer.tick()
            #expect(timer.finished)
            #expect(timer.left == 0)
            #expect(all > 0, "the time is up")
            _ = watching
        }

        /// A second is a third of a point on a ring of fifty minutes.
        @Test func testTheRingOnlyGlidesWhereYouSeeIt() {
            #expect(CookDial.glides(60))
            #expect(CookDial.glides(10 * 60))
            #expect(!CookDial.glides(25 * 60))
            #expect(!CookDial.glides(50 * 60))
        }

        /// The flame that moves is as big as the symbol it stands in for, in the kitchen and in every room.
        @Test func testTheFlameIsAsBigAsItsSymbol() throws {
            _ = NSApplication.shared
            for look in RailLook.allCases {
                for size in [10.0, 11, 13] {
                    let symbol = NSHostingView(rootView: Image(systemName: "flame.fill").font(look.ticket.font(size, weight: .bold))).fittingSize
                    let view = FlameView(frame: NSRect(origin: .zero, size: symbol))
                    view.look = FlameView.Look(look.ticket, size)
                    view.layout()
                    let flame = view.flame
                    #expect(flame.contents != nil)
                    #expect(abs(flame.bounds.width - symbol.width) <= 2 && abs(flame.bounds.height - symbol.height) <= 2,
                            "\(look) at \(size): \(flame.bounds.size), its symbol \(symbol)")
                    #expect(abs(flame.position.x - symbol.width / 2) < 0.01)
                    #expect(abs(flame.position.y) <= 1, "it stands on its foot")
                }
            }
        }
    }
}

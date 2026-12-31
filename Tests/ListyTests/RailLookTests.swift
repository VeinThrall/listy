import AppKit
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The rail's looks have the same parts in the same places, so whatever hangs from them, stretches or swings never has to
    /// know which one it is.
    @MainActor
    struct RailLookTests {
        func size(_ part: AnyView, _ look: RailLook) -> CGSize {
            NSHostingView(rootView: part.environment(\.railLook, look)).fittingSize
        }

        @Test func testEveryPartIsAsBigAsTheSteelOne() {
            compare()
            // (The rooms' own pictures aren't there otherwise.)
            RoomTests.withPictures { compare() }
        }

        private func compare() {
            let parts: [(name: String, view: AnyView)] = [
                ("rail with brackets", AnyView(RailBar().frame(width: 400))),
                ("rail without", AnyView(RailBar(inset: 12, brackets: false).frame(width: 400))),
                ("clip", AnyView(RailClip())),
                ("what holds a ticket", AnyView(TicketClip(station: "exam"))),
                ("end", AnyView(RailEndCap(hot: false))),
                ("knob", AnyView(RailKnob(symbol: "plus", help: "New task", action: {}))),
                ("end of the cord", AnyView(CordEnd(hot: false)))
            ]
            for part in parts {
                let steel = size(part.view, .kitchen)
                #expect(steel.width > 0 && steel.height > 0)
                for look in RailLook.allCases {
                    let s = size(part.view, look)
                    // (The cloth button is a point bigger than the ball.)
                    #expect(abs(s.width - steel.width) <= 1 && abs(s.height - steel.height) <= 1, "\(part.name), \(look.title): \(s), not \(steel)")
                }
            }
        }

        @Test func testTheRailIsSteelUnlessYouPickAnother() {
            #expect(EnvironmentValues().railLook == .kitchen)
            #expect(Config().railLook == .kitchen)
        }

        /// What every other spike stands on is where the steel disc is, or the rod would hang in the air.
        @Test func testEverySpikeStandsOnTheSameSpot() {
            let steel = size(AnyView(SpikeBase()), .kitchen)
            for look in RailLook.allCases {
                #expect(size(AnyView(SpikeStand(look: look)), look) == steel, "\(look.title)")
            }
        }
    }
}

import AppKit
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

        @Test func testThreeLooksSaveAndLoad() throws {
            #expect(RailLook.allCases.count == 3)
            #expect(Set(RailLook.allCases.map(\.title)).count == 3)
            for look in RailLook.allCases {
                var c = Config()
                c.railLook = look
                let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
                #expect(back.railLook == look)
            }
            let odd = try JSONDecoder().decode(Config.self, from: Data("{\"railLook\":\"marble\"}".utf8))
            #expect(odd.railLook == .kitchen, "a look from a newer version falls back to steel")
        }
    }
}

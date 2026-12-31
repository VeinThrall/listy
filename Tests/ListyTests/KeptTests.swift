import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Paper and steel are drawn once and kept as pictures. The pictures look like the real thing, and there are never many.
    @MainActor
    struct KeptTests {
        /// A view on a grey wall, as numbers: red, green, blue and one more for every pixel.
        static func pixels<V: View>(_ v: V) throws -> [UInt8] {
            let r = ImageRenderer(content: v.environment(\.displayScale, 2).background(Color(hex: 0xB9B1A6)))
            r.scale = 2
            let p = try #require(r.cgImage)
            var bytes = [UInt8](repeating: 0, count: p.width * p.height * 4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let c = try #require(CGContext(data: &bytes, width: p.width, height: p.height, bitsPerComponent: 8, bytesPerRow: p.width * 4, space: space,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(p, in: CGRect(x: 0, y: 0, width: p.width, height: p.height))
            return bytes
        }

        /// How far apart two views are: on average, and the part of the pixels where you could see it.
        static func apart<A: View, B: View>(_ a: A, _ b: B) throws -> (average: Double, seen: Double) {
            let x = try pixels(a), y = try pixels(b)
            try #require(x.count == y.count && !x.isEmpty)
            var sum = 0, seen = 0
            for i in x.indices {
                let d = abs(Int(x[i]) - Int(y[i]))
                sum += d
                if d > 10 { seen += 1 }
            }
            return (Double(sum) / Double(x.count), Double(seen) / Double(x.count))
        }

        private func hung<V: View>(_ v: V, _ width: CGFloat, _ height: CGFloat) -> some View {
            v.frame(width: width, height: height).padding(44)
        }

        @Test(arguments: [CGFloat(200), 120, 330]) func testATicketsPaperLooksLikeTheReceipts(_ height: CGFloat) throws {
            for scheme in [ColorScheme.light, .dark] {
                let kept = hung(TicketPaper(seed: 3, wide: 236), 236, height).environment(\.colorScheme, scheme)
                let drawn = hung(ReceiptPaper(seed: 3), 236, height).environment(\.colorScheme, scheme)
                let d = try Self.apart(kept, drawn)
                print("kept paper \(height) \(scheme):", d)
                #expect(d.average < 0.8 && d.seen < 0.01, "\(d)")
            }
        }

        /// A picture of a paper that's a little wider or narrower is stretched, and that doesn't show.
        @Test func testPaperOfAnyWidth() throws {
            for width in [CGFloat(74), 131, 305, 418] {
                let d = try Self.apart(hung(TicketPaper(seed: 5), width, 160), hung(ReceiptPaper(seed: 5), width, 160))
                print("kept paper, \(width) wide:", d)
                // (Its teeth sit a little differently.)
                #expect(d.average < 1.2 && d.seen < 0.03, "\(width): \(d)")
                #expect(abs(PaperPicture.near(width) / width - 1) < 0.04, "\(width)")
            }
        }

        /// The same few sheets do for every ticket, and paper that isn't torn needs only one.
        @Test func testTicketsShareTheirPaper() {
            func paper(_ seed: Int, _ look: RailLook, _ light: RoomLight = .day, dark: Bool = false) -> PaperPicture {
                PaperPicture(seed: seed, width: 236, look: look, light: light, dark: dark, scale: 2)
            }
            #expect(Set((-500...500).map { paper($0, .kitchen) }).count == PaperPicture.tears)
            #expect(Set((-500...500).map { paper($0, .pastry) }).count == 1)
            #expect(paper(4, .board) == paper(4, .whites) && paper(4, .board) == paper(4, .kitchen))
            #expect(paper(4, .kitchen) != paper(4, .kitchen, dark: true))
            #expect(paper(4, .cafe) == paper(4, .cafe, dark: true), "a room's light says how dark it is")
            #expect(paper(4, .cafe) != paper(4, .cafe, .lamp))
            #expect(paper(4, .kitchen).image === paper(4 + PaperPicture.tears, .kitchen).image)
        }

        /// When there are more than it keeps, the ones that were used last stay.
        @Test func testOnlySoManyAreKept() throws {
            let kept = Kept()
            let dot = try #require(Easel.picture(CGSize(width: 1, height: 1), air: EdgeInsets(), scale: 1) { _ in })
            var drawn: [Int] = []
            func ask(_ i: Int) { _ = kept.picture(i) { drawn.append(i); return dot } }
            for i in 0..<Kept.most { ask(i) }
            ask(0)
            ask(Kept.most)
            #expect(kept.count == Kept.most)
            drawn = []
            ask(0)
            #expect(drawn.isEmpty, "it was used a moment ago")
            ask(1)
            #expect(drawn == [1])
        }

        /// The rail and its ball: as big as they were, and there at once.
        @Test func testSteel() throws {
            for scale in [CGFloat(1), 2] {
                let ball = try #require(SteelPicture.ball(scale))
                #expect(CGFloat(ball.width) == (RailBall.size + SteelPicture.ballAir * 2) * scale)
                for brackets in [true, false] {
                    let rail = try #require(SteelPicture.rail(brackets: brackets, scale))
                    #expect(CGFloat(rail.height) == ((brackets ? SteelRail.plate : SteelRail.height) + SteelPicture.railAir.top + SteelPicture.railAir.bottom) * scale)
                }
            }
        }

        /// The chips over the rail count the tickets of each station.
        @Test func testEachStationCountsItsOwn() {
            func task(_ i: Int, _ title: String) -> DeadlineGroup {
                DeadlineGroup(entries: [SourceEntry(id: "manual:\(i)", source: .manual, title: title, start: Date(timeIntervalSince1970: 1_800_000_000))])
            }
            let list = StationDef.defaults
            let open = [task(1, "Quiz 4"), task(2, "Quiz 5"), task(3, "Read chapter two"), task(4, "Final exam")]
            let counts = StationBar.counts(open, list)
            #expect(counts.values.reduce(0, +) == open.count)
            for st in list { #expect(counts[st.id] ?? 0 == open.filter { Rail.station($0, list).id == st.id }.count, "\(st.name)") }
        }
    }
}

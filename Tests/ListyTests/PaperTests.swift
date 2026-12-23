import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// What happens to paper when you're finished with it, and how its edges are drawn.
    @MainActor
    struct PaperTests {
        let note = CGSize(width: 206, height: 206)

        func area(_ p: [CGPoint]) -> Double {
            var sum: Double = 0
            for i in p.indices {
                let a = p[i], b = p[(i + 1) % p.count]
                sum += Double(a.x * b.y - b.x * a.y)
            }
            return abs(sum) / 2
        }

        // MARK: Scrunched up

        @Test func testItStartsAsTheWholeSheet() {
            let mesh = CrumpleMesh(size: note, progress: 0, seed: 41)
            #expect(mesh.outline.count == CrumpleMesh.rings[0])
            #expect(abs(area(mesh.outline) - 206 * 206) < 1)
            #expect(mesh.outline.contains(CGPoint(x: 0, y: 0)) && mesh.outline.contains(CGPoint(x: 206, y: 206)))
            #expect(mesh.faces.allSatisfy { CrumpleMesh.shade($0) == 0 }, "flat paper has no folds to shade")
        }

        @Test func testItGetsSmallerAllTheWayToABall() {
            for size in [note, CGSize(width: 186, height: 420), CGSize(width: 158, height: 132)] {
                for seed in [3, 977, 120_345] {
                    var last = Double.infinity
                    for step in 0...20 {
                        let now = area(CrumpleMesh(size: size, progress: CGFloat(step) / 20, seed: seed).outline)
                        #expect(now <= last + 0.5, "never bigger again (step \(step))")
                        last = now
                    }
                    let ball = CrumpleMesh(size: size, progress: 1, seed: seed)
                    let reach = min(size.width, size.height) * 0.17
                    let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                    #expect(ball.outline.allSatisfy { hypot($0.x - middle.x, $0.y - middle.y) <= reach })
                }
            }
        }

        @Test func testTheSamePaperFoldsTheSameWay() {
            let a = CrumpleMesh(size: note, progress: 0.4, seed: 12), b = CrumpleMesh(size: note, progress: 0.4, seed: 12)
            let c = CrumpleMesh(size: note, progress: 0.4, seed: 13)
            #expect(a.rings == b.rings && a.middle == b.middle)
            #expect(a.rings != c.rings)
            #expect(a.faces.count == 70)
        }

        /// Light comes from the top left: a fold that faces it is bright, and one that faces away is dark.
        @Test func testFoldsCatchTheLight() {
            func face(_ tilt: CGFloat) -> [CrumpleMesh.Fold] {
                [.init(x: 0, y: 0, z: 0), .init(x: 10, y: 0, z: tilt), .init(x: 0, y: 10, z: tilt)]
            }
            #expect(CrumpleMesh.shade(face(0)) == 0)
            #expect(CrumpleMesh.shade(face(4)) > 0, "it rises to the bottom right, so it faces the lamp")
            #expect(CrumpleMesh.shade(face(-4)) < 0)
            let shades = Set(CrumpleMesh(size: note, progress: 0.4, seed: 12).faces.map(CrumpleMesh.shade))
            #expect(shades.count > 4, "some of each")
            #expect(shades.isSubset(of: Set(CrumpleMesh.shades + [0])))
        }

        // MARK: Onto the spike

        @Test func testItLeavesFromWhereItWasAndLandsOnTheSpike() {
            let a = NSPoint(x: 40, y: 700), b = NSPoint(x: 1500, y: 90)
            #expect(PaperCarrier.path(from: a, to: b, arc: 80, part: 0) == a)
            #expect(PaperCarrier.path(from: a, to: b, arc: 80, part: 1) == b)
            #expect(PaperCarrier.path(from: a, to: b, arc: 80, part: 7) == b, "it never goes past")
            // Off gently, then faster and faster.
            let early = PaperCarrier.path(from: a, to: b, arc: 0, part: 0.25).x - a.x
            let late = b.x - PaperCarrier.path(from: a, to: b, arc: 0, part: 0.75).x
            #expect(early < late)
            // Up over an arc on the way.
            #expect(PaperCarrier.path(from: a, to: b, arc: 80, part: 0.4).y > PaperCarrier.path(from: a, to: b, arc: 0, part: 0.4).y + 60)
        }

        @Test func testTheTripIsQuickFromAnywhere() {
            for far in [0, 90, 400, 1200, 4000] as [CGFloat] {
                let trip = SpikeTrip.flight(far)
                #expect(trip.seconds <= 0.64)
                #expect(trip.seconds >= Skewered.seconds, "time to tip flat before it lands")
                #expect(trip.arc >= 0 && trip.arc <= 90)
            }
            #expect(SpikeTrip.flight(120).arc == 0, "a short drop goes straight there")
        }

        @Test func testTheSpikeStandsInsideItsPicture() {
            #expect(SpikeView.tipY > 0 && SpikeView.tipY < SpikeView.baseY)
            #expect(SpikeView.baseY < SpikeView.size.height)
            #expect(SpikeView.rodX - SpikeView.slip.width / 2 >= 0)
            #expect(SpikeView.rodX + SpikeView.slip.width / 2 <= SpikeView.size.width)
        }

        /// The spike turns see-through for a ticket behind it, and only where its papers hide it.
        @Test func testTheSpikeStandsAsideForTheTicketBehindIt() {
            let page = CGSize(width: 960, height: 620)
            let papers = SpikeAside.papers(on: page)
            #expect(CGRect(origin: .zero, size: page).contains(papers))
            let aside = SpikeAside()
            aside.page = page
            aside.point(.active(CGPoint(x: papers.midX, y: papers.midY)))
            #expect(aside.on)
            aside.point(.active(CGPoint(x: papers.minX - 40, y: papers.midY)))
            #expect(!aside.on, "beside it")
            aside.point(.active(CGPoint(x: papers.midX, y: papers.minY - 20)))
            #expect(!aside.on, "only the rod is there")
            aside.point(.active(CGPoint(x: papers.midX, y: papers.midY)))
            aside.point(.ended)
            #expect(!aside.on, "you left the ticket")
        }

        // MARK: Edges

        @Test func testANotesEdgeStaysWithThePaperWhenItBends() {
            let r = CGRect(origin: .zero, size: note)
            let flat = PostItShape().path(in: r).boundingRect
            #expect(abs(flat.width - 206) < 1 && abs(flat.height - 206) < 3)
            // Bent by nothing at all, it's the same note.
            let still = PostItShape(bend: PaperBend(size: note, grip: CGPoint(x: 20, y: 20))).path(in: r).boundingRect
            #expect(still == flat)
            let bend = PaperBend(size: note, grip: CGPoint(x: 103, y: 0), lean: 10, curl: 14)
            let bent = PostItShape(bend: bend).path(in: r).boundingRect
            #expect(bent.minX < flat.minX - 20, "held at the top and leaning clockwise, the bottom swings left")
        }

        @Test func testADesignedNoteBendsTheSameWay() {
            let r = CGRect(x: 0, y: 0, width: 240, height: 200)
            for corner in [0, 6, 28, 400] as [CGFloat] {
                let flat = NoteOutline(corner: corner).path(in: r).boundingRect
                #expect(abs(flat.width - 240) < 0.5 && abs(flat.height - 200) < 0.5)
                let sheet = CGSize(width: 268, height: 228)
                let bend = PaperBend(size: sheet, grip: CGPoint(x: 134, y: 14), lean: 0.02, curl: 0)
                let bent = NoteOutline(corner: corner, bend: bend, origin: CGPoint(x: 14, y: 14)).path(in: r).boundingRect
                #expect(abs(bent.width - 240) < 1 && abs(bent.height - 200) < 1, "hardly bent, it hardly changes")
            }
            // Ruled lines bend with the paper under them.
            let bend = PaperBend(size: CGSize(width: 268, height: 228), grip: CGPoint(x: 134, y: 14), lean: 8, curl: 10)
            let straight = PaperPattern(pattern: .lines).path(in: r).boundingRect
            let curved = PaperPattern(pattern: .lines, bend: bend, origin: CGPoint(x: 14, y: 14)).path(in: r).boundingRect
            #expect(curved.minX < straight.minX - 5)
        }

        // MARK: Printing

        @Test func testThePaperFeedsInTimeWithTheRecording() {
            let beats = PrinterLayout.beats
            #expect(zip(beats, beats.dropFirst()).allSatisfy { $0 < $1 })
            #expect(beats.allSatisfy { $0 < PrinterLayout.lastFeed })
            #expect(PrinterLayout.fed(after: 0) == 0)
            var last: CGFloat = 0
            for i in 1...beats.count {
                #expect(PrinterLayout.fed(after: i) > last)
                last = PrinterLayout.fed(after: i)
            }
            #expect(last < 1, "the last feed brings out the rest")
            #expect(PrinterLayout.lastFeed + PrinterLayout.lastFeedTime < 2.2)
        }

        // MARK: On the Tasks page

        @Test func testADoneTicketFliesToThePoint() {
            // A ticket near the top left of an 800 by 600 page, seen from the ticket.
            let size = CGSize(width: 236, height: 150)
            let page = CGRect(x: -40, y: -60, width: 800, height: 600)
            let point = CGSize(width: 118, height: 262)
            func pose(_ t: CGFloat) -> SpikeFlight.Pose { SpikeFlight.pose(t, size: size, page: page, point: point, hop: 54) }
            #expect(pose(0) == SpikeFlight.Pose(), "still on the rail")
            let end = pose(1)
            #expect(end.fade < 0.001)
            #expect(abs(size.width / 2 + end.move.width - (page.maxX - point.width)) < 0.5, "over the rod")
            #expect(end.move.height > page.maxY - point.height, "and a little way down it")
            var last = pose(0)
            for i in 1...100 {
                let p = pose(CGFloat(i) / 100)
                #expect(hypot(p.move.width - last.move.width, p.move.height - last.move.height) < 16, "it never jumps")
                #expect(p.scale <= last.scale)
                if p.fade < 1 { #expect(p.move.width > end.move.width * 0.94, "it's there before it goes") }
                last = p
            }
            #expect(SpikeFlight.lands < SpikeFlight.seconds)
        }

        @Test func testTicketsCloseUpAndMakeRoom() {
            let moves = RailMoves()
            let all = ["a", "b", "c", "d", "e", "f", "g"]
            let less = all.filter { $0 != "c" }
            moves.look(at: all, station: "All")
            #expect(moves.way == 0, "nothing has moved yet")
            moves.look(at: less, station: "All")
            #expect(moves.way == 1)
            moves.look(at: less, station: "All")
            #expect(moves.way == 1, "drawn again while they're moving")
            moves.look(at: all, station: "All")
            #expect(moves.way == -1, "one came back")
            moves.look(at: ["a", "b"], station: "Quiz")
            #expect(moves.way == 0, "another station isn't tickets moving up")
            moves.look(at: ["a"], station: "Quiz")
            #expect(moves.way == 1)
        }

        /// Paper lying flat is its full height, and it's never turned inside out on its way down.
        @Test func testPaperTipsWithoutA3DTurn() {
            #expect(Tipped.height(0) == 1)
            #expect(abs(Tipped.height(60) - 0.5) < 0.0001)
            #expect(Tipped.height(74) > 0.2)
        }

        // MARK: Textures

        @Test func testEveryTextureIsMade() {
            for (name, picture) in [("steel", Grain.steel), ("plastic", Grain.plastic)] {
                #expect(picture != nil, "\(name)")
            }
        }

        /// Tickets and receipts are clean white, and a station's highlighter is bright, never a muddy brown.
        @Test func testPaperIsClean() {
            func dimmest(_ c: UInt32) -> UInt32 { min((c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF) }
            func brightest(_ c: UInt32) -> UInt32 { max((c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF) }
            let light = ReceiptPaper.tones(dark: false), dark = ReceiptPaper.tones(dark: true)
            #expect(light.top == 0xFFFFFF && dimmest(light.bottom) >= 0xF5)
            #expect(dimmest(dark.bottom) >= 0xE5)
            for s in StationDef.defaults {
                let marker = StationColor.marker(s.color)
                #expect(brightest(marker) >= 0xF8 && dimmest(marker) >= 0xA8, "\(s.name)")
            }
        }
    }
}

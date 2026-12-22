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
            #expect(mesh.outer.count == CrumpleMesh.around)
            #expect(abs(area(mesh.outer) - 206 * 206) < 1)
            #expect(mesh.outer.contains(CGPoint(x: 0, y: 0)) && mesh.outer.contains(CGPoint(x: 206, y: 206)))
        }

        @Test func testItGetsSmallerAllTheWayToABall() {
            for size in [note, CGSize(width: 186, height: 420), CGSize(width: 158, height: 132)] {
                for seed in [3, 977, 120_345] {
                    var last = Double.infinity
                    for step in 0...20 {
                        let now = area(CrumpleMesh(size: size, progress: CGFloat(step) / 20, seed: seed).outer)
                        #expect(now <= last + 0.5, "never bigger again (step \(step))")
                        last = now
                    }
                    let ball = CrumpleMesh(size: size, progress: 1, seed: seed)
                    let reach = min(size.width, size.height) * 0.13 * 1.2
                    let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                    #expect(ball.outer.allSatisfy { hypot($0.x - middle.x, $0.y - middle.y) <= reach })
                    #expect(ball.inner.allSatisfy { hypot($0.x - middle.x, $0.y - middle.y) <= reach })
                }
            }
        }

        @Test func testTheSamePaperCreasesTheSameWay() {
            let a = CrumpleMesh(size: note, progress: 0.4, seed: 12), b = CrumpleMesh(size: note, progress: 0.4, seed: 12)
            let c = CrumpleMesh(size: note, progress: 0.4, seed: 13)
            #expect(a.outer == b.outer && a.inner == b.inner)
            #expect(a.outer != c.outer)
            #expect(a.faces.count == CrumpleMesh.around * 2)
            // The faces are turned every which way: some catch the light, some don't.
            let shades = Set((0..<a.faces.count).compactMap { CrumpleMesh.shade(face: $0, seed: 12) })
            #expect(shades == [0, 1, 2, 3])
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
                #expect(trip.seconds >= 0.3 && trip.seconds <= 0.62)
                #expect(trip.arc >= 0 && trip.arc <= 90)
                #expect(trip.seconds > Skewered.seconds - 0.05, "time to tip flat before it lands")
            }
            #expect(SpikeTrip.flight(120).arc == 0, "a short drop goes straight there")
        }

        @Test func testTheSpikeStandsInsideItsPicture() {
            #expect(SpikeView.tipY > 0 && SpikeView.tipY < SpikeView.baseY)
            #expect(SpikeView.baseY < SpikeView.size.height)
            #expect(SpikeView.rodX - SpikeView.slip.width / 2 >= 0)
            #expect(SpikeView.rodX + SpikeView.slip.width / 2 <= SpikeView.size.width)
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

        // MARK: Textures

        @Test func testEveryTextureIsMadeAndRepeats() {
            for (name, picture) in [("paper", Grain.tile), ("steel", Grain.steel), ("plastic", Grain.plastic)] {
                #expect(picture != nil, "\(name)")
            }
            #expect(Grain.tile?.width == 384 && Grain.tile?.height == 384, "192 points at two pixels a point: how far a bent sheet reaches past its edges")
        }
    }
}

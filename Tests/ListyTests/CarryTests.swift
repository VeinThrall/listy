import AppKit
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Paper in your hand: how it bends, how it swings, and that it's never cut off at its window's edge.
    @MainActor
    struct CarryTests {
        /// A one-line receipt up to a full one.
        let receipts: [CGSize] = [240, 300, 370, 440, 510].map { CGSize(width: 186, height: $0) }
        let grips: [CGPoint] = [CGPoint(x: 0.05, y: 0.03), CGPoint(x: 0.5, y: 0.04), CGPoint(x: 0.95, y: 0.05), CGPoint(x: 0.5, y: 0.5),
                                CGPoint(x: 0.04, y: 0.55), CGPoint(x: 0.96, y: 0.6), CGPoint(x: 0.1, y: 0.97), CGPoint(x: 0.9, y: 0.96)]

        func grip(_ g: CGPoint, on size: CGSize) -> CGPoint { CGPoint(x: g.x * size.width, y: g.y * size.height) }

        func distance(_ a: CGPoint, _ b: CGPoint) -> Double { Double(hypot(a.x - b.x, a.y - b.y)) }

        // MARK: Bending

        @Test func testAFlatSheetIsWhereItWas() {
            let b = PaperBend(size: CGSize(width: 186, height: 400), grip: CGPoint(x: 90, y: 40))
            #expect(b.isFlat)
            for p in [CGPoint(x: 0, y: 0), CGPoint(x: 186, y: 400), CGPoint(x: 50, y: 210)] {
                #expect(distance(b.point(x: p.x, y: p.y), p) < 0.0001)
            }
            #expect(b.angle(y: 300) == 0)
        }

        @Test func testThePointYouHoldNeverMoves() {
            for size in receipts {
                for g in grips {
                    let at = grip(g, on: size)
                    let b = PaperBend(size: size, grip: at, lean: 12, curl: -16)
                    #expect(distance(b.point(x: at.x, y: at.y), at) < 0.0001)
                }
            }
        }

        /// Paper bends; it doesn't stretch.
        @Test func testBendingKeepsItsLength() {
            for size in receipts {
                let b = PaperBend(size: size, grip: CGPoint(x: size.width / 2, y: 30), lean: 10, curl: 17)
                var length: Double = 0
                var last = b.point(x: b.grip.x, y: 0)
                for i in 1...200 {
                    let next = b.point(x: b.grip.x, y: size.height * CGFloat(i) / 200)
                    length += distance(last, next)
                    last = next
                }
                #expect(abs(length - Double(size.height)) < 0.5)
                let top = b.point(x: 0, y: 0), corner = b.point(x: size.width, y: 0)
                #expect(abs(distance(top, corner) - Double(size.width)) < 0.001, "as wide as ever")
            }
        }

        @Test func testPrintTurnsWithThePaper() {
            let b = PaperBend(size: CGSize(width: 186, height: 400), grip: CGPoint(x: 93, y: 0), lean: 5, curl: 10)
            #expect(abs(b.angle(y: 0) - 5 * .pi / 180) < 0.000001)
            #expect(abs(b.angle(y: 400) - 15 * .pi / 180) < 0.000001)
        }

        // MARK: Swinging

        /// The hand's speed at a moment: a fast throw, a dead stop, back again, then a shake.
        func hand(_ t: Double, _ kind: Int) -> CGVector {
            switch kind {
            case 0: return CGVector(dx: t < 0.3 ? 2600 : 0, dy: t < 0.3 ? 900 : 0)
            case 1: return CGVector(dx: CGFloat(1800 * sin(t * 15)), dy: CGFloat(700 * cos(t * 11)))
            case 2: return CGVector(dx: Int(t * 6) % 2 == 0 ? 5000 : -5000, dy: 0)
            default: return CGVector(dx: CGFloat(900 * sin(t * 4)), dy: CGFloat(2500 * sin(t * 9)))
            }
        }

        /// The bug this replaced: a receipt swinging past the edge of its window, where it was cut off.
        @Test func testAReceiptIsNeverCutOffHoweverYouThrowIt() {
            var cut: [String] = []
            for size in receipts {
                let room = PrinterWindows.room(for: size)
                for g in grips {
                    for tilt in [-4.0, 0, 4] {
                        for kind in 0..<4 {
                            var s = PaperSwing(size: size, grip: grip(g, on: size))
                            s.limit(room: room, tilt: tilt, keep: 26)
                            s.jolt(lean: -140, curl: 170)
                            var inside = true
                            for frame in 0..<180 {
                                let t = Double(frame) / 60
                                s.step(1.0 / 60, hand: hand(t, kind), held: t < 2.2)
                                if !s.bend.fits(room: room, tilt: tilt, keep: 20) { inside = false }
                            }
                            if !inside { cut.append("\(size.height) \(g) \(tilt) \(kind)") }
                        }
                    }
                }
            }
            #expect(cut.isEmpty, "\(cut.prefix(5))")
        }

        @Test func testANoteIsNeverCutOff() {
            var cut: [String] = []
            for g in grips {
                for tilt in [-3.2, 3.4] {
                    for kind in 0..<4 {
                        var s = PaperSwing(size: DeskWindows.notePaper, grip: grip(g, on: DeskWindows.notePaper),
                                           maxLean: PaperSwing.noteLean, maxCurl: PaperSwing.noteCurl)
                        s.limit(room: DeskWindows.noteRoom, tilt: tilt, keep: 20)
                        #expect(s.maxLean == PaperSwing.noteLean && s.maxCurl == PaperSwing.noteCurl, "its window lets it swing all the way")
                        // The tape gives as it's picked up, and it's let go after a second and a half.
                        s.jolt(lean: -140 * PaperCarrier.glue, curl: 170 * PaperCarrier.glue)
                        for frame in 0..<180 {
                            if frame == 90 {
                                s.regrip(CGPoint(x: DeskWindows.notePaper.width / 2, y: 2))
                                s.limit(room: DeskWindows.noteRoom, tilt: tilt, keep: 20)
                            }
                            s.step(1.0 / 60, hand: hand(Double(frame) / 60, kind), held: frame < 90)
                            if !s.bend.fits(room: DeskWindows.noteRoom, tilt: tilt, keep: 15) { cut.append("\(g) \(tilt) \(kind)") }
                        }
                    }
                }
            }
            #expect(cut.isEmpty, "\(cut.prefix(5))")
        }

        @Test func testItTrailsBehindYourHand() {
            let size = CGSize(width: 186, height: 400)
            var right = PaperSwing(size: size, grip: CGPoint(x: 93, y: 20))
            for _ in 0..<12 { right.step(1.0 / 60, hand: CGVector(dx: 900, dy: 0), held: true) }
            #expect(right.lean > 1, "moving right, the bottom swings left")
            let bottom = right.bend.point(x: 93, y: 400)
            #expect(bottom.x < 93 - 5)
            var left = PaperSwing(size: size, grip: CGPoint(x: 93, y: 20))
            for _ in 0..<12 { left.step(1.0 / 60, hand: CGVector(dx: -900, dy: 0), held: true) }
            #expect(abs(left.lean + right.lean) < 0.0001, "the same the other way")
        }

        /// The old one stayed tilted while you held it still.
        @Test func testHeldStillItHangsStraight() {
            var s = PaperSwing(size: CGSize(width: 186, height: 400), grip: CGPoint(x: 93, y: 20))
            for _ in 0..<20 { s.step(1.0 / 60, hand: CGVector(dx: 1500, dy: 0), held: true) }
            #expect(!s.isSettled)
            for _ in 0..<200 { s.step(1.0 / 60, hand: .zero, held: true) }
            #expect(s.isSettled)
            #expect(abs(s.lean) < 0.04)
        }

        @Test func testLetGoItSettlesSoon() {
            var s = PaperSwing(size: CGSize(width: 186, height: 400), grip: CGPoint(x: 20, y: 380))
            for _ in 0..<20 { s.step(1.0 / 60, hand: CGVector(dx: -4000, dy: 2000), held: true) }
            var frames = 0
            while !s.isSettled && frames < 600 {
                s.step(1.0 / 60, hand: .zero, held: false)
                frames += 1
            }
            #expect(frames < 180, "settled within three seconds")
        }

        /// The same motion looks the same on a 60 Hz and a 120 Hz screen.
        @Test func testItMovesTheSameAtAnyRefreshRate() {
            func run(_ hz: Int) -> Double {
                var s = PaperSwing(size: CGSize(width: 186, height: 400), grip: CGPoint(x: 93, y: 20))
                for i in 0..<hz / 2 { s.step(1 / Double(hz), hand: CGVector(dx: Double(i) / Double(hz) < 0.25 ? 1000 : 0, dy: 0), held: true) }
                return s.lean
            }
            #expect(abs(run(60) - run(120)) < 0.6)
        }

        @Test func testALongPauseBetweenFramesIsHarmless() {
            var s = PaperSwing(size: CGSize(width: 186, height: 400), grip: CGPoint(x: 93, y: 20))
            s.step(30, hand: CGVector(dx: 90_000, dy: 0), held: true)
            #expect(s.lean.isFinite)
            #expect(abs(s.lean) <= s.maxLean)
            #expect(abs(s.curl) <= s.maxCurl)
        }

        // MARK: Carrying

        @Test func testTheGripIsWhereYouPressedEvenOnACrookedSheet() {
            let c = PaperCarrier(paper: CGSize(width: 200, height: 300), room: CGSize(width: 100, height: 60))
            #expect(distance(c.paperPoint(CGPoint(x: 100, y: 60)), .zero) < 0.0001)
            #expect(c.paperPoint(CGPoint(x: 5000, y: -5000)) == CGPoint(x: 200, y: 0), "never outside the paper")
            c.tilt = 90
            // Turned a quarter clockwise about its middle, the sheet's top edge is on the right.
            let p = c.paperPoint(CGPoint(x: 100 + 100 + 149, y: 60 + 150))
            #expect(abs(p.x - 100) < 0.001)
            #expect(p.y < 2)
        }

        // MARK: Tape

        /// Pressed on, lifting under the pointer, off, and springing past; pulled about in every direction.
        let tapes: [TapeSheet] = {
            var all: [TapeSheet] = []
            for lift in [-0.3, 0, 0.1, TapeSpot.hover, 0.6, TapeSpot.held, 1.3] as [CGFloat] {
                for pull in [CGSize.zero, CGSize(width: -9, height: -3), CGSize(width: 4, height: 11), CGSize(width: 0, height: -12)] {
                    for way in TapeWay.allCases { all.append(TapeSheet(lift: lift, pull: pull, way: way)) }
                }
            }
            return all
        }()

        @Test func testThePartOnTheNoteNeverMoves() {
            for tape in tapes {
                for u in [0, 0.13, 0.5, 0.8, 1] as [CGFloat] {
                    for y in [tape.edge, 13, 19, TapeSheet.size.height] as [CGFloat] {
                        #expect(tape.point(u: u, y: y) == CGPoint(x: TapeSheet.size.width * u, y: y), "\(tape)")
                    }
                }
            }
        }

        /// From pressed on to carried around, there's never a moment without tape on the note.
        @Test func testTheTapeStaysOnTheNote() {
            let r = CGRect(origin: .zero, size: TapeSheet.size)
            for tape in tapes {
                let whole = TapeOutline(sheet: tape).path(in: r)
                #expect(whole.contains(CGPoint(x: 39, y: 18)), "\(tape)")
                #expect(abs(whole.boundingRect.maxY - TapeSheet.size.height) < 0.01)
                #expect(whole.boundingRect.width >= TapeSheet.size.width)
                let loose = TapeOutline(sheet: tape, looseOnly: true).path(in: r)
                #expect(!loose.isEmpty)
                #expect(!loose.contains(CGPoint(x: 39, y: 18)), "that part isn't loose")
            }
        }

        /// The way it comes unless you choose otherwise: paper and tape are one piece, so no part of the tape ever moves
        /// on the note, however you pull.
        @Test func testLiftedTogetherTheTapeNeverPeels() {
            #expect(TapeSheet().way == .together)
            for tape in tapes where tape.way == .together {
                #expect(tape.isFlat)
                #expect(tape.top == 0)
                for u in [0, 0.3, 0.5, 1] as [CGFloat] {
                    for y in [0, 4, 11, 20] as [CGFloat] {
                        #expect(tape.point(u: u, y: y) == CGPoint(x: TapeSheet.size.width * u, y: y), "\(tape)")
                    }
                }
            }
            #expect(!TapeWay.together.peels)
            #expect(TapeWay.together.hover == 0, "nor under your pointer")
        }

        /// Peeled, one end comes up first and the other one last, and the left is the right in a mirror.
        @Test func testItPeelsFromTheEndYouChose() {
            for way in [TapeWay.right, .left] {
                let first: CGFloat = way == .right ? 1 : 0, last: CGFloat = 1 - first
                let flat = TapeSheet(way: way)
                #expect(flat.isFlat)
                #expect(flat.top == 0)
                #expect(flat.strain == 0)
                let hover = TapeSheet(lift: TapeSpot.hover, way: way)
                #expect(hover.point(u: first, y: 0).y > 1, "its end is up")
                #expect(hover.point(u: last, y: 0).y == 0, "the other one is still on the wall")
                var before: CGFloat = 0
                for step in 1...10 {
                    let tape = TapeSheet(lift: CGFloat(step) / 10, way: way)
                    #expect(!tape.isFlat)
                    let one = tape.point(u: first, y: 0).y, middle = tape.point(u: 0.5, y: 0).y, other = tape.point(u: last, y: 0).y
                    #expect(one > middle || middle == 0)
                    #expect(one > other)
                    #expect(one >= before, "it never goes back down")
                    #expect(one < tape.edge, "and still stands up from the note")
                    before = one
                }
                let held = TapeSheet(lift: TapeSpot.held, way: way)
                #expect(held.top > 1, "in your hand, all of it is off")
            }
            for lift in [0.2, 0.5, 0.8, 1] as [CGFloat] {
                let right = TapeSheet(lift: lift, way: .right), left = TapeSheet(lift: lift, way: .left)
                for u in [0, 0.2, 0.5, 0.9] as [CGFloat] {
                    let a = right.point(u: u, y: 0), b = left.point(u: 1 - u, y: 0)
                    #expect(distance(a, CGPoint(x: TapeSheet.size.width - b.x, y: b.y)) < 0.0001)
                }
            }
        }

        /// While you start to peel, the end still on the wall stays exactly where it was and the tape goes tight.
        @Test func testTheWallKeepsItsEnd() {
            for moved in [CGSize(width: 2, height: 10), CGSize(width: -9, height: 3), CGSize(width: 5, height: -8)] {
                for way in [TapeWay.right, .left] {
                    let tape = TapeSheet(pull: CGSize(width: -moved.width, height: -moved.height), way: way)
                    let first: CGFloat = way == .right ? 1 : 0, last: CGFloat = 1 - first
                    let end = tape.point(u: last, y: 0)
                    let onTheWall = CGPoint(x: end.x + moved.width, y: end.y + moved.height)
                    #expect(distance(onTheWall, CGPoint(x: TapeSheet.size.width * last, y: 0)) < 0.0001)
                    #expect(tape.off(at: first) > 0.5, "the end you peel is already up")
                    #expect(tape.strain > 0.5 && tape.strain < 1)
                }
            }
            #expect(TapeSheet(pull: CGSize(width: 0, height: TapeSpot.reach * 3)).strain == 1, "as tight as it gets")
        }

        @Test func testItHoldsOnUntilYouReachFarEnough() {
            let reach = TapeSpot.reach
            #expect(PaperCarrier.clings(after: .zero))
            #expect(PaperCarrier.clings(after: CGVector(dx: reach - 0.5, dy: 0)))
            #expect(PaperCarrier.clings(after: CGVector(dx: 0, dy: 0.5 - reach)))
            #expect(!PaperCarrier.clings(after: CGVector(dx: reach, dy: 0)))
            #expect(!PaperCarrier.clings(after: CGVector(dx: 0, dy: -reach)))
            #expect(!PaperCarrier.clings(after: CGVector(dx: reach * 0.75, dy: reach * 0.75)), "whichever way you pull")
        }

        /// A pretend hand, and how often the wall has let go.
        final class Hand {
            var at = NSPoint(x: 500, y: 500)
            var freed = 0
        }

        /// Waits a moment for something to come true. (The paper moves once per screen refresh.)
        func soon(_ done: () -> Bool) async -> Bool {
            for _ in 0..<300 {
                if done() { return true }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            return done()
        }

        @Test func testTheTapeClingsAndThenComesAlong() async {
            _ = NSApplication.shared
            let hand = Hand()
            let c = PaperCarrier(paper: BoardLayout.note, room: CGSize(width: 110, height: 110))
            c.pointer = { hand.at }
            c.grab(grip: CGPoint(x: 80, y: 10), jolt: PaperCarrier.glue) { hand.freed += 1 }
            #expect(c.held)
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                #expect(hand.freed == 1, "with Reduce Motion on it's simply off")
                c.stop()
                return
            }
            #expect(c.cling == .zero)
            #expect(hand.freed == 0)
            hand.at = NSPoint(x: 506, y: 493)
            let clings = await soon { c.cling != .zero }
            #expect(clings)
            #expect(c.cling == CGVector(dx: 6, dy: 7), "to the right, and down")
            #expect(hand.freed == 0, "it's still on the wall")
            hand.at = NSPoint(x: 520, y: 480)
            let free = await soon { hand.freed > 0 }
            #expect(free)
            #expect(c.cling == .zero, "all at once")
            #expect(c.held)
            hand.at = NSPoint(x: 700, y: 300)
            let swings = await soon { !c.bend.isFlat }
            #expect(swings, "the note springs as it comes off")
            c.letGo()
            #expect(hand.freed == 1, "it only comes off once")
            #expect(c.cling == .zero)
            c.stop()
        }

        /// Lifted together, there's nothing to wait for: the tape is off as soon as you pick the note up.
        @Test func testTogetherItComesOffStraightAway() {
            _ = NSApplication.shared
            let hand = Hand()
            let c = PaperCarrier(paper: BoardLayout.note, room: CGSize(width: 110, height: 110))
            c.pointer = { hand.at }
            c.grab(grip: CGPoint(x: 80, y: 10), jolt: TapeWay.together.jolt, clings: TapeWay.together.peels) { hand.freed += 1 }
            #expect(c.held)
            #expect(hand.freed == 1)
            #expect(c.cling == .zero, "it never holds the note back")
            c.letGo()
            #expect(hand.freed == 1)
            c.stop()
        }

        /// Nudged and let go again, a note is still taped to the wall: nothing came off, so nothing is pressed back on.
        @Test func testANudgeDoesntTakeTheTapeOff() async {
            _ = NSApplication.shared
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            let hand = Hand()
            let c = PaperCarrier(paper: BoardLayout.note, room: CGSize(width: 110, height: 110))
            c.pointer = { hand.at }
            c.grab(grip: CGPoint(x: 80, y: 10), jolt: PaperCarrier.glue) { hand.freed += 1 }
            hand.at = NSPoint(x: 495, y: 500)
            let clings = await soon { c.cling != .zero }
            #expect(clings)
            c.letGo(hang: CGPoint(x: 79, y: 2))
            #expect(c.cling == .zero, "back where it was")
            #expect(!c.held)
            #expect(hand.freed == 0)
            // Paper with no tape (a receipt) just comes along.
            c.grab(grip: CGPoint(x: 80, y: 10), jolt: 1)
            hand.at = NSPoint(x: 498, y: 500)
            let swings = await soon { c.bend.lean != 0 }
            #expect(swings)
            #expect(c.cling == .zero)
            c.stop()
        }

        @Test func testEachNotesTapeSitsItsOwnWay() {
            let seeds = (0..<40).map { PaperTone.seed("note \($0)") }
            #expect(seeds.allSatisfy { abs(TapeSpot.turn($0)) <= 4 })
            #expect(seeds.allSatisfy { abs(TapeSpot.shift($0)) <= 12 })
            #expect(Set(seeds.map { TapeSpot.turn($0) }).count > 4)
        }

        // MARK: Places

        @Test func testPlacesSavedBeforeTheWindowsGrewStillPointAtTheSameSpot() {
            let old = ["note:a": DeskSpot(x: 100, y: 200), "printer": DeskSpot(x: 12, y: 300), "rail": DeskSpot(x: 1, y: 2), "spike": DeskSpot(x: 3, y: 4)]
            let new = DeskPlaces.upgraded(old)
            #expect(new["note:a"] == DeskSpot(x: 84, y: 184))
            #expect(new["printer"] == DeskSpot(x: 12, y: 250))
            #expect(new["rail"] == old["rail"])
            #expect(new["spike"] == old["spike"])
            #expect(DeskWindows.margin == 46, "a new size needs a new version of the saved places")
            #expect(PrinterLayout.window.height == 690, "a new size needs a new version of the saved places")
        }

        @Test func testANotesSavedFrameIsWithoutTheRoomAroundIt() {
            let r = NSRect(x: 40, y: 50, width: 260, height: 230)
            #expect(NoteWindows.noteFrame(for: NoteWindows.windowFrame(for: r)) == r)
            // A task's note: its window grew too, and its saved place didn't change.
            let saved = NSRect(origin: NSPoint(x: 84, y: 184), size: DeskWindows.noteWindow)
            let window = DeskWindows.noteWindowFrame(saved)
            #expect(DeskWindows.savedNoteFrame(window) == saved)
            #expect(DeskWindows.spot(ofNoteWindow: window) == DeskSpot(x: 84, y: 184))
            #expect(window.width == DeskWindows.notePaper.width + DeskWindows.noteRoom.width * 2)
            #expect(window.height == DeskWindows.notePaper.height + DeskWindows.noteRoom.height * 2)
        }

        @Test func testThePrinterStartsBesideYourWidgets() {
            let screen = NSRect(x: 0, y: 0, width: 1800, height: 1080)
            let seen = CGRect(x: 12, y: 400, width: 496, height: 280)
            let usual = NSPoint(x: 12, y: 386)
            #expect(DeskWidgets.clear(usual, seen: seen, screen: screen, widgets: []) == usual)
            // Three large widgets along the top left.
            let widgets = [CGRect(x: 8, y: 720, width: 360, height: 360), CGRect(x: 368, y: 720, width: 360, height: 360),
                           CGRect(x: 728, y: 720, width: 360, height: 360)]
            let o = DeskWidgets.clear(usual, seen: seen, screen: screen, widgets: widgets)
            #expect(!DeskWidgets.covered(seen.offsetBy(dx: o.x, dy: o.y), by: widgets))
            #expect(screen.contains(seen.offsetBy(dx: o.x, dy: o.y)))
            // Widgets everywhere: the usual place is as good as any.
            #expect(DeskWidgets.clear(usual, seen: seen, screen: screen, widgets: [screen]) == usual)
        }
    }
}

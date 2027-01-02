import SwiftUI
import AppKit
import QuartzCore

// Paper in your hand.
// Pick up a receipt, a note or the rail and it hangs from the exact point you hold: the free ends trail behind
// your hand, the sheet flexes, and when you stop it swings back and settles. The motion is worked out once per
// screen refresh (not once per mouse event), and it can only swing as far as its window has room for, so nothing
// is ever cut off at a window's edge.

// MARK: - A bent sheet

/// A sheet of paper held at one point: turned about that point by `lean`, and curled along its length by `curl`.
/// Points are measured from the sheet's top-left corner, with y going down.
struct PaperBend: Equatable, Sendable {
    /// The name of the sheet's own coordinate space (its rows ask where they are in it).
    static let space = "listy-sheet"

    var size: CGSize
    /// Where it's held.
    var grip: CGPoint
    /// Degrees, clockwise: the bottom swings to the left.
    var lean: Double = 0
    /// Degrees of bend from one end of the sheet to the other.
    var curl: Double = 0

    var isFlat: Bool { abs(lean) < 0.01 && abs(curl) < 0.01 }

    /// The grip as fractions of the sheet, to turn or scale a view about it.
    var gripUnit: UnitPoint {
        UnitPoint(x: size.width > 0 ? grip.x / size.width : 0.5, y: size.height > 0 ? grip.y / size.height : 0.5)
    }

    /// Which way a line of print at this height is turned, in radians.
    func angle(y: CGFloat) -> Double {
        let bend: Double = size.height > 0 ? curl * Double((y - grip.y) / size.height) : 0
        return (lean + bend) * .pi / 180
    }

    /// Where a point of the flat sheet ends up. The curl bends the sheet into an arc of a circle through the grip,
    /// so distances along the paper stay the same (paper bends; it doesn't stretch).
    func point(x: CGFloat, y: CGFloat) -> CGPoint {
        let a: Double = lean * .pi / 180
        let k: Double = size.height > 0 ? curl * .pi / 180 / Double(size.height) : 0
        let s: Double = Double(y - grip.y)
        let f: Double = a + k * s
        var dx: Double
        var dy: Double
        if abs(k) < 1e-7 {
            dx = -sin(a) * s
            dy = cos(a) * s
        } else {
            dx = (cos(f) - cos(a)) / k
            dy = (sin(f) - sin(a)) / k
        }
        let across: Double = Double(x - grip.x)
        dx += across * cos(f)
        dy += across * sin(f)
        return CGPoint(x: grip.x + CGFloat(dx), y: grip.y + CGFloat(dy))
    }

    /// Points around the sheet's edge, enough to know how much room it takes.
    func outline(steps: Int = 12) -> [CGPoint] {
        var out: [CGPoint] = []
        for i in 0...steps {
            let y = size.height * CGFloat(i) / CGFloat(steps)
            out.append(point(x: 0, y: y))
            out.append(point(x: size.width, y: y))
        }
        return out
    }

    /// Whether the sheet, resting at `tilt` degrees about its middle, stays inside its window: `room` around it,
    /// less `keep` for its shadow.
    func fits(room: CGSize, tilt: Double = 0, keep: CGFloat = 0) -> Bool {
        let t: Double = tilt * .pi / 180
        let c = CGFloat(cos(t)), s = CGFloat(sin(t))
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        let minX = -room.width + keep, maxX = size.width + room.width - keep
        let minY = -room.height + keep, maxY = size.height + room.height - keep
        for p in outline() {
            let ox = p.x - mid.x, oy = p.y - mid.y
            let x = mid.x + ox * c - oy * s
            let y = mid.y + ox * s + oy * c
            if x < minX || x > maxX || y < minY || y > maxY { return false }
        }
        return true
    }
}

// MARK: - How it swings

/// The physics: two damped springs, one for the turn about your hand and a quicker one for the flex.
/// There are no views in it, so it can be tested.
struct PaperSwing: Equatable {
    var size: CGSize
    var grip: CGPoint
    /// The furthest it may turn and flex, in degrees.
    var maxLean: Double
    var maxCurl: Double

    private(set) var lean: Double = 0
    private(set) var curl: Double = 0
    private(set) var leanSpeed: Double = 0
    private(set) var curlSpeed: Double = 0
    /// Your hand's speed, smoothed, in points a second (y down).
    private(set) var velocity: CGVector = .zero

    static let receiptLean: Double = 13
    static let receiptCurl: Double = 17
    /// A sticky note is shorter and a little stiffer than a receipt.
    static let noteLean: Double = 12
    static let noteCurl: Double = 15
    private static let leanRate: Double = 2 * .pi * 1.7
    private static let curlRate: Double = 2 * .pi * 2.5

    init(size: CGSize, grip: CGPoint, maxLean: Double = PaperSwing.receiptLean, maxCurl: Double = PaperSwing.receiptCurl) {
        self.size = size
        self.grip = grip
        self.maxLean = maxLean
        self.maxCurl = maxCurl
    }

    var bend: PaperBend { PaperBend(size: size, grip: grip, lean: lean, curl: curl) }

    /// Brings the limits down until the sheet fits its window however it swings.
    mutating func limit(room: CGSize, tilt: Double = 0, keep: CGFloat = 0) {
        for _ in 0..<40 {
            var inside = true
            for a in [-1.0, 1.0] {
                for b in [-1.0, 1.0] {
                    let worst = PaperBend(size: size, grip: grip, lean: maxLean * a, curl: maxCurl * b)
                    if !worst.fits(room: room, tilt: tilt, keep: keep) { inside = false }
                }
            }
            if inside { return }
            maxLean *= 0.9
            maxCurl *= 0.9
        }
        maxLean = 0
        maxCurl = 0
    }

    /// Picked up somewhere else while it was still swinging: it carries on from how it was.
    mutating func regrip(_ point: CGPoint) {
        grip = point
    }

    /// A sudden jerk, like a rip.
    mutating func jolt(lean l: Double, curl c: Double) {
        leanSpeed += l
        curlSpeed += c
    }

    /// Moves the paper on by `dt` seconds. `hand` is how fast your hand is moving (points a second, y down).
    mutating func step(_ dt: Double, hand: CGVector, held: Bool) {
        guard dt > 0 else { return }
        let time = min(dt, 0.1)
        // Mouse positions arrive unevenly, so the speed is smoothed over about three frames.
        let mix = CGFloat(1 - exp(-time / 0.045))
        velocity.dx += (hand.dx - velocity.dx) * mix
        velocity.dy += (hand.dy - velocity.dy) * mix

        var leanTo: Double = 0
        var curlTo: Double = 0
        if held {
            // The sheet's middle drags behind your hand, which turns it about the point you hold.
            let rx = Double(size.width / 2 - grip.x), ry = Double(size.height / 2 - grip.y)
            let reach = max(1, hypot(Double(size.width), Double(size.height)) / 2)
            let drag = (ry * Double(velocity.dx) - rx * Double(velocity.dy)) / reach
            // It gives less and less near its limit, so a fast flick never slams into it.
            leanTo = maxLean * tanh(drag * 0.0125 / max(maxLean, 0.1))
            curlTo = maxCurl * tanh(Double(velocity.dx) * 0.013 / max(maxCurl, 0.1))
        }
        let steps = max(1, Int((time * 240).rounded(.up)))
        let h = time / Double(steps)
        let leanDamp: Double = held ? 0.42 : 0.38
        let curlDamp: Double = held ? 0.34 : 0.32
        for _ in 0..<steps {
            leanSpeed += (Self.leanRate * Self.leanRate * (leanTo - lean) - 2 * leanDamp * Self.leanRate * leanSpeed) * h
            lean += leanSpeed * h
            curlSpeed += (Self.curlRate * Self.curlRate * (curlTo - curl) - 2 * curlDamp * Self.curlRate * curlSpeed) * h
            curl += curlSpeed * h
            Self.hold(&lean, &leanSpeed, within: maxLean)
            Self.hold(&curl, &curlSpeed, within: maxCurl)
        }
    }

    /// At the limit it stops and comes softly back.
    private static func hold(_ value: inout Double, _ speed: inout Double, within limit: Double) {
        if value > limit {
            value = limit
            if speed > 0 { speed *= -0.2 }
        } else if value < -limit {
            value = -limit
            if speed < 0 { speed *= -0.2 }
        }
    }

    var isSettled: Bool {
        abs(lean) < 0.04 && abs(curl) < 0.05 && abs(leanSpeed) < 0.6 && abs(curlSpeed) < 0.8
    }

    mutating func rest() {
        lean = 0
        curl = 0
        leanSpeed = 0
        curlSpeed = 0
        velocity = .zero
    }
}

// MARK: - Carrying it

/// Carries a piece of paper with the pointer, once per screen refresh: its window follows your hand exactly, and
/// the paper swings. It runs only while something moves, then stops by itself.
@MainActor
final class PaperCarrier: NSObject, ObservableObject {
    @Published private(set) var bend: PaperBend
    @Published private(set) var held = false
    /// How far the note has been pulled while its tape still clings to the wall. Zero once it has let go.
    @Published private(set) var cling: CGVector = .zero

    /// The paper, the room around it in its window, and how crooked it lies.
    private(set) var paper: CGSize
    private(set) var room: CGSize
    var tilt: Double = 0
    /// How crooked it will lie once it's put down, if that's more than now.
    var willLie: Double = 0
    /// Room kept free at the window's edge for the shadow.
    var keep: CGFloat = 0
    /// Where the pointer is. (The demo's checks move a pretend one.)
    var pointer: @MainActor () -> NSPoint = { NSEvent.mouseLocation }
    /// The spike gets ready when this is held over it (a task's note, a receipt).
    var spikes = false
    /// Whether it ever swung past its window's edge, for the Mac checks. It never should.
    private(set) var everCut = false

    private let maxLean: Double
    private let maxCurl: Double
    private var swing: PaperSwing
    private weak var window: NSWindow?
    private var start: (mouse: NSPoint, origin: NSPoint)?
    private var lastMouse: NSPoint = .zero
    /// Caught again mid-swing, the point it turns about slides over to your hand instead of jumping there.
    private var gripLag: CGVector = .zero
    private var lastTime: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var timer: Timer?
    private var framesSeen = 0
    /// On its way by itself, with no hand under it.
    private var flying = false
    /// Its tape is still on the wall: where you took hold, how hard the paper springs when it gives, and who to tell.
    private var tape: (from: NSPoint, jolt: Double, free: @MainActor () -> Void)?

    /// `curl` 0 is stiff, like a ticket on the rail; receipts and sticky notes flex.
    init(paper: CGSize, room: CGSize, lean: Double = PaperSwing.receiptLean, curl: Double = PaperSwing.receiptCurl) {
        self.paper = paper
        self.room = room
        maxLean = lean
        maxCurl = curl
        let middle = CGPoint(x: paper.width / 2, y: paper.height / 2)
        swing = PaperSwing(size: paper, grip: middle, maxLean: lean, maxCurl: curl)
        bend = PaperBend(size: paper, grip: middle)
        super.init()
    }

    /// The paper changed size (a line was added, or the note was resized).
    func fit(paper newPaper: CGSize, room newRoom: CGSize) {
        guard newPaper != paper || newRoom != room else { return }
        paper = newPaper
        room = newRoom
        guard !held else { return }
        let middle = CGPoint(x: newPaper.width / 2, y: newPaper.height / 2)
        swing = PaperSwing(size: newPaper, grip: middle, maxLean: maxLean, maxCurl: maxCurl)
        bend = PaperBend(size: newPaper, grip: middle)
    }

    /// Where on the paper a point of its window is (y down from the window's top-left), as if it lay straight.
    func paperPoint(_ p: CGPoint) -> CGPoint {
        let mid = CGPoint(x: paper.width / 2, y: paper.height / 2)
        let ox = p.x - room.width - mid.x, oy = p.y - room.height - mid.y
        let t = CGFloat(-tilt * .pi / 180)
        let x = mid.x + ox * cos(t) - oy * sin(t)
        let y = mid.y + ox * sin(t) + oy * cos(t)
        return CGPoint(x: min(max(x, 0), paper.width), y: min(max(y, 0), paper.height))
    }

    /// Picks the paper up where the pointer is, or by `grip` (tickets always hang from their clips). It jerks as it
    /// comes free: `jolt` 1 is a receipt ripping, a sticky note's tape gives more gently. With `tape`, it's held up by
    /// tape that clings until you've pulled a little way; then the tape comes along, and `tape` is told. Without
    /// `clings`, the tape comes off the wall together with the paper, straight away. `from` is where you took hold of it
    /// (`tookHold`), if that's known: the pointer may be further on by now.
    func grab(window w: NSWindow, from: NSPoint? = nil, grip: CGPoint? = nil, jolt: Double = 0, clings: Bool = true, tape: (@MainActor () -> Void)? = nil) {
        let mouse = from ?? pointer()
        start = (mouse, w.frame.origin)
        window = w
        begin(grip: grip ?? paperPoint(CGPoint(x: mouse.x - w.frame.minX, y: w.frame.maxY - mouse.y)), mouse: pointer())
        hold(by: tape, from: mouse, jolt: jolt, clings: clings)
    }

    /// Picks up paper that isn't a window of its own (a note on Today's board): only the swing is worked out here.
    func grab(grip: CGPoint, jolt: Double = 0, clings: Bool = true, tape: (@MainActor () -> Void)? = nil) {
        start = nil
        window = nil
        begin(grip: grip, mouse: pointer())
        hold(by: tape, from: lastMouse, jolt: jolt, clings: clings)
    }

    private func hold(by free: (@MainActor () -> Void)?, from: NSPoint, jolt: Double, clings: Bool) {
        guard let free else {
            jerk(jolt)
            return
        }
        tape = (from, jolt, free)
        // With Reduce Motion on it's simply off.
        if !clings || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { comeFree() }
    }

    /// Whether the wall still has hold of the tape after pulling this far.
    nonisolated static func clings(after pull: CGVector) -> Bool { hypot(pull.dx, pull.dy) < TapeSpot.reach }

    /// The wall lets go of the tape, all at once, and the paper springs.
    private func comeFree() {
        guard let t = tape else { return }
        tape = nil
        jerk(t.jolt)
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(calm ? nil : TapeSpot.free) {
            cling = .zero
            t.free()
        }
    }

    private func jerk(_ jolt: Double) {
        guard jolt > 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        swing.jolt(lean: (bend.grip.x > paper.width / 2 ? 140 : -140) * jolt, curl: 170 * jolt)
    }

    /// How hard a sticky note's tape holds on, against a receipt's rip.
    nonisolated static let glue: Double = 0.6

    private func begin(grip: CGPoint, mouse: NSPoint) {
        // With Reduce Motion on, paper follows your hand without swinging or bending.
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let maxLean = calm ? 0 : self.maxLean
        let maxCurl = calm ? 0 : self.maxCurl
        var next = PaperSwing(size: paper, grip: grip, maxLean: maxLean, maxCurl: maxCurl)
        next.limit(room: room, tilt: abs(willLie) > abs(tilt) ? willLie : tilt, keep: keep)
        gripLag = .zero
        if !swing.isSettled {
            // Caught again while it was still swinging.
            gripLag = CGVector(dx: bend.grip.x - grip.x, dy: bend.grip.y - grip.y)
            next = swing
            next.maxLean = maxLean
            next.maxCurl = maxCurl
            next.regrip(grip)
            next.limit(room: room, tilt: abs(willLie) > abs(tilt) ? willLie : tilt, keep: keep)
        }
        swing = next
        bend = shape()
        held = true
        lastMouse = mouse
        // (Anew: the refreshes from last time may have come from a window that's gone, and then nothing would move.)
        halt()
        run()
    }

    /// The pointer moved. The window follows on the next refresh anyway; this keeps going if refreshes stop, or never start.
    func follow() {
        guard held else { return }
        if link == nil && timer == nil { run() }
        if framesSeen == 0 || CACurrentMediaTime() - lastTime > 0.1 { moveWindow(to: pointer()) }
    }

    /// Lets go: it stays where it is and settles. A sticky note is stuck up again at `hang` (the middle of its tape), so
    /// from then on the rest of it flaps from there until it's still.
    func letGo(hang: CGPoint? = nil) {
        guard held else { return }
        moveWindow(to: pointer())
        held = false
        start = nil
        if tape != nil {
            // Never pulled hard enough: the tape is still on the wall.
            tape = nil
            withAnimation(.easeOut(duration: 0.12)) { cling = .zero }
        }
        if spikes { SpikeAim.shared.set(false) }
        if let hang, !swing.isSettled {
            let now = bend.grip
            swing.regrip(hang)
            swing.limit(room: room, tilt: abs(willLie) > abs(tilt) ? willLie : tilt, keep: keep)
            // The point it turns about slides from your hand to the tape.
            gripLag = CGVector(dx: now.x - hang.x, dy: now.y - hang.y)
        }
        run()
    }

    /// Carries it by itself to `origin` (onto the spike), swinging as it goes as if a hand had it by the top edge.
    func fly(window w: NSWindow, to origin: NSPoint, seconds: Double, arc: CGFloat, done: @escaping @MainActor () -> Void) {
        let from = w.frame.origin
        let began = CACurrentMediaTime()
        let real = pointer
        flying = true
        pointer = { Self.path(from: from, to: origin, arc: arc, part: (CACurrentMediaTime() - began) / seconds) }
        if held {
            start = (pointer(), from)
            window = w
            lastMouse = pointer()
        } else {
            grab(window: w, grip: CGPoint(x: paper.width / 2, y: 0))
        }
        runAfter(seconds) { [weak self] in
            w.setFrameOrigin(origin)
            self?.held = false
            self?.start = nil
            self?.pointer = real
            self?.flying = false
            done()
        }
    }

    /// Where it is on its way: off gently, faster and faster, up over an arc and down onto the point.
    nonisolated static func path(from a: NSPoint, to b: NSPoint, arc: CGFloat, part: Double) -> NSPoint {
        let t = CGFloat(min(1, max(0, part)))
        let e = t * t * (1.6 - 0.6 * t)
        return NSPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e + arc * 4 * t * (1 - t))
    }

    /// Stops at once, lying flat (it's about to burn, crumple or go on the spike).
    func stop() {
        held = false
        start = nil
        tape = nil
        if cling != .zero { cling = .zero }
        swing.rest()
        if !bend.isFlat { bend = swing.bend }
        halt()
    }

    /// The sheet as it looks now.
    private func shape() -> PaperBend {
        var b = swing.bend
        b.grip.x += gripLag.dx
        b.grip.y += gripLag.dy
        return b
    }

    // MARK: Each refresh

    private func run() {
        guard link == nil, timer == nil else { return }
        framesSeen = 0
        lastTime = CACurrentMediaTime()
        if let view = window?.contentView ?? NSApp.keyWindow?.contentView {
            let l = view.displayLink(target: ScreenBeat(self), selector: #selector(ScreenBeat.refresh(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
        // No refreshes after a moment (some virtual screens never send them), or no view to ask: a plain timer.
        let wait: Double = link == nil ? 0 : 0.12
        runAfter(wait) { [weak self] in
            guard let self, self.framesSeen == 0, self.timer == nil, self.held || !self.swing.isSettled else { return }
            self.link?.invalidate()
            self.link = nil
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(t, forMode: .common)
            self.timer = t
        }
    }

    private func halt() {
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
        framesSeen = 0
    }

    // (The paper went away while you held it, with whoever had this: nothing asks the screen for refreshes any more.)
    deinit {
        link?.invalidate()
        timer?.invalidate()
    }

    fileprivate func tick() {
        framesSeen += 1
        let now = CACurrentMediaTime()
        let dt = now - lastTime
        guard dt > 0.001 else { return }
        lastTime = now
        let mouse = pointer()
        var hand = CGVector.zero
        if held {
            moveWindow(to: mouse)
            if spikes && !flying { SpikeAim.shared.look(at: mouse) }
            if let t = tape {
                let pulled = CGVector(dx: mouse.x - t.from.x, dy: t.from.y - mouse.y)
                if !Self.clings(after: pulled) { comeFree() } else if pulled != cling { cling = pulled }
            }
            hand = CGVector(dx: (mouse.x - lastMouse.x) / CGFloat(dt), dy: -(mouse.y - lastMouse.y) / CGFloat(dt))
        }
        let still = mouse == lastMouse
        lastMouse = mouse
        swing.step(dt, hand: hand, held: held)
        let ease = CGFloat(exp(-dt / 0.05))
        gripLag.dx *= ease
        gripLag.dy *= ease
        if swing.isSettled && (!held || still) {
            // Nothing left to move: lie flat and stop. Moving your hand again starts it up.
            let speed = hypot(swing.velocity.dx, swing.velocity.dy)
            if !held || speed < 1 {
                swing.rest()
                if !bend.isFlat { bend = swing.bend }
                halt()
                return
            }
        }
        let next = shape()
        if next != bend { bend = next }
        if Demo.isOn, !next.fits(room: room, tilt: tilt) { everCut = true }
    }

    private func moveWindow(to mouse: NSPoint) {
        guard let s = start, let w = window else { return }
        let to = NSPoint(x: s.origin.x + mouse.x - s.mouse.x, y: s.origin.y + mouse.y - s.mouse.y)
        if w.frame.origin != to { w.setFrameOrigin(to) }
    }
}

/// Passes the screen's refreshes on. A display link holds on to what it calls, and it would keep the paper in your hand, and
/// what carries it, for as long as Listy runs if its window went away meanwhile.
@MainActor
private final class ScreenBeat: NSObject {
    private weak var carrier: PaperCarrier?

    init(_ carrier: PaperCarrier) { self.carrier = carrier }

    @objc func refresh(_ link: CADisplayLink) {
        guard let carrier else { return link.invalidate() }
        carrier.tick()
    }
}

// MARK: - Views that ride along

/// A row of print on a bent sheet: it moves and turns with the paper under it.
private struct RidesOnSheet: ViewModifier {
    @Environment(\.sheetBend) private var bend

    func body(content: Content) -> some View {
        // (The same view whether it's bent or not, so nothing is rebuilt when a swing starts or ends.)
        let sheet = bend
        return content.visualEffect { row, geo in
            var turn: Double = 0
            var shift = CGSize.zero
            if let sheet, !sheet.isFlat {
                let f = geo.frame(in: .named(PaperBend.space))
                let p = sheet.point(x: f.midX, y: f.midY)
                turn = sheet.angle(y: f.midY)
                shift = CGSize(width: p.x - f.midX, height: p.y - f.midY)
            }
            return row
                .rotationEffect(.radians(turn))
                .offset(shift)
        }
    }
}

private struct SheetBendKey: EnvironmentKey {
    static let defaultValue: PaperBend? = nil
}

extension EnvironmentValues {
    /// The bent sheet these rows are printed on (nil: it's lying flat).
    var sheetBend: PaperBend? {
        get { self[SheetBendKey.self] }
        set { self[SheetBendKey.self] = newValue }
    }
}

extension View {
    func ridesOnSheet() -> some View { modifier(RidesOnSheet()) }
}

/// Paper that bends in your hand: a sticky note. The sheet curves, and everything on it (its writing, its tape, its
/// check mark) rides on the curve. Only this and the paper redraw while it swings.
struct HeldSheet: ViewModifier {
    @ObservedObject var carrier: PaperCarrier
    /// A little bigger while it's lifted: about the point you hold, so the paper never slides under your pointer.
    var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(PaperBend.space))
            .environment(\.sheetBend, carrier.bend)
            .scaleEffect(scale, anchor: carrier.bend.gripUnit)
    }
}

/// Stiff paper (a ticket, a sheet of glass) turning about the point you hold. Only this redraws while it swings; its
/// own contents don't.
struct HeldTurn: ViewModifier {
    @ObservedObject var carrier: PaperCarrier
    /// How much of the swing to show (tickets on a rail each swing a little differently).
    var share: Double = 1
    /// A little bigger while it's lifted: about the point you hold, so the paper never slides under your pointer.
    var scale: CGFloat = 1
    /// Always turn about this point instead (a ticket hangs from its clip).
    var anchor: UnitPoint? = nil

    func body(content: Content) -> some View {
        let point: UnitPoint = anchor ?? carrier.bend.gripUnit
        return content
            .scaleEffect(scale, anchor: point)
            .rotationEffect(.degrees(carrier.bend.lean * share), anchor: point)
    }
}

// MARK: - For the demo's checks

/// A pretend hand: it carries paper across the desktop, stops, comes back fast and shakes it a little.
struct DemoHand {
    static let seconds: Double = 3.6
    let start: NSPoint
    /// Goes left first (from the right side of the screen).
    var mirrored = false
    private let began = CACurrentMediaTime()

    init(start: NSPoint, mirrored: Bool = false) {
        self.start = start
        self.mirrored = mirrored
    }

    var now: NSPoint { Self.track(from: start, after: CACurrentMediaTime() - began, mirrored: mirrored) }

    static func track(from start: NSPoint, after t: Double, mirrored: Bool = false) -> NSPoint {
        func ease(_ a: Double, _ b: Double) -> Double {
            let u = max(0, min(1, (t - a) / (b - a)))
            return u * u * (3 - 2 * u)
        }
        let x = 660 * ease(0.05, 0.75) - 420 * ease(1.5, 1.95)
        let y = 170 * ease(0.05, 0.75) - 60 * ease(1.5, 1.95)
        let shake = t > 2.4 && t < 3.2 ? 46 * sin((t - 2.4) * 2 * .pi * 2.5) : 0
        return NSPoint(x: start.x + CGFloat(x + shake) * (mirrored ? -1 : 1), y: start.y - CGFloat(y))
    }
}

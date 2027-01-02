import SwiftUI
import AppKit

// MARK: - How long the desktop rail is

/// Which end of the rail your hand is on.
enum RailEnd: CaseIterable {
    case left, right
}

/// Where the desktop rail's line of tickets is, and where it's going. (Not published: it changes with every ticket you slide past.)
@MainActor
final class RailLine {
    struct Stop: Equatable {
        let index: Int
        let id: String
    }

    /// The first whole ticket at the start of the rail, wherever a swipe or a knob left it.
    var first = 0
    /// How often it was sent somewhere, and how often it set off.
    var turn = 0, slides = 0
    private var going: Stop?
    private var moving = false

    /// Where the knobs go on from: the place it's on its way to, or else where it is.
    var at: Int { going?.index ?? first }

    /// Sends it to a ticket. What comes back is where to slide it now: nil while it's still moving, because macOS leaves out a
    /// slide that's asked for during another one. It goes there next, then.
    func head(for stop: Stop) -> Stop? {
        going = stop
        guard !moving else { return nil }
        moving = true
        return stop
    }

    /// It's there. What comes back is where it goes next, if it was sent on meanwhile.
    func reached(_ stop: Stop) -> Stop? {
        if let going, going != stop { return going }
        going = nil
        moving = false
        return nil
    }
}

/// The sums behind pulling the desktop rail longer or shorter. No windows here, so it can be tested.
enum RailStretch {
    static let gap: CGFloat = 16
    /// Room before the first ticket and after the last: the end caps, and space for a ticket to swing.
    static let ends: CGFloat = 64
    /// How far down from the top of a rail you can catch it to move it: the bar, and down to where a ticket's words begin.
    static let grasp: CGFloat = 32
    /// The shortest it goes: one ticket.
    static let least: CGFloat = length(tickets: 1)
    /// The least room after the last ticket for it to count as showing (it clears the end cap).
    static let clear: CGFloat = 12
    /// How near a whole number of tickets it settles onto when you let go.
    static let catchRange: CGFloat = 34

    /// The length that shows exactly this many tickets.
    static func length(tickets n: Int) -> CGFloat {
        let count = CGFloat(max(1, n))
        return ends + count * TicketView.width + (count - 1) * gap
    }

    /// How many whole tickets show at this width.
    static func fits(_ width: CGFloat) -> Int {
        max(1, Int(((width - ends / 2 - clear + gap) / (TicketView.width + gap)).rounded(.down)))
    }

    /// Which ticket comes first after "Back" (-1) or "More tickets" (1), when the one at `at` does now: on by as many as show.
    static func slid(from at: Int, by direction: Int, fits: Int, of count: Int) -> Int {
        let last = max(0, count - fits)
        return max(0, min(last, min(last, max(0, at)) + direction * fits))
    }

    /// Which ticket is the first whole one when the line has been slid this far.
    static func first(slid offset: CGFloat) -> Int {
        // (One that's only a sliver past the start still counts.)
        max(0, Int((offset / (TicketView.width + gap) - 0.1).rounded(.up)))
    }

    /// Where the line closes up to once there are fewer tickets, or nil when nothing's empty at its end.
    static func closed(at first: Int, fits: Int, of count: Int) -> Int? {
        let last = max(0, count - fits)
        return first >= last ? last : nil
    }

    /// The rail after your hand has moved `dx` with an end in it. The other end stays where it is, and the end you're
    /// holding stops at the edge of the screen.
    static func pulled(_ start: NSRect, end: RailEnd, by dx: CGFloat, screen: NSRect) -> NSRect {
        var f = start
        switch end {
        case .right:
            let furthest = max(screen.maxX, start.maxX)
            let edge = min(max(start.maxX + dx, start.minX + least), furthest)
            f.size.width = edge - start.minX
        case .left:
            let furthest = min(screen.minX, start.minX)
            let edge = max(min(start.minX + dx, start.maxX - least), furthest)
            f.origin.x = edge
            f.size.width = start.maxX - edge
        }
        return f
    }

    /// Let go close to a whole number of tickets and it settles there, so none is cut off at the end.
    static func settled(_ f: NSRect, end: RailEnd, screen: NSRect) -> NSRect {
        let n = ((f.width - ends + gap) / (TicketView.width + gap)).rounded()
        let change = length(tickets: Int(n)) - f.width
        guard abs(change) <= catchRange else { return f }
        return pulled(f, end: end, by: end == .right ? change : -change, screen: screen)
    }

    /// Double-click an end: the whole width of the screen, or back to the usual length if it's there already.
    static func toggled(_ f: NSRect, usual: NSRect, screen: NSRect) -> NSRect {
        let whole = NSRect(x: screen.minX, y: f.minY, width: screen.width, height: f.height)
        guard f.width >= whole.width - 24 else { return whole }
        return NSRect(x: usual.minX, y: f.minY, width: usual.width, height: f.height)
    }

    // MARK: More than one

    /// The window of a single rail: the rail, a tall ticket, and room below it to swing.
    static let one: CGFloat = 410
    /// From one rail to the next below it, with everyday tickets hanging in between.
    static let drop: CGFloat = 250
    /// A rail and an everyday ticket: what has to show on the screen.
    static let shown: CGFloat = 262
    static let mostEver = 4

    /// How many rails fit above each other on this screen.
    static func most(on screen: NSRect) -> Int {
        max(1, min(mostEver, 1 + Int(((screen.height - shown) / drop).rounded(.down))))
    }

    /// How tall the window is. (Tickets with steps and notes are taller than most, so there's more than `drop` for each.)
    static func height(rows: Int) -> CGFloat { one + CGFloat(max(1, rows) - 1) * (drop + 90) }

    /// The empty part at the bottom of that window.
    static func below(rows: Int) -> CGFloat { height(rows: rows) - (one - 170) - CGFloat(max(1, rows) - 1) * drop }

    /// The same rail with this many rows. The top one stays where it is, unless the last one's tickets would hang off the
    /// bottom of the screen: then they all move up as far as they need to. `down`: how far down the lowest ticket really hangs,
    /// once that's known. (Some looks have taller tickets than others, and so do steps and notes.)
    static func stacked(_ f: NSRect, rows: Int, screen: NSRect, down: CGFloat = 0) -> NSRect {
        let tall = height(rows: rows)
        let needs = max(shown + CGFloat(max(1, rows) - 1) * drop, down)
        let top = min(max(f.maxY, screen.minY + needs), max(screen.maxY, f.maxY))
        return NSRect(x: f.minX, y: top - tall, width: f.width, height: tall)
    }

    /// Which tickets hang on which rail: every rail but the last holds as many as fit, and the last has the rest (they
    /// slide along).
    static func hung<T>(_ tickets: [T], rows: Int, per: Int) -> [[T]] {
        let n = max(1, rows), size = max(1, per)
        return (0..<n).map { row in
            let first = min(tickets.count, row * size)
            let end = row == n - 1 ? tickets.count : min(tickets.count, first + size)
            return Array(tickets[first..<end])
        }
    }

    /// Never wider than the screen it's on (you unplugged the big one).
    static func within(_ f: NSRect, screen: NSRect) -> NSRect {
        guard f.width > screen.width else { return f }
        return NSRect(x: screen.minX, y: f.minY, width: max(least, screen.width), height: f.height)
    }
}

// MARK: - Pulling it

/// Your hand on an end of the desktop rail: its window follows, a soft click counts the tickets, and it settles on whole
/// ones when you let go.
@MainActor
final class RailPuller: ObservableObject {
    /// The end in your hand, if there is one.
    @Published private(set) var held: RailEnd?
    /// Where the pointer is. (The demo's checks and the tests move a pretend one.)
    var pointer: @MainActor () -> NSPoint = { NSEvent.mouseLocation }
    /// Remembers where the rail is and how long. (The tests only look.)
    var remember: @MainActor (NSRect) -> Void = { DeskPlaces.shared.setRail($0) }
    /// Slides the last bit into place. Off with Reduce Motion, and in the tests.
    var slides = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    private var start: (mouse: NSPoint, frame: NSRect)?
    private var fitted = 0

    /// Picks up an end, or moves it along. The tickets hang from the left end, so pulling that one swings them.
    func pull(_ end: RailEnd, window w: NSWindow, carrier: PaperCarrier? = nil) {
        let mouse = pointer()
        if held != end || start == nil {
            // Caught again while it was still sliding into place: it stops where it is.
            if slides { w.stopSliding() }
            held = end
            start = (w.tookHold ?? mouse, w.frame)
            fitted = RailStretch.fits(w.frame.width)
            if end == .left { carrier?.grab(grip: CGPoint(x: TicketView.width / 2, y: 0)) }
            Demo.log("stretch rail")
        }
        guard let s = start else { return }
        let to = RailStretch.pulled(s.frame, end: end, by: mouse.x - s.mouse.x, screen: Self.screen(of: w))
        if to != w.frame { w.setFrame(to, display: true) }
        if end == .left { carrier?.follow() }
        // The rail catches each time one more ticket fits, or one fewer.
        let n = RailStretch.fits(to.width)
        if n != fitted {
            fitted = n
            Sounds.play(.notch)
        }
    }

    func letGo(window w: NSWindow, carrier: PaperCarrier? = nil) {
        guard let end = held else { return }
        held = nil
        start = nil
        if end == .left { carrier?.letGo() }
        settle(RailStretch.settled(w.frame, end: end, screen: Self.screen(of: w)), window: w)
    }

    /// Double-click an end: the whole screen, or back to its usual length.
    func toggle(window w: NSWindow) {
        let screen = Self.screen(of: w)
        settle(RailStretch.toggled(w.frame, usual: DeskWindows.railFrame(on: screen), screen: screen), window: w)
    }

    /// VoiceOver and the keyboard: some tickets longer, or shorter.
    func nudge(_ end: RailEnd, by tickets: Int, window w: NSWindow) {
        let change = RailStretch.length(tickets: RailStretch.fits(w.frame.width) + tickets) - w.frame.width
        settle(RailStretch.pulled(w.frame, end: end, by: end == .right ? change : -change, screen: Self.screen(of: w)), window: w)
    }

    private func settle(_ to: NSRect, window w: NSWindow) {
        if to != w.frame {
            if slides {
                NSAnimationContext.runAnimationGroup { c in
                    c.duration = abs(to.width - w.frame.width) > 80 ? 0.28 : 0.14
                    c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    w.animator().setFrame(to, display: true)
                }
            } else {
                w.setFrame(to, display: true)
            }
        }
        remember(to)
        Sounds.play(.stick)
        Demo.log("rail shows \(RailStretch.fits(to.width)) tickets")
    }

    private static func screen(of w: NSWindow) -> NSRect { w.screen?.visibleFrame ?? DeskWindows.screen }

    /// Demo screenshots and checks: a pretend hand pulls the right end out to the edge of the screen, then the left.
    func demo(window w: NSWindow, carrier: PaperCarrier) {
        let before = RailStretch.fits(w.frame.width)
        let began = CACurrentMediaTime()
        let each = 0.9
        let far = Self.screen(of: w)
        let right = far.maxX - w.frame.maxX, left = far.minX - w.frame.minX
        func ease(_ t: Double) -> CGFloat {
            let u = max(0, min(1, t))
            return CGFloat(u * u * (3 - 2 * u))
        }
        pointer = {
            let t = (CACurrentMediaTime() - began) / each
            return NSPoint(x: t < 1 ? right * ease(t) : left * ease(t - 1), y: 0)
        }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                let t = (CACurrentMediaTime() - began) / each
                if t < 1 {
                    self.pull(.right, window: w, carrier: carrier)
                } else {
                    if self.held == .right { self.letGo(window: w, carrier: carrier) }
                    self.pull(.left, window: w, carrier: carrier)
                }
                if t >= 2 {
                    timer.invalidate()
                    self.letGo(window: w, carrier: carrier)
                    self.pointer = { NSEvent.mouseLocation }
                    Demo.log("rail stretched from \(before) to \(RailStretch.fits(w.frame.width)) tickets")
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}

// MARK: - The end caps

/// An end of the desktop rail. Pull it and the rail gets longer or shorter; double-click it for the whole screen. The
/// other end stays put.
struct RailCap: View {
    let end: RailEnd
    let window: WindowRef
    @ObservedObject var puller: RailPuller
    /// Swings the tickets while they move.
    let carrier: PaperCarrier
    @State private var hovering = false
    /// Whether it's in your hand. (It goes back to false even if the drag is cut short.)
    @GestureState private var pulling = false

    var body: some View {
        RailEndCap(hot: hovering || puller.held == end)
            // Easy to catch: the cap is small, the area around it isn't.
            .frame(width: 34, height: 36)
            .background(Color.black.opacity(0.01))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($pulling) { _, down, _ in down = true }
                    .onChanged { _ in if let w = window.window { puller.pull(end, window: w, carrier: carrier) } }
                    .onEnded { _ in letGo() }
            )
            .onChange(of: pulling) { _, down in if !down { letGo() } }
            .simultaneousGesture(TapGesture(count: 2).onEnded { if let w = window.window { puller.toggle(window: w) } })
            .onHover { h in
                withAnimation(.easeOut(duration: 0.12)) { hovering = h }
                let cursor: NSCursor = h ? .resizeLeftRight : .arrow
                cursor.set()
            }
            .instantName("Pull: longer or shorter. Double-click: the whole screen")
            .accessibilityElement()
            .accessibilityLabel(end == .left ? "Left end of the rail" : "Right end of the rail")
            .accessibilityAdjustableAction { way in
                if let w = window.window { puller.nudge(end, by: way == .increment ? 1 : -1, window: w) }
            }
    }

    private func letGo() {
        if let w = window.window { puller.letGo(window: w, carrier: carrier) }
    }
}

// MARK: - The cord

/// Hangs from the right end of the last rail. Pull it down and another rail drops into place; push it up and one goes
/// away. A click does the same as a pull.
struct RailCord: View {
    let rows: Int
    let most: Int
    let hang: (Int) -> Void
    @State private var pull: CGFloat = 0
    @State private var hovering = false
    /// This pull has already done its work.
    @State private var spent = false
    /// Whether it's in your hand. (It goes back to false even if the drag is cut short.)
    @GestureState private var pulling = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let length: CGFloat = 30
    /// How far you pull before the next rail lets go.
    static let reach: CGFloat = 30

    private var full: Bool { rows >= most }

    var body: some View {
        VStack(spacing: -1) {
            CordLine().frame(width: 6, height: max(4, Self.length + pull))
            CordEnd(hot: hovering || pull != 0, up: full)
        }
        .frame(width: 28, height: Self.length + CordEnd.size + 26, alignment: .top)
        // (Nearly invisible, so all of it can be caught.)
        .background(Color.black.opacity(0.01))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .updating($pulling) { _, down, _ in down = true }
                .onChanged { v in pulled(v.translation.height) }
                .onEnded { _ in letGo() }
        )
        .onChange(of: pulling) { _, down in if !down { letGo() } }
        .simultaneousGesture(TapGesture().onEnded { hang(full ? 1 : rows + 1) })
        .onHover { h in
            withAnimation(.easeOut(duration: 0.12)) { hovering = h }
            let cursor: NSCursor = h ? .resizeUpDown : .arrow
            cursor.set()
        }
        .instantName(full ? "Push up: one rail fewer. Click: back to one" : "Pull down: another rail" + (rows > 1 ? ". Push up: one fewer" : ""))
        .accessibilityElement()
        .accessibilityLabel("Number of rails")
        .accessibilityValue("\(rows)")
        .accessibilityAdjustableAction { way in hang(rows + (way == .increment ? 1 : -1)) }
    }

    private func pulled(_ dy: CGFloat) {
        guard !spent else { return }
        // It gives a little less the further you pull.
        pull = dy > 0 ? min(dy * 0.8, Self.reach + 6) : max(dy, -18)
        if dy > Self.reach + 6, !full {
            finish(rows + 1)
        } else if dy < -16, rows > 1 {
            finish(rows - 1)
        }
    }

    private func finish(_ n: Int) {
        spent = true
        letGo(keep: true)
        hang(n)
    }

    private func letGo(keep: Bool = false) {
        if !keep { spent = false }
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.45)) { pull = 0 }
    }
}

// MARK: - Tickets at the end of the line

/// A ticket fades as it goes past the rail's end, so none is ever cut in half there. Pull the rail longer and the next
/// one comes in.
private struct FadesAtTheEnd: ViewModifier {
    func body(content: Content) -> some View {
        content.visualEffect { ticket, geo in
            let f = geo.frame(in: .scrollView(axis: .horizontal))
            let room = geo.bounds(of: .scrollView(axis: .horizontal))?.width ?? .greatestFiniteMagnitude
            let out = max(0, max(-f.minX, f.maxX - room)) / max(f.width, 1)
            return ticket.opacity(Double(1 - min(1, out * 1.5)))
        }
    }
}

extension View {
    func fadesAtTheEnd() -> some View { modifier(FadesAtTheEnd()) }
}

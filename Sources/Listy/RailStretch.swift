import SwiftUI
import AppKit

// MARK: - How long the desktop rail is

/// Which end of the rail your hand is on.
enum RailEnd: CaseIterable {
    case left, right
}

/// The sums behind pulling the desktop rail longer or shorter. No windows here, so it can be tested.
enum RailStretch {
    static let gap: CGFloat = 16
    /// Room before the first ticket and after the last: the end caps, and space for a ticket to swing.
    static let ends: CGFloat = 64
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
            if slides {
                NSAnimationContext.runAnimationGroup { c in
                    c.duration = 0
                    w.animator().setFrame(w.frame, display: true)
                }
            }
            held = end
            start = (mouse, w.frame)
            fitted = RailStretch.fits(w.frame.width)
            if end == .left { carrier?.grab(grip: CGPoint(x: TicketView.width / 2, y: 0)) }
            Demo.log("stretch rail")
        }
        guard let s = start else { return }
        let to = RailStretch.pulled(s.frame, end: end, by: mouse.x - s.mouse.x, screen: Self.screen(of: w))
        if to != w.frame { w.setFrame(to, display: true) }
        if end == .left { carrier?.follow() }
        // A soft click each time one more ticket fits, or one fewer.
        let n = RailStretch.fits(to.width)
        if n != fitted {
            fitted = n
            Sounds.play(.tap)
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
        settle(RailStretch.toggled(w.frame, usual: DeskWindows.railFrame(), screen: Self.screen(of: w)), window: w)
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

/// A steel end cap of the desktop rail. Pull it and the rail gets longer or shorter; double-click it for the whole
/// screen. The other end stays put.
struct RailCap: View {
    let end: RailEnd
    let window: WindowRef
    @ObservedObject var puller: RailPuller
    /// Swings the tickets while they move.
    let carrier: PaperCarrier
    @State private var hovering = false

    var body: some View {
        cap(hot: hovering || puller.held == end)
            // Easy to catch: the cap is small, the area around it isn't.
            .frame(width: 34, height: 36)
            .background(Color.black.opacity(0.01))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { _ in if let w = window.window { puller.pull(end, window: w, carrier: carrier) } }
                    .onEnded { _ in if let w = window.window { puller.letGo(window: w, carrier: carrier) } }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { if let w = window.window { puller.toggle(window: w) } })
            .onHover { h in
                withAnimation(.easeOut(duration: 0.12)) { hovering = h }
                let cursor: NSCursor = h ? .resizeLeftRight : .arrow
                cursor.set()
            }
            .help("Pull to make the rail longer or shorter. Double-click for the whole screen.")
            .accessibilityElement()
            .accessibilityLabel(end == .left ? "Left end of the rail" : "Right end of the rail")
            .accessibilityAdjustableAction { way in
                if let w = window.window { puller.nudge(end, by: way == .increment ? 1 : -1, window: w) }
            }
    }

    /// The cap: brushed steel with two arrows punched in it, so you can see it moves.
    private func cap(hot: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xE4E8EB), Color(hex: 0xA2AAB1), Color(hex: 0x7F878E)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.85), Color.black.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 9, weight: .black))
                .foregroundStyle(Color(hex: hot ? 0x23282D : 0x4B535A))
                // A light lower edge makes them look pressed into the steel.
                .shadow(color: Color.white.opacity(0.7), radius: 0, y: 0.7)
        }
        .frame(width: 20, height: 30)
        .brightness(hot ? 0.06 : 0)
        .scaleEffect(hot ? 1.08 : 1)
        .shadow(color: Color.black.opacity(hot ? 0.35 : 0.25), radius: hot ? 2.5 : 1.5, y: 1)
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

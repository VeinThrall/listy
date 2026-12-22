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
    /// How near a whole number of tickets it settles onto when you let go.
    static let catchRange: CGFloat = 34

    /// The length that shows exactly this many tickets.
    static func length(tickets n: Int) -> CGFloat {
        let count = CGFloat(max(1, n))
        return ends + count * TicketView.width + (count - 1) * gap
    }

    /// How many whole tickets show at this width.
    static func fits(_ width: CGFloat) -> Int {
        max(1, Int(((width - ends + gap) / (TicketView.width + gap)).rounded(.down)))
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

// MARK: - The end caps

/// A steel end cap of the desktop rail. Pull it and the rail gets longer or shorter; double-click it for the whole
/// screen. The other end stays put.
struct RailCap: View {
    let end: RailEnd
    let window: WindowRef
    /// Swings the tickets while they move (they hang from the left end, so only that one moves them).
    var carrier: PaperCarrier?
    @State private var start: (mouse: NSPoint, frame: NSRect)?
    @State private var hovering = false
    @State private var fitted = 0

    var body: some View {
        let hot = hovering || start != nil
        return cap(hot: hot)
            // Easy to catch: the cap is small, the area around it isn't.
            .frame(width: 34, height: 36)
            .background(Color.black.opacity(0.01))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { _ in pull() }
                    .onEnded { _ in letGo() }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { toggle() })
            .onHover { h in
                withAnimation(.easeOut(duration: 0.12)) { hovering = h }
                let cursor: NSCursor = h ? .resizeLeftRight : .arrow
                cursor.set()
            }
            .help("Pull to make the rail longer or shorter. Double-click for the whole screen.")
            .accessibilityElement()
            .accessibilityLabel(end == .left ? "Left end of the rail" : "Right end of the rail")
            .accessibilityValue(fitted > 0 ? "\(fitted) tickets" : "")
            .accessibilityAdjustableAction { way in nudge(way == .increment ? 1 : -1) }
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

    private var screen: NSRect { window.window?.screen?.visibleFrame ?? DeskWindows.screen }

    private func pull() {
        guard let w = window.window else { return }
        let mouse = NSEvent.mouseLocation
        if start == nil {
            start = (mouse, w.frame)
            fitted = RailStretch.fits(w.frame.width)
            carrier?.grab(grip: CGPoint(x: TicketView.width / 2, y: 0))
            Demo.log("stretch rail")
        }
        guard let s = start else { return }
        let to = RailStretch.pulled(s.frame, end: end, by: mouse.x - s.mouse.x, screen: screen)
        if to != w.frame { w.setFrame(to, display: true) }
        carrier?.follow()
        // A soft click each time one more ticket fits, or one fewer.
        let n = RailStretch.fits(to.width)
        if n != fitted {
            fitted = n
            Sounds.play(.tap)
        }
    }

    private func letGo() {
        guard let w = window.window, start != nil else { return }
        start = nil
        carrier?.letGo()
        settle(RailStretch.settled(w.frame, end: end, screen: screen))
    }

    private func toggle() {
        guard let w = window.window else { return }
        settle(RailStretch.toggled(w.frame, usual: DeskWindows.railFrame(), screen: screen))
    }

    /// VoiceOver and the keyboard: one ticket longer or shorter.
    private func nudge(_ by: Int) {
        guard let w = window.window else { return }
        let change = RailStretch.length(tickets: RailStretch.fits(w.frame.width) + by) - w.frame.width
        settle(RailStretch.pulled(w.frame, end: end, by: end == .right ? change : -change, screen: screen))
    }

    private func settle(_ to: NSRect) {
        guard let w = window.window else { return }
        fitted = RailStretch.fits(to.width)
        if to != w.frame {
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                w.setFrame(to, display: true)
            } else {
                NSAnimationContext.runAnimationGroup { c in
                    c.duration = abs(to.width - w.frame.width) > 80 ? 0.28 : 0.14
                    c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    w.animator().setFrame(to, display: true)
                }
            }
        }
        DeskPlaces.shared.setRail(to)
        Sounds.play(.stick)
        Demo.log("rail shows \(fitted) tickets")
    }
}

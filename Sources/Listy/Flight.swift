import SwiftUI

// How tickets and notes move on the Tasks page when the list changes.

/// Which way the tickets on the rails are moving. It's looked at while they move: a ticket that's leaving isn't drawn
/// again, so by then it can't be told anything itself.
@MainActor
final class RailMoves {
    /// 1: one left, and the ones after it close up. -1: one came, and they make room. 0: it's another list altogether
    /// (a different station, a sync with many changes), so they just fade.
    private(set) var way: CGFloat = 0
    /// Coming back from the spike (Undo).
    var back: String?
    private var last: [String]?
    private var station = ""

    /// Compares the list with the one before, just before the page draws it.
    func look(at ids: [String], station now: String) {
        defer { station = now }
        guard let before = last, before != ids else {
            last = ids
            return
        }
        last = ids
        let old = Set(before), new = Set(ids)
        let gone = old.subtracting(new).count, came = new.subtracting(old).count
        way = station != now || gone + came > 3 ? 0 : (gone > came ? 1 : (came > gone ? -1 : 0))
    }
}

/// How one comes and goes. Done, it flies to the spike, and Undo brings it back the same way. When the others close up,
/// the one pushed off the end of its rail slides on to the rail above, so two are never in one place.
struct PaperMove: Transition {
    let key: String
    let moves: RailMoves
    let completions: CompletionStore
    /// From one ticket to the next along the rail (0 for notes, which move by themselves).
    var step: CGFloat = 0
    var hop: CGFloat = 54
    /// The room it's in: there it goes into a jar, a box or onto a card instead.
    var room: Room?
    /// With Reduce Motion, everything just fades.
    let calm: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let done = phase == .didDisappear && completions.items[key] != nil
        let back = phase == .willAppear && moves.back == key
        let flies = !calm && (done || back)
        content
            .modifier(SpikeFlight(progress: flies ? 1 : 0, hop: hop, room: room))
            .offset(x: calm || flies ? 0 : -CGFloat(phase.value) * moves.way * step)
            .opacity(phase.isIdentity || flies ? 1 : 0)
    }
}

/// The spike stands in front of the rails, so a ticket may hang behind its papers. Point at that part of the ticket and
/// they turn see-through, so you can read it and find its buttons. (Clicks go through them anyway.)
@MainActor
final class SpikeAside: ObservableObject {
    @Published private(set) var on = false
    /// The size of the page the spike stands on, and the room it's in.
    var page = CGSize.zero
    var room: Room?

    /// The pointer moved on a ticket, or left one.
    func point(_ phase: HoverPhase) {
        var behind = false
        if case .active(let p) = phase {
            behind = Self.papers(on: page, in: room).contains(p) && (DemoSpeed.tries.contains("noexclude") || !Self.flame(on: page, in: room).contains(p))
        }
        if behind != on { on = behind }
    }

    /// Where the spike's papers and its base are on the page, for a full spike. (Or the room's jar, box or card.)
    static func papers(on page: CGSize, in room: Room? = nil) -> CGRect {
        if let room, room.done != .spike {
            let wide = RoomDone.width(room)
            return CGRect(x: page.width - RoomDone.opening(room).width - wide / 2, y: page.height - room.tall, width: wide, height: room.tall)
        }
        let top = SpikeView.restY(CompletionStore.spikeHolds - 1) - SpikeView.holeY
        return CGRect(x: SpikeView.rodX - SpikeView.slip.width / 2, y: top, width: SpikeView.slip.width, height: SpikeView.size.height - top)
            .offsetBy(dx: corner(on: page).x, dy: corner(on: page).y)
    }

    /// Where the spike's little flame is. Point at that and the spike stays as it is: see-through, it couldn't be pressed.
    /// (The button of a jar, a box or a card is beside it.)
    static func flame(on page: CGSize, in room: Room? = nil) -> CGRect {
        if let room, room.done != .spike { return .null }
        return SpikeView.flame.offsetBy(dx: corner(on: page).x, dy: corner(on: page).y)
    }

    /// The spike's top left corner on the page.
    private static func corner(on page: CGSize) -> CGPoint {
        CGPoint(x: page.width - SpikeFlight.corner.width - SpikeView.size.width, y: page.height - SpikeFlight.corner.height - SpikeView.size.height)
    }
}

/// Goes behind the page, to tell how big it is, and how big the window is. (Their bottom right corners are the same.)
struct SpikePage: View {
    let aside: SpikeAside
    var room: Room?
    var window: (CGSize) -> Void = { _ in }

    var body: some View {
        GeometryReader { geo in
            let all = geo.frame(in: .global)
            Color.clear
                .onAppear { tell(geo.size, all) }
                .onChange(of: geo.size) { _, new in tell(new, all) }
        }
    }

    private func tell(_ page: CGSize, _ all: CGRect) {
        aside.page = page
        aside.room = room
        window(CGSize(width: all.maxX, height: all.maxY))
    }
}

/// The spike, see-through while you're pointing at a ticket behind it.
struct StandAside: ViewModifier {
    @ObservedObject var aside: SpikeAside

    func body(content: Content) -> some View {
        content
            .opacity(aside.on ? 0.12 : 1)
            .animation(.easeOut(duration: 0.15), value: aside.on)
    }
}

/// Paper on its way to the spike in the corner of the page: it comes away, swings across, and tips onto the point.
struct SpikeFlight: ViewModifier, Animatable {
    var progress: CGFloat
    /// How far it swings up on the way.
    var hop: CGFloat = 54
    /// The room it's in: there it's aimed at the jar, the box or the card, and gets small enough to go in.
    var room: Room?

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// The page the spike stands on.
    nonisolated static let page = "tasks page"
    /// How far the spike's corner is from the page's.
    static let corner = CGSize(width: 30, height: Space.l)
    /// How long the whole trip takes, and when its slip comes down the rod.
    nonisolated static let seconds: Double = 0.46
    nonisolated static let lands: Double = 0.3

    struct Pose: Equatable {
        var move = CGSize.zero
        var scale: CGFloat = 1
        var lean: Double = 0
        var tip: Double = 0
        var fade: Double = 1
    }

    func body(content: Content) -> some View {
        // The point of the rod, from the page's bottom right corner.
        let spike = CGSize(width: Self.corner.width + SpikeView.size.width - SpikeView.rodX,
                           height: Self.corner.height + SpikeView.size.height - SpikeView.tipY)
        let into = room.flatMap { $0.done == .spike ? nil : $0 }
        let point = into.map { RoomDone.opening($0) } ?? spike
        let shrink: CGFloat = into == nil ? 0.46 : 0.8
        content.visualEffect { [progress, hop] view, place in
            let p = Self.pose(progress, size: place.size, page: progress > 0 ? place.bounds(of: .named(Self.page)) : nil, point: point, hop: hop, shrink: shrink)
            return view
                .scaleEffect(x: p.scale, y: p.scale * Tipped.height(p.tip), anchor: .top)
                .rotationEffect(.degrees(p.lean), anchor: .top)
                .offset(p.move)
                .opacity(p.fade)
        }
    }

    /// Where it is and how it's held, part of the way. `page` is in the paper's own coordinates.
    nonisolated static func pose(_ progress: CGFloat, size: CGSize, page: CGRect?, point: CGSize, hop: CGFloat, shrink: CGFloat = 0.46) -> Pose {
        let t = min(1, max(0, progress))
        guard t > 0, let page else { return Pose() }
        // The rod goes through the middle of its top edge.
        let to = CGPoint(x: page.maxX - point.width, y: page.maxY - point.height)
        let there = min(1, t / 0.84)
        let tip = max(0, (t - 0.5) / 0.5)
        let push = max(0, (t - 0.84) / 0.16)
        return Pose(move: CGSize(width: (to.x - size.width / 2) * there,
                                 height: to.y * there - hop * 4 * there * (1 - there) + 34 * push),
                    scale: 1 - shrink * there,
                    lean: 8 * sin(Double.pi * Double(there)),
                    tip: Double(tip) * 64,
                    fade: Double(1 - max(0, (t - 0.8) / 0.2)))
    }
}

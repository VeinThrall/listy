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
    /// With Reduce Motion, everything just fades.
    let calm: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let done = phase == .didDisappear && completions.items[key] != nil
        let back = phase == .willAppear && moves.back == key
        let flies = !calm && (done || back)
        content
            .modifier(SpikeFlight(progress: flies ? 1 : 0, hop: hop))
            .offset(x: calm || flies ? 0 : -CGFloat(phase.value) * moves.way * step)
            .opacity(phase.isIdentity || flies ? 1 : 0)
    }
}

/// Paper on its way to the spike in the corner of the page: it comes away, swings across, and tips onto the point.
struct SpikeFlight: ViewModifier, Animatable {
    var progress: CGFloat
    /// How far it swings up on the way.
    var hop: CGFloat = 54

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
        let point = CGSize(width: Self.corner.width + SpikeView.size.width - SpikeView.rodX,
                           height: Self.corner.height + SpikeView.size.height - SpikeView.tipY)
        content.visualEffect { [progress, hop] view, place in
            let p = Self.pose(progress, size: place.size, page: progress > 0 ? place.bounds(of: .named(Self.page)) : nil, point: point, hop: hop)
            return view
                .rotation3DEffect(.degrees(p.tip), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.5)
                .scaleEffect(p.scale, anchor: .top)
                .rotationEffect(.degrees(p.lean), anchor: .top)
                .offset(p.move)
                .opacity(p.fade)
        }
    }

    /// Where it is and how it's held, part of the way. `page` is in the paper's own coordinates.
    nonisolated static func pose(_ progress: CGFloat, size: CGSize, page: CGRect?, point: CGSize, hop: CGFloat) -> Pose {
        let t = min(1, max(0, progress))
        guard t > 0, let page else { return Pose() }
        // The rod goes through the middle of its top edge.
        let to = CGPoint(x: page.maxX - point.width, y: page.maxY - point.height)
        let there = min(1, t / 0.84)
        let tip = max(0, (t - 0.5) / 0.5)
        let push = max(0, (t - 0.84) / 0.16)
        return Pose(move: CGSize(width: (to.x - size.width / 2) * there,
                                 height: to.y * there - hop * 4 * there * (1 - there) + 34 * push),
                    scale: 1 - 0.46 * there,
                    lean: 8 * sin(Double.pi * Double(there)),
                    tip: Double(tip) * 64,
                    fade: Double(1 - max(0, (t - 0.8) / 0.2)))
    }
}

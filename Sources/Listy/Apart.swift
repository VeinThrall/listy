import AppKit
import SwiftUI

/// Something that moves on a full page, in a view of its own. For every picture of a motion SwiftUI goes through everything
/// that shares its view, however small the thing is that moves, and a page of tickets takes much longer than the thing itself.
/// So the page doesn't notice what goes on in here. It's only to look at: the mouse goes straight through it.
struct Apart<Content: View>: NSViewRepresentable {
    var clicks = false
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> ApartView {
        let view = ApartView(rootView: scene(context))
        view.clicks = clicks
        return view
    }
    func updateNSView(_ view: ApartView, context: Context) { view.rootView = scene(context) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ApartView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }

    /// (With the page's own light, room and the rest.)
    private func scene(_ context: Context) -> AnyView { AnyView(content().environment(\.self, context.environment)) }
}

final class ApartView: NSHostingView<AnyView> {
    var clicks = false

    required init(rootView: AnyView) {
        super.init(rootView: rootView)
        // (The page says how big it is, and it may reach out of that.)
        sizingOptions = []
        safeAreaRegions = []
        clipsToBounds = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { clicks ? super.hitTest(point) : nil }
}

import AppKit
import SwiftUI

/// `--demo-speed pieces`: twelve of each thing a page is made of, in a window of their own, to see which ones cost the most.
@MainActor
final class PieceShow: ObservableObject {
    @Published var name: String?
    @Published var now = Date()

    static let all = ["nothing", "ticket", "ticket café", "paper", "paper café", "clip", "clip café", "symbol", "symbol named", "symbol helped", "more", "box",
                      "stamp", "words", "words system", "head", "rules", "hover", "listeners", "tap", "spoken", "rail", "rail café", "front paper", "row", "chip",
                      "pane café", "marker", "nothing", "ticket"]
}

struct PiecesPage: View {
    @ObservedObject var show: PieceShow
    let groups: [DeadlineGroup]
    let list: [StationDef]
    let cal: Calendar
    let fmt: Fmt

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let name = show.name {
                ForEach(0..<3, id: \.self) { row in
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(0..<4, id: \.self) { i in
                            one(name, row * 4 + i).frame(maxWidth: 236, alignment: .topLeading)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.wallScale, 1)
        .coordinateSpace(.named(RoomWall.space))
    }

    /// A view of macOS's own with nothing in it.
    private struct Bare: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView { NSView() }
        func updateNSView(_ v: NSView, context: Context) {}
    }

    private func one(_ name: String, _ i: Int) -> some View {
        let cafe = name.hasSuffix(" café")
        return piece(cafe ? String(name.dropLast(5)) : name, i)
            .railLook(cafe ? .cafe : .kitchen, .light, black: false)
    }

    @ViewBuilder private func piece(_ name: String, _ i: Int) -> some View {
        let g = groups[i % groups.count]
        switch name {
        case "ticket": ticket(g)
        case "paper": TicketPaper(seed: i, wide: 236).frame(height: 210)
        case "clip": TicketClip(station: "quiz")
        case "rail": RailBar()
        default: small(name, i, g)
        }
    }

    @ViewBuilder private func small(_ name: String, _ i: Int, _ g: DeadlineGroup) -> some View {
        switch name {
        case "symbol": symbol
        case "symbol named": symbol.instantName("Start cooking")
        case "symbol helped": symbol.help("Start cooking")
        case "marker": Color.clear.frame(width: 20, height: 20).background(Bare())
        case "more":
            Menu {
                Button {} label: { Label("Edit", systemImage: "pencil") }
                Menu {
                    ForEach(Rail.holdOptions(for: g, cal: cal, now: show.now), id: \.self) { o in
                        Button(o.label + " · " + fmt.string(o.date, "EEE MMM d")) {}
                    }
                } label: { Label("Hold until", systemImage: "pause") }
                Button {} label: { Label("Details", systemImage: "info.circle") }
                Divider()
                Button {} label: { Label("Not for me", systemImage: "eye.slash") }
            } label: {
                Text("···").font(.receipt(13, weight: .bold)).frame(width: 28, height: 24).contentShape(Rectangle())
            }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
        case "box": HandCheckButton(size: 21, help: "Done", action: {})
        case "stamp": RubberStamp(text: "LATE", angle: -8)
        default: smaller(name, i, g)
        }
    }

    @ViewBuilder private func smaller(_ name: String, _ i: Int, _ g: DeadlineGroup) -> some View {
        let left = Countdown.text(to: g.due(cal: cal), now: show.now)
        switch name {
        case "words", "words system":
            let own = name == "words"
            VStack(alignment: .leading, spacing: 3) {
                Text(g.title).font(own ? .receipt(14, weight: .semibold) : .system(size: 14, weight: .semibold)).lineLimit(4)
                Text(metaLine(g.course, left)).font(own ? .receipt(10.5) : .system(size: 10.5)).opacity(0.62).lineLimit(2)
                Text("Added by you").font(own ? .receipt(10.5, weight: .medium) : .system(size: 10.5, weight: .medium)).lineLimit(2)
                Text("Two pages about chapter \(i).").font(own ? .receipt(10.5) : .system(size: 10.5)).lineLimit(4)
            }
        case "head": TicketHead(number: Rail.number(i), station: Rail.station(g, list), countdown: left, ink: Ink.soon, style: RailLook.kitchen.ticket)
        case "rules":
            VStack(spacing: 8) {
                TicketRule()
                TicketRule()
            }
        case "hover": Color.clear.frame(width: 236, height: 100).onContinuousHover { _ in }.onDisappear {}
        case "listeners":
            Color.clear.frame(width: 236, height: 100)
                .onReceive(NotificationCenter.default.publisher(for: .listyStopWriting)) { _ in }
                .onReceive(NotificationCenter.default.publisher(for: .listyDemoWrite)) { _ in }
        case "tap": Color.clear.frame(width: 236, height: 100).contentShape(Rectangle()).gesture(TapGesture().onEnded {}, including: .all)
        case "spoken": Color.clear.frame(width: 236, height: 100).accessibilityElement(children: .contain).accessibilityLabel(left)
        case "front paper": Color.clear.frame(height: 150).background(TicketPaper(seed: i))
        case "row": TaskRow(group: g, onDone: {}, open: {})
        case "chip": EventChip(group: g, fmt: fmt, wrap: true, begins: true) {}
        case "pane": Color.clear.frame(height: 100).background { RoomPane(room: .cafe, shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
        default: Color.clear.frame(width: 236, height: 100)
        }
    }

    private var symbol: some View {
        Button {} label: { Image(systemName: "frying.pan") }.buttonStyle(PrintedIconStyle(tint: Ink.print))
    }

    private func ticket(_ g: DeadlineGroup) -> some View {
        TicketView(group: g, station: Rail.station(g, list), fired: nil, steps: [], cookedMinutes: 0, headsUpDays: 0, now: show.now, cal: cal, fmt: fmt,
                   onFire: {}, onCook: {}, onServe: {}, onOpen: {}, onToggleStep: { _ in }, onHold: { _ in }, onVoid: {}, note: nil, onNote: { _ in })
    }
}

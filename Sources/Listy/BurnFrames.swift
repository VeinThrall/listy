import SwiftUI
import AppKit

/// For the release checks only: `--demo --demo-burn-sheet` shows a ticket, a spike slip and a receipt burning, each held
/// at four moments, in one window on the desktop, so a screenshot shows every stage of the fire (a live burn is over
/// in two seconds and screenshots of it depend on timing). Sample paper only.
@MainActor
enum BurnFrames {
    static let moments: [CGFloat] = [0.12, 0.35, 0.6, 0.85]
    private static var panel: NotePanel?

    /// Opens the sheet in the middle of the main screen, scaled to fit.
    static func show() {
        let sheet = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sheets().enumerated()), id: \.offset) { _, entry in entry.1 }
        }
        .background(Color(hex: 0x23262B))
        let host = NSHostingView(rootView: AnyView(sheet))
        let natural = host.fittingSize
        let screen = DeskWindows.screen
        let scale = min(1, (screen.width * 0.94) / max(1, natural.width), (screen.height * 0.94) / max(1, natural.height))
        let size = NSSize(width: natural.width * scale, height: natural.height * scale)
        let scaled = NSHostingView(rootView: AnyView(sheet.scaleEffect(scale, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)))
        let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        let p = NotePanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NoteWindows.desktopLevel
        p.title = "Listy burn sheet"
        p.contentView = scaled
        p.orderFrontRegardless()
        panel = p
        Demo.log("burn sheet shown")
    }

    static func sheets() -> [(String, AnyView)] {
        let now = Date(timeIntervalSince1970: 1_796_847_300)
        let slip = SpikeSlip(id: "burn-frames-slip", title: "Business Case Analysis", course: "FDNBUSM", kind: "Assignment", at: now, angle: 0)
        let lines = [
            ReceiptLine(id: "b1", at: now.addingTimeInterval(-9000), text: "workout", minutes: 60),
            ReceiptLine(id: "b2", at: now.addingTimeInterval(-6000), text: "read chapter 5", minutes: 45),
            ReceiptLine(id: "b3", at: now.addingTimeInterval(-3000), text: "iced coffee", cents: 14_500),
        ]
        let receipt = TornReceipt(id: "burn-frames-receipt", number: 7, started: now.addingTimeInterval(-9000), printed: now, lines: lines)
        return [
            ("burn-ticket", AnyView(row { p in
                sampleTicket.modifier(BurnAway(progress: p, embers: true, seed: PaperTone.seed("burn-frames-ticket")))
            })),
            ("burn-slip", AnyView(row { p in
                SpikeSlipFace(slip: slip, stripe: Color(hex: 0x2F7D4F), stamped: true)
                    .frame(width: SpikeView.slip.width, height: SpikeView.slip.height)
                    .modifier(BurnAway(progress: p, embers: true, seed: PaperTone.seed(slip.id), slant: 0.55))
            })),
            ("burn-receipt", AnyView(row { p in
                TornReceiptView(receipt: receipt)
                    .modifier(BurnAway(progress: p, embers: true, seed: receipt.number &* 7919 &+ 13, slant: -0.3))
            })),
        ]
    }

    /// One piece of paper at each moment, side by side on a dark desk, with room above for smoke and below for ash.
    static func row<V: View>(@ViewBuilder _ make: @escaping (CGFloat) -> V) -> some View {
        HStack(alignment: .top, spacing: 40) {
            ForEach(Array(moments.enumerated()), id: \.offset) { _, p in
                VStack(spacing: 10) {
                    make(p)
                    Text("\(Int((p * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.7))
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 90)
        .padding(.bottom, 60)
        .background(Color(hex: 0x23262B))
        .environment(\.colorScheme, .light)
    }

    /// A ticket like the ones on the rail: thermal paper, a header, a title and a dashed rule.
    static var sampleTicket: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("#575 ASSIGNMENT").font(.receipt(8.5, weight: .bold))
                Spacer()
                Text("IN 7 HOURS").font(.receipt(8.5, weight: .bold)).foregroundStyle(Ink.red)
            }
            DashedRule()
            Text("Reflection Journal: Week 10").font(.receipt(12, weight: .bold))
            Text("FDNECON · Thu Dec 17, 11:59 PM").font(.receipt(9)).opacity(0.7)
            DashedRule()
            HStack {
                Text("☐ DONE").font(.receipt(10, weight: .bold))
                Spacer()
                Text("FIRE").font(.receipt(9.5, weight: .bold))
            }
        }
        .foregroundStyle(Ink.print)
        .padding(14)
        .frame(width: 220, height: 180, alignment: .topLeading)
        .background(ReceiptPaper(seed: 575))
    }
}

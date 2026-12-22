import SwiftUI
import AppKit

/// For the release checks only: `--demo --demo-burn-sheet` shows a ticket, a spike slip and a receipt burning, each held
/// at four moments, in one window on the desktop, so a screenshot shows every stage of the fire (a live burn is over
/// in two seconds and screenshots of it depend on timing). Sample paper only.
@MainActor
enum BurnFrames {
    static let moments: [CGFloat] = [0.12, 0.35, 0.6, 0.85]
    private static var panel: NotePanel?

    static func show() {
        present(AnyView(VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sheets().enumerated()), id: \.offset) { _, entry in entry.1 }
        }
        .background(Color(hex: 0x23262B))), title: "Listy burn sheet", event: "burn sheet shown")
    }

    /// Opens a sheet in the middle of the main screen, scaled to fit.
    static func present(_ sheet: AnyView, title: String, event: String) {
        let host = NSHostingView(rootView: sheet)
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
        p.title = title
        p.contentView = scaled
        p.orderFrontRegardless()
        panel = p
        Demo.log(event)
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

/// For the release checks only: `--demo --demo-paper-sheet` shows a receipt held at several moments of being carried,
/// each inside an outline of its real window (nothing may cross it), and a sticky note's tape at each stage of its peel.
@MainActor
enum PaperFrames {
    static func show() {
        BurnFrames.present(AnyView(sheet), title: "Listy paper sheet", event: "paper sheet shown")
    }

    /// Held near the top, by a side, and by the bottom; thrown right, thrown left, and lying still.
    static let poses: [(grip: CGPoint, lean: Double, curl: Double)] = [
        (CGPoint(x: 0.5, y: 0.5), 0, 0), (CGPoint(x: 0.5, y: 0.06), 13, 17), (CGPoint(x: 0.5, y: 0.06), -13, -17),
        (CGPoint(x: 0.92, y: 0.5), 9, -17), (CGPoint(x: 0.2, y: 0.95), -13, 14),
    ]
    static let peels: [CGFloat] = [0, 0.17, 0.4, TapeSpot.held, 0.94]

    static var sheet: some View {
        let now = Date(timeIntervalSince1970: 1_796_847_300)
        let lines = [
            ReceiptLine(id: "p1", at: now.addingTimeInterval(-9000), text: "workout", minutes: 60),
            ReceiptLine(id: "p2", at: now.addingTimeInterval(-6000), text: "read chapter 5", minutes: 45),
            ReceiptLine(id: "p3", at: now.addingTimeInterval(-3000), text: "iced coffee", cents: 14_500),
            ReceiptLine(id: "p4", at: now.addingTimeInterval(-900), text: "lab report draft", minutes: 90),
        ]
        let receipt = TornReceipt(id: "paper-frames-receipt", number: 8, started: now.addingTimeInterval(-9000), printed: now, lines: lines)
        let paper = PrinterWindows.paperSize(of: receipt)
        let room = PrinterWindows.room(for: paper)
        return VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(poses.enumerated()), id: \.offset) { _, pose in
                    let grip = CGPoint(x: pose.grip.x * paper.width, y: pose.grip.y * paper.height)
                    let bend = held(paper, grip: grip, lean: pose.lean, curl: pose.curl, room: room)
                    TornReceiptView(receipt: receipt, lifted: !bend.isFlat)
                        .environment(\.sheetBend, bend)
                        .overlay(alignment: .topLeading) {
                            Circle().stroke(Color.red.opacity(bend.isFlat ? 0 : 0.8), lineWidth: 2)
                                .frame(width: 14, height: 14)
                                .offset(x: grip.x - 7, y: grip.y - 7)
                        }
                        .padding(EdgeInsets(top: room.height, leading: room.width, bottom: room.height, trailing: room.width))
                        .overlay(Rectangle().strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }
            }
            HStack(alignment: .top, spacing: 60) {
                ForEach(Array(peels.enumerated()), id: \.offset) { i, amount in
                    StickyFace(paper: PostIt.all[i % PostIt.all.count], header: "FDNBUSM", title: "Business Case Analysis", note: nil, due: "in 1 day",
                               dueUrgent: i == 1, lifted: amount > 0.3, onDone: {})
                        .frame(width: DeskWindows.notePaper.width, height: DeskWindows.notePaper.height)
                        .overlay(alignment: .top) { NoteTape(seed: 20 + i * 7, amount: amount) }
                        .rotationEffect(.degrees(amount > 0.3 ? 6 : -1.4), anchor: .topLeading)
                }
            }
            .padding(.leading, 60)
        }
        .padding(40)
        .background(Color(hex: 0x6E7F80))
        .environment(\.colorScheme, .light)
    }

    /// A pose, no further than its window lets it go (the same limit as when you carry it).
    private static func held(_ paper: CGSize, grip: CGPoint, lean: Double, curl: Double, room: CGSize) -> PaperBend {
        var swing = PaperSwing(size: paper, grip: grip)
        swing.limit(room: room, tilt: 4, keep: 26)
        return PaperBend(size: paper, grip: grip, lean: max(-swing.maxLean, min(swing.maxLean, lean)), curl: max(-swing.maxCurl, min(swing.maxCurl, curl)))
    }
}

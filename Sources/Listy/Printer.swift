import SwiftUI
import AppKit
import Combine

// A receipt printer on your desktop.
// Type what you did and it prints a line; tasks you finish print by themselves. PRINT adds the totals.
// Grab the paper and pull: it rips off (with a tear) and hangs from your hand, bending as you carry it (Carry.swift).
// Drop it on the spike to spike it, or anywhere on the desktop to keep it there.

// MARK: - Paper

/// Receipt paper with torn, serrated ends, like paper ripped against a printer's teeth. It can be bent.
struct TornPaperShape: Shape {
    var seed: Int = 0
    var top: Bool = true
    var bottom: Bool = true
    var tooth: CGFloat = 3.2
    /// How the sheet is bent (nil: it lies flat).
    var bend: PaperBend? = nil

    func path(in r: CGRect) -> Path {
        var p = Path()
        guard r.width > 1, r.height > 1 else { return p }
        let bent: PaperBend? = (bend?.isFlat ?? true) ? nil : bend
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            guard let bent else { return CGPoint(x: x, y: y) }
            let q = bent.point(x: x - r.minX, y: y - r.minY)
            return CGPoint(x: r.minX + q.x, y: r.minY + q.y)
        }
        let n = max(4, Int(r.width / 6.5))
        let step = r.width / CGFloat(n)
        var s = UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 7
        func depth() -> CGFloat {
            s = s &* 1_664_525 &+ 1_013_904_223
            return tooth * (0.55 + CGFloat(s >> 24) / 255 * 0.8)
        }
        let topY = r.minY + (top ? tooth : 0)
        let bottomY = r.maxY - (bottom ? tooth : 0)
        /// A long edge: straight when it's flat, and in short pieces when it's bent.
        func side(_ x: CGFloat, from a: CGFloat, to b: CGFloat) {
            let pieces = bent == nil ? 1 : 16
            for i in 1...pieces { p.addLine(to: at(x, a + (b - a) * CGFloat(i) / CGFloat(pieces))) }
        }
        p.move(to: at(r.minX, topY))
        if top {
            for i in 0..<n {
                let x0 = r.minX + CGFloat(i) * step
                p.addLine(to: at(x0 + step / 2, topY - depth()))
                p.addLine(to: at(x0 + step, topY))
            }
        } else {
            p.addLine(to: at(r.maxX, topY))
        }
        side(r.maxX, from: topY, to: bottomY)
        if bottom {
            for i in 0..<n {
                let x0 = r.maxX - CGFloat(i) * step
                p.addLine(to: at(x0 - step / 2, bottomY + depth()))
                p.addLine(to: at(x0 - step, bottomY))
            }
        } else {
            p.addLine(to: at(r.minX, bottomY))
        }
        side(r.minX, from: bottomY, to: topY)
        p.closeSubpath()
        return p
    }
}

/// Clean white thermal paper. On a bent sheet, light rolls over the curve.
struct ThermalPaper: View {
    var seed: Int = 0
    var top = true
    var bottom = true
    var lifted = false
    @Environment(\.sheetBend) private var bend
    @Environment(\.sheetScrunched) private var scrunched

    var body: some View {
        let shape = TornPaperShape(seed: seed, top: top, bottom: bottom, bend: bend)
        let shadow: Double = lifted ? 0.28 : 0.16
        let blur: CGFloat = lifted ? 16 : 7
        let drop: CGFloat = lifted ? 14 : 5
        let tone = ReceiptPaper.tones(dark: false)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: tone.top), Color(hex: tone.bottom)], startPoint: .top, endPoint: .bottom))
            shape.fill(RollCurl.shade)
            shape.fill(light)
            CutEdge(shape: shape, strength: 0.8)
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.14), radius: 0.6, y: 0.5)
        .shadow(color: Color.black.opacity(shadow), radius: blur, x: 2, y: drop)
        .opacity(scrunched ? 0 : 1)
        .accessibilityHidden(true)
    }

    /// The bend catches the light on one side and falls into shade on the other.
    private var light: LinearGradient {
        let curl: Double = bend?.curl ?? 0
        let a: Double = min(0.16, abs(curl) * 0.009)
        let stops: [Gradient.Stop] = curl >= 0
            ? [.init(color: Color.white.opacity(0), location: 0), .init(color: Color.white.opacity(a * 0.6), location: 0.55), .init(color: Color.black.opacity(a), location: 1)]
            : [.init(color: Color.white.opacity(0), location: 0), .init(color: Color.black.opacity(a * 0.5), location: 0.5), .init(color: Color.white.opacity(a * 0.8), location: 1)]
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

/// A barcode: bars from the receipt's number, so every receipt has its own.
struct ReceiptBarcode: View {
    let seed: Int
    var height: CGFloat = 30
    var scale: CGFloat = 1.15
    var ink = Ink.print

    var body: some View {
        let bars = ReceiptFormat.bars(seed)
        HStack(spacing: 0) {
            ForEach(Array(bars.enumerated()), id: \.offset) { i, w in
                Rectangle()
                    .fill(i % 2 == 0 ? ink : Color.clear)
                    .frame(width: CGFloat(w) * scale)
            }
        }
        .frame(height: height)
        .accessibilityLabel("Barcode")
    }
}

/// "8:15PM workout ............ 1H"
struct ReceiptLineRow: View {
    let line: ReceiptLine
    var tz: TimeZone = ReceiptFormat.zone

    var body: some View {
        // The time and the amount always print in full; the words get what's left (and end in … if they must).
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(ReceiptFormat.time(line.at, tz: tz))
                .fixedSize()
            Text(line.text.lowercased())
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            DotLeader()
            Text(ReceiptFormat.amount(line))
                .fixedSize()
        }
        .font(.receipt(9.5))
        .foregroundStyle(Ink.print)
        .accessibilityElement(children: .combine)
    }
}

/// The dots between a line's words and its amount.
struct DotLeader: View {
    var ink = Ink.print

    var body: some View {
        Line()
            .stroke(ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [0.1, 3.4]))
            .frame(height: 1)
            .frame(minWidth: 6)
            .accessibilityHidden(true)
    }
}

/// TODAY'S RECEIPT, the date and when it started.
struct ReceiptHeader: View {
    let started: Date
    var tz: TimeZone = ReceiptFormat.zone

    var body: some View {
        VStack(spacing: 2) {
            Text("TODAY'S RECEIPT").font(.receipt(12, weight: .heavy)).tracking(1)
            Text("* * *").font(.receipt(9))
            Text(ReceiptFormat.date(started, tz: tz)).font(.receipt(9.5, weight: .semibold))
            Text("STARTED " + ReceiptFormat.time(started, tz: tz)).font(.receipt(9))
        }
        .foregroundStyle(Ink.print)
        .frame(maxWidth: .infinity)
    }
}

/// Totals, the thank-you, the barcode and the number: what PRINT adds.
struct ReceiptFooter: View {
    let totals: ReceiptTotals
    let number: Int
    let printed: Date
    var tz: TimeZone = ReceiptFormat.zone

    var body: some View {
        VStack(spacing: 5) {
            DashedRule().ridesOnSheet()
            total("ITEMS", "\(totals.items)").ridesOnSheet()
            total("FOCUS TIME", totals.minutes > 0 ? ReceiptFormat.duration(totals.minutes) : "—").ridesOnSheet()
            total("SPENT", ReceiptFormat.money(totals.cents)).ridesOnSheet()
            DashedRule().ridesOnSheet()
            Text("THANK YOU FOR SHOWING UP").font(.receipt(9.5, weight: .bold)).tracking(0.6)
                .frame(maxWidth: .infinity)
                .ridesOnSheet()
            ReceiptBarcode(seed: number &* 7919 &+ Int(printed.timeIntervalSince1970) / 86_400)
                .frame(maxWidth: .infinity)
                .ridesOnSheet()
            HStack {
                Text(ReceiptFormat.number(number))
                Spacer()
                Text(ReceiptFormat.time(printed, tz: tz))
            }
            .font(.receipt(8.5))
            .opacity(0.75)
            .ridesOnSheet()
        }
        .foregroundStyle(Ink.print)
    }

    func total(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(label).font(.receipt(9.5, weight: .bold)).fixedSize()
            DotLeader()
            Text(value).font(.receipt(9.5, weight: .bold)).fixedSize()
        }
    }
}

/// A finished receipt, read top to bottom. It's the same sheet in the printer (cut straight at the slot) and in your
/// hand (torn at the top), so nothing changes at the moment it rips.
struct TornReceiptView: View {
    let receipt: TornReceipt
    var lifted = false
    /// Torn at the top, or still coming out of the printer.
    var torn = true

    static let width: CGFloat = PrinterLayout.paperWidth

    var body: some View {
        rows
            .background(ThermalPaper(seed: receipt.number, top: torn, lifted: lifted))
            .coordinateSpace(.named(PaperBend.space))
    }

    var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ReceiptHeader(started: receipt.started).ridesOnSheet()
            DashedRule().ridesOnSheet()
            ForEach(receipt.lines) { ReceiptLineRow(line: $0).ridesOnSheet() }
            ReceiptFooter(totals: receipt.totals, number: receipt.number, printed: receipt.printed)
        }
        .padding(.horizontal, 12)
        .padding(.top, 15)
        .padding(.bottom, 14)
        .frame(width: Self.width)
    }
}

/// The paper while the day is still going: what you did last is at the top, by the slot, and the title, printed
/// first, has come out furthest.
struct PrinterTape: View {
    let lines: [ReceiptLine]
    let started: Date
    /// The line that's printing right now, and how far along it is.
    var printingID: String? = nil
    var printed: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(lines.reversed()) { line in
                ReceiptLineRow(line: line)
                    .modifier(PrintReveal(progress: line.id == printingID ? printed : 1))
                    .ridesOnSheet()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            DashedRule().ridesOnSheet()
            ReceiptHeader(started: started).ridesOnSheet()
        }
        .padding(.horizontal, 12)
        .padding(.top, 15)
        .padding(.bottom, 14)
        .frame(width: PrinterLayout.paperWidth, alignment: .leading)
    }
}

/// Ripped off before PRINT, the receipt finishes itself in your hand: the paper runs out to its full length first,
/// then the totals and the reading order develop on it. `progress` goes from 0 (the tape as it was) to 1 (finished).
struct FinishingReceipt: View, Animatable {
    let receipt: TornReceipt
    let tapeHeight: CGFloat
    let fullHeight: CGFloat
    var lifted = false
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let paper = min(1, max(0, progress / 0.5))
        let ink = min(1, max(0, (progress - 0.35) / 0.65))
        let height = tapeHeight + (fullHeight - tapeHeight) * paper
        ZStack(alignment: .top) {
            TornReceiptView(receipt: receipt).rows
                .opacity(Double(ink))
            if ink < 1 {
                PrinterTape(lines: receipt.lines, started: receipt.started)
                    .opacity(Double(1 - ink))
            }
        }
        .frame(width: PrinterLayout.paperWidth, height: fullHeight, alignment: .top)
        .background(alignment: .top) {
            ThermalPaper(seed: receipt.number, lifted: lifted)
                .frame(height: height)
        }
        .coordinateSpace(.named(PaperBend.space))
    }
}

// MARK: - The printer

/// A small cream ticket printer: a molded case with a lid, air vents, a lit button, and a dark mouth with a steel bar
/// to tear against.
struct PrinterBody: View {
    var printing = false
    /// The round button on the lid prints the totals.
    var onButton: (() -> Void)? = nil

    private static let width: CGFloat = PrinterLayout.body.width
    private static let height: CGFloat = PrinterLayout.body.height

    var body: some View {
        ZStack(alignment: .topLeading) {
            feet
            shell
            name
            vents.offset(x: 92, y: 15)
            light.offset(x: 164 - 8, y: 24 - 8)
            button.offset(x: 186 - 12, y: 24 - 12)
            mouth
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Receipt printer")
    }

    // MARK: The case

    private var feet: some View {
        ForEach(0..<2, id: \.self) { i in
            RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                .fill(Color(hex: 0x1D1A17))
                .frame(width: 24, height: 6)
                .offset(x: i == 0 ? 20 : Self.width - 44, y: Self.height - 3)
        }
    }

    private var shell: some View {
        let shape = PrinterCase()
        return ZStack(alignment: .topLeading) {
            shape.fill(SteelTone.down([
                .init(color: Color(hex: 0xFFFCF6), location: 0),
                .init(color: Color(hex: 0xF8F4EB), location: 0.10),
                .init(color: Color(hex: 0xF1EBDE), location: 0.36),
                .init(color: Color(hex: 0xE4DCCB), location: 0.38),
                .init(color: Color(hex: 0xECE5D6), location: 0.62),
                .init(color: Color(hex: 0xCFC5B0), location: 1)
            ]))
            MoldedOverlay(strength: 0.12)
            // It's rounded: the sides turn away from the light.
            Rectangle().fill(SteelTone.across([
                .init(color: Color.black.opacity(0.14), location: 0),
                .init(color: Color.white.opacity(0.10), location: 0.05),
                .init(color: Color.white.opacity(0.28), location: 0.12),
                .init(color: Color.white.opacity(0), location: 0.24),
                .init(color: Color.white.opacity(0), location: 0.78),
                .init(color: Color.black.opacity(0.02), location: 0.93),
                .init(color: Color.black.opacity(0.16), location: 1)
            ]))
            Rectangle()
                .fill(LinearGradient(stops: [
                    .init(color: Color.white.opacity(0.85), location: 0),
                    .init(color: Color.white.opacity(0.3), location: 0.25),
                    .init(color: Color.white.opacity(0), location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .frame(height: 16)
            seam
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .clipShape(shape)
        .compositingGroup()
        .overlay(shape.stroke(LinearGradient(colors: [Color.white.opacity(0.95), Color.white.opacity(0.2), Color(hex: 0x4A4130).opacity(0.55)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
        .shadow(color: Color.black.opacity(0.26), radius: 2, y: 2)
        .shadow(color: Color.black.opacity(0.27), radius: 11, y: 11)
    }

    /// Where the lid opens, with a notch for a fingertip.
    private var seam: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(hex: 0x5A4F3C).opacity(0.55)).frame(height: 1.1).offset(y: 39.5)
            Rectangle().fill(Color.white.opacity(0.75)).frame(height: 0.9).offset(y: 40.7)
            FingerNotch()
                .fill(LinearGradient(colors: [Color(hex: 0x8F8468), Color(hex: 0xD9CFB9)], startPoint: .top, endPoint: .bottom))
                .frame(width: 34, height: 6)
                .offset(x: Self.width / 2 - 17, y: 40.5)
        }
    }

    /// Pressed into the plastic.
    private var name: some View {
        Text("LISTY")
            .font(.system(size: 9, weight: .black, design: .rounded))
            .tracking(2.4)
            .foregroundStyle(Color(hex: 0x8F8468))
            .shadow(color: Color.white.opacity(0.85), radius: 0, y: 0.8)
            .offset(x: 22, y: 18)
            .accessibilityHidden(true)
    }

    private var vents: some View {
        HStack(spacing: 3.8) {
            ForEach(0..<5, id: \.self) { _ in
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0x5D533F), Color(hex: 0xA99D84)], startPoint: .top, endPoint: .bottom))
                    .overlay(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 0.4).offset(x: 0.4, y: 0.5))
                    .frame(width: 2.6, height: 14)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Its light and button

    private var light: some View {
        ZStack {
            Circle().fill(Color(hex: 0x3BD16F).opacity(0.55)).frame(width: 16, height: 16).blur(radius: 3.5).opacity(printing ? 1 : 0)
            Circle().fill(Color(hex: 0x6D6249)).frame(width: 6.2, height: 6.2)
            Circle()
                .fill(RadialGradient(colors: printing ? [Color(hex: 0xD6FFE4), Color(hex: 0x3BD16F), Color(hex: 0x13823D)]
                                                      : [Color(hex: 0xC9D8CC), Color(hex: 0x87A591), Color(hex: 0x5F7A68)],
                                     center: UnitPoint(x: 0.37, y: 0.35), startRadius: 0, endRadius: 2.8))
                .frame(width: 4.6, height: 4.6)
        }
        .frame(width: 16, height: 16)
        .animation(.easeOut(duration: 0.15), value: printing)
        .accessibilityHidden(true)
    }

    private var button: some View {
        Button { onButton?() } label: {
            Image(systemName: "chevron.up")
                .font(.system(size: 8, weight: .black))
                .foregroundStyle(Color(hex: 0x6D6249))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(MoldedButtonStyle())
        .disabled(onButton == nil)
        .instantName("Print the totals")
    }

    // MARK: The mouth

    /// Where the paper comes out. (The steel bar you tear against is drawn over the paper: `TearBar`.)
    private var mouth: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x0F0D0B), Color(hex: 0x231F1A), Color(hex: 0x4A4337)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(LinearGradient(colors: [Color.black.opacity(0.55), Color.white.opacity(0.8)], startPoint: .top, endPoint: .bottom), lineWidth: 0.9))
            .frame(width: Self.width - 12, height: 15)
            .offset(x: 6, y: 69)
            .accessibilityHidden(true)
    }
}

/// The printer's outline: a little wider at the bottom, with soft shoulders.
struct PrinterCase: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x, y: r.minY + y) }
        var p = Path()
        p.move(to: at(22, 0))
        p.addLine(to: at(w - 22, 0))
        p.addQuadCurve(to: at(w - 1.6, 18), control: at(w - 3, 0))
        p.addLine(to: at(w, h - 22))
        p.addQuadCurve(to: at(w - 22, h), control: at(w, h))
        p.addLine(to: at(22, h))
        p.addQuadCurve(to: at(0, h - 22), control: at(0, h))
        p.addLine(to: at(1.6, 18))
        p.addQuadCurve(to: at(22, 0), control: at(3, 0))
        p.closeSubpath()
        return p
    }
}

private struct FingerNotch: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + 9, y: r.maxY), control: CGPoint(x: r.minX + 3, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - 9, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - 3, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// A round button molded into the case: it sits in a ring and goes down when you press it.
private struct MoldedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        ZStack {
            Circle().fill(Color.white.opacity(0.7)).frame(width: 22.4, height: 22.4).offset(y: 0.8)
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0xA2967B), Color(hex: 0xEFE7D6)], startPoint: .top, endPoint: .bottom))
                .frame(width: 22.4, height: 22.4)
            Circle()
                .fill(LinearGradient(colors: down ? [Color(hex: 0xD8CDB6), Color(hex: 0xE9E0CD)] : [Color(hex: 0xFDFAF2), Color(hex: 0xE6DCC8), Color(hex: 0xC6BAA1)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(Circle().stroke(Color(hex: 0x5A4F3C).opacity(0.35), lineWidth: 0.5))
                .frame(width: 18.4, height: 18.4)
                .shadow(color: Color.black.opacity(down ? 0.1 : 0.35), radius: down ? 0.4 : 1.1, y: down ? 0.3 : 1.2)
            configuration.label.offset(y: down ? 0.6 : 0)
        }
        .frame(width: 24, height: 24)
        .contentShape(Circle())
        .animation(.easeOut(duration: 0.08), value: down)
    }
}

/// The steel bar across the printer's mouth. The paper comes out from under its teeth, and tears against them.
struct TearBar: View {
    static let size = CGSize(width: PrinterLayout.body.width - 22, height: 7)

    var body: some View {
        let shape = TearTeeth()
        ZStack {
            shape.fill(SteelTone.down([
                .init(color: Color(hex: 0xFBFCFD), location: 0),
                .init(color: Color(hex: 0xC4CBD1), location: 0.35),
                .init(color: Color(hex: 0xEEF1F3), location: 0.6),
                .init(color: Color(hex: 0x8E979F), location: 1)
            ]))
            BrushedOverlay(strength: 0.6)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(shape)
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.55), radius: 0.8, y: 1.2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TearTeeth: Shape {
    func path(in r: CGRect) -> Path {
        let teeth = 48, step = r.width / CGFloat(teeth), gum = r.minY + r.height * 0.66
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: gum))
        for i in 0..<teeth {
            let x = r.maxX - CGFloat(i) * step
            p.addLine(to: CGPoint(x: x - step / 2, y: r.maxY))
            p.addLine(to: CGPoint(x: x - step, y: gum))
        }
        p.closeSubpath()
        return p
    }
}

/// Where things sit in the printer's window.
enum PrinterLayout {
    /// Tall enough for a full receipt (16 lines and the totals) to hang, be pulled, and keep its shadow.
    static let window = NSSize(width: 520, height: 690)
    static let body = CGSize(width: 210, height: 108)
    static let bodyOrigin = CGPoint(x: 16, y: 16)
    static let panelOrigin = CGPoint(x: 240, y: 16)
    static let panelWidth: CGFloat = 264
    /// The paper comes out of the slot here (window coordinates, from the top-left).
    static let slot = CGPoint(x: 16 + 105, y: 16 + 82)
    static let paperWidth: CGFloat = 186
    /// The part of the window with something in it (y going up): the printer, its pad and a few lines of paper.
    static let seen = CGRect(x: 12, y: window.height - 290, width: 496, height: 280)

    /// Whether you can get at the printer itself with its window there. (Most of the window is room for paper below it.)
    static func isInReach(_ origin: NSPoint, screens: [NSRect]) -> Bool {
        let printer = NSRect(x: origin.x + bodyOrigin.x, y: origin.y + window.height - bodyOrigin.y - body.height, width: body.width, height: body.height)
        return screens.contains { $0.intersects(printer.insetBy(dx: body.width * 0.3, dy: body.height * 0.3)) }
    }

    /// The printer's window, with the top of the printer where you can catch it.
    @MainActor
    static func caught(_ f: NSRect, on places: [DeskReach.Place]? = nil) -> NSRect {
        DeskReach.frame(f, handle: NSRect(x: bodyOrigin.x, y: f.height - bodyOrigin.y - 56, width: body.width, height: 56), on: places ?? DeskReach.places)
    }

    /// How far you pull before it rips.
    static let tearPull: CGFloat = 34
    /// Where your hand was as it ripped: from where you took hold, as far along your pull as the paper gives. (A busy Mac tells
    /// Listy late, when the pointer is already further on.)
    static func ripsAt(_ hold: NSPoint, way: CGSize, pull: CGFloat) -> NSPoint {
        let part = min(1, tearPull / max(pull, 1))
        return NSPoint(x: hold.x + way.width * part, y: hold.y - way.height * part)
    }
    /// When each line of the totals is printed, from the start of its sound (the same recording: scripts/make-sounds.py,
    /// `printTotals`), and the last long feed.
    static let beats: [Double] = [0.09, 0.32, 0.52, 0.71, 0.90, 1.11, 1.21, 1.33]
    static let lastFeed: Double = 1.51
    static let lastFeedTime: Double = 0.38

    /// How much of the receipt is out after so many lines (the long feed brings out the rest).
    static func fed(after lines: Int) -> CGFloat {
        0.72 * CGFloat(min(max(lines, 0), beats.count)) / CGFloat(beats.count)
    }
}

// MARK: - The log panel, like a little order pad

struct PrinterPanel: View {
    let window: WindowRef
    @EnvironmentObject var receipts: ReceiptStore
    @State private var text = ""
    @State private var minutes: Int?
    @State private var customTime = false
    @State private var customText = ""
    @State private var money = ""
    @FocusState private var typing: Bool

    var body: some View {
        let book = receipts.book
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("DAILY")
                    .font(.receipt(9, weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Ink.print, in: RoundedRectangle(cornerRadius: 2))
                Spacer()
                TimelineView(.everyMinute) { ctx in
                    Text(ReceiptFormat.time(ctx.date))
                        .font(.receipt(9))
                        .foregroundStyle(Ink.print.opacity(0.55))
                }
            }
            TextField(book.finished ? "Rip it off to start again" : book.isFull ? "Paper's full: press PRINT" : "What did you do?",
                      text: $text)
                .textFieldStyle(.plain)
                .font(.receipt(13))
                .foregroundStyle(Ink.print)
                .focused($typing)
                .disabled(!book.canLog)
                .onSubmit { log() }
            HStack(spacing: 5) {
                ForEach([15, 30, 60, 120], id: \.self) { m in
                    chip(ReceiptFormat.duration(m).lowercased().replacingOccurrences(of: " ", with: ""), on: minutes == m && !customTime) {
                        customTime = false
                        minutes = minutes == m ? nil : m
                    }
                }
                chip("···", on: customTime) { customTime.toggle() }
                    .help("Another length")
                if customTime {
                    TextField("1h 30m", text: $customText)
                        .textFieldStyle(.plain)
                        .font(.receipt(10))
                        .frame(width: 54)
                        .onSubmit { if log() { typing = true } }
                }
            }
            HStack(spacing: 4) {
                Text(Locale.current.currencySymbol ?? "$").font(.receipt(11)).foregroundStyle(Ink.print.opacity(0.6))
                TextField("amount", text: $money)
                    .textFieldStyle(.plain)
                    .font(.receipt(11))
                    // (Back to the words, for the next line.)
                    .onSubmit { if log() { typing = true } }
            }
            DashedRule()
            HStack {
                Text(book.finished ? "Pull the paper to rip it off" : (text.isEmpty ? "" : "↵ prints it"))
                    .font(.receipt(8.5))
                    .foregroundStyle(Ink.print.opacity(0.5))
                Spacer()
                Button {
                    if !text.trimmingCharacters(in: .whitespaces).isEmpty, !log() { return }
                    receipts.printReceipt()
                } label: {
                    Text("PRINT")
                        .font(.receipt(10.5, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Ink.print, in: RoundedRectangle(cornerRadius: 3))
                }
                .buttonStyle(.plain)
                .disabled(book.current.isEmpty || book.finished)
                .opacity(book.current.isEmpty || book.finished ? 0.4 : 1)
                .help("Print your day: the totals, a thank-you and a barcode. Then rip it off.")
            }
        }
        .padding(12)
        .frame(width: PrinterLayout.panelWidth, alignment: .leading)
        // The desktop is behind every window: a click here gives the pad the keyboard, so you can type.
        .simultaneousGesture(TapGesture().onEnded { window.window?.makeKey() })
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(hex: ReceiptPaper.tones(dark: false).top))
                .shadow(color: Color.black.opacity(0.16), radius: 1, y: 1)
                .shadow(color: Color.black.opacity(0.18), radius: 12, y: 8)
        )
    }

    func chip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.receipt(9.5, weight: on ? .bold : .regular))
                .foregroundStyle(on ? Color.white : Ink.print)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(on ? Ink.print : Color.clear, in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Ink.print.opacity(on ? 0 : 0.35), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    /// Prints the line. A time or an amount that can't be read stays where you typed it, instead of going missing.
    @discardableResult
    func log() -> Bool {
        let m = customTime ? ReceiptFormat.minutes(from: customText) : minutes
        func isBad(_ typed: String, _ read: Int?) -> Bool { read == nil && !typed.trimmingCharacters(in: .whitespaces).isEmpty }
        if (customTime && isBad(customText, m)) || isBad(money, ReceiptFormat.cents(from: money)) {
            Sounds.play(.error)
            return false
        }
        if receipts.log(text, minutes: m, cents: ReceiptFormat.cents(from: money)) {
            text = ""
            money = ""
            customText = ""
            minutes = nil
            customTime = false
        }
        return true
    }
}

// MARK: - The printer on the desktop

/// How much of the paper has come out of the slot: 1 all of it, 0 none.
private struct FeedOut: ViewModifier, Animatable {
    var part: CGFloat

    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func body(content: Content) -> some View {
        let hidden: CGFloat = part - 1
        return content.visualEffect { paper, geo in paper.offset(y: hidden * geo.size.height) }
    }
}

struct DeskPrinterView: View {
    let window: WindowRef
    @EnvironmentObject var receipts: ReceiptStore
    @EnvironmentObject var store: ConfigStore
    @State private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    /// Whether the mouse is down on the printer, or on its paper. (They go back to false even if the drag is cut short.)
    @GestureState private var moving = false
    @GestureState private var ripping = false
    /// How far the paper's being pulled (before it rips).
    @State private var pull: CGFloat = 0
    /// After it rips: the receipt that's in your hand.
    @State private var torn: String?
    @State private var printing = false
    /// The line that's printing right now, and how far along it is.
    @State private var revealID: String?
    @State private var reveal: CGFloat = 1
    /// How much of the paper is out of the printer: 1 all of it, 0 none.
    @State private var out: CGFloat = 1
    /// The finished receipt is on the paper (after PRINT), instead of the running tape.
    @State private var finished = false

    var body: some View {
        let book = receipts.book
        ZStack(alignment: .topLeading) {
            PrinterBody(printing: printing, onButton: book.current.isEmpty || book.finished ? nil : { receipts.printReceipt() })
                .contentShape(Rectangle())
                .gesture(move)
                .onChange(of: moving) { _, down in if !down { putPrinterDown() } }
                .help("Drag to move the printer")
                .contextMenu {
                    Button { store.config.deskPrinter = false } label: { Label("Hide", systemImage: "eye.slash") }
                    Divider()
                    DeskSettingsMenu()
                }
                .offset(x: PrinterLayout.bodyOrigin.x, y: PrinterLayout.bodyOrigin.y)
            // The paper hangs out of the slot, in front of the printer's face. (It stays in place, invisible,
            // while a ripped-off receipt is carried, so the pull that ripped it keeps going.)
            if book.hasPaper || torn != nil {
                hangingPaper(book)
                    .opacity(torn == nil ? 1 : 0)
                    .offset(x: PrinterLayout.slot.x - PrinterLayout.paperWidth / 2, y: PrinterLayout.slot.y - 2)
            }
            // It's still in the shade of the mouth where it comes out.
            if book.hasPaper && torn == nil {
                Rectangle()
                    .fill(LinearGradient(colors: [Color.black.opacity(0.3), Color.black.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: PrinterLayout.paperWidth, height: 9)
                    .offset(x: PrinterLayout.slot.x - PrinterLayout.paperWidth / 2, y: PrinterLayout.slot.y - 2)
                    .allowsHitTesting(false)
            }
            // The bar you tear against, over the paper's edge.
            TearBar()
                .offset(x: PrinterLayout.bodyOrigin.x + 11, y: PrinterLayout.slot.y - 9.4)
            PrinterPanel(window: window)
                .offset(x: PrinterLayout.panelOrigin.x, y: PrinterLayout.panelOrigin.y)
        }
        .frame(width: PrinterLayout.window.width, height: PrinterLayout.window.height, alignment: .topLeading)
        // Paper and cream plastic look the same in Dark Mode (and the pad's hints stay readable on it).
        .environment(\.colorScheme, .light)
        .onChange(of: receipts.feeds) { _, _ in feed() }
        .onChange(of: book.finished) { _, done in
            if done { printReceipt() } else { finished = false; out = 1 }
        }
        .onAppear { finished = book.finished }
    }

    /// The paper in the printer. Only the part that's come out of the slot shows.
    func hangingPaper(_ book: ReceiptBook) -> some View {
        let sheet = finished ? book.preview(at: book.printedAt ?? Date()) : nil
        return ZStack(alignment: .top) {
            // (One container for both, so a pull that's under way carries on when the paper in it changes.)
            ZStack(alignment: .top) {
                if let sheet {
                    TornReceiptView(receipt: sheet, lifted: pull > 4, torn: false)
                } else {
                    PrinterTape(lines: book.current, started: book.started ?? Date(), printingID: revealID, printed: reveal)
                        .background(ThermalPaper(seed: book.nextNumber, top: false, lifted: pull > 4))
                        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: book.current.count)
                }
            }
            .contentShape(Rectangle())
            .gesture(rip)
            .onChange(of: ripping) { _, down in if !down { letGoOfPaper() } }
            .contextMenu {
                if !book.finished { Button { receipts.printReceipt() } label: { Label("Print the totals", systemImage: "printer") } }
                Button { ripOffAndDrop() } label: { Label("Rip it off", systemImage: "scissors") }
            }
            .help("Pull the paper to rip it off")
            .modifier(FeedOut(part: out))
            .offset(y: pull * 0.45)
        }
        .frame(width: PrinterLayout.paperWidth, height: PrinterLayout.window.height - PrinterLayout.slot.y - 12, alignment: .top)
        // Cut off only at the slot. (Its shadow needs the room at the sides and below.)
        .mask(Rectangle().padding(EdgeInsets(top: 0, leading: -40, bottom: -40, trailing: -40)))
    }

    // MARK: Printing

    /// A new line: the printer chatters, the paper feeds out and the line prints across, left to right.
    func feed() {
        Sounds.play(.printLine)
        printing = true
        revealID = receipts.book.current.last?.id
        reveal = 0
        runAfter(0.02) { withAnimation(.easeOut(duration: 0.42)) { reveal = 1 } }
        runAfter(0.55) { printing = false }
    }

    /// PRINT: the tape runs back in, and the finished receipt feeds out a line at a time, in time with the printer's
    /// sound: the very sheet you rip off.
    func printReceipt() {
        printing = true
        withAnimation(.easeIn(duration: 0.2)) { out = 0 }
        runAfter(0.22) {
            guard receipts.book.finished else {
                printing = false
                return
            }
            finished = true
            Sounds.play(.printTotals)
            for (i, at) in PrinterLayout.beats.enumerated() {
                runAfter(at) {
                    guard receipts.book.finished else { return }
                    withAnimation(.easeOut(duration: 0.09)) { out = PrinterLayout.fed(after: i + 1) }
                }
            }
            runAfter(PrinterLayout.lastFeed) {
                guard receipts.book.finished else {
                    printing = false
                    return
                }
                withAnimation(.linear(duration: PrinterLayout.lastFeedTime)) { out = 1 }
                runAfter(PrinterLayout.lastFeedTime) { printing = false }
            }
        }
    }

    // MARK: Moving the printer

    var move: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($moving) { _, down, _ in down = true }
            .onChanged { _ in WindowDrag(window: window, place: "printer").changed(&dragStart) }
            .onEnded { _ in putPrinterDown() }
    }

    private func putPrinterDown() {
        guard dragStart != nil else { return }
        dragStart = nil
        WindowDrag(window: window, place: "printer", caught: { PrinterLayout.caught($0) }).ended()
        Sounds.play(.stick)
    }

    // MARK: Ripping it off

    /// Pull the paper: it gives a little, then rips and comes away in your hand.
    var rip: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($ripping) { _, down, _ in down = true }
            .onChanged { v in
                if let id = torn {
                    // Torn off: it hangs from your hand now.
                    PrinterWindows.shared?.carrying(id)
                    return
                }
                // Not while it's still printing.
                guard out >= 1 else { return }
                if pull == 0 { PrinterWindows.shared?.getReady(receipts.book) }
                pull = max(0.01, max(0, v.translation.height) + abs(v.translation.width) * 0.3)
                if pull > PrinterLayout.tearPull { ripOff(v.translation) }
            }
            .onEnded { _ in letGoOfPaper() }
    }

    private func letGoOfPaper() {
        if let id = torn {
            torn = nil
            PrinterWindows.shared?.putDown(id)
        } else if pull > 0 {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { pull = 0 }
            PrinterWindows.shared?.forgetReady()
        }
    }

    /// Where the paper's top-left corner is on the screen right now.
    func paperCorner() -> CGPoint? {
        guard let w = window.window else { return nil }
        return CGPoint(x: w.frame.minX + PrinterLayout.slot.x - PrinterLayout.paperWidth / 2,
                       y: w.frame.maxY - (PrinterLayout.slot.y - 2 + min(pull, PrinterLayout.tearPull) * 0.45))
    }

    /// `way` is how far you've pulled.
    func ripOff(_ way: CGSize) {
        guard torn == nil, let corner = paperCorner() else { return }
        Sounds.play(.tear)
        let hand = window.window?.tookHold.map { PrinterLayout.ripsAt($0, way: way, pull: pull) }
        guard let id = PrinterWindows.shared?.rip(at: corner, from: hand) else { return }
        torn = id
        pull = 0
    }

    /// From the right-click menu: rips it off and lets it drop just below the printer.
    func ripOffAndDrop() {
        guard out >= 1, let corner = paperCorner() else { return }
        Sounds.play(.tear)
        guard let r = receipts.tear(left: Double(corner.x + 30), top: Double(corner.y - 60)) else { return }
        PrinterWindows.shared?.openLoose(r)
    }
}

// MARK: - A torn receipt on the desktop

struct LooseReceiptView: View {
    let receipt: TornReceipt
    /// The tape's height when it was ripped off before PRINT (it finishes itself in your hand).
    var tapeHeight: CGFloat? = nil
    @ObservedObject var carrier: PaperCarrier
    @EnvironmentObject var receipts: ReceiptStore
    @State private var skewering = false
    /// 0 whole, 1 burnt away.
    @State private var burn: CGFloat = 0
    /// Thrown away: scrunched into a ball.
    @State private var crumple = false
    /// How far a receipt ripped off early has finished itself.
    @State private var finishing: CGFloat = 0
    @State private var lifted = false
    /// How crooked it lies.
    @State private var tilt: Double = 0
    /// Whether the mouse is down on it. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false

    var id: String { receipt.id }

    var body: some View {
        let seed: Int = receipt.number &* 7919 &+ 13
        sheet
            .environment(\.sheetBend, carrier.bend)
            .modifier(BurnAway(progress: burn, embers: true, seed: seed, slant: -0.3))
            .modifier(Crumpled(progress: crumple ? 1 : 0, paper: Color(hex: ReceiptPaper.tones(dark: false).top), seed: seed))
            .scaleEffect(lifted ? 1.03 : 1, anchor: carrier.bend.gripUnit)
            .modifier(Skewered(on: skewering))
            .rotationEffect(.degrees(skewering ? 0 : tilt))
            .contentShape(Rectangle())
            .gesture(carry)
            .onChange(of: dragging) { _, down in if !down { PrinterWindows.shared?.putDown(id) } }
            .contextMenu {
                Button { spike() } label: { Label("Spike it", systemImage: "arrow.down.to.line") }
                Button { startBurn() } label: { Label("Burn it", systemImage: "flame.fill") }
                Button { copy(receipt) } label: { Label("Copy as text", systemImage: "doc.on.doc") }
                Divider()
                Button(role: .destructive) { throwAway() } label: { Label("Throw away", systemImage: "trash") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.colorScheme, .light)
            .onReceive(NotificationCenter.default.publisher(for: .listyBurnReceipt)) { note in
                if note.userInfo?["id"] as? String == id { startBurn() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .listySkewerReceipt)) { note in
                guard note.userInfo?["id"] as? String == id else { return }
                withAnimation(.easeIn(duration: Skewered.seconds)) { skewering = true }
            }
            // Listy closes while it burns, crumples or goes down the spike: then it's done.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                if burn > 0 { receipts.burn(id) } else if crumple { receipts.throwAway(id) } else if skewering { receipts.spike(id) }
            }
            .onChange(of: carrier.held) { _, held in
                withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) { lifted = held }
                if held {
                    if tapeHeight != nil, finishing == 0 { withAnimation(.easeOut(duration: 0.42)) { finishing = 1 } }
                } else {
                    // Put down, it lies a little crooked, its own way.
                    withAnimation(.interpolatingSpring(stiffness: 60, damping: 7)) { tilt = receipt.restTilt }
                }
            }
            .onAppear {
                tilt = carrier.tilt
                lifted = carrier.held
            }
    }

    @ViewBuilder private var sheet: some View {
        if let tapeHeight {
            FinishingReceipt(receipt: receipt, tapeHeight: tapeHeight, fullHeight: carrier.paper.height, lifted: lifted, progress: finishing)
        } else {
            TornReceiptView(receipt: receipt, lifted: lifted)
        }
    }

    /// Onto the spike, unless it's burning or thrown away already.
    func spike() {
        guard burn == 0, !skewering, !crumple else { return }
        PrinterWindows.shared?.spikeLoose(id)
    }

    /// Burn it: the lighter catches and it burns away from the bottom, then it's gone.
    func startBurn() {
        guard burn == 0, !skewering, !crumple else { return }
        carrier.stop()
        Sounds.play(.lighter)
        withAnimation(.easeOut(duration: 0.2)) { burn = 0.001 }
        runAfter(0.3) {
            Sounds.play(.burn)
            withAnimation(.fire(2.2)) { burn = 1 }
        }
        runAfter(2.75) { receipts.burn(id) }
    }

    /// Scrunched into a ball, and gone.
    func throwAway() {
        guard burn == 0, !skewering, !crumple else { return }
        carrier.stop()
        Sounds.play(.crumple)
        withAnimation(.easeIn(duration: Crumpled.seconds)) { crumple = true }
        runAfter(Crumpled.seconds + 0.02) { receipts.throwAway(id) }
    }

    /// Drag it anywhere; let go over the spike to spike it.
    var carry: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($dragging) { _, down, _ in down = true }
            .onChanged { _ in
                guard burn == 0, !skewering, !crumple else { return }
                PrinterWindows.shared?.carrying(id)
            }
            .onEnded { _ in PrinterWindows.shared?.putDown(id) }
    }

    func copy(_ r: TornReceipt) {
        var out = ["TODAY'S RECEIPT", ReceiptFormat.date(r.started), "STARTED " + ReceiptFormat.time(r.started), ""]
        for l in r.lines { out.append("\(ReceiptFormat.time(l.at)) \(l.text) ... \(ReceiptFormat.amount(l))") }
        let t = r.totals
        out += ["", "ITEMS \(t.items)", "FOCUS TIME \(t.minutes > 0 ? ReceiptFormat.duration(t.minutes) : "—")",
                "SPENT \(ReceiptFormat.money(t.cents))", "", "THANK YOU FOR SHOWING UP", ReceiptFormat.number(r.number)]
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(out.joined(separator: "\n"), forType: .string)
    }
}

extension Notification.Name {
    /// A torn receipt is going onto the spike (userInfo: id): it tips flat as it goes down.
    static let listySkewerReceipt = Notification.Name("listySkewerReceipt")
    /// Burn a torn receipt (userInfo: id).
    static let listyBurnReceipt = Notification.Name("listyBurnReceipt")
}

// MARK: - The windows

/// The printer's window and the torn receipts lying on the desktop.
@MainActor
final class PrinterWindows {
    static weak var shared: PrinterWindows?

    /// A receipt lying on the desktop: its window, and what carries it.
    struct Loose {
        let panel: NotePanel
        let carrier: PaperCarrier
    }

    private var printer: NotePanel?
    private var loose: [String: Loose] = [:]
    /// The next receipt's window, made as you start to pull, so the rip never waits for it (or blinks).
    private var ready: (receipt: TornReceipt, paper: Loose)?
    /// Receipts on their way onto the spike (their windows stay until they're down).
    private var leaving: Set<String> = []
    private var away = PaperAway()
    /// The screens when it was last looked at.
    private var were = DeskReach.screens
    private let store: ConfigStore
    private let receipts: ReceiptStore
    private let wrap: (AnyView) -> AnyView
    private var watch: AnyCancellable?
    private var screens: AnyCancellable?

    init(store: ConfigStore, receipts: ReceiptStore, wrap: @escaping (AnyView) -> AnyView) {
        self.store = store
        self.receipts = receipts
        self.wrap = wrap
        Self.shared = self
    }

    func start() {
        watch = Publishers.Merge(store.objectWillChange.map { _ in () }, receipts.objectWillChange.map { _ in () })
            .debounce(for: .milliseconds(60), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
        screens = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rescue() }
        sync()
    }

    /// Puts the printer and its receipts away (someone signed out).
    func stop() {
        watch = nil
        screens = nil
        forgetReady()
        printer?.orderOut(nil)
        printer = nil
        for (_, l) in loose {
            l.carrier.stop()
            l.panel.orderOut(nil)
        }
        loose = [:]
        leaving = []
        away = PaperAway()
    }

    // MARK: Sizes

    /// Room around a receipt in its window: enough for it to swing and flex in your hand, with its shadow. Longer
    /// paper swings further out at the bottom.
    static func room(for paper: CGSize) -> CGSize {
        CGSize(width: min(230, max(110, paper.height * 0.42)), height: 66)
    }

    /// Exactly how big a receipt's paper is.
    static func paperSize(of r: TornReceipt) -> CGSize {
        measure(TornReceiptView(receipt: r), lines: r.lines.count, extra: 122)
    }

    static func tapeHeight(of book: ReceiptBook) -> CGFloat {
        measure(PrinterTape(lines: book.current, started: book.started ?? Date()), lines: book.current.count, extra: 0).height
    }

    private static func measure<V: View>(_ view: V, lines: Int, extra: CGFloat) -> CGSize {
        let height = NSHostingView(rootView: view).fittingSize.height
        // (A sensible size if macOS can't lay it out yet.)
        let fallback = 100 + CGFloat(lines) * 18 + extra
        return CGSize(width: PrinterLayout.paperWidth, height: height > 60 ? height.rounded(.up) : fallback)
    }

    /// The window around a paper whose top-left corner is at `corner` on the screen.
    static func windowFrame(paper: CGSize, corner: CGPoint) -> NSRect {
        let around = room(for: paper)
        let size = NSSize(width: paper.width + around.width * 2, height: paper.height + around.height * 2)
        return NSRect(x: corner.x - around.width, y: corner.y + around.height - size.height, width: size.width, height: size.height)
    }

    /// The paper's top-left corner on the screen, from its window.
    private static func cornerOnScreen(_ l: Loose) -> CGPoint {
        CGPoint(x: l.panel.frame.minX + l.carrier.room.width, y: l.panel.frame.maxY - l.carrier.room.height)
    }

    /// Whether enough of the paper itself is on one of the screens to see it.
    private static func visible(paper: CGSize, corner: CGPoint) -> Bool {
        DeskWindows.onScreen(DeskSpot(x: Double(corner.x), y: Double(corner.y - paper.height)), size: paper) != nil
    }

    // MARK: Keeping up

    /// After a screen is unplugged or changes size, the printer and receipts come where they can be seen. They go back to their
    /// own places when those are on a screen again. (Like the rest of the paper: DeskWindows.rescue.)
    func rescue(changed: Bool? = nil) {
        let now = DeskReach.screens, changed = changed ?? (now != were)
        were = now
        if let p = printer {
            let screens = NSScreen.screens.map(\.visibleFrame)
            let own = Self.savedPrinter
            let step = away.step("printer", home: own.map { PrinterLayout.isInReach($0, screens: screens) },
                                 seen: !changed && PrinterLayout.isInReach(p.frame.origin, screens: screens))
            var to = p.frame
            switch step {
            case .stay: break
            case .borrow: to.origin = Self.printerOrigin()
            case .home: to.origin = own ?? Self.printerOrigin()
            }
            to = PrinterLayout.caught(to)
            if to.origin != p.frame.origin { p.setFrameOrigin(to.origin) }
        }
        for (i, entry) in loose.sorted(by: { $0.key < $1.key }).enumerated() {
            let l = entry.value, paper = l.carrier.paper
            // (Not from your hand, or on its way to the spike.)
            guard !l.carrier.held, !leaving.contains(entry.key) else { continue }
            let own = receipts.book.loose.first { $0.id == entry.key }?.corner
            let to: CGPoint
            switch away.step(entry.key, home: own.map { Self.visible(paper: paper, corner: $0) }, seen: !changed && Self.visible(paper: paper, corner: Self.cornerOnScreen(l))) {
            case .stay: continue
            case .borrow: to = Self.spareCorner(i)
            case .home: to = own ?? Self.spareCorner(i)
            }
            l.panel.setFrame(Self.windowFrame(paper: paper, corner: to), display: true)
        }
    }

    /// The place you left the printer in.
    private static var savedPrinter: NSPoint? { DeskPlaces.shared.spot("printer").map { NSPoint(x: $0.x, y: $0.y) } }

    /// Beside the printer, for a receipt with no place of its own.
    private static func spareCorner(_ i: Int) -> CGPoint {
        let o = printerOrigin()
        return CGPoint(x: o.x + 330 + CGFloat(i % 6) * 26, y: o.y + PrinterLayout.window.height - 190 - CGFloat(i % 6) * 26)
    }

    func sync() {
        let on = store.config.deskPrinter
        if on, printer == nil { openPrinter() }
        if !on, let p = printer {
            p.orderOut(nil)
            printer = nil
        }
        let ids = Set(receipts.book.loose.map(\.id))
        for (id, l) in loose where !ids.contains(id) && !leaving.contains(id) {
            l.carrier.stop()
            l.panel.orderOut(nil)
            loose[id] = nil
        }
        guard on else {
            for (_, l) in loose { l.panel.orderOut(nil) }
            loose = [:]
            return
        }
        for r in receipts.book.loose where loose[r.id] == nil { openLoose(r) }
    }

    // MARK: Opening

    private func panel(_ frame: NSRect, title: String) -> NotePanel {
        let p = NotePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = DeskLevel.paper
        p.title = title
        return p
    }

    /// Where the printer goes the first time: the top left of the main screen (sticky notes start at the top right,
    /// the rail and the spike along the bottom), with its paper hanging down, clear of any widgets there.
    static func printerOrigin(widgets: [CGRect]? = nil) -> NSPoint {
        let s = DeskWindows.screen
        let usual = NSPoint(x: s.minX + 12, y: s.maxY - PrinterLayout.window.height - 4)
        // (Only the left half: sticky notes start on the right.)
        let left = NSRect(x: s.minX, y: s.minY, width: max(540, s.width * 0.5), height: s.height)
        return DeskWidgets.clear(usual, seen: PrinterLayout.seen, screen: left, widgets: widgets ?? DeskWidgets.frames())
    }

    private func openPrinter() {
        let size = PrinterLayout.window
        let screens = NSScreen.screens.map(\.visibleFrame), saved = Self.savedPrinter
        let home = saved.flatMap { PrinterLayout.isInReach($0, screens: screens) ? $0 : nil }
        away.opens("printer", home: saved == nil ? nil : home != nil)
        let origin = home ?? Self.printerOrigin()
        let p = panel(PrinterLayout.caught(NSRect(origin: origin, size: size)), title: "Listy receipt printer")
        let seen = PrinterLayout.seen
        p.room = NSEdgeInsets(top: size.height - seen.maxY, left: seen.minX, bottom: seen.minY, right: size.width - seen.maxX)
        let ref = WindowRef()
        ref.window = p
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskPrinterView(window: ref))))
        p.orderFrontRegardless()
        printer = p
    }

    private func make(_ r: TornReceipt, corner: CGPoint, tapeHeight: CGFloat? = nil, tilt: Double) -> Loose {
        let paper = Self.paperSize(of: r)
        let carrier = PaperCarrier(paper: paper, room: Self.room(for: paper))
        carrier.spikes = true
        carrier.tilt = tilt
        carrier.willLie = r.restTilt
        // The shadow, and the little bit bigger it looks when it's lifted.
        carrier.keep = 26
        let p = panel(Self.windowFrame(paper: paper, corner: corner), title: "Listy receipt \(r.number)")
        p.contentView = DeskHosting(rootView: wrap(AnyView(LooseReceiptView(receipt: r, tapeHeight: tapeHeight, carrier: carrier))))
        return Loose(panel: p, carrier: carrier)
    }

    @discardableResult
    func openLoose(_ r: TornReceipt) -> NotePanel {
        if let l = loose[r.id] { return l.panel }
        let paper = Self.paperSize(of: r)
        let home = r.corner.flatMap { Self.visible(paper: paper, corner: $0) ? $0 : nil }
        away.opens(r.id, home: r.corner == nil ? nil : home != nil)
        let spot = home ?? Self.spareCorner(loose.count)
        let l = make(r, corner: spot, tilt: r.restTilt)
        l.panel.orderFrontRegardless()
        loose[r.id] = l
        return l.panel
    }

    // MARK: Ripping

    /// You've started to pull: the receipt's window is made and drawn now, out of sight, so it's there when it rips.
    func getReady(_ book: ReceiptBook, at now: Date = ReceiptStore.now()) {
        forgetReady()
        guard let r = book.preview(at: now), let pw = printer else { return }
        let corner = CGPoint(x: pw.frame.minX + PrinterLayout.slot.x - PrinterLayout.paperWidth / 2, y: pw.frame.maxY - PrinterLayout.slot.y)
        let l = make(r, corner: corner, tapeHeight: book.finished ? nil : Self.tapeHeight(of: book), tilt: 0)
        l.panel.alphaValue = 0
        l.panel.orderFrontRegardless()
        ready = (r, l)
    }

    func forgetReady() {
        ready?.paper.panel.orderOut(nil)
        ready = nil
    }

    /// It rips: the paper leaves the printer and is in your hand, in the same place, already swinging. `hand` is where that was,
    /// if it's known (the pointer may be further on by now).
    func rip(at corner: CGPoint, from hand: NSPoint? = nil) -> String? {
        // Made as the pull began. If a task you finished has printed since, the sheet is made again with it on.
        let now = ready?.receipt.torn ?? ReceiptStore.now()
        if ready == nil || ready?.receipt.lines != receipts.book.current { getReady(receipts.book, at: now) }
        guard let (sheet, l) = ready else { return nil }
        ready = nil
        guard let r = receipts.tear(at: now, left: Double(corner.x), top: Double(corner.y)), r.id == sheet.id else {
            l.panel.orderOut(nil)
            return nil
        }
        l.panel.setFrame(Self.windowFrame(paper: l.carrier.paper, corner: corner), display: true)
        l.panel.alphaValue = 1
        l.panel.orderFrontRegardless()
        loose[r.id] = l
        l.carrier.grab(window: l.panel, from: hand, jolt: 1)
        Demo.log("ripped receipt")
        return r.id
    }

    // MARK: Carrying and dropping

    /// The pointer is moving with a receipt under it: picks it up the first time.
    func carrying(_ id: String) {
        guard let l = loose[id], !leaving.contains(id) else { return }
        if !l.carrier.held {
            Sounds.play(.peel)
            l.panel.orderFrontRegardless()
            l.carrier.grab(window: l.panel, from: l.panel.tookHold)
            Demo.log("drag receipt")
        }
        l.carrier.follow()
    }

    /// Let go: over the spike it goes on the spike; anywhere else it stays where it fell.
    func putDown(_ id: String) {
        guard let l = loose[id], l.carrier.held, !leaving.contains(id) else { return }
        let mouse = l.carrier.pointer()
        l.carrier.letGo()
        if Demo.isOn { Demo.log(l.carrier.everCut ? "receipt cut off while carried" : "receipt carried whole") }
        if SpikeTrip.catches(mouse) {
            spikeLoose(id)
            return
        }
        Sounds.play(.stick)
        if let r = receipts.book.loose.first(where: { $0.id == id }) { l.carrier.tilt = r.restTilt }
        let spot = Self.cornerOnScreen(l)
        receipts.move(id, left: Double(spot.x), top: Double(spot.y))
    }

    /// Onto the spike: the receipt slides to the spike's point, tips flat and goes down onto the pile.
    func spikeLoose(_ id: String) {
        guard let l = loose[id], !leaving.contains(id) else { return }
        l.carrier.letGo()
        let p = l.panel
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let to = SpikeTrip.landing(for: p.frame.size, room: l.carrier.room) else {
            // No spike on the desktop to watch it land on (or you'd rather not watch things fly): the click plays here (and only once).
            l.carrier.stop()
            p.orderOut(nil)
            loose[id] = nil
            SpikeView.dropSounds[id] = Date()
            Sounds.play(.spike)
            receipts.spike(id)
            return
        }
        leaving.insert(id)
        SpikeAim.shared.set(true)
        let trip = SpikeTrip.flight(hypot(to.x - p.frame.minX, to.y - p.frame.minY))
        // It tips flat as it arrives.
        runAfter(max(0, trip.seconds - Skewered.seconds + 0.04)) {
            NotificationCenter.default.post(name: .listySkewerReceipt, object: nil, userInfo: ["id": id])
        }
        l.carrier.fly(window: p, to: to, seconds: trip.seconds, arc: trip.arc) { [weak self] in
            SpikeAim.shared.set(false)
            runAfter(0.08) {
                l.carrier.stop()
                p.orderOut(nil)
                self?.loose[id] = nil
                self?.leaving.remove(id)
                self?.receipts.spike(id)
            }
        }
    }

    // MARK: Demo checks

    /// Rips the paper off and leaves it on the desktop beside the printer (demo screenshots and checks).
    func demoTear() {
        guard let pw = printer else { return }
        Sounds.play(.tear)
        guard let r = receipts.tear(left: Double(pw.frame.minX + 364), top: Double(pw.frame.maxY - 190)) else { return }
        openLoose(r)
    }

    /// Rips the paper off by its middle and carries it around with a pretend hand, then puts it down: the real rip,
    /// the real swing (demo screenshots and checks).
    func demoCarry() {
        guard let pw = printer, receipts.book.hasPaper else { return }
        let corner = CGPoint(x: pw.frame.minX + PrinterLayout.slot.x - PrinterLayout.paperWidth / 2, y: pw.frame.maxY - PrinterLayout.slot.y)
        getReady(receipts.book)
        guard let l = ready?.paper else { return }
        let hand = DemoHand(start: NSPoint(x: corner.x + 104, y: corner.y - 46))
        l.carrier.pointer = { hand.now }
        guard let id = rip(at: corner) else { return }
        runAfter(DemoHand.seconds) { [weak self] in self?.putDown(id) }
    }

    /// Spikes the first receipt on the desktop (demo checks).
    func demoSpike() {
        if let r = receipts.book.loose.first { spikeLoose(r.id) }
    }

    /// Burns the first receipt on the desktop (demo checks).
    func demoBurn() {
        if let r = receipts.book.loose.first {
            NotificationCenter.default.post(name: .listyBurnReceipt, object: nil, userInfo: ["id": r.id])
        }
    }
}

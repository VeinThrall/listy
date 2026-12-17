import SwiftUI
import AppKit
import Combine

// A receipt printer on your desktop.
// Type what you did and it prints a line; tasks you finish print by themselves. PRINT adds the totals.
// Grab the paper and pull: it rips off (with a tear) and follows your hand. Drop it on the spike to spike it,
// or anywhere on the desktop to keep it there.

// MARK: - Paper

/// Receipt paper with torn, serrated ends, like paper ripped against a printer's teeth.
struct TornPaperShape: Shape {
    var seed: Int = 0
    var top: Bool = true
    var bottom: Bool = true
    var tooth: CGFloat = 3.2

    func path(in r: CGRect) -> Path {
        var p = Path()
        let n = max(4, Int(r.width / 6.5))
        let step = r.width / CGFloat(n)
        var s = UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 7
        func depth() -> CGFloat {
            s = s &* 1_664_525 &+ 1_013_904_223
            return tooth * (0.55 + CGFloat(s >> 24) / 255 * 0.8)
        }
        let topY = r.minY + (top ? tooth : 0)
        let bottomY = r.maxY - (bottom ? tooth : 0)
        p.move(to: CGPoint(x: r.minX, y: topY))
        if top {
            for i in 0..<n {
                let x0 = r.minX + CGFloat(i) * step
                p.addLine(to: CGPoint(x: x0 + step / 2, y: topY - depth()))
                p.addLine(to: CGPoint(x: x0 + step, y: topY))
            }
        } else {
            p.addLine(to: CGPoint(x: r.maxX, y: topY))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: bottomY))
        if bottom {
            for i in 0..<n {
                let x0 = r.maxX - CGFloat(i) * step
                p.addLine(to: CGPoint(x: x0 - step / 2, y: bottomY + depth()))
                p.addLine(to: CGPoint(x: x0 - step, y: bottomY))
            }
        } else {
            p.addLine(to: CGPoint(x: r.minX, y: bottomY))
        }
        p.closeSubpath()
        return p
    }
}

/// Warm thermal paper with a little grain.
struct ThermalPaper: View {
    var seed: Int = 0
    var top = true
    var bottom = true
    var lifted = false

    var body: some View {
        let shape = TornPaperShape(seed: seed, top: top, bottom: bottom)
        let shadow: Double = lifted ? 0.28 : 0.16
        let blur: CGFloat = lifted ? 16 : 7
        let drop: CGFloat = lifted ? 14 : 5
        let tone = ReceiptPaper.tones(dark: false)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: tone.top), Color(hex: tone.bottom)], startPoint: .top, endPoint: .bottom))
            GrainOverlay(strength: 0.3).clipShape(shape)
            // The faint curl thermal paper keeps from the roll.
            shape.fill(LinearGradient(colors: [Color.black.opacity(0.05), .clear, .clear, Color.black.opacity(0.035)],
                                      startPoint: .leading, endPoint: .trailing))
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.14), radius: 0.6, y: 0.5)
        .shadow(color: Color.black.opacity(shadow), radius: blur, x: 2, y: drop)
        .accessibilityHidden(true)
    }
}

/// A barcode: bars from the receipt's number, so every receipt has its own.
struct ReceiptBarcode: View {
    let seed: Int
    var height: CGFloat = 30
    var scale: CGFloat = 1.15

    var body: some View {
        let bars = ReceiptFormat.bars(seed)
        HStack(spacing: 0) {
            ForEach(Array(bars.enumerated()), id: \.offset) { i, w in
                Rectangle()
                    .fill(i % 2 == 0 ? Ink.print : Color.clear)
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
    var tz: TimeZone = .current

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
    var body: some View {
        Line()
            .stroke(Ink.print.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [0.1, 3.4]))
            .frame(height: 1)
            .frame(minWidth: 6)
            .accessibilityHidden(true)
    }
}

/// TODAY'S RECEIPT, the date and when it started.
struct ReceiptHeader: View {
    let started: Date
    var tz: TimeZone = .current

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

/// Totals, the thank-you, the barcode and the number: what PRINT adds. `rows` lets it print one row at a time.
struct ReceiptFooter: View {
    let totals: ReceiptTotals
    let number: Int
    let printed: Date
    var rows: Int = .max
    var tz: TimeZone = .current

    static let rowCount = 6

    var body: some View {
        VStack(spacing: 5) {
            if rows >= 1 {
                DashedRule()
                total("ITEMS", "\(totals.items)")
            }
            if rows >= 2 { total("FOCUS TIME", totals.minutes > 0 ? ReceiptFormat.duration(totals.minutes) : "—") }
            if rows >= 3 { total("SPENT", ReceiptFormat.money(totals.cents)) }
            if rows >= 4 {
                DashedRule()
                Text("THANK YOU FOR SHOWING UP").font(.receipt(9.5, weight: .bold)).tracking(0.6)
                    .frame(maxWidth: .infinity)
            }
            if rows >= 5 { ReceiptBarcode(seed: number &* 7919 &+ Int(printed.timeIntervalSince1970) / 86_400).padding(.horizontal, 6) }
            if rows >= 6 {
                HStack {
                    Text(ReceiptFormat.number(number))
                    Spacer()
                    Text(ReceiptFormat.time(printed, tz: tz))
                }
                .font(.receipt(8.5))
                .opacity(0.75)
            }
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

/// A torn-off receipt, read top to bottom.
struct TornReceiptView: View {
    let receipt: TornReceipt
    var lifted = false

    static let width: CGFloat = PrinterLayout.paperWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ReceiptHeader(started: receipt.started)
            DashedRule()
            ForEach(receipt.lines) { ReceiptLineRow(line: $0) }
            ReceiptFooter(totals: receipt.totals, number: receipt.number, printed: receipt.printed)
        }
        .padding(.horizontal, 12)
        .padding(.top, 15)
        .padding(.bottom, 14)
        .frame(width: Self.width)
        .background(ThermalPaper(seed: receipt.number, lifted: lifted))
    }
}

// MARK: - The printer

/// A small cream thermal printer: rounded body, a paper slot with a dark lip, and a button with a light.
struct PrinterBody: View {
    var printing = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Body.
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xF3EDE0), Color(hex: 0xE3D9C5), Color(hex: 0xD2C6AE)],
                                     startPoint: .top, endPoint: .bottom))
            // The top face catches the light.
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
                .padding(3)
                .frame(height: 64)
            GrainOverlay(strength: 0.4)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            // A seam between lid and base.
            Capsule()
                .fill(Color.black.opacity(0.08))
                .frame(height: 1.2)
                .padding(.horizontal, 18)
                .offset(y: 40)
            // The paper slot, with its dark lip.
            ZStack {
                Capsule().fill(LinearGradient(colors: [Color(hex: 0x2B2722), Color(hex: 0x4A4339)], startPoint: .top, endPoint: .bottom))
                Capsule().stroke(Color.black.opacity(0.35), lineWidth: 0.8)
            }
            .frame(width: 196, height: 9)
            .offset(x: 7, y: 76)
            // Little feed button with its light.
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(hex: 0xEDE6D8), Color(hex: 0xC9BEA8)], startPoint: .top, endPoint: .bottom))
                Circle().stroke(Color.black.opacity(0.14), lineWidth: 0.8)
                Circle()
                    .fill(printing ? Color(hex: 0x3BD16F) : Color(hex: 0x8FB89A))
                    .frame(width: 5, height: 5)
                    .shadow(color: printing ? Color(hex: 0x3BD16F) : .clear, radius: 3)
            }
            .frame(width: 20, height: 20)
            .offset(x: 176, y: 14)
            // Pressed into the plastic.
            Text("LISTY")
                .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                .tracking(2.2)
                .foregroundStyle(Color.black.opacity(0.16))
                .shadow(color: Color.white.opacity(0.6), radius: 0, y: 0.8)
                .offset(x: 22, y: 18)
        }
        .frame(width: PrinterLayout.body.width, height: PrinterLayout.body.height)
        .shadow(color: Color.black.opacity(0.18), radius: 1, y: 1)
        .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: 10)
        .accessibilityLabel("Receipt printer")
    }
}

/// Where things sit in the printer's window.
enum PrinterLayout {
    static let window = NSSize(width: 520, height: 640)
    static let body = CGSize(width: 210, height: 108)
    static let bodyOrigin = CGPoint(x: 16, y: 16)
    static let panelOrigin = CGPoint(x: 240, y: 16)
    static let panelWidth: CGFloat = 264
    /// The paper comes out of the slot here (window coordinates, from the top-left).
    static let slot = CGPoint(x: 16 + 105, y: 16 + 82)
    static let paperWidth: CGFloat = 186
    /// How far you pull before it rips.
    static let tearPull: CGFloat = 34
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
                chip("custom", on: customTime) { customTime.toggle() }
                if customTime {
                    TextField("1h 30m", text: $customText)
                        .textFieldStyle(.plain)
                        .font(.receipt(10))
                        .frame(width: 54)
                        .onSubmit { log() }
                }
            }
            HStack(spacing: 4) {
                Text(Locale.current.currencySymbol ?? "$").font(.receipt(11)).foregroundStyle(Ink.print.opacity(0.6))
                TextField("amount (optional)", text: $money)
                    .textFieldStyle(.plain)
                    .font(.receipt(11))
                    .onSubmit { log() }
            }
            DashedRule()
            HStack {
                Text(book.finished ? "Pull the paper to rip it off" : "↵ to log · \(book.current.count) on the paper")
                    .font(.receipt(8.5))
                    .foregroundStyle(Ink.print.opacity(0.5))
                Spacer()
                Button {
                    if !text.trimmingCharacters(in: .whitespaces).isEmpty { log() }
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
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(hex: 0xFFFEFA))
                GrainOverlay(strength: 0.25).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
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

    func log() {
        let m = customTime ? ReceiptFormat.minutes(from: customText) : minutes
        if receipts.log(text, minutes: m, cents: ReceiptFormat.cents(from: money)) {
            text = ""
            money = ""
            customText = ""
            minutes = nil
            customTime = false
        }
    }
}

// MARK: - The printer on the desktop

struct DeskPrinterView: View {
    let window: WindowRef
    @EnvironmentObject var receipts: ReceiptStore
    @EnvironmentObject var store: ConfigStore
    @State private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    /// How far the paper's being pulled (before it rips).
    @State private var pull: CGFloat = 0
    /// After it rips: the torn receipt and its window, following your hand.
    @State private var torn: (id: String, start: NSPoint, origin: NSPoint)?
    @State private var footerRows = 0
    @State private var printing = false
    /// The line that's printing right now, and how far along it is.
    @State private var revealID: String?
    @State private var reveal: CGFloat = 1

    var body: some View {
        let book = receipts.book
        ZStack(alignment: .topLeading) {
            PrinterBody(printing: printing)
                .offset(x: PrinterLayout.bodyOrigin.x, y: PrinterLayout.bodyOrigin.y)
                .gesture(move)
                .help("Drag to move the printer")
                .contextMenu {
                    Button("Hide the printer") { store.config.deskPrinter = false }
                }
            // The paper hangs out of the slot, in front of the printer's face. (It stays in place, invisible,
            // while a ripped-off receipt is carried, so the pull that ripped it keeps going.)
            if book.hasPaper || torn != nil {
                hangingPaper(book)
                    .opacity(torn == nil ? 1 : 0)
                    .offset(x: PrinterLayout.slot.x - PrinterLayout.paperWidth / 2, y: PrinterLayout.slot.y - 2 + pull * 0.45)
                    .gesture(rip)
                    .contextMenu {
                        Button("Rip it off") { ripOffAndDrop() }
                        if !book.finished { Button("Print the totals") { receipts.printReceipt() } }
                    }
                    .help("Pull the paper to rip it off")
            }
            // The slot's lip, over the paper's edge, so it looks like it's coming out of the printer.
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0x2B2722), Color(hex: 0x3C362E)], startPoint: .top, endPoint: .bottom))
                .frame(width: 196, height: 5)
                .offset(x: PrinterLayout.bodyOrigin.x + 7, y: PrinterLayout.slot.y - 6)
                .allowsHitTesting(false)
            PrinterPanel(window: window)
                .offset(x: PrinterLayout.panelOrigin.x, y: PrinterLayout.panelOrigin.y)
        }
        .frame(width: PrinterLayout.window.width, height: PrinterLayout.window.height, alignment: .topLeading)
        // Paper and cream plastic look the same in Dark Mode (and the pad's hints stay readable on it).
        .environment(\.colorScheme, .light)
        .onChange(of: receipts.feeds) { _, _ in feed() }
        .onChange(of: book.finished) { _, done in if done { printFooter() } else { footerRows = 0 } }
        .onAppear { footerRows = book.finished ? ReceiptFooter.rowCount : 0 }
    }

    /// The paper in the printer, newest line by the slot (it's printed first that comes out furthest).
    func hangingPaper(_ book: ReceiptBook) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if book.finished {
                ReceiptFooter(totals: ReceiptTotals(book.current), number: book.nextNumber, printed: book.printedAt ?? Date(), rows: footerRows)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            ForEach(book.current.reversed()) { line in
                ReceiptLineRow(line: line)
                    .modifier(PrintReveal(progress: line.id == revealID ? reveal : 1))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            DashedRule()
            ReceiptHeader(started: book.started ?? Date())
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 13)
        .frame(width: PrinterLayout.paperWidth, alignment: .leading)
        .background(ThermalPaper(seed: book.nextNumber, top: false, bottom: true, lifted: pull > 4))
        .frame(maxHeight: PrinterLayout.window.height - PrinterLayout.slot.y - 12, alignment: .top)
        .clipped()
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: book.current.count)
        .animation(.easeOut(duration: 0.12), value: footerRows)
        .contentShape(Rectangle())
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

    /// PRINT: the totals, thank-you and barcode come out a row at a time.
    func printFooter() {
        footerRows = 0
        printing = true
        Sounds.play(.printTotals)
        for i in 1...ReceiptFooter.rowCount {
            runAfter(Double(i) * 0.2) { footerRows = i }
        }
        runAfter(Double(ReceiptFooter.rowCount) * 0.2 + 0.3) { printing = false }
    }

    // MARK: Moving the printer

    var move: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in WindowDrag(window: window, place: "printer").changed(&dragStart) }
            .onEnded { _ in
                dragStart = nil
                WindowDrag(window: window, place: "printer").ended()
                Sounds.play(.stick)
            }
    }

    // MARK: Ripping it off

    /// Pull the paper: it gives a little, then rips and comes away in your hand.
    var rip: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { v in
                let mouse = NSEvent.mouseLocation
                if let t = torn {
                    // Torn off: the receipt's own window follows the pointer exactly.
                    PrinterWindows.shared?.moveLoose(t.id, to: NSPoint(x: t.origin.x + mouse.x - t.start.x, y: t.origin.y + mouse.y - t.start.y))
                    return
                }
                pull = max(0, v.translation.height) + abs(v.translation.width) * 0.3
                if pull > PrinterLayout.tearPull { ripOff(startMouse: mouse) }
            }
            .onEnded { _ in
                if let t = torn {
                    torn = nil
                    PrinterWindows.shared?.dropLoose(t.id)
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { pull = 0 }
                }
            }
    }

    /// Where the paper is on the screen right now (as a torn receipt's window would sit).
    func paperFrame() -> NSRect? {
        guard let w = window.window else { return nil }
        let size = PrinterWindows.looseSize(for: receipts.book.current.count)
        // The paper's top-left in the window (from the top), turned into screen coordinates (from the bottom).
        let left = w.frame.minX + PrinterLayout.slot.x - size.width / 2
        let top = w.frame.maxY - (PrinterLayout.slot.y - 2 + pull * 0.45) + PrinterWindows.looseMargin
        return NSRect(x: left, y: top - size.height, width: size.width, height: size.height)
    }

    func ripOff(startMouse: NSPoint) {
        guard torn == nil, let frame = paperFrame() else { return }
        Sounds.play(.tear)
        guard let r = receipts.tear(x: Double(frame.minX), y: Double(frame.minY)) else { return }
        PrinterWindows.shared?.openLoose(r, lifted: true)
        torn = (r.id, startMouse, frame.origin)
        pull = 0
    }

    /// From the right-click menu: rips it off and lets it drop just below the printer.
    func ripOffAndDrop() {
        guard let frame = paperFrame() else { return }
        Sounds.play(.tear)
        guard let r = receipts.tear(x: Double(frame.minX + 30), y: Double(frame.minY - 60)) else { return }
        PrinterWindows.shared?.openLoose(r, lifted: false)
    }
}

// MARK: - A torn receipt on the desktop

struct LooseReceiptView: View {
    let id: String
    let window: WindowRef
    var startLifted = false
    @EnvironmentObject var receipts: ReceiptStore
    @State private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    @State private var lastX: CGFloat?
    @State private var sway: Double = 0
    @State private var lifted = false
    @State private var skewering = false
    /// 0 whole, 1 burnt away.
    @State private var burn: CGFloat = 0

    var receipt: TornReceipt? { receipts.book.loose.first { $0.id == id } }

    var body: some View {
        if let r = receipt {
            // Paper sways as it's carried, then settles; going onto the spike, it tips flat and shrinks away.
            let tilt: Double = Double((r.number * 37) % 9) - 4
            let yaw: Double = skewering ? 74 : sway * 0.8
            let axis: (x: CGFloat, y: CGFloat, z: CGFloat) = skewering ? (x: 1, y: 0, z: 0) : (x: 0, y: 1, z: 0)
            let pivot: UnitPoint = skewering ? .top : .center
            let lean: Double = lifted ? 0.4 : 1
            // It swings from where it's held (the top), and lies a little crooked when put down.
            let hang: Double = skewering ? 0 : sway
            let crooked: Double = skewering ? 0 : tilt * lean
            let size: CGFloat = skewering ? 0.62 : (lifted ? 1.03 : 1)
            let shown: Double = skewering ? 0 : 1
            TornReceiptView(receipt: r, lifted: lifted)
                .modifier(BurnAway(progress: burn, embers: true, seed: r.number &* 7919 &+ 13, slant: -0.3))
                .rotation3DEffect(.degrees(yaw), axis: axis, anchor: pivot, perspective: 0.55)
                .rotationEffect(.degrees(hang), anchor: .top)
                .rotationEffect(.degrees(crooked))
                .scaleEffect(size)
                .opacity(shown)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, PrinterWindows.looseMargin)
                .contentShape(Rectangle())
                .environment(\.colorScheme, .light)
                .gesture(carry)
                .contextMenu {
                    Button("Spike it") { PrinterWindows.shared?.spikeLoose(id) }
                    Button("Burn it") { startBurn() }
                    Button("Copy as text") { copy(r) }
                    Divider()
                    Button("Throw away", role: .destructive) {
                        Sounds.play(.crumple)
                        receipts.throwAway(id)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .listyBurnReceipt)) { note in
                    if note.userInfo?["id"] as? String == id { startBurn() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .listySkewerReceipt)) { note in
                    guard note.userInfo?["id"] as? String == id else { return }
                    withAnimation(.easeIn(duration: 0.34)) { skewering = true }
                }
                .onReceive(NotificationCenter.default.publisher(for: .listyCarryReceipt)) { note in
                    // Being carried from the printer: lifted, swaying with the pointer.
                    guard note.userInfo?["id"] as? String == id else { return }
                    if let dx = note.userInfo?["dx"] as? Double { swing(dx) }
                    if note.userInfo?["done"] as? Bool == true { settle() }
                }
                .onAppear {
                    guard startLifted else { return }
                    // Just ripped off: it jerks and swings from your hand, then settles into the swing.
                    lifted = true
                    sway = r.number % 2 == 0 ? 9 : -9
                    runAfter(0.02) { withAnimation(.interpolatingSpring(stiffness: 60, damping: 4)) { sway = 0 } }
                }
        }
    }

    /// Burn it: the lighter catches and it burns away from the bottom, then it's gone.
    func startBurn() {
        guard burn == 0, !skewering else { return }
        Sounds.play(.lighter)
        withAnimation(.easeOut(duration: 0.2)) { burn = 0.001 }
        runAfter(0.3) {
            Sounds.play(.burn)
            withAnimation(.easeIn(duration: 2.2)) { burn = 1 }
        }
        runAfter(2.75) { receipts.burn(id) }
    }

    /// Drag it anywhere; let go over the spike to spike it.
    var carry: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in
                guard burn == 0 else { return }
                let mouse = NSEvent.mouseLocation
                if dragStart == nil {
                    Sounds.play(.peel)
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) { lifted = true }
                }
                WindowDrag(window: window, place: "receipt").changedOnly(&dragStart)
                if let x = lastX { swing(Double(mouse.x - x)) }
                lastX = mouse.x
            }
            .onEnded { _ in
                dragStart = nil
                lastX = nil
                PrinterWindows.shared?.dropLoose(id)
            }
    }

    /// Carried, it swings the other way from the movement, like paper held at the top.
    func swing(_ dx: Double) {
        withAnimation(.interpolatingSpring(stiffness: 70, damping: 5)) { sway = max(-14, min(14, -dx * 0.9)) }
    }

    /// Put down: it swings back and forth a little and comes to rest.
    func settle() {
        withAnimation(.interpolatingSpring(stiffness: 60, damping: 3.6)) {
            sway = 0
            lifted = false
        }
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

extension WindowDrag {
    /// Moves the window with the pointer without saving a place (receipts save theirs in the receipt file).
    @MainActor
    func changedOnly(_ start: inout (mouse: NSPoint, origin: NSPoint)?) {
        changed(&start)
    }
}

extension Notification.Name {
    /// A torn receipt is going onto the spike (userInfo: id): it tips flat as it goes down.
    static let listySkewerReceipt = Notification.Name("listySkewerReceipt")
    /// A torn receipt is being carried from the printer (userInfo: id, dx, done).
    static let listyCarryReceipt = Notification.Name("listyCarryReceipt")
    /// Burn a torn receipt (userInfo: id).
    static let listyBurnReceipt = Notification.Name("listyBurnReceipt")
}

// MARK: - The windows

/// The printer's window and the torn receipts lying on the desktop.
@MainActor
final class PrinterWindows {
    static weak var shared: PrinterWindows?
    /// Room above and below a torn receipt for its shadow and lift.
    static let looseMargin: CGFloat = 30
    /// Room at its sides: it tilts and sways as it's carried.
    static let looseSide: CGFloat = 64

    private var printer: NotePanel?
    private var loose: [String: NotePanel] = [:]
    /// Receipts on their way onto the spike (their windows stay until they're down).
    private var leaving: Set<String> = []
    private var lastMouseX: CGFloat?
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

    /// After a screen is unplugged or changes size, the printer and receipts come back where they can be seen.
    func rescue() {
        if let p = printer, DeskWindows.onScreen(DeskSpot(x: Double(p.frame.minX), y: Double(p.frame.minY)), size: p.frame.size) == nil {
            p.setFrameOrigin(Self.printerOrigin())
            DeskPlaces.shared.set("printer", DeskSpot(x: Double(p.frame.minX), y: Double(p.frame.minY)))
        }
        for (i, entry) in loose.sorted(by: { $0.key < $1.key }).enumerated() {
            let p = entry.value
            guard DeskWindows.onScreen(DeskSpot(x: Double(p.frame.minX), y: Double(p.frame.minY)), size: p.frame.size) == nil else { continue }
            let o = Self.printerOrigin()
            p.setFrameOrigin(NSPoint(x: o.x + 300 + CGFloat(i) * 24, y: o.y - CGFloat(i) * 24))
            receipts.move(entry.key, x: Double(p.frame.minX), y: Double(p.frame.minY))
        }
    }

    /// A torn receipt's window size, from how many lines it has.
    static func looseSize(for lines: Int) -> NSSize {
        // Header ~70, each line ~19, footer ~165, paper padding ~30, plus the margin all round.
        let h = 70 + CGFloat(lines) * 19.5 + 168 + 30 + looseMargin * 2
        return NSSize(width: TornReceiptView.width + looseSide * 2, height: min(h, 900))
    }

    func sync() {
        let on = store.config.deskPrinter
        if on, printer == nil { openPrinter() }
        if !on, let p = printer {
            p.orderOut(nil)
            printer = nil
        }
        let ids = Set(receipts.book.loose.map(\.id))
        for (id, p) in loose where !ids.contains(id) && !leaving.contains(id) {
            p.orderOut(nil)
            loose[id] = nil
        }
        guard on else {
            for (_, p) in loose { p.orderOut(nil) }
            loose = [:]
            return
        }
        for r in receipts.book.loose where loose[r.id] == nil { openLoose(r, lifted: false) }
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
        p.level = NoteWindows.desktopLevel
        p.title = title
        return p
    }

    /// Where the printer goes the first time: the top left of the main screen (sticky notes start at the top right,
    /// the rail and the spike along the bottom), with its paper hanging down.
    static func printerOrigin() -> NSPoint {
        let s = DeskWindows.screen
        return NSPoint(x: s.minX + 12, y: s.maxY - PrinterLayout.window.height - 4)
    }

    private func openPrinter() {
        let size = PrinterLayout.window
        let origin = DeskWindows.onScreen(DeskPlaces.shared.spot("printer"), size: size) ?? Self.printerOrigin()
        let p = panel(NSRect(origin: origin, size: size), title: "Listy receipt printer")
        let ref = WindowRef()
        ref.window = p
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskPrinterView(window: ref))))
        p.orderFrontRegardless()
        printer = p
    }

    @discardableResult
    func openLoose(_ r: TornReceipt, lifted: Bool) -> NotePanel {
        if let p = loose[r.id] { return p }
        let size = Self.looseSize(for: r.lines.count)
        let saved = DeskSpot(x: r.x ?? 0, y: r.y ?? 0)
        let origin = r.x != nil ? (DeskWindows.onScreen(saved, size: size) ?? Self.printerOrigin()) : Self.printerOrigin()
        let p = panel(NSRect(origin: origin, size: size), title: "Listy receipt \(r.number)")
        let ref = WindowRef()
        ref.window = p
        p.contentView = DeskHosting(rootView: wrap(AnyView(LooseReceiptView(id: r.id, window: ref, startLifted: lifted))))
        p.orderFrontRegardless()
        loose[r.id] = p
        return p
    }

    // MARK: Carrying and dropping

    /// While a just-torn receipt is carried from the printer.
    func moveLoose(_ id: String, to origin: NSPoint) {
        guard let p = loose[id] else { return }
        let x = NSEvent.mouseLocation.x
        let dx = lastMouseX.map { Double(x - $0) } ?? 0
        lastMouseX = x
        p.setFrameOrigin(origin)
        NotificationCenter.default.post(name: .listyCarryReceipt, object: nil, userInfo: ["id": id, "dx": dx])
    }

    /// Let go: over the spike it goes on the spike; anywhere else it stays where it fell.
    func dropLoose(_ id: String) {
        lastMouseX = nil
        guard let p = loose[id] else { return }
        if let spike = DeskWindows.spikeWindow, spike.isVisible,
           spike.frame.insetBy(dx: -36, dy: -24).contains(NSEvent.mouseLocation) {
            spikeLoose(id)
            return
        }
        Sounds.play(.stick)
        NotificationCenter.default.post(name: .listyCarryReceipt, object: nil, userInfo: ["id": id, "done": true])
        receipts.move(id, x: Double(p.frame.minX), y: Double(p.frame.minY))
    }

    /// Onto the spike: the receipt slides to the spike's point, tips flat and goes down onto the pile.
    func spikeLoose(_ id: String) {
        guard let p = loose[id], !leaving.contains(id) else { return }
        guard let spike = DeskWindows.spikeWindow, spike.isVisible else {
            // No spike on the desktop to watch it land on: the click plays here (and only once).
            p.orderOut(nil)
            loose[id] = nil
            SpikeView.dropSounds[id] = Date()
            Sounds.play(.spike)
            receipts.spike(id)
            return
        }
        leaving.insert(id)
        let tip = NSPoint(x: spike.frame.minX + DeskWindows.spikeMargin + 88, y: spike.frame.maxY - DeskWindows.spikeMargin - 40)
        let size = p.frame.size
        let target = NSRect(x: tip.x - size.width / 2, y: tip.y - size.height + Self.looseMargin + 10, width: size.width, height: size.height)
        NotificationCenter.default.post(name: .listySkewerReceipt, object: nil, userInfo: ["id": id])
        // It slides to the spike's point, speeding up as it goes (60 steps a second, for 0.3 seconds).
        let start = p.frame.origin
        let steps = 18
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let e = CGFloat(t * t)
            runAfter(0.3 * t) {
                p.setFrameOrigin(NSPoint(x: start.x + (target.minX - start.x) * e, y: start.y + (target.minY - start.y) * e))
            }
        }
        runAfter(0.4) { [weak self] in
            p.orderOut(nil)
            self?.loose[id] = nil
            self?.leaving.remove(id)
            self?.receipts.spike(id)
        }
    }

    // MARK: Demo checks

    /// Rips the paper off and leaves it on the desktop beside the printer (demo screenshots and checks).
    func demoTear() {
        guard let pw = printer else { return }
        Sounds.play(.tear)
        guard let r = receipts.tear(x: Double(pw.frame.minX + 300), y: Double(pw.frame.minY + 40)) else { return }
        openLoose(r, lifted: false)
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

    var printerCount: Int { printer == nil ? 0 : 1 }
    var looseCount: Int { loose.count }
}

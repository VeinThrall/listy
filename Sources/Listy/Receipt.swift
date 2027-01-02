import Foundation
import SwiftUI
import Combine

// Today's receipt: what you did, printed like a real receipt.
// - Type what you did (with how long it took or what it cost) and it prints as a line.
// - Tasks you finish print as lines by themselves (with the time you cooked them on the focus timer).
// - PRINT adds the totals, "Thank you for showing up" and a barcode. Rip it off and spike it.
// Saved in receipt.json in your data folder (this Mac or your iCloud Drive), never anywhere else.

/// One line on a receipt.
struct ReceiptLine: Codable, Hashable, Identifiable {
    var id: String
    var at: Date
    var text: String
    /// How long it took.
    var minutes: Int?
    /// What it cost, in cents.
    var cents: Int?
    /// Set when the line is a task you finished.
    var taskKey: String?

    init(id: String = UUID().uuidString, at: Date = Date(), text: String, minutes: Int? = nil, cents: Int? = nil, taskKey: String? = nil) {
        self.id = id
        self.at = at
        self.text = text
        self.minutes = minutes
        self.cents = cents
        self.taskKey = taskKey
    }
}

/// A receipt that's been torn off the printer.
struct TornReceipt: Codable, Hashable, Identifiable {
    var id: String
    var number: Int
    var started: Date
    var printed: Date
    var lines: [ReceiptLine]
    /// When it was ripped off.
    var torn: Date?
    /// Where the paper's top-left corner is on the desktop (screen points, y going up).
    var left: Double?
    var top: Double?
    /// Builds before the bending receipt saved its window's bottom-left corner instead.
    var x: Double?
    var y: Double?

    var totals: ReceiptTotals { ReceiptTotals(lines) }

    /// Where it lies. A place saved by an earlier build is worked out from the window it had then.
    var corner: CGPoint? {
        if let left, let top { return CGPoint(x: left, y: top) }
        guard let x, let y else { return nil }
        let oldHeight = min(328 + Double(lines.count) * 19.5, 900)
        return CGPoint(x: x + 64, y: y + oldHeight - 30)
    }

    /// How crooked it lies when it's put down, always the same for the same receipt.
    var restTilt: Double { Double((number * 37) % 9) - 4 }
}

/// Items, focus time and money spent.
struct ReceiptTotals: Equatable {
    var items: Int
    var minutes: Int
    var cents: Int

    init(_ lines: [ReceiptLine]) {
        items = lines.count
        minutes = lines.compactMap(\.minutes).reduce(0, +)
        cents = lines.compactMap(\.cents).reduce(0, +)
    }
}

/// Everything about the printer: the roll in it, what's waiting to print, and receipts lying on the desktop.
struct ReceiptBook: Codable, Equatable {
    /// On the paper in the printer, oldest first.
    var current: [ReceiptLine] = []
    /// When the paper in the printer was started (its first line).
    var started: Date?
    /// PRINT was pressed: the totals are printed and it's waiting to be torn off.
    var finished: Bool = false
    var printedAt: Date?
    /// Finished tasks that came in after PRINT: they go on the next receipt.
    var waiting: [ReceiptLine] = []
    var nextNumber: Int = 1
    /// Torn off and lying on the desktop.
    var loose: [TornReceipt] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        current = (try? c.decodeIfPresent([ReceiptLine].self, forKey: .current)) ?? []
        started = try? c.decodeIfPresent(Date.self, forKey: .started)
        finished = (try? c.decodeIfPresent(Bool.self, forKey: .finished)) ?? false
        printedAt = try? c.decodeIfPresent(Date.self, forKey: .printedAt)
        waiting = (try? c.decodeIfPresent([ReceiptLine].self, forKey: .waiting)) ?? []
        nextNumber = min(1_000_000, max(1, (try? c.decodeIfPresent(Int.self, forKey: .nextNumber)) ?? 1))
        loose = (try? c.decodeIfPresent([TornReceipt].self, forKey: .loose)) ?? []
    }

    /// The most lines one receipt holds (as many as hang below the printer with the totals); past this, PRINT is
    /// needed, and finished tasks wait for the next receipt.
    static let maxLines = 16

    var canLog: Bool { !finished && current.count < Self.maxLines }
    /// The paper's full: PRINT, then rip it off.
    var isFull: Bool { !finished && current.count >= Self.maxLines }
    var hasPaper: Bool { !current.isEmpty || finished }

    // MARK: Changes (pure, so they can be tested)

    /// At most this many lines wait for the next receipt (the oldest go first), so the file never grows without end.
    static let maxWaiting = 48

    /// Adds a line: onto the paper, or after PRINT, onto the next receipt.
    mutating func add(_ line: ReceiptLine) {
        if finished || current.count >= Self.maxLines {
            waiting.append(line)
            if waiting.count > Self.maxWaiting { waiting.removeFirst(waiting.count - Self.maxWaiting) }
        } else {
            if current.isEmpty { started = line.at }
            current.append(line)
        }
    }

    /// Takes away the line for a task that's no longer done, if it hasn't been torn off yet.
    @discardableResult
    mutating func remove(taskKey: String) -> Bool {
        let before = current.count + waiting.count
        waiting.removeAll { $0.taskKey == taskKey }
        if !finished { current.removeAll { $0.taskKey == taskKey } }
        if current.isEmpty && !finished { started = nil }
        let gone = current.count + waiting.count != before
        fill()
        return gone
    }

    /// There's room on the paper again: what waited because it was full prints now, in its turn.
    private mutating func fill() {
        while !finished, current.count < Self.maxLines, !waiting.isEmpty { add(waiting.removeFirst()) }
    }

    /// PRINT: the totals go on and the receipt is ready to tear off.
    mutating func finish(at now: Date = Date()) {
        guard !current.isEmpty, !finished else { return }
        finished = true
        printedAt = now
    }

    /// Rips the paper off. Returns the torn receipt (nil with nothing printed).
    mutating func tear(at now: Date = Date(), left: Double? = nil, top: Double? = nil) -> TornReceipt? {
        guard !current.isEmpty else { return nil }
        let r = TornReceipt(id: "receipt-\(nextNumber)-\(Int(now.timeIntervalSince1970))", number: nextNumber,
                            started: started ?? current.first?.at ?? now, printed: printedAt ?? now,
                            lines: current, torn: now, left: left, top: top)
        nextNumber += 1
        loose.append(r)
        current = []
        started = nil
        finished = false
        printedAt = nil
        // Whatever was waiting starts the next receipt.
        let next = waiting
        waiting = []
        for l in next { add(l) }
        return r
    }

    /// The receipt you'd get by ripping the paper off now (nil with nothing printed). Nothing changes.
    func preview(at now: Date = Date()) -> TornReceipt? {
        var copy = self
        return copy.tear(at: now)
    }

    /// Puts a torn receipt's top-left corner here on the desktop.
    mutating func move(_ id: String, left: Double, top: Double) {
        guard let i = loose.firstIndex(where: { $0.id == id }) else { return }
        loose[i].left = left
        loose[i].top = top
        loose[i].x = nil
        loose[i].y = nil
    }

    @discardableResult
    mutating func takeLoose(_ id: String) -> TornReceipt? {
        guard let i = loose.firstIndex(where: { $0.id == id }) else { return nil }
        return loose.remove(at: i)
    }
}

// MARK: - How things are printed

enum ReceiptFormat {
    private static func formatter(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        return d
    }
    private static let clock = formatter("h:mma")
    private static let day = formatter("EEE dd MMM yyyy")

    /// The time zone you chose. Kept in step with Settings by ConfigStore.
    static var zone = TimeZone.current

    /// "8:15PM"
    static func time(_ d: Date, tz: TimeZone = ReceiptFormat.zone) -> String {
        clock.timeZone = tz
        return clock.string(from: d).uppercased()
    }

    /// "WED 09 DEC 2026"
    static func date(_ d: Date, tz: TimeZone = ReceiptFormat.zone) -> String {
        day.timeZone = tz
        return day.string(from: d).uppercased()
    }

    /// "45M", "1H", "1H 45M"
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m)M" }
        return m == 0 ? "\(h)H" : "\(h)H \(m)M"
    }

    /// "₱120.00" (or your Mac's own currency sign).
    static func money(_ cents: Int, symbol: String = Locale.current.currencySymbol ?? "$") -> String {
        symbol + String(format: "%d.%02d", cents / 100, abs(cents % 100))
    }

    /// What goes at the right end of a line: the time it took, what it cost, or both. With neither, a task you
    /// finished says DONE and anything else gets a tick.
    static func amount(_ line: ReceiptLine) -> String {
        var parts: [String] = []
        if let m = line.minutes, m > 0 { parts.append(duration(m)) }
        if let c = line.cents, c > 0 { parts.append(money(c)) }
        if parts.isEmpty { return line.taskKey != nil ? "DONE" : "✓" }
        return parts.joined(separator: " ")
    }

    /// The short title a receipt has on the spike: "4 ITEMS · 3H 15M" (its label already says RECEIPT).
    static func spikeTitle(_ t: ReceiptTotals) -> String {
        let items = "\(t.items) \(t.items == 1 ? "ITEM" : "ITEMS")"
        if t.minutes > 0 { return items + " · " + duration(t.minutes) }
        if t.cents > 0 { return items + " · " + money(t.cents) }
        return items
    }

    /// "No. 000123"
    static func number(_ n: Int) -> String { String(format: "No. %06d", n) }

    /// Reads "$8", "8.50", "₱120" or "120" as cents; nil when it isn't an amount.
    static func cents(from text: String) -> Int? {
        let digits = "0123456789.,"
        let s = text.lowercased().trimmed
        guard let first = s.firstIndex(where: { digits.contains($0) }), let last = s.lastIndex(where: { digits.contains($0) }) else { return nil }
        // Around it there can only be the currency. ("20k", "-50" and "50+30" aren't what they'd look like without the rest.)
        let around = [s[..<first], s[s.index(after: last)...]].map { String($0).trimmed }
        let words: Set<String> = ["", "php", "p", "peso", "pesos", "usd", "us$", "dollar", "dollars", "eur", "euro", "euros"]
        guard around.allSatisfy({ w in words.contains(w) || w.unicodeScalars.allSatisfy { $0.properties.generalCategory == .currencySymbol } }) else { return nil }
        // A comma only goes before three digits: "1,200", and "8,50" isn't 850.
        let number = String(s[first...last])
        guard number.range(of: #"^(\d{1,3}(,\d{3})+|\d+)?(\.\d*)?$"#, options: .regularExpression) != nil else { return nil }
        guard let v = Double(number.replacingOccurrences(of: ",", with: "")), v >= 0, v < 1_000_000 else { return nil }
        return Int((v * 100).rounded())
    }

    /// Reads "45", "45m", "30 min", "1h", "1.5h", "1h 30m" or "1:30" as minutes; nil when it isn't a time.
    static func minutes(from text: String) -> Int? {
        var s = text.lowercased().replacingOccurrences(of: " ", with: "")
        for word in ["hours", "hour", "hrs", "hr"] { s = s.replacingOccurrences(of: word, with: "h") }
        for word in ["minutes", "minute", "mins", "min"] { s = s.replacingOccurrences(of: word, with: "m") }
        // (No day is longer than that, and a number without end is more than a Mac can count.)
        guard !s.isEmpty, s.count <= 8 else { return nil }
        if s.hasSuffix("h"), s.contains("."), let h = Double(s.dropLast()) {
            return h > 0 && h <= 24 ? max(1, Int((h * 60).rounded())) : nil
        }
        if s.contains(":") {
            let p = s.split(separator: ":", omittingEmptySubsequences: false)
            guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]), h >= 0, (0..<60).contains(m) else { return nil }
            let all = h * 60 + m
            return all > 0 && all <= 24 * 60 ? all : nil
        }
        var total = 0, number = ""
        for ch in s {
            if ch.isNumber { number.append(ch); continue }
            guard let n = Int(number) else { return nil }
            switch ch {
            case "h": total += n * 60
            case "m": total += n
            default: return nil
            }
            number = ""
        }
        if !number.isEmpty {
            // A bare number (or the end of "1h30") is minutes.
            guard let n = Int(number) else { return nil }
            total += n
        }
        return total > 0 && total <= 24 * 60 ? total : nil
    }

    /// The bars of a receipt's barcode: widths 1–3, from its number, so each receipt has its own.
    static func bars(_ seed: Int, count: Int = 46) -> [Int] {
        var x = UInt32(truncatingIfNeeded: seed &* 2_654_435_761 &+ 97)
        return (0..<count).map { _ in
            x ^= x << 13; x ^= x >> 17; x ^= x << 5
            return Int(x % 3) + 1
        }
    }
}

// MARK: - The store

/// The printer's paper and the receipts on your desktop. Saved in receipt.json in your data folder.
@MainActor
final class ReceiptStore: ObservableObject {
    @Published private(set) var book = ReceiptBook()
    /// Goes up each time a line prints (the printer feeds and chatters for it).
    @Published private(set) var feeds = 0
    let demo: Bool
    private var watch: [AnyCancellable] = []

    init(demo: Bool = false) {
        self.demo = demo
        reload()
        // Tasks you finish print as lines; ones you un-finish come off again (until the paper is torn off).
        watch.append(NotificationCenter.default.publisher(for: .listyTaskFinished)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let key = note.userInfo?["key"] as? String, let title = note.userInfo?["title"] as? String else { return }
                self?.taskFinished(key: key, title: title, minutes: note.userInfo?["minutes"] as? Int)
            })
        watch.append(NotificationCenter.default.publisher(for: .listyTaskUnfinished)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let key = note.userInfo?["key"] as? String else { return }
                self?.taskUnfinished(key: key)
            })
    }

    func reload() {
        book = Storage.load(ReceiptBook.self, from: "receipt.json") ?? ReceiptBook()
    }

    /// Now, to the second (the saved file keeps whole seconds, so what's on screen and on disk always match).
    nonisolated static func now() -> Date { Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970)) }

    private func save() {
        Storage.save(book, to: "receipt.json")
    }

    /// Something printed on another Mac since it was read here (iCloud Drive): start from that, so it isn't lost.
    private func catchUp() {
        guard Storage.changedElsewhere("receipt.json"), let latest = Storage.load(ReceiptBook.self, from: "receipt.json") else { return }
        book = latest
    }

    /// Something you did. Returns false when there's nothing to print or the paper is full.
    @discardableResult
    func log(_ text: String, minutes: Int? = nil, cents: Int? = nil) -> Bool {
        catchUp()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, book.canLog else { return false }
        let line = ReceiptLine(at: Self.now(), text: String(t.prefix(40)), minutes: minutes.flatMap { $0 > 0 ? $0 : nil },
                               cents: cents.flatMap { $0 > 0 ? $0 : nil })
        book.add(line)
        feeds += 1
        save()
        if demo { Demo.log("receipt line printed") }
        return true
    }

    func taskFinished(key: String, title: String, minutes: Int?) {
        // With the printer put away, nothing prints.
        guard AppModel.shared.store?.config.deskPrinter ?? true else { return }
        catchUp()
        // A task already on the paper (or waiting for the next one) doesn't print twice.
        guard !(book.current + book.waiting).contains(where: { $0.taskKey == key }) else { return }
        let line = ReceiptLine(id: "task:" + key, at: Self.now(), text: String(title.prefix(40)),
                               minutes: minutes.flatMap { $0 > 0 ? $0 : nil }, taskKey: key)
        let printsNow = book.canLog
        book.add(line)
        if printsNow { feeds += 1 }
        save()
        if demo { Demo.log(printsNow ? "receipt task printed" : "receipt task waiting") }
    }

    func taskUnfinished(key: String) {
        catchUp()
        if book.remove(taskKey: key) { save() }
    }

    /// PRINT.
    func printReceipt() {
        catchUp()
        guard !book.current.isEmpty, !book.finished else { return }
        book.finish(at: Self.now())
        save()
        if demo { Demo.log("receipt printed") }
    }

    /// Rips the paper off; its top-left corner is at left, top on the screen.
    @discardableResult
    func tear(at now: Date = ReceiptStore.now(), left: Double?, top: Double?) -> TornReceipt? {
        catchUp()
        guard let r = book.tear(at: now, left: left, top: top) else { return nil }
        save()
        if demo { Demo.log("receipt torn") }
        return r
    }

    func move(_ id: String, left: Double, top: Double) {
        catchUp()
        book.move(id, left: left, top: top)
        save()
    }

    /// Onto the spike: it joins the stack of done tickets (and burns with them at seven).
    func spike(_ id: String) {
        catchUp()
        guard let r = book.takeLoose(id) else { return }
        save()
        AppModel.shared.completions?.spikeReceipt(id: r.id, title: ReceiptFormat.spikeTitle(r.totals))
        if demo { Demo.log("receipt spiked") }
    }

    /// Into the bin.
    func throwAway(_ id: String) {
        catchUp()
        guard book.takeLoose(id) != nil else { return }
        save()
    }

    /// Burnt: gone for good (it was only paper).
    func burn(_ id: String) {
        catchUp()
        guard book.takeLoose(id) != nil else { return }
        save()
        if demo { Demo.log("receipt burned") }
    }

    /// Demo screenshots: a few things done today, like the receipt in the video.
    func demoFill(now: Date = ReceiptStore.now()) {
        let lines = [
            ReceiptLine(id: "demo-1", at: now.addingTimeInterval(-3 * 3600), text: "workout", minutes: 60),
            ReceiptLine(id: "demo-2", at: now.addingTimeInterval(-2 * 3600 - 600), text: "read chapter 5", minutes: 45),
            ReceiptLine(id: "demo-3", at: now.addingTimeInterval(-3600 - 300), text: "iced coffee", cents: 14_500),
            ReceiptLine(id: "demo-4", at: now.addingTimeInterval(-1500), text: "lab report draft", minutes: 90),
        ]
        for l in lines { book.add(l) }
        save()
    }
}

extension Notification.Name {
    /// A task was marked done (userInfo: key, title, minutes).
    static let listyTaskFinished = Notification.Name("listyTaskFinished")
    /// A done task was brought back (userInfo: key).
    static let listyTaskUnfinished = Notification.Name("listyTaskUnfinished")
}

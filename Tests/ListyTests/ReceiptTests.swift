import XCTest
@testable import Listy

/// The receipt printer on the desktop: what you did today, printed, torn off and spiked.
final class ReceiptTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!
    /// Wed 09 Dec 2026, 8:15 PM UTC (whole seconds, so saved files read back the same).
    let evening = Date(timeIntervalSince1970: 1_796_847_300)

    func line(_ text: String, minutes: Int? = nil, cents: Int? = nil, key: String? = nil, at offset: TimeInterval = 0) -> ReceiptLine {
        ReceiptLine(id: text, at: evening.addingTimeInterval(offset), text: text, minutes: minutes, cents: cents, taskKey: key)
    }

    // MARK: The paper

    func testLinesGoOnThePaperOldestFirst() {
        var b = ReceiptBook()
        XCTAssertFalse(b.hasPaper)
        b.add(line("workout", minutes: 60))
        b.add(line("read", minutes: 30, at: 600))
        XCTAssertEqual(b.current.map(\.text), ["workout", "read"])
        XCTAssertEqual(b.started, evening, "the receipt starts with its first line")
        XCTAssertTrue(b.hasPaper)
        XCTAssertTrue(b.canLog)
    }

    func testTotalsAddUpTimeAndMoney() {
        let t = ReceiptTotals([line("a", minutes: 45), line("b", cents: 14_500), line("c", minutes: 60, cents: 250), line("d")])
        XCTAssertEqual(t.items, 4)
        XCTAssertEqual(t.minutes, 105)
        XCTAssertEqual(t.cents, 14_750)
        XCTAssertEqual(ReceiptTotals([]), ReceiptTotals([]))
        XCTAssertEqual(ReceiptTotals([]).items, 0)
    }

    func testPrintFinishesTheReceiptAndLaterLinesWait() {
        var b = ReceiptBook()
        b.finish(at: evening)
        XCTAssertFalse(b.finished, "nothing to print yet")
        b.add(line("workout", minutes: 60))
        b.finish(at: evening.addingTimeInterval(60))
        XCTAssertTrue(b.finished)
        XCTAssertEqual(b.printedAt, evening.addingTimeInterval(60))
        XCTAssertFalse(b.canLog)
        b.add(line("late task", key: "k1"))
        XCTAssertEqual(b.current.count, 1, "a printed receipt doesn't change")
        XCTAssertEqual(b.waiting.map(\.text), ["late task"])
        b.finish(at: evening.addingTimeInterval(120))
        XCTAssertEqual(b.printedAt, evening.addingTimeInterval(60), "PRINT twice prints once")
    }

    func testTearingNumbersTheReceiptAndStartsTheNext() throws {
        var b = ReceiptBook()
        XCTAssertNil(b.tear(at: evening), "nothing to tear off")
        b.add(line("workout", minutes: 60))
        b.add(line("coffee", cents: 14_500))
        b.finish(at: evening)
        b.add(line("waiting", key: "k2"))
        let r = try XCTUnwrap(b.tear(at: evening.addingTimeInterval(5), x: 100, y: 200))
        XCTAssertEqual(r.number, 1)
        XCTAssertTrue(r.id.hasPrefix("receipt-1-"))
        XCTAssertEqual(r.lines.map(\.text), ["workout", "coffee"])
        XCTAssertEqual(r.printed, evening)
        XCTAssertEqual(r.x, 100)
        XCTAssertEqual(r.y, 200)
        XCTAssertEqual(r.totals.cents, 14_500)
        XCTAssertEqual(b.nextNumber, 2)
        XCTAssertEqual(b.loose.map(\.id), [r.id])
        XCTAssertFalse(b.finished)
        XCTAssertNil(b.printedAt)
        XCTAssertEqual(b.current.map(\.text), ["waiting"], "what was waiting starts the next receipt")
        XCTAssertTrue(b.waiting.isEmpty)
        // A receipt torn off without PRINT still has a time on it.
        let r2 = try XCTUnwrap(b.tear(at: evening.addingTimeInterval(9)))
        XCTAssertEqual(r2.number, 2)
        XCTAssertEqual(r2.printed, evening.addingTimeInterval(9))
        XCTAssertFalse(b.hasPaper)
        XCTAssertEqual(b.loose.count, 2)
    }

    func testAFullPaperWaitsForPrint() {
        var b = ReceiptBook()
        for i in 0..<ReceiptBook.maxLines { b.add(line("thing \(i)", minutes: 15)) }
        XCTAssertEqual(b.current.count, ReceiptBook.maxLines)
        XCTAssertTrue(b.isFull)
        XCTAssertFalse(b.canLog)
        b.add(line("one more", key: "k"))
        XCTAssertEqual(b.current.count, ReceiptBook.maxLines)
        XCTAssertEqual(b.waiting.count, 1)
        b.finish()
        XCTAssertFalse(b.isFull, "once it's printed it isn't full, it's finished")
    }

    func testWaitingLinesNeverPileUpWithoutEnd() {
        var b = ReceiptBook()
        b.add(line("first"))
        b.finish()
        for i in 0..<(ReceiptBook.maxWaiting + 10) { b.add(line("late \(i)")) }
        XCTAssertEqual(b.waiting.count, ReceiptBook.maxWaiting)
        XCTAssertEqual(b.waiting.last?.text, "late \(ReceiptBook.maxWaiting + 9)", "the newest are kept")
    }

    func testUnfinishingATaskTakesItsLineOff() {
        var b = ReceiptBook()
        b.add(line("essay", key: "essay"))
        b.add(line("mine"))
        XCTAssertTrue(b.remove(taskKey: "essay"))
        XCTAssertEqual(b.current.map(\.text), ["mine"])
        XCTAssertFalse(b.remove(taskKey: "essay"), "already gone")
        b.add(line("quiz", key: "quiz"))
        b.finish()
        b.add(line("lab", key: "lab"))
        XCTAssertTrue(b.remove(taskKey: "lab"), "a waiting line comes off")
        XCTAssertFalse(b.remove(taskKey: "quiz"), "a printed line stays printed")
        XCTAssertEqual(b.current.map(\.text), ["mine", "quiz"])
        var single = ReceiptBook()
        single.add(line("only", key: "only"))
        single.remove(taskKey: "only")
        XCTAssertNil(single.started, "an empty paper hasn't started")
    }

    func testReceiptsOnTheDesktopMoveAndLeave() throws {
        var b = ReceiptBook()
        b.add(line("workout"))
        let r = try XCTUnwrap(b.tear())
        b.move(r.id, x: 40, y: 50)
        XCTAssertEqual(b.loose.first?.x, 40)
        XCTAssertEqual(b.loose.first?.y, 50)
        b.move("nope", x: 1, y: 1)
        XCTAssertNil(b.takeLoose("nope"))
        XCTAssertEqual(b.takeLoose(r.id)?.id, r.id)
        XCTAssertTrue(b.loose.isEmpty)
    }

    // MARK: Saved files

    func testOldOrDamagedFilesStillLoad() throws {
        let empty = try JSONDecoder().decode(ReceiptBook.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, ReceiptBook())
        let odd = try JSONDecoder().decode(ReceiptBook.self, from: Data(#"{"nextNumber":0,"finished":"yes","current":7,"extra":true}"#.utf8))
        XCTAssertEqual(odd.nextNumber, 1, "numbers start at 1")
        XCTAssertFalse(odd.finished)
        XCTAssertTrue(odd.current.isEmpty)
    }

    func testABookRoundTrips() throws {
        var b = ReceiptBook()
        b.add(line("workout", minutes: 60))
        b.add(line("coffee", cents: 14_500, at: 60))
        b.finish(at: evening.addingTimeInterval(120))
        b.add(line("lab", key: "lab", at: 180))
        _ = b.tear(at: evening.addingTimeInterval(240), x: 10, y: 20)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(ReceiptBook.self, from: enc.encode(b))
        XCTAssertEqual(back, b)
    }

    // MARK: How it prints

    func testTimesAndDatesLookLikeAReceipt() {
        XCTAssertEqual(ReceiptFormat.time(evening, tz: utc), "8:15PM")
        XCTAssertEqual(ReceiptFormat.time(Date(timeIntervalSince1970: 1_796_803_500), tz: utc), "8:05AM")
        XCTAssertEqual(ReceiptFormat.date(evening, tz: utc), "WED 09 DEC 2026")
        XCTAssertEqual(ReceiptFormat.time(evening, tz: TimeZone(identifier: "Asia/Manila")!), "4:15AM", "Manila is 8 hours ahead")
    }

    func testDurationsMoneyAndNumbers() {
        XCTAssertEqual(ReceiptFormat.duration(45), "45M")
        XCTAssertEqual(ReceiptFormat.duration(60), "1H")
        XCTAssertEqual(ReceiptFormat.duration(105), "1H 45M")
        XCTAssertEqual(ReceiptFormat.money(14_500, symbol: "₱"), "₱145.00")
        XCTAssertEqual(ReceiptFormat.money(5, symbol: "$"), "$0.05")
        XCTAssertEqual(ReceiptFormat.money(0, symbol: "$"), "$0.00")
        XCTAssertEqual(ReceiptFormat.number(213), "No. 000213")
        XCTAssertEqual(ReceiptFormat.amount(line("x")), "✓")
        XCTAssertEqual(ReceiptFormat.amount(line("essay", key: "essay")), "DONE", "a finished task with no time says DONE")
        XCTAssertEqual(ReceiptFormat.amount(line("essay", minutes: 25, key: "essay")), "25M")
        XCTAssertEqual(ReceiptFormat.spikeTitle(ReceiptTotals([line("a", minutes: 60), line("b", minutes: 135)])), "2 ITEMS · 3H 15M")
        XCTAssertEqual(ReceiptFormat.spikeTitle(ReceiptTotals([line("a")])), "1 ITEM")
        XCTAssertTrue(ReceiptFormat.spikeTitle(ReceiptTotals([line("a", cents: 500)])).hasPrefix("1 ITEM · "))
        XCTAssertEqual(ReceiptFormat.amount(line("x", minutes: 90)), "1H 30M")
        XCTAssertTrue(ReceiptFormat.amount(line("x", minutes: 30, cents: 250)).hasPrefix("30M "))
    }

    func testTypedTimesAreRead() {
        XCTAssertEqual(ReceiptFormat.minutes(from: "45"), 45)
        XCTAssertEqual(ReceiptFormat.minutes(from: "45m"), 45)
        XCTAssertEqual(ReceiptFormat.minutes(from: "1h"), 60)
        XCTAssertEqual(ReceiptFormat.minutes(from: "1h 30m"), 90)
        XCTAssertEqual(ReceiptFormat.minutes(from: "1H30"), 90)
        XCTAssertEqual(ReceiptFormat.minutes(from: "1:30"), 90)
        XCTAssertNil(ReceiptFormat.minutes(from: ""))
        XCTAssertNil(ReceiptFormat.minutes(from: "abc"))
        XCTAssertNil(ReceiptFormat.minutes(from: "0"))
        XCTAssertNil(ReceiptFormat.minutes(from: "25h"), "more than a day")
        XCTAssertNil(ReceiptFormat.minutes(from: "1:75"))
        XCTAssertNil(ReceiptFormat.minutes(from: "h"))
    }

    func testTypedAmountsAreRead() {
        XCTAssertEqual(ReceiptFormat.cents(from: "$8"), 800)
        XCTAssertEqual(ReceiptFormat.cents(from: "8.50"), 850)
        XCTAssertEqual(ReceiptFormat.cents(from: "₱1,200"), 120_000)
        XCTAssertEqual(ReceiptFormat.cents(from: "0.1"), 10)
        XCTAssertNil(ReceiptFormat.cents(from: ""))
        XCTAssertNil(ReceiptFormat.cents(from: "free"))
        XCTAssertNil(ReceiptFormat.cents(from: "1.2.3"))
    }

    func testEveryReceiptHasItsOwnBarcode() {
        let a = ReceiptFormat.bars(5)
        XCTAssertEqual(a, ReceiptFormat.bars(5), "the same receipt prints the same barcode")
        XCTAssertNotEqual(a, ReceiptFormat.bars(6))
        XCTAssertEqual(a.count, 46)
        XCTAssertTrue(a.allSatisfy { (1...3).contains($0) })
    }

    // MARK: Settings and your data

    func testThePrinterStartsOnAndOldSettingsKeepIt() throws {
        XCTAssertTrue(Config().deskPrinter)
        XCTAssertTrue(try JSONDecoder().decode(Config.self, from: Data("{}".utf8)).deskPrinter)
        XCTAssertFalse(try JSONDecoder().decode(Config.self, from: Data(#"{"deskPrinter":false}"#.utf8)).deskPrinter)
    }

    func testReceiptsAreYourDataFile() {
        XCTAssertTrue(Storage.dataFiles.contains("receipt.json"), "moves with your data between this Mac and iCloud")
    }

    // MARK: The store

    func withTempFolder(_ body: () throws -> Void) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("listy-receipt-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let before = Storage.demoFolder
        Storage.demoFolder = dir
        defer {
            Storage.demoFolder = before
            try? fm.removeItem(at: dir)
        }
        try body()
    }

    @MainActor
    func testTheStoreLogsPrintsAndSaves() throws {
        try withTempFolder {
            let store = ReceiptStore()
            XCTAssertFalse(store.log("   "), "nothing to print")
            XCTAssertTrue(store.log("  workout  ", minutes: 60, cents: 0))
            XCTAssertEqual(store.book.current.first?.text, "workout")
            XCTAssertNil(store.book.current.first?.cents, "no amount is no amount")
            XCTAssertEqual(store.feeds, 1)
            XCTAssertTrue(store.log(String(repeating: "x", count: 80)))
            XCTAssertEqual(store.book.current.last?.text.count, 40, "a line fits on the paper")
            store.printReceipt()
            XCTAssertTrue(store.book.finished)
            XCTAssertFalse(store.log("too late"), "after PRINT, rip it off first")
            XCTAssertEqual(ReceiptStore().book, store.book, "saved in your data folder")
            let r = try XCTUnwrap(store.tear(x: 5, y: 6))
            XCTAssertEqual(r.lines.count, 2)
            store.move(r.id, x: 7, y: 8)
            XCTAssertEqual(ReceiptStore().book.loose.first?.x, 7)
            store.throwAway(r.id)
            XCTAssertTrue(ReceiptStore().book.loose.isEmpty)
        }
    }

    @MainActor
    func testFinishedTasksPrintOnceAndComeOffWhenUndone() throws {
        try withTempFolder {
            let store = ReceiptStore()
            store.taskFinished(key: "essay", title: "Essay draft", minutes: 25)
            store.taskFinished(key: "essay", title: "Essay draft", minutes: 25)
            XCTAssertEqual(store.book.current.count, 1, "the same task prints once")
            XCTAssertEqual(store.book.current.first?.taskKey, "essay")
            XCTAssertEqual(store.book.current.first?.minutes, 25)
            XCTAssertEqual(store.feeds, 1)
            store.taskUnfinished(key: "essay")
            XCTAssertTrue(store.book.current.isEmpty)
            store.taskFinished(key: "quiz", title: "Quiz", minutes: 0)
            XCTAssertNil(store.book.current.first?.minutes, "no focus time, no time on the line")
        }
    }

    @MainActor
    func testNothingPrintsWithThePrinterPutAway() throws {
        try withTempFolder {
            let config = ConfigStore(demo: true, initial: { var c = Config(); c.deskPrinter = false; return c }())
            let before = AppModel.shared.store
            AppModel.shared.store = config
            defer { AppModel.shared.store = before }
            let store = ReceiptStore()
            store.taskFinished(key: "essay", title: "Essay", minutes: 10)
            XCTAssertTrue(store.book.current.isEmpty)
            config.config.deskPrinter = true
            store.taskFinished(key: "essay", title: "Essay", minutes: 10)
            XCTAssertEqual(store.book.current.count, 1)
        }
    }

    @MainActor
    func testDoneTasksReachTheReceipt() throws {
        try withTempFolder {
            let done = CompletionStore(demo: true)
            let g = DeadlineGroup(entries: [SourceEntry(id: "print-me", source: .manual, title: "Lab report", start: Date().addingTimeInterval(3600))])
            let finished = expectation(forNotification: .listyTaskFinished, object: nil) { note in
                note.userInfo?["key"] as? String == "print-me" && note.userInfo?["title"] as? String == "Lab report"
            }
            done.toggle(g, cal: Calendar(identifier: .gregorian))
            wait(for: [finished], timeout: 1)
            let unfinished = expectation(forNotification: .listyTaskUnfinished, object: nil) { note in
                note.userInfo?["key"] as? String == "print-me"
            }
            done.undo("print-me")
            wait(for: [unfinished], timeout: 1)
        }
    }

    @MainActor
    func testASpikedReceiptJoinsTheDoneTickets() throws {
        try withTempFolder {
            let done = CompletionStore(demo: true)
            let before = AppModel.shared.completions
            AppModel.shared.completions = done
            defer { AppModel.shared.completions = before }
            let store = ReceiptStore()
            store.log("workout", minutes: 60)
            store.log("coffee", cents: 14_500)
            let r = try XCTUnwrap(store.tear(x: nil, y: nil))
            store.spike(r.id)
            XCTAssertTrue(store.book.loose.isEmpty)
            XCTAssertEqual(done.spike.last?.id, r.id)
            XCTAssertEqual(done.spike.last?.kind, "Receipt")
            XCTAssertEqual(done.spike.last?.title, "2 ITEMS · 1H", "short enough for the slip on the spike")
            store.spike(r.id)
            XCTAssertEqual(done.spike.filter { $0.id == r.id }.count, 1, "spiked once")
        }
    }
}

import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The receipt printer on the desktop: what you did today, printed, torn off and spiked.
    @MainActor
    struct ReceiptTests {
        let utc = TimeZone(identifier: "UTC")!
        /// Wed 09 Dec 2026, 8:15 PM UTC (whole seconds, so saved files read back the same).
        let evening = Date(timeIntervalSince1970: 1_796_847_300)

        func line(_ text: String, minutes: Int? = nil, cents: Int? = nil, key: String? = nil, at offset: TimeInterval = 0) -> ReceiptLine {
            ReceiptLine(id: text, at: evening.addingTimeInterval(offset), text: text, minutes: minutes, cents: cents, taskKey: key)
        }

        // MARK: The paper

        @Test func testLinesGoOnThePaperOldestFirst() {
            var b = ReceiptBook()
            #expect(!b.hasPaper)
            b.add(line("workout", minutes: 60))
            b.add(line("read", minutes: 30, at: 600))
            #expect(b.current.map(\.text) == ["workout", "read"])
            #expect(b.started == evening, "the receipt starts with its first line")
            #expect(b.hasPaper)
            #expect(b.canLog)
        }

        @Test func testTotalsAddUpTimeAndMoney() {
            let t = ReceiptTotals([line("a", minutes: 45), line("b", cents: 14_500), line("c", minutes: 60, cents: 250), line("d")])
            #expect(t.items == 4)
            #expect(t.minutes == 105)
            #expect(t.cents == 14_750)
            #expect(ReceiptTotals([]) == ReceiptTotals([]))
            #expect(ReceiptTotals([]).items == 0)
        }

        @Test func testPrintFinishesTheReceiptAndLaterLinesWait() {
            var b = ReceiptBook()
            b.finish(at: evening)
            #expect(!b.finished, "nothing to print yet")
            b.add(line("workout", minutes: 60))
            b.finish(at: evening.addingTimeInterval(60))
            #expect(b.finished)
            #expect(b.printedAt == evening.addingTimeInterval(60))
            #expect(!b.canLog)
            b.add(line("late task", key: "k1"))
            #expect(b.current.count == 1, "a printed receipt doesn't change")
            #expect(b.waiting.map(\.text) == ["late task"])
            b.finish(at: evening.addingTimeInterval(120))
            #expect(b.printedAt == evening.addingTimeInterval(60), "PRINT twice prints once")
        }

        @Test func testTearingNumbersTheReceiptAndStartsTheNext() throws {
            var b = ReceiptBook()
            let nothing = b.tear(at: evening)
            #expect(nothing == nil, "nothing to tear off")
            b.add(line("workout", minutes: 60))
            b.add(line("coffee", cents: 14_500))
            b.finish(at: evening)
            b.add(line("waiting", key: "k2"))
            let torn = b.tear(at: evening.addingTimeInterval(5), left: 100, top: 200)
            let r = try #require(torn)
            #expect(r.number == 1)
            #expect(r.id.hasPrefix("receipt-1-"))
            #expect(r.lines.map(\.text) == ["workout", "coffee"])
            #expect(r.printed == evening)
            #expect(r.left == 100)
            #expect(r.top == 200)
            #expect(r.torn == evening.addingTimeInterval(5))
            #expect(r.totals.cents == 14_500)
            #expect(b.nextNumber == 2)
            #expect(b.loose.map(\.id) == [r.id])
            #expect(!b.finished)
            #expect(b.printedAt == nil)
            #expect(b.current.map(\.text) == ["waiting"], "what was waiting starts the next receipt")
            #expect(b.waiting.isEmpty)
            // A receipt torn off without PRINT still has a time on it.
            let torn2 = b.tear(at: evening.addingTimeInterval(9))
            let r2 = try #require(torn2)
            #expect(r2.number == 2)
            #expect(r2.printed == evening.addingTimeInterval(9))
            #expect(!b.hasPaper)
            #expect(b.loose.count == 2)
        }

        @Test func testAFullPaperWaitsForPrint() {
            var b = ReceiptBook()
            for i in 0..<ReceiptBook.maxLines { b.add(line("thing \(i)", minutes: 15)) }
            #expect(b.current.count == ReceiptBook.maxLines)
            #expect(b.isFull)
            #expect(!b.canLog)
            b.add(line("one more", key: "k"))
            #expect(b.current.count == ReceiptBook.maxLines)
            #expect(b.waiting.count == 1)
            b.finish()
            #expect(!b.isFull, "once it's printed it isn't full, it's finished")
        }

        @Test func testWaitingLinesNeverPileUpWithoutEnd() {
            var b = ReceiptBook()
            b.add(line("first"))
            b.finish()
            for i in 0..<(ReceiptBook.maxWaiting + 10) { b.add(line("late \(i)")) }
            #expect(b.waiting.count == ReceiptBook.maxWaiting)
            #expect(b.waiting.last?.text == "late \(ReceiptBook.maxWaiting + 9)", "the newest are kept")
        }

        @Test func testUnfinishingATaskTakesItsLineOff() {
            var b = ReceiptBook()
            b.add(line("essay", key: "essay"))
            b.add(line("mine"))
            let removed = b.remove(taskKey: "essay")
            #expect(removed)
            #expect(b.current.map(\.text) == ["mine"])
            let again = b.remove(taskKey: "essay")
            #expect(!again, "already gone")
            b.add(line("quiz", key: "quiz"))
            b.finish()
            b.add(line("lab", key: "lab"))
            let lab = b.remove(taskKey: "lab")
            #expect(lab, "a waiting line comes off")
            let quiz = b.remove(taskKey: "quiz")
            #expect(!quiz, "a printed line stays printed")
            #expect(b.current.map(\.text) == ["mine", "quiz"])
            var single = ReceiptBook()
            single.add(line("only", key: "only"))
            single.remove(taskKey: "only")
            #expect(single.started == nil, "an empty paper hasn't started")
        }

        @Test func testReceiptsOnTheDesktopMoveAndLeave() throws {
            var b = ReceiptBook()
            b.add(line("workout"))
            let torn = b.tear()
            let r = try #require(torn)
            b.move(r.id, left: 40, top: 50)
            #expect(b.loose.first?.corner == CGPoint(x: 40, y: 50))
            b.move("nope", left: 1, top: 1)
            let none = b.takeLoose("nope")
            #expect(none == nil)
            let taken = b.takeLoose(r.id)
            #expect(taken?.id == r.id)
            #expect(b.loose.isEmpty)
        }

        @Test func testLookingAtTheNextReceiptChangesNothing() throws {
            var b = ReceiptBook()
            #expect(b.preview() == nil, "nothing printed, nothing to rip")
            b.add(line("workout"))
            let before = b
            let now = Date(timeIntervalSince1970: 1_797_000_000)
            let shown = try #require(b.preview(at: now))
            #expect(b == before)
            let torn = b.tear(at: now)
            let r = try #require(torn)
            #expect(shown.id == r.id, "what's ready to rip is what rips")
            #expect(shown.lines == r.lines)
            #expect(r.torn == now)
        }

        // MARK: Saved files

        /// Earlier builds saved the corner of the receipt's window; the paper has to come back in the same place.
        @Test func testAPlaceSavedByAnEarlierBuildIsKept() throws {
            var r = TornReceipt(id: "r", number: 3, started: Date(), printed: Date(), lines: [line("a"), line("b")])
            #expect(r.corner == nil, "no place yet")
            r.x = 100
            r.y = 200
            // The old window was 328 + 19.5 points a line tall, with 64 points at each side and 30 at the top.
            #expect(r.corner == CGPoint(x: 164, y: 200 + 328 + 39 - 30))
            var b = ReceiptBook()
            b.add(line("a"))
            let torn = b.tear(left: 1, top: 2)
            let id = try #require(torn).id
            b.move(id, left: 5, top: 6)
            #expect(b.loose.first?.x == nil, "the new place replaces the old one")
            #expect(b.loose.first?.corner == CGPoint(x: 5, y: 6))
        }

        @Test func testEachReceiptLiesItsOwnWay() {
            var tilts = Set<Double>()
            for n in 1...30 {
                let r = TornReceipt(id: "r\(n)", number: n, started: Date(), printed: Date(), lines: [])
                #expect(abs(r.restTilt) <= 4)
                tilts.insert(r.restTilt)
            }
            #expect(tilts.count > 4)
        }

        @Test func testOldOrDamagedFilesStillLoad() throws {
            let empty = try JSONDecoder().decode(ReceiptBook.self, from: Data("{}".utf8))
            #expect(empty == ReceiptBook())
            let odd = try JSONDecoder().decode(ReceiptBook.self, from: Data(#"{"nextNumber":0,"finished":"yes","current":7,"extra":true}"#.utf8))
            #expect(odd.nextNumber == 1, "numbers start at 1")
            #expect(!odd.finished)
            #expect(odd.current.isEmpty)
        }

        @Test func testABookRoundTrips() throws {
            var b = ReceiptBook()
            b.add(line("workout", minutes: 60))
            b.add(line("coffee", cents: 14_500, at: 60))
            b.finish(at: evening.addingTimeInterval(120))
            b.add(line("lab", key: "lab", at: 180))
            _ = b.tear(at: evening.addingTimeInterval(240), left: 10, top: 20)
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let back = try dec.decode(ReceiptBook.self, from: enc.encode(b))
            #expect(back == b)
        }

        // MARK: How it prints

        @Test func testTimesAndDatesLookLikeAReceipt() {
            #expect(ReceiptFormat.time(evening, tz: utc) == "8:15PM")
            #expect(ReceiptFormat.time(Date(timeIntervalSince1970: 1_796_803_500), tz: utc) == "8:05AM")
            #expect(ReceiptFormat.date(evening, tz: utc) == "WED 09 DEC 2026")
            #expect(ReceiptFormat.time(evening, tz: TimeZone(identifier: "Asia/Manila")!) == "4:15AM", "Manila is 8 hours ahead")
        }

        @Test func testDurationsMoneyAndNumbers() {
            #expect(ReceiptFormat.duration(45) == "45M")
            #expect(ReceiptFormat.duration(60) == "1H")
            #expect(ReceiptFormat.duration(105) == "1H 45M")
            #expect(ReceiptFormat.money(14_500, symbol: "₱") == "₱145.00")
            #expect(ReceiptFormat.money(5, symbol: "$") == "$0.05")
            #expect(ReceiptFormat.money(0, symbol: "$") == "$0.00")
            #expect(ReceiptFormat.number(213) == "No. 000213")
            #expect(ReceiptFormat.amount(line("x")) == "✓")
            #expect(ReceiptFormat.amount(line("essay", key: "essay")) == "DONE", "a finished task with no time says DONE")
            #expect(ReceiptFormat.amount(line("essay", minutes: 25, key: "essay")) == "25M")
            #expect(ReceiptFormat.spikeTitle(ReceiptTotals([line("a", minutes: 60), line("b", minutes: 135)])) == "2 ITEMS · 3H 15M")
            #expect(ReceiptFormat.spikeTitle(ReceiptTotals([line("a")])) == "1 ITEM")
            #expect(ReceiptFormat.spikeTitle(ReceiptTotals([line("a", cents: 500)])).hasPrefix("1 ITEM · "))
            #expect(ReceiptFormat.amount(line("x", minutes: 90)) == "1H 30M")
            #expect(ReceiptFormat.amount(line("x", minutes: 30, cents: 250)).hasPrefix("30M "))
        }

        @Test func testTypedTimesAreRead() {
            #expect(ReceiptFormat.minutes(from: "45") == 45)
            #expect(ReceiptFormat.minutes(from: "45m") == 45)
            #expect(ReceiptFormat.minutes(from: "1h") == 60)
            #expect(ReceiptFormat.minutes(from: "1h 30m") == 90)
            #expect(ReceiptFormat.minutes(from: "1H30") == 90)
            #expect(ReceiptFormat.minutes(from: "1:30") == 90)
            #expect(ReceiptFormat.minutes(from: "") == nil)
            #expect(ReceiptFormat.minutes(from: "abc") == nil)
            #expect(ReceiptFormat.minutes(from: "0") == nil)
            #expect(ReceiptFormat.minutes(from: "25h") == nil, "more than a day")
            #expect(ReceiptFormat.minutes(from: "1:75") == nil)
            #expect(ReceiptFormat.minutes(from: "h") == nil)
        }

        @Test func testTypedAmountsAreRead() {
            #expect(ReceiptFormat.cents(from: "$8") == 800)
            #expect(ReceiptFormat.cents(from: "8.50") == 850)
            #expect(ReceiptFormat.cents(from: "₱1,200") == 120_000)
            #expect(ReceiptFormat.cents(from: "0.1") == 10)
            #expect(ReceiptFormat.cents(from: "") == nil)
            #expect(ReceiptFormat.cents(from: "free") == nil)
            #expect(ReceiptFormat.cents(from: "1.2.3") == nil)
        }

        @Test func testEveryReceiptHasItsOwnBarcode() {
            let a = ReceiptFormat.bars(5)
            #expect(a == ReceiptFormat.bars(5), "the same receipt prints the same barcode")
            #expect(a != ReceiptFormat.bars(6))
            #expect(a.count == 46)
            #expect(a.allSatisfy { (1...3).contains($0) })
        }

        // MARK: Settings and your data

        @Test func testThePrinterStartsOnAndOldSettingsKeepIt() throws {
            #expect(Config().deskPrinter)
            let old = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
            #expect(old.deskPrinter, "settings saved before the printer existed keep it on")
            let off = try JSONDecoder().decode(Config.self, from: Data(#"{"deskPrinter":false}"#.utf8))
            #expect(!off.deskPrinter)
        }

        @Test func testReceiptsAreYourDataFile() {
            #expect(Storage.dataFiles.contains("receipt.json"), "moves with your data between this Mac and iCloud")
        }

        // MARK: The store

        /// What the notification observers heard (a class, so the observers can set it).
        final class Heard: @unchecked Sendable {
            var finished = false
            var unfinished = false
        }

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
        @Test func testTheStoreLogsPrintsAndSaves() throws {
            try withTempFolder {
                let store = ReceiptStore()
                #expect(!store.log("   "), "nothing to print")
                #expect(store.log("  workout  ", minutes: 60, cents: 0))
                #expect(store.book.current.first?.text == "workout")
                #expect(store.book.current.first?.cents == nil, "no amount is no amount")
                #expect(store.feeds == 1)
                #expect(store.log(String(repeating: "x", count: 80)))
                #expect(store.book.current.last?.text.count == 40, "a line fits on the paper")
                store.printReceipt()
                #expect(store.book.finished)
                #expect(!store.log("too late"), "after PRINT, rip it off first")
                #expect(ReceiptStore().book == store.book, "saved in your data folder")
                let r = try #require(store.tear(left: 5, top: 6))
                #expect(r.lines.count == 2)
                store.move(r.id, left: 7, top: 8)
                #expect(ReceiptStore().book.loose.first?.left == 7)
                store.throwAway(r.id)
                #expect(ReceiptStore().book.loose.isEmpty)
            }
        }

        @MainActor
        @Test func testFinishedTasksPrintOnceAndComeOffWhenUndone() throws {
            try withTempFolder {
                let store = ReceiptStore()
                store.taskFinished(key: "essay", title: "Essay draft", minutes: 25)
                store.taskFinished(key: "essay", title: "Essay draft", minutes: 25)
                #expect(store.book.current.count == 1, "the same task prints once")
                #expect(store.book.current.first?.taskKey == "essay")
                #expect(store.book.current.first?.minutes == 25)
                #expect(store.feeds == 1)
                store.taskUnfinished(key: "essay")
                #expect(store.book.current.isEmpty)
                store.taskFinished(key: "quiz", title: "Quiz", minutes: 0)
                #expect(store.book.current.first?.minutes == nil, "no focus time, no time on the line")
            }
        }

        @MainActor
        @Test func testNothingPrintsWithThePrinterPutAway() throws {
            try withTempFolder {
                let config = ConfigStore(demo: true, initial: { var c = Config(); c.deskPrinter = false; return c }())
                let before = AppModel.shared.store
                AppModel.shared.store = config
                defer { AppModel.shared.store = before }
                let store = ReceiptStore()
                store.taskFinished(key: "essay", title: "Essay", minutes: 10)
                #expect(store.book.current.isEmpty)
                config.config.deskPrinter = true
                store.taskFinished(key: "essay", title: "Essay", minutes: 10)
                #expect(store.book.current.count == 1)
            }
        }

        @MainActor
        @Test func testDoneTasksReachTheReceipt() throws {
            try withTempFolder {
                let done = CompletionStore(demo: true)
                let g = DeadlineGroup(entries: [SourceEntry(id: "print-me", source: .manual, title: "Lab report", start: Date().addingTimeInterval(3600))])
                // Done and Undo tell the receipt straight away, on the same thread.
                let heard = Heard()
                let center = NotificationCenter.default
                let a = center.addObserver(forName: .listyTaskFinished, object: nil, queue: nil) { note in
                    if note.userInfo?["key"] as? String == "print-me" && note.userInfo?["title"] as? String == "Lab report" {
                        heard.finished = true
                    }
                }
                let b = center.addObserver(forName: .listyTaskUnfinished, object: nil, queue: nil) { note in
                    if note.userInfo?["key"] as? String == "print-me" { heard.unfinished = true }
                }
                defer {
                    center.removeObserver(a)
                    center.removeObserver(b)
                }
                done.toggle(g, cal: Calendar(identifier: .gregorian))
                #expect(heard.finished, "Done tells the receipt")
                done.undo("print-me")
                #expect(heard.unfinished, "Undo takes it back")
            }
        }

        @MainActor
        @Test func testASpikedReceiptJoinsTheDoneTickets() throws {
            try withTempFolder {
                let done = CompletionStore(demo: true)
                let before = AppModel.shared.completions
                AppModel.shared.completions = done
                defer { AppModel.shared.completions = before }
                let store = ReceiptStore()
                store.log("workout", minutes: 60)
                store.log("coffee", cents: 14_500)
                let r = try #require(store.tear(left: nil, top: nil))
                store.spike(r.id)
                #expect(store.book.loose.isEmpty)
                #expect(done.spike.last?.id == r.id)
                #expect(done.spike.last?.kind == "Receipt")
                #expect(done.spike.last?.title == "2 ITEMS · 1H", "short enough for the slip on the spike")
                store.spike(r.id)
                #expect(done.spike.filter { $0.id == r.id }.count == 1, "spiked once")
            }
        }
    }
}

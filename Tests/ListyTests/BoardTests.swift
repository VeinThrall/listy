import XCTest
@testable import Listy

/// The sticky board on Today and the order spike on the Tasks page.
final class BoardTests: XCTestCase {
    let board = CGSize(width: 900, height: 300)

    // MARK: Note text

    func testFirstLineIsTheTitle() {
        let w = BoardText.words("  Email Ms. Reyes\nAsk about the quiz\nand the deadline \n")
        XCTAssertEqual(w.title, "Email Ms. Reyes")
        XCTAssertEqual(w.note, "Ask about the quiz\nand the deadline")
        XCTAssertNil(BoardText.words("Buy index cards").note)
        XCTAssertEqual(BoardText.words("   \n  ").title, "")
    }

    func testTextRoundTrip() {
        let text = BoardText.join(title: "Print waiver", note: "For NSTP")
        XCTAssertEqual(text, "Print waiver\nFor NSTP")
        let back = BoardText.words(text)
        XCTAssertEqual(back.title, "Print waiver")
        XCTAssertEqual(back.note, "For NSTP")
        XCTAssertEqual(BoardText.join(title: "Only a title", note: "  "), "Only a title")
    }

    // MARK: Placing notes

    func testNewNotesFindFreeSpots() {
        var taken: [BoardSpot] = []
        for i in 0..<10 {
            let s = BoardLayout.free(among: taken, seed: i)
            XCTAssertFalse(taken.contains { abs($0.x - s.x) < 0.01 && abs($0.y - s.y) < 0.01 }, "spot \(i) is new")
            XCTAssertTrue((0...1).contains(s.x) && (0...1).contains(s.y))
            XCTAssertTrue(BoardLayout.papers.contains(s.paper))
            taken.append(s)
        }
        // A full board still gives a spot on the board.
        let extra = BoardLayout.free(among: taken, seed: 10)
        XCTAssertTrue((0...1).contains(extra.x))
    }

    func testNotesStayOnTheBoard() {
        let size = BoardLayout.note
        for (x, y) in [(-1.0, -1.0), (0.0, 0.0), (2.0, 5.0), (0.5, 0.5), (1.0, 1.0)] {
            let c = BoardLayout.center(BoardSpot(x: x, y: y, paper: 0, tilt: 0), in: board)
            XCTAssertGreaterThanOrEqual(c.x - size.width / 2, 0)
            XCTAssertLessThanOrEqual(c.x + size.width / 2, board.width)
            XCTAssertGreaterThanOrEqual(c.y - size.height / 2, 0)
            XCTAssertLessThanOrEqual(c.y + size.height / 2, board.height)
        }
    }

    func testDroppedNoteSticksWhereItIsLetGo() {
        let old = BoardSpot(x: 0.2, y: 0.5, paper: 0xFFF1B8, tilt: -2)
        let moved = BoardLayout.spot(old, droppedAt: CGPoint(x: 450, y: 150), in: board)
        XCTAssertEqual(moved.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(moved.y, 0.5, accuracy: 0.0001)
        XCTAssertEqual(moved.paper, old.paper, "keeps its color")
        XCTAssertEqual(moved.tilt, old.tilt, "keeps its lean")
        // Dropped past the edge: it stays on the board.
        let out = BoardLayout.spot(old, droppedAt: CGPoint(x: 5000, y: -400), in: board)
        let c = BoardLayout.center(out, in: board)
        XCTAssertLessThanOrEqual(c.x + BoardLayout.note.width / 2, board.width + 0.001)
        XCTAssertGreaterThanOrEqual(c.y - BoardLayout.note.height / 2, -0.001)
    }

    // MARK: Saved files

    func testTasksFromBeforeTheBoardStillLoad() throws {
        let old = Data("""
        [{"id":"manual:1","title":"Read chapter 5","kind":"Assignment","due":"2026-12-18T15:59:00Z","allDay":false}]
        """.utf8)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let tasks = try dec.decode([ManualTask].self, from: old)
        XCTAssertEqual(tasks.first?.title, "Read chapter 5")
        XCTAssertNil(tasks.first?.board)
    }

    func testBoardNoteRoundTrip() throws {
        var t = ManualTask(due: Date(timeIntervalSince1970: 1_800_000_000))
        t.title = "Buy index cards"
        t.noDueDate = true
        t.board = BoardSpot(x: 0.3, y: 0.7, paper: 0xDCE8F7, tilt: 1.8)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(ManualTask.self, from: enc.encode(t))
        XCTAssertEqual(back, t)
        // A board note is a normal task: it's on the rail, in the No due date lane.
        let e = back.entries(stations: Stations.list(Config()), until: Date(), cal: Calendar(identifier: .gregorian))
        XCTAssertEqual(e.count, 1)
        XCTAssertTrue(e[0].undated)
        XCTAssertEqual(e[0].title, "Buy index cards")
    }

    func testTicketFilesFromBeforeTheSpikeStillLoad() throws {
        let old = Data("{\"steps\":{},\"held\":{},\"voided\":{}}".utf8)
        let x = try JSONDecoder().decode(TicketExtras.self, from: old)
        XCTAssertTrue(x.spike.isEmpty)
        XCTAssertEqual(x.burned, 0)
        XCTAssertTrue(x.notes.isEmpty)
    }

    // MARK: Look and the desktop

    func testNoteLookSettings() throws {
        let fresh = Config()
        XCTAssertEqual(fresh.taskNoteLook, .sticky, "sticky notes to start with")
        XCTAssertTrue(fresh.taskNotesOnDesktop)
        // Settings saved before this version still load, with the defaults.
        let old = try JSONDecoder().decode(Config.self, from: Data("{\"notesOnDesktop\":false}".utf8))
        XCTAssertEqual(old.taskNoteLook, .sticky)
        XCTAssertFalse(old.notesOnDesktop)
        var c = Config()
        c.taskNoteLook = .ticket
        c.taskNotesOnDesktop = false
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.taskNoteLook, .ticket)
        XCTAssertFalse(back.taskNotesOnDesktop)
        XCTAssertEqual(TaskNoteLook.allCases.map(\.rawValue), ["sticky", "ticket"])
        let odd = try JSONDecoder().decode(Config.self, from: Data("{\"taskNoteLook\":\"poster\"}".utf8))
        XCTAssertEqual(odd.taskNoteLook, .sticky, "an unknown look falls back to sticky notes")
    }

    func testDesktopSpotIsSaved() throws {
        var t = ManualTask(due: Date(timeIntervalSince1970: 1_800_000_000))
        t.title = "Print waiver"
        t.board = BoardSpot(x: 0.1, y: 0.3, paper: 0xFFF1B8, tilt: -2.4)
        t.desk = DeskSpot(x: 312, y: 640)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(ManualTask.self, from: enc.encode(t))
        XCTAssertEqual(back.desk, DeskSpot(x: 312, y: 640))
        XCTAssertEqual(back, t)
    }

    @MainActor
    func testBurnedTicketsAreDoneButNotOnTheSpike() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("listy-burn-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let before = Storage.demoFolder
        Storage.demoFolder = dir
        defer {
            Storage.demoFolder = before
            try? fm.removeItem(at: dir)
        }
        let store = CompletionStore(demo: true)
        let g = DeadlineGroup(entries: [SourceEntry(id: "burn-me", source: .manual, title: "Order ticket", start: Date())])
        store.toggle(g, cal: Calendar(identifier: .gregorian), spike: false)
        XCTAssertTrue(store.isDone(g))
        XCTAssertTrue(store.spike.isEmpty, "a burned ticket doesn't go on the spike")
        XCTAssertEqual(CompletionStore(demo: true).isDone(key: "burn-me"), true, "saved")
        store.undo("burn-me")
        XCTAssertFalse(store.isDone(g))
    }

    // MARK: The spike

    @MainActor
    func testDoneTicketsGoOnTheSpikeAndBurnAtSeven() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("listy-spike-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let before = Storage.demoFolder
        Storage.demoFolder = dir
        defer {
            Storage.demoFolder = before
            try? fm.removeItem(at: dir)
        }
        let cal = Calendar(identifier: .gregorian)
        let store = CompletionStore(demo: true)
        let groups = (0..<7).map { i in
            DeadlineGroup(entries: [SourceEntry(id: "t\(i)", source: .manual, title: "Task \(i)", start: Date().addingTimeInterval(3600))])
        }
        XCTAssertEqual(CompletionStore.spikeHolds, 7)
        for g in groups.prefix(6) { store.toggle(g, cal: cal) }
        XCTAssertEqual(store.spike.map(\.id), (0..<6).map { "t\($0)" }, "oldest at the bottom")
        XCTAssertFalse(store.spikeIsFull)

        // Undo takes the ticket back off the spike.
        store.undo("t5")
        XCTAssertEqual(store.spike.count, 5)
        store.toggle(groups[5], cal: cal)
        store.toggle(groups[6], cal: cal)
        XCTAssertTrue(store.spikeIsFull)
        XCTAssertTrue(store.spike.allSatisfy { (-9...9).contains($0.angle) })

        // A note on a ticket stays with it.
        store.setNote(groups[0], "  Bring the printed copy ")
        XCTAssertEqual(store.note(groups[0]), "Bring the printed copy")
        store.setNote(groups[0], "   ")
        XCTAssertNil(store.note(groups[0]))

        // The lighter burns the slips, but the tasks stay done.
        store.burnSpike()
        XCTAssertTrue(store.spike.isEmpty)
        XCTAssertTrue(groups.allSatisfy { store.isDone($0) })
        XCTAssertTrue(store.isDone(key: "t3"))

        // Saved: a fresh store reads the same state back.
        let again = CompletionStore(demo: true)
        XCTAssertTrue(again.spike.isEmpty)
        XCTAssertTrue(again.isDone(key: "t6"))
    }
}

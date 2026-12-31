import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The sticky board on Today, whose notes burn when they're done, and the spike done tickets go on.
    @MainActor
    struct BoardTests {
        let board = CGSize(width: 900, height: 300)

        // MARK: Note text

        @Test func testFirstLineIsTheTitle() {
            let w = BoardText.words("  Email Ms. Reyes\nAsk about the quiz\nand the deadline \n")
            #expect(w.title == "Email Ms. Reyes")
            #expect(w.note == "Ask about the quiz\nand the deadline")
            #expect(BoardText.words("Buy index cards").note == nil)
            #expect(BoardText.words("   \n  ").title == "")
        }

        @Test func testTextRoundTrip() {
            let text = BoardText.join(title: "Print waiver", note: "For NSTP")
            #expect(text == "Print waiver\nFor NSTP")
            let back = BoardText.words(text)
            #expect(back.title == "Print waiver")
            #expect(back.note == "For NSTP")
            #expect(BoardText.join(title: "Only a title", note: "  ") == "Only a title")
        }

        // MARK: Placing notes

        @Test func testNewNotesFindFreeSpots() {
            var taken: [BoardSpot] = []
            for i in 0..<10 {
                let s = BoardLayout.free(among: taken, seed: i)
                #expect(!(taken.contains { abs($0.x - s.x) < 0.01 && abs($0.y - s.y) < 0.01 }), "spot \(i) is new")
                #expect((0...1).contains(s.x) && (0...1).contains(s.y))
                #expect(BoardLayout.papers.contains(s.paper))
                taken.append(s)
            }
            // A full board still gives a spot on the board.
            let extra = BoardLayout.free(among: taken, seed: 10)
            #expect((0...1).contains(extra.x))
        }

        @Test func testNotesStayOnTheBoard() {
            let size = BoardLayout.note
            for (x, y) in [(-1.0, -1.0), (0.0, 0.0), (2.0, 5.0), (0.5, 0.5), (1.0, 1.0)] {
                let c = BoardLayout.center(BoardSpot(x: x, y: y, paper: 0, tilt: 0), in: board)
                #expect(c.x - size.width / 2 >= 0)
                #expect(c.x + size.width / 2 <= board.width)
                #expect(c.y - size.height / 2 >= 0)
                #expect(c.y + size.height / 2 <= board.height)
            }
        }

        @Test func testDroppedNoteSticksWhereItIsLetGo() {
            let old = BoardSpot(x: 0.2, y: 0.5, paper: 0xFFF1B8, tilt: -2)
            let moved = BoardLayout.spot(old, droppedAt: CGPoint(x: 450, y: 150), in: board)
            #expect(abs((moved.x) - (0.5)) <= 0.0001)
            #expect(abs((moved.y) - (0.5)) <= 0.0001)
            #expect(moved.paper == old.paper, "keeps its color")
            #expect(moved.tilt == old.tilt, "keeps its lean")
            // Dropped past the edge: it stays on the board.
            let out = BoardLayout.spot(old, droppedAt: CGPoint(x: 5000, y: -400), in: board)
            let c = BoardLayout.center(out, in: board)
            #expect(c.x + BoardLayout.note.width / 2 <= board.width + 0.001)
            #expect(c.y - BoardLayout.note.height / 2 >= -0.001)
        }

        // MARK: Saved files

        @Test func testTasksFromBeforeTheBoardStillLoad() throws {
            let old = Data("""
            [{"id":"manual:1","title":"Read chapter 5","kind":"Assignment","due":"2026-12-18T15:59:00Z","allDay":false}]
            """.utf8)
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let tasks = try dec.decode([ManualTask].self, from: old)
            #expect(tasks.first?.title == "Read chapter 5")
            #expect(tasks.first?.board == nil)
        }

        @Test func testBoardNoteRoundTrip() throws {
            var t = ManualTask(due: Date(timeIntervalSince1970: 1_800_000_000))
            t.title = "Buy index cards"
            t.noDueDate = true
            t.board = BoardSpot(x: 0.3, y: 0.7, paper: 0xDCE8F7, tilt: 1.8)
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let back = try dec.decode(ManualTask.self, from: enc.encode(t))
            #expect(back == t)
            // A board note is a normal task: it's on the rail, in the No due date lane.
            let e = back.entries(stations: Stations.list(Config()), until: Date(), cal: Calendar(identifier: .gregorian))
            #expect(e.count == 1)
            #expect(e[0].undated)
            #expect(e[0].title == "Buy index cards")
        }

        @Test func testTicketFilesFromBeforeTheSpikeStillLoad() throws {
            let old = Data("{\"steps\":{},\"held\":{},\"voided\":{}}".utf8)
            let x = try JSONDecoder().decode(TicketExtras.self, from: old)
            #expect(x.spike.isEmpty)
            #expect(x.burned == 0)
            #expect(x.notes.isEmpty)
        }

        // MARK: Look and the desktop

        @Test func testNoteLookSettings() throws {
            let fresh = Config()
            #expect(fresh.taskNotesOnDesktop)
            // Settings saved before this version still load, with the defaults.
            let old = try JSONDecoder().decode(Config.self, from: Data("{\"notesOnDesktop\":false}".utf8))
            #expect(!old.notesOnDesktop)
            var c = Config()
            c.taskNotesOnDesktop = false
            let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
            #expect(!back.taskNotesOnDesktop)
            // And with a setting there no longer is (the "ticket" look for notes).
            let gone = try JSONDecoder().decode(Config.self, from: Data("{\"taskNoteLook\":\"ticket\",\"notesOnDesktop\":false}".utf8))
            #expect(!gone.notesOnDesktop)
        }

        @Test func testDesktopSpotIsSaved() throws {
            var t = ManualTask(due: Date(timeIntervalSince1970: 1_800_000_000))
            t.title = "Print waiver"
            t.board = BoardSpot(x: 0.1, y: 0.3, paper: 0xFFF1B8, tilt: -2.4)
            t.desk = DeskSpot(x: 312, y: 640)
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let back = try dec.decode(ManualTask.self, from: enc.encode(t))
            #expect(back.desk == DeskSpot(x: 312, y: 640))
            #expect(back == t)
        }

        /// Runs with a data folder of its own, thrown away afterwards.
        func withFolder(_ body: () throws -> Void) throws {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("listy-board-\(UUID().uuidString)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? fm.removeItem(at: dir)
            }
            try body()
        }

        @Test func testABurnedNoteIsDoneButNotOnTheSpike() throws {
            try withFolder {
                let store = CompletionStore(demo: true)
                let g = DeadlineGroup(entries: [SourceEntry(id: "burn-me", source: .manual, title: "Sticky note", start: Date())])
                store.toggle(g, cal: Calendar(identifier: .gregorian), spike: false)
                #expect(store.isDone(g))
                #expect(store.spike.isEmpty, "a burned note leaves nothing for the spike")
                #expect(store.extras.burned == 1)
                #expect(CompletionStore(demo: true).isDone(key: "burn-me"), "saved")
                store.undo("burn-me")
                #expect(!store.isDone(g))
            }
        }

        /// Done, the two ways there are: a sticky note burns, and a ticket goes on the rail's spike.
        @Test func testNotesBurnAndTicketsGoOnTheSpike() throws {
            try withFolder {
                var c = Config()
                c.soundEffects = false
                let settings = ConfigStore(demo: true, initial: c)
                defer { Sounds.enabled = true }
                let engine = SyncEngine(config: settings, google: GoogleAuth(config: settings), apple: AppleCalendarService(),
                                        school: SchoolCalendar(store: settings, demo: true), demo: true)
                let done = CompletionStore(demo: true)
                var note = ManualTask(due: Date().addingTimeInterval(86_400))
                note.title = "Buy index cards"
                note.board = BoardSpot(x: 0.3, y: 0.3, paper: BoardLayout.papers[0], tilt: 1)
                var ticket = ManualTask(due: Date().addingTimeInterval(2 * 86_400))
                ticket.title = "Case study"
                engine.loadDemoBoard([note, ticket])
                @MainActor func onTheBoard() -> [String] { TaskNotes.open(engine: engine, completions: done).map { $0.id } }
                #expect(onTheBoard() == [note.id])

                let key = TaskNotes.finish(note, engine: engine, completions: done, store: settings)
                #expect(key == note.id)
                #expect(done.isDone(key: key))
                #expect(done.spike.isEmpty)
                #expect(onTheBoard().isEmpty)

                let hanging = engine.groups.first { $0.title == "Case study" }
                let g = try #require(hanging)
                done.toggle(g, cal: settings.calendar)
                let slips = done.spike.map { $0.title }
                #expect(slips == ["Case study"])

                // Undo brings the note back, and leaves the spike alone.
                done.undo(key)
                #expect(onTheBoard() == [note.id])
                #expect(done.spike.count == 1)
            }
        }

        /// Done on a new note with no words on it doesn't leave an empty task behind.
        @Test func testANoteNobodyWroteOnIsBlank() {
            var t = ManualTask(due: Date())
            t.title = "New note"
            #expect(TaskNotes.isBlank(t))
            t.note = "Bring the printed copy"
            #expect(!TaskNotes.isBlank(t))
            t.note = nil
            t.title = "Print waiver"
            #expect(!TaskNotes.isBlank(t))
        }

        // MARK: The focus timer

        /// Paused, and on to another ticket: each keeps the minutes spent on it.
        @Test func testMinutesStayWithTheirTicket() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                let timer = CookTimer(minutes: 50)
                timer.completions = done
                var clock = Date(timeIntervalSince1970: 1_800_000_000)
                timer.now = { clock }
                timer.begin(key: "a", title: "Case study")
                clock.addTimeInterval(20 * 60)
                timer.pause()
                timer.pick(key: "b", title: "Quiz")
                #expect(done.cookedMinutes("a") == 20)
                #expect(timer.left == 30 * 60, "the time that's left goes on")
                timer.start()
                clock.addTimeInterval(10 * 60)
                timer.stop()
                #expect(done.cookedMinutes("a") == 20)
                #expect(done.cookedMinutes("b") == 10)
            }
        }

        /// However a task is finished, the timer on it stops first, so its minutes are on the receipt.
        @Test func testFinishingATaskStopsItsTimer() throws {
            final class Heard: @unchecked Sendable { var minutes: Int? }
            try withFolder {
                let done = CompletionStore(demo: true)
                let timer = CookTimer(minutes: 50)
                timer.completions = done
                var clock = Date(timeIntervalSince1970: 1_800_000_000)
                timer.now = { clock }
                let a = DeadlineGroup(entries: [SourceEntry(id: "manual:a", source: .manual, title: "Case study", start: clock)])
                let b = DeadlineGroup(entries: [SourceEntry(id: "manual:b", source: .manual, title: "Quiz", start: clock)])
                timer.begin(key: a.taskKey, title: a.title)
                clock.addTimeInterval(25 * 60)
                let heard = Heard()
                let watch = NotificationCenter.default.addObserver(forName: .listyTaskFinished, object: nil, queue: nil) {
                    if $0.userInfo?["key"] as? String == "manual:a" { heard.minutes = $0.userInfo?["minutes"] as? Int }
                }
                defer { NotificationCenter.default.removeObserver(watch) }
                done.toggle(b, cal: Calendar(identifier: .gregorian), spike: false)
                #expect(timer.running, "another task's")
                done.toggle(a, cal: Calendar(identifier: .gregorian), spike: false)
                #expect(!timer.running)
                #expect(done.cookedMinutes("manual:a") == 25)
                #expect(heard.minutes == 25)
                // Taking it back starts nothing.
                done.toggle(a, cal: Calendar(identifier: .gregorian), spike: false)
                #expect(!timer.running)
            }
        }

        /// Started on nothing in particular: the ticket you pick while it's paused is what you were on, so it gets it all.
        @Test func testATimerOnNothingGoesToTheTicketYouPick() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                let timer = CookTimer(minutes: 50)
                timer.completions = done
                var clock = Date(timeIntervalSince1970: 1_800_000_000)
                timer.now = { clock }
                timer.begin(key: nil, title: nil)
                clock.addTimeInterval(10 * 60)
                timer.pause()
                timer.pick(key: "a", title: "Case study")
                #expect(timer.left == 40 * 60)
                timer.start()
                clock.addTimeInterval(15 * 60)
                timer.stop()
                #expect(done.cookedMinutes("a") == 25)
                #expect(done.extras.cooked.count == 1, "none of it counted twice")
            }
        }

        /// The timer's note has one button, so when the time is up that starts another round. (It did nothing then.)
        @Test func testStartAfterTheTimeIsUpIsAnotherRound() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                let timer = CookTimer(minutes: 25)
                timer.completions = done
                var clock = Date(timeIntervalSince1970: 1_800_000_000)
                timer.now = { clock }
                timer.begin(key: "a", title: "Case study")
                clock.addTimeInterval(25 * 60)
                timer.pause()
                #expect(timer.finished)
                #expect(timer.left == 0)
                timer.start()
                #expect(timer.running)
                #expect(!timer.finished)
                #expect(timer.left == 25 * 60)
                #expect(timer.ticketTitle == "Case study", "still on the same task")
                clock.addTimeInterval(10 * 60)
                timer.stop()
                #expect(done.cookedMinutes("a") == 35)
            }
        }

        // MARK: The spike

        @Test func testDoneTicketsGoOnTheSpikeAndBurnAtSeven() throws {
            try withFolder { fillTheSpike() }
        }

        func fillTheSpike() {
            let cal = Calendar(identifier: .gregorian)
            let store = CompletionStore(demo: true)
            let groups = (0..<7).map { i in
                DeadlineGroup(entries: [SourceEntry(id: "t\(i)", source: .manual, title: "Task \(i)", start: Date().addingTimeInterval(3600))])
            }
            #expect(CompletionStore.spikeHolds == 7)
            for g in groups.prefix(6) { store.toggle(g, cal: cal) }
            #expect(store.spike.map(\.id) == (0..<6).map { "t\($0)" }, "oldest at the bottom")
            #expect(store.spike.count < CompletionStore.spikeHolds)

            // Undo takes the ticket back off the spike.
            store.undo("t5")
            #expect(store.spike.count == 5)
            store.toggle(groups[5], cal: cal)
            store.toggle(groups[6], cal: cal)
            #expect(store.spike.count == CompletionStore.spikeHolds)
            #expect(store.spike.allSatisfy { (-9...9).contains($0.angle) })

            // A note on a ticket stays with it.
            store.setNote(groups[0], "  Bring the printed copy ")
            #expect(store.note(groups[0]) == "Bring the printed copy")
            store.setNote(groups[0], "   ")
            #expect(store.note(groups[0]) == nil)

            // The lighter burns the slips, but the tasks stay done.
            store.burnSpike()
            #expect(store.spike.isEmpty)
            #expect(groups.allSatisfy { store.isDone($0) })
            #expect(store.isDone(key: "t3"))

            // Saved: a fresh store reads the same state back.
            let again = CompletionStore(demo: true)
            #expect(again.spike.isEmpty)
            #expect(again.isDone(key: "t6"))
        }
    }
}

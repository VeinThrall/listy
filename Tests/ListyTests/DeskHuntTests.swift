import AppKit
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Paper on the desktop, with the real views and windows: what's burning, what's waiting for its screen, places that must
    /// not be forgotten, and windows that must go once they're closed.
    @MainActor
    struct DeskHuntTests {
        final class Told: ObservableObject {
            @Published var minute = 0
            @Published var picked = 0
        }

        /// Paper that says the time, with a menu that has another one in it.
        struct Paper: View {
            @ObservedObject var told: Told
            var body: some View {
                Color.orange
                    .overlay(Text("\(told.minute)"))
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Minute \(told.minute)") {}
                        Menu("Inside") { ForEach(0..<4) { i in Button("Item \(i)") { told.picked = i } } }
                    }
            }
        }

        /// A minute goes by with the printer's menu open: the menu inside it closed under the pointer, and a click went to what was
        /// behind it.
        @Test func testAnOpenMenuStaysAsItIsWhenThePaperIsDrawnAgain() async throws {
            _ = NSApplication.shared
            let told = Told(), host = DeskHosting(rootView: Paper(told: told))
            let p = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 200, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            p.contentView = host
            p.orderFrontRegardless()
            defer { p.close() }
            try await Task.sleep(nanoseconds: 300_000_000)
            let click = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 100, y: 100), modifierFlags: [], timestamp: 0,
                                                        windowNumber: p.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            let menu = try #require(host.menu(for: click))
            let inside = try #require(menu.items.first { $0.title == "Inside" }?.submenu)
            for _ in 0..<3 {
                told.minute += 1
                try await Task.sleep(nanoseconds: 120_000_000)
            }
            #expect(menu.items.first?.title == "Minute 0")
            #expect(menu.items.first { $0.title == "Inside" }?.submenu === inside)
            let item = try #require(inside.items.firstIndex { $0.title == "Item 2" })
            inside.performActionForItem(at: item)
            try await Task.sleep(nanoseconds: 120_000_000)
            #expect(told.picked == 2, "and what you pick in it is done")
        }

        /// Everything the desktop's paper needs, with sample tasks, in a folder that's thrown away.
        @MainActor
        final class Desk {
            let store: ConfigStore
            let engine: SyncEngine
            let done: CompletionStore
            let kitchen: Kitchen
            let receipts: ReceiptStore
            let cook = CookTimer()
            private let folder: URL
            private let before: URL?
            private let places = UserDefaults.standard.data(forKey: "deskPlaces")

            init(_ choice: DeskChoice = .notes, style: NotesStyle = .each, printer: Bool = false, tasks: [ManualTask] = []) throws {
                _ = NSApplication.shared
                folder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-desk-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                before = Storage.demoFolder
                Storage.demoFolder = folder
                DeskPlaces.shared.forget()
                var c = Config()
                c.soundEffects = false
                c.deskChoice = choice
                c.deskPrinter = printer
                c.notesStyle = style
                store = ConfigStore(demo: true, initial: c)
                engine = SyncEngine(config: store, apple: AppleCalendarService(), demo: true)
                done = CompletionStore(demo: true)
                if !tasks.isEmpty { engine.loadDemoBoard(tasks) }
                kitchen = Kitchen(engine: engine, completions: done, store: store)
                receipts = ReceiptStore()
            }

            /// Puts everything back as it was.
            func clear() {
                DeskUndo.shared.close()
                DeskPlaces.shared.forget()
                if let places { UserDefaults.standard.set(places, forKey: "deskPlaces") }
                Storage.demoFolder = before
                Sounds.enabled = true
                try? FileManager.default.removeItem(at: folder)
            }

            func wrap(_ view: AnyView) -> AnyView {
                AnyView(view.environmentObject(store).environmentObject(engine).environmentObject(done)
                    .environmentObject(kitchen).environmentObject(receipts).environmentObject(cook))
            }

            var windows: DeskWindows { DeskWindows(engine: engine, completions: done, store: store, kitchen: kitchen) { [self] in wrap($0) } }

            /// A view in a window of its own.
            func show<V: View>(size: NSSize, _ view: (Listy.WindowRef) -> V) -> (panel: NotePanel, ref: Listy.WindowRef) {
                let p = NotePanel(contentRect: NSRect(origin: NSPoint(x: 120, y: 120), size: size), styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
                p.isReleasedWhenClosed = false
                let ref = WindowRef()
                ref.window = p
                p.handle = ref
                p.contentView = DeskHosting(rootView: wrap(AnyView(view(ref))))
                p.orderFrontRegardless()
                return (p, ref)
            }
        }

        func task(_ title: String, days: Double = 1) -> ManualTask {
            var t = ManualTask(due: Date().addingTimeInterval(days * 86_400))
            t.title = title
            return t
        }

        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

        func soon(_ seconds: Double = 12, _ done: () -> Bool) async -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if done() { return true }
                await wait(0.03)
            }
            return done()
        }

        func slips(_ n: Int) -> [SpikeSlip] {
            (0..<n).map { SpikeSlip(id: "old\($0)", title: "Old \($0)", course: nil, kind: "To-do", at: Date(), angle: 0) }
        }

        // MARK: Names

        /// What marks a control's place can take a moment to get there on a busy Mac. Its name comes all the same.
        @Test func testANameWaitsForItsPlace() async throws {
            let window = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let control = NSView(frame: NSRect(x: 80, y: 80, width: 40, height: 40))
            window.contentView?.addSubview(control)
            window.orderFrontRegardless()
            defer {
                NameTag.shared.close()
                window.close()
            }
            func names() -> [NSWindow] {
                NSApplication.shared.windows.filter { $0.isVisible && $0.level.rawValue == Int(CGWindowLevelForKey(.helpWindow)) }
            }
            let spot = ScreenSpot()
            NameTag.shared.point(at: spot, words: NameTag.Words(name: "Late"), side: .below, wait: 0)
            await wait(0.4)
            #expect(names().isEmpty, "it has no place yet")
            spot.view = control
            #expect(await soon(2) { names().count == 1 })
            NameTag.shared.leave(spot)
            #expect(names().isEmpty)
        }

        // MARK: The spike

        /// A ticket that's done while the seven before it burn wasn't in the fire: it stays on the spike.
        @Test func testATicketDoneDuringTheFireStaysOnTheSpike() async throws {
            let desk = try Desk()
            defer { desk.clear() }
            desk.done.loadDemoSpike(slips(7))
            let (panel, _) = desk.show(size: NSSize(width: 220, height: 300)) { DeskSpikeView(window: $0) }
            defer {
                panel.orderOut(nil)
                panel.contentView = nil
            }
            // (The lighter comes after 0.7 seconds, and the fire is out 4.1 after that.)
            await wait(2.2)
            #expect(desk.done.spike.count == 7, "they're still burning")
            desk.done.spikeReceipt(id: "late", title: "Late")
            let burnt = await soon { !desk.done.spike.contains { $0.id == "old0" } }
            #expect(burnt)
            #expect(desk.done.spike.map(\.id) == ["late"])
        }

        /// Seven more by the time the fire is out: the lighter comes back for them.
        @Test func testASpikeThatsFullAgainBurnsAgain() async throws {
            let desk = try Desk()
            defer { desk.clear() }
            desk.done.loadDemoSpike(slips(7))
            let (panel, _) = desk.show(size: NSSize(width: 220, height: 300)) { DeskSpikeView(window: $0) }
            defer {
                panel.orderOut(nil)
                panel.contentView = nil
            }
            await wait(2.2)
            for i in 0..<7 { desk.done.spikeReceipt(id: "late\(i)", title: "Late") }
            let empty = await soon(16) { desk.done.spike.isEmpty }
            #expect(empty)
        }

        /// The spike as it stands on the Tasks page.
        private struct PageSpike: View {
            @EnvironmentObject private var completions: CompletionStore
            var body: some View { SpikeView(slips: completions.spike, stripe: { _ in .yellow }, onBurned: { completions.burnSpike($0) }, apart: true) }
        }

        /// There it's in a view of its own, which has to hear of every done ticket. Nothing in that view takes a click.
        @Test func testTheSpikeOnThePageBurnsAsWell() async throws {
            let desk = try Desk(.off)
            defer { desk.clear() }
            desk.done.loadDemoSpike(slips(6))
            let (panel, _) = desk.show(size: SpikeView.size) { _ in PageSpike() }
            defer {
                panel.orderOut(nil)
                panel.contentView = nil
            }
            await wait(1.5)
            #expect(desk.done.spike.count == 6, "it isn't full")
            let own = try #require(panel.contentView.flatMap { Self.apart(in: $0) })
            #expect(own.frame.size == SpikeView.size)
            #expect(own.hitTest(NSPoint(x: SpikeView.rodX, y: SpikeView.baseY - 40)) == nil)
            desk.done.spikeReceipt(id: "seventh", title: "Seventh")
            let empty = await soon { desk.done.spike.isEmpty }
            #expect(empty)
        }

        /// What's in a view of its own somewhere in this one.
        private static func apart(in view: NSView) -> ApartView? {
            (view as? ApartView) ?? view.subviews.lazy.compactMap { apart(in: $0) }.first
        }

        // MARK: Places

        /// Listy opens its paper before your tasks are read. With many places saved, all of the notes' were forgotten then.
        @Test func testPlacesAreKeptUntilYourTasksAreRead() throws {
            let desk = try Desk(.off)
            defer { desk.clear() }
            for i in 0..<160 { DeskPlaces.shared.set("note:t\(i)", DeskSpot(x: Double(i), y: 5)) }
            let windows = desk.windows
            windows.start()
            defer { windows.stop() }
            #expect(DeskPlaces.shared.spot("note:t7") == DeskSpot(x: 7, y: 5))
        }

        /// A task on hold is still yours, and so is its note's place. Places of tasks that are gone do go.
        @Test func testATaskOnHoldKeepsItsPlace() throws {
            let desk = try Desk(.off)
            defer { desk.clear() }
            let e = SourceEntry(id: "held", source: .apple, title: "Held", start: Date().addingTimeInterval(3 * 86_400))
            desk.engine.loadDemo(dated: [e])
            let g = try #require(desk.engine.groups.first)
            desk.done.hold(g, until: Date().addingTimeInterval(86_400))
            desk.kitchen.recompute()
            for i in 0..<160 { DeskPlaces.shared.set("note:gone\(i)", DeskSpot(x: 1, y: 1)) }
            DeskPlaces.shared.set("note:" + g.taskKey, DeskSpot(x: 40, y: 50))
            let windows = desk.windows
            windows.start()
            defer { windows.stop() }
            #expect(DeskPlaces.shared.spot("note:" + g.taskKey) == DeskSpot(x: 40, y: 50))
            #expect(DeskPlaces.shared.spot("note:gone3") == nil)
        }

        /// A note that waits on this screen while its own is unplugged is done, and that's undone: its own place is still the
        /// one on the other screen.
        @Test func testUndoKeepsThePlaceOnTheOtherScreen() async throws {
            let t = task("Essay")
            let desk = try Desk(.notes, tasks: [t])
            defer { desk.clear() }
            let key = try #require((desk.kitchen.open + desk.kitchen.anytime).first?.taskKey)
            let own = DeskSpot(x: 9_000, y: 9_000)
            DeskPlaces.shared.set("note:" + key, own)
            let (panel, _) = desk.show(size: DeskWindows.noteWindow) { DeskNoteView(key: key, window: $0) }
            defer {
                panel.orderOut(nil)
                panel.contentView = nil
                DeskWindows.firstNoteKey = nil
            }
            DeskWindows.firstNoteKey = key
            await wait(0.4)
            NotificationCenter.default.post(name: .listyDemoFinish, object: nil)
            let done = await soon { desk.done.isDone(key: key) }
            #expect(done)
            DeskUndo.shared.undoNow()
            #expect(!desk.done.isDone(key: key))
            #expect(DeskPlaces.shared.spot("note:" + key) == own)
        }

        /// A repeating task goes by another key once its day changes. Its note stays where you put it.
        @Test func testANoteStaysPutWhenItsDayChanges() throws {
            var t = task("Water the plants")
            t.repeatRule = .weekly
            let desk = try Desk(.notes, tasks: [t])
            defer { desk.clear() }
            let app = AppModel.shared
            let was = (app.engine, app.completions, app.store)
            defer { (app.engine, app.completions, app.store) = was }
            (app.engine, app.completions, app.store) = (desk.engine, desk.done, desk.store)
            let g = try #require(desk.kitchen.open.first)
            let place = DeskSpot(x: 321, y: 234)
            DeskPlaces.shared.set("note:" + g.taskKey, place)
            CardState.move(g.taskKey, to: g.start.addingTimeInterval(86_400))
            desk.kitchen.recompute()
            let now = try #require(desk.kitchen.open.first)
            #expect(now.taskKey != g.taskKey)
            #expect(DeskPlaces.shared.spot("note:" + now.taskKey) == place)
        }

        /// The rail waits on this screen while its own is unplugged. Hanging another one under it doesn't make this its place.
        @Test func testHangingARailKeepsThePlaceOnTheOtherScreen() throws {
            let desk = try Desk(.off)
            defer { desk.clear() }
            let places = DeskPlaces.shared
            places.setRail(NSRect(x: 9_000, y: 9_000, width: 700, height: 190), rows: 1)
            #expect(DeskWindows.railIsHome == false)
            places.hung(NSRect(x: 40, y: 10, width: 700, height: 360), rows: 2)
            #expect(places.spot("rail") == DeskSpot(x: 9_000, y: 9_000))
            #expect(places.spot("rail:size") == DeskSpot(x: 700, y: 190))
            #expect(places.railRows == 2)
            // On its own screen, it's saved as it hangs there now.
            let s = DeskWindows.screen
            places.setRail(NSRect(x: s.minX + 20, y: s.minY + 200, width: 700, height: 190), rows: 1)
            #expect(DeskWindows.railIsHome == true)
            places.hung(NSRect(x: s.minX + 20, y: s.minY + 30, width: 700, height: 360), rows: 2)
            #expect(places.spot("rail") == DeskSpot(x: Double(s.minX) + 20, y: Double(s.minY) + 30))
        }

        /// A ticket that comes up by itself (a calendar that's read, an event that moved, a new day) makes no sound. The printer
        /// is heard for one you put there: a new task, or one you take back.
        @Test func testOnlyATicketYouPutThereIsHeard() async throws {
            let desk = try Desk(.rail)
            defer { desk.clear() }
            let windows = desk.windows
            windows.start()
            defer { windows.stop() }
            func printed() -> Bool { Sounds.asked[.printLine] != nil }
            func read(_ id: String, days: Double) {
                var e = SourceEntry(id: id, source: .apple, title: "Essay", start: Date().addingTimeInterval(days * 86_400))
                e.kind = "Assignment"
                desk.engine.loadDemo(dated: [e])
            }
            await wait(0.6)
            Sounds.asked = [:]
            read("essay-1", days: 1)
            await wait(0.8)
            #expect(desk.kitchen.open.count == 1, "it's on the rail")
            #expect(!printed(), "your calendar was read")
            read("essay-2", days: 2)
            await wait(0.8)
            #expect(desk.kitchen.open.first?.id == "essay-2")
            #expect(!printed(), "the event moved")
            desk.engine.saveManual(task("Buy paper"))
            #expect(await soon(3) { printed() }, "a new one of yours")
            await wait(2.2)
            let g = try #require(desk.kitchen.open.first { $0.title == "Buy paper" })
            desk.done.toggle(g, cal: desk.store.calendar)
            await wait(0.6)
            Sounds.asked = [:]
            desk.done.undo(g.taskKey)
            #expect(await soon(3) { printed() }, "one you took back")
        }

        /// The screen was smaller for a while (a game, a projector): the rail is as long as you'd pulled it again after, and
        /// everything that macOS moved meanwhile is back in its place.
        @Test func testASmallerScreenForAWhileChangesNothing() async throws {
            let desk = try Desk(.both, tasks: [task("Buy paper")])
            defer { desk.clear() }
            let screen = DeskWindows.screen
            let rail = NSRect(x: screen.minX + 30, y: screen.minY + 260, width: RailStretch.length(tickets: 3), height: DeskWindows.railHeight)
            DeskPlaces.shared.setRail(rail, rows: 1)
            DeskPlaces.shared.set("spike", DeskSpot(x: Double(screen.minX + 300), y: Double(screen.minY + 200)))
            let windows = desk.windows
            windows.start()
            defer { windows.stop() }
            func panel(_ title: String) -> NotePanel? { NotePanel.all.first { $0.isVisible && $0.title == title } }
            let r = try #require(panel("Listy rail")), s = try #require(panel("Listy spike")), n = try #require(panel("Listy note: Buy paper"))
            let places = [r, s, n].map(\.frame)
            // What a small screen did to them.
            r.setFrame(NSRect(x: r.frame.minX, y: r.frame.minY + 40, width: 400, height: r.frame.height), display: false)
            s.setFrameOrigin(NSPoint(x: s.frame.minX + 200, y: s.frame.minY + 90))
            n.setFrameOrigin(NSPoint(x: n.frame.minX - 150, y: n.frame.minY - 60))
            windows.rescue(changed: true)
            #expect([r, s, n].map(\.frame) == places)
            // Nothing of it was saved on the way, either.
            #expect(DeskPlaces.shared.spot("rail:size")?.x == Double(rail.width))
            // With the screens as they were, paper stays where it is.
            n.setFrameOrigin(NSPoint(x: n.frame.minX - 50, y: n.frame.minY))
            windows.rescue(changed: false)
            #expect(n.frame.minX == places[2].minX - 50)
        }

        // MARK: The receipt

        /// The paper is full and one line waits. A task on the paper is undone, so there's room: the one that waited is next.
        @Test func testAWaitingLineTakesTheFreePlace() {
            func line(_ n: Int) -> ReceiptLine {
                ReceiptLine(id: "task:\(n)", at: Date(timeIntervalSince1970: Double(n)), text: "Task \(n)", taskKey: "\(n)")
            }
            var book = ReceiptBook()
            for n in 1...(ReceiptBook.maxLines + 2) { book.add(line(n)) }
            #expect(book.waiting.count == 2)
            book.remove(taskKey: "3")
            #expect(book.current.count == ReceiptBook.maxLines)
            #expect(book.current.last?.taskKey == "17")
            #expect(book.waiting.map(\.taskKey) == ["18"])
            // Whatever comes next is still after it.
            book.remove(taskKey: "4")
            book.add(line(30))
            #expect(book.current.last?.taskKey == "18")
            #expect(book.waiting.map(\.taskKey) == ["30"])
            // After PRINT nothing goes on it any more.
            book.finish()
            book.remove(taskKey: "5")
            #expect(book.current.count == ReceiptBook.maxLines)
            #expect(book.waiting.map(\.taskKey) == ["30"])
        }

        /// Listy closes while a receipt burns: it's burnt, and not back the next time.
        @Test func testAReceiptThatBurnsAsListyClosesIsGone() async throws {
            let desk = try Desk(printer: true)
            defer { desk.clear() }
            desk.receipts.log("workout", minutes: 60)
            let r = try #require(desk.receipts.tear(left: nil, top: nil))
            let carrier = PaperCarrier(paper: PrinterWindows.paperSize(of: r), room: CGSize(width: 110, height: 66))
            let (panel, _) = desk.show(size: NSSize(width: 480, height: 520)) { _ in LooseReceiptView(receipt: r, carrier: carrier) }
            defer {
                panel.orderOut(nil)
                panel.contentView = nil
            }
            await wait(0.4)
            NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApp)
            #expect(desk.receipts.book.loose.count == 1, "just lying there, it stays")
            NotificationCenter.default.post(name: .listyBurnReceipt, object: nil, userInfo: ["id": r.id])
            await wait(1)
            NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApp)
            #expect(desk.receipts.book.loose.isEmpty)
        }

        // MARK: The list

        /// A list near the bottom of the screen has grown past it since. When you write on it, the line you write on shows.
        @Test func testTheLineYouWriteOnIsOnTheScreen() async throws {
            let desk = try Desk(.notes, style: .list, tasks: (1...9).map { task("Task \($0)", days: Double($0)) })
            defer { desk.clear() }
            let s = DeskWindows.screen
            let own = DeskSpot(x: Double(s.minX) + 60, y: Double(s.minY + ListLayout.height(0)) + 10)
            DeskPlaces.shared.set(DeskListView.place, own)
            let windows = desk.windows
            windows.start()
            defer { windows.stop() }
            await wait(0.5)
            let p = try #require(NotePanel.all.first { $0.title == "Listy list" && $0.isVisible })
            #expect(DeskWindows.spot(ofList: p.frame) == own, "it opens where you left it")
            #expect(p.paper.height == ListLayout.tallest)
            NotificationCenter.default.post(name: .listyNewLine, object: nil)
            let seen = await soon(3) { p.paper.minY >= s.minY }
            #expect(seen, "the last line is \(s.minY - p.paper.minY) points below the screen")
            #expect(DeskPlaces.shared.spot(DeskListView.place) == own)
        }

        /// Ticked, taken back at once, and ticked again. And what's crossed out as Listy closes is done.
        @Test func testALineCanBeTickedAgainAfterUndo() async throws {
            let desk = try Desk(.notes, style: .list, tasks: [task("Essay")])
            defer { desk.clear() }
            let key = try #require(desk.kitchen.open.first?.taskKey)
            let windows = desk.windows
            windows.start()
            defer { windows.stop() }
            await wait(0.5)
            for pause in [0.6, 0, 0] {
                NotificationCenter.default.post(name: .listyDemoFinish, object: nil)
                let done = await soon(3) { desk.done.isDone(key: key) }
                #expect(done, "after \(pause) seconds")
                await wait(pause)
                DeskUndo.shared.undoNow()
                #expect(!desk.done.isDone(key: key))
                // (A tick counts again 0.9 s after the list has closed up. A slow Mac needs more than a moment on top of that.)
                await wait(1.6)
            }
            NotificationCenter.default.post(name: .listyDemoFinish, object: nil)
            await wait(0.1)
            #expect(!desk.done.isDone(key: key))
            NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApp)
            #expect(desk.done.isDone(key: key))
        }

        // MARK: Windows that are gone

        /// How many of Listy's panels with a name like this are still in memory.
        func panels(_ title: String) -> Int {
            autoreleasepool { NotePanel.all.filter { $0.title.hasPrefix(title) }.count }
        }

        /// Pulling at the paper and letting go makes a window each time. It must go again.
        @Test func testPullingAtThePaperLeavesNothingBehind() async throws {
            let desk = try Desk(.off, printer: true)
            defer { desk.clear() }
            desk.receipts.log("workout", minutes: 60)
            let before = panels("Listy receipt")
            let printer = PrinterWindows(store: desk.store, receipts: desk.receipts) { desk.wrap($0) }
            autoreleasepool { printer.start() }
            await wait(0.4)
            for _ in 0..<5 {
                autoreleasepool {
                    printer.getReady(desk.receipts.book)
                    printer.forgetReady()
                }
                await wait(0.1)
            }
            _ = await soon(4) { panels("Listy receipt") <= before + 1 }
            #expect(panels("Listy receipt") <= before + 1, "only the printer itself")
            autoreleasepool { printer.stop() }
            _ = await soon(4) { panels("Listy receipt") <= before }
            #expect(panels("Listy receipt") <= before)
        }

        /// A receipt that's thrown away takes its window along.
        @Test func testAThrownAwayReceiptTakesItsWindowAlong() async throws {
            let desk = try Desk(.off, printer: true)
            defer { desk.clear() }
            let before = panels("Listy receipt")
            let printer = PrinterWindows(store: desk.store, receipts: desk.receipts) { desk.wrap($0) }
            autoreleasepool { printer.start() }
            for _ in 0..<4 {
                desk.receipts.log("coffee", cents: 100)
                desk.receipts.tear(left: 300, top: 600)
            }
            await wait(0.4)
            #expect(panels("Listy receipt") == before + 5)
            for r in desk.receipts.book.loose { desk.receipts.throwAway(r.id) }
            _ = await soon(4) { panels("Listy receipt") <= before + 1 }
            #expect(panels("Listy receipt") <= before + 1)
            autoreleasepool { printer.stop() }
        }

        /// The same for sticky notes, the rail and the spike, for someone who signs out and in again.
        @Test func testDeskWindowsGoWhenTheyreClosed() async throws {
            let desk = try Desk(.both, tasks: [task("One"), task("Two")])
            defer { desk.clear() }
            let names = ["Listy note", "Listy rail", "Listy spike"], before = names.map(panels)
            for _ in 0..<3 {
                let windows = desk.windows
                autoreleasepool { windows.start() }
                await wait(0.4)
                autoreleasepool { windows.stop() }
            }
            _ = await soon(4) { names.map(panels) == before }
            #expect(names.map(panels) == before)
        }

        @Test func testTheListGoesWhenItsClosed() async throws {
            let desk = try Desk(.notes, style: .list, tasks: [task("One"), task("Two")])
            defer { desk.clear() }
            let before = panels("Listy list")
            for _ in 0..<3 {
                let windows = desk.windows
                autoreleasepool { windows.start() }
                await wait(0.4)
                autoreleasepool { windows.stop() }
            }
            _ = await soon(4) { panels("Listy list") == before }
            #expect(panels("Listy list") == before)
        }

        @Test func testUndoSlipsGo() async throws {
            let desk = try Desk(.off)
            defer { desk.clear() }
            let before = panels("Listy: Undo")
            for i in 0..<5 {
                autoreleasepool { DeskUndo.shared.offer("Task \(i)") {} }
                await wait(0.1)
            }
            autoreleasepool { DeskUndo.shared.close() }
            _ = await soon(4) { panels("Listy: Undo") <= before }
            #expect(panels("Listy: Undo") <= before)
        }

        /// The keyboard goes back to your app once you're done on the paper, and never while you write there.
        @Test func testTheKeyboardStaysWhileYouWrite() throws {
            _ = NSApplication.shared
            let p = NotePanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
            p.isReleasedWhenClosed = false
            let room = try #require(p.contentView)
            #expect(p.busy == .no)
            let said = NSTextField(labelWithString: "Buy index cards")
            room.addSubview(said)
            #expect(p.busy == .no, "words you only read")
            said.removeFromSuperview()
            let field = NSTextField(string: "")
            room.addSubview(field)
            #expect(p.busy == .maybe, "a field you may be about to write in")
            p.makeFirstResponder(field)
            #expect(p.busy == .writing, "you write in it")
            p.makeFirstResponder(nil)
            field.removeFromSuperview()
            room.addSubview(NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 100)))
            #expect(p.busy == .writing, "a note that's open for writing")
            #expect(p.canBecomeKey)
            #expect(KeyBack.patience(.writing) == nil)
            let quick = try #require(KeyBack.patience(.no)), slow = try #require(KeyBack.patience(.maybe))
            #expect(quick < slow)
        }

        /// A note is taken off the desktop while it's in your hand. What carried it doesn't go on for ever.
        @Test func testPaperTakenOutOfYourHandLetsGo() async throws {
            _ = NSApplication.shared
            weak var gone: PaperCarrier?
            weak var window: NotePanel?
            func pickUp() {
                let p = NotePanel(contentRect: NSRect(x: 200, y: 200, width: 300, height: 300), styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
                p.isReleasedWhenClosed = false
                p.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
                p.orderFrontRegardless()
                let c = PaperCarrier(paper: CGSize(width: 150, height: 150), room: CGSize(width: 75, height: 75))
                c.grab(window: p, jolt: 1)
                runAfter(0.5) {
                    // (Until here it's in use.)
                    _ = c.held
                    p.orderOut(nil)
                    p.contentView = nil
                }
                gone = c
                window = p
            }
            autoreleasepool { pickUp() }
            await wait(0.3)
            #expect(gone != nil)
            let letGo = await soon(4) { gone == nil && window == nil }
            #expect(letGo, "carrier \(gone == nil ? "gone" : "still there"), window \(window == nil ? "gone" : "still there")")
        }
    }
}

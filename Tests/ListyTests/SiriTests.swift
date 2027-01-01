import AppIntents
import AppKit
import Foundation
import Testing
import UserNotifications
@testable import Listy

// What Siri and Shortcuts ask Listy to do, done for real, on tasks that are thrown away.
extension ListyUnitTests {
    @MainActor
    struct SiriTests {
        func withListy(open: Bool = true, _ body: (SyncEngine, CompletionStore, CookTimer) async throws -> Void) async throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-siri-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let model = AppModel.shared, folder = Storage.demoFolder
            let before = (model.engine, model.completions, model.store, model.cook, model.gate)
            Storage.demoFolder = dir
            var c = Config()
            c.soundEffects = false
            let settings = ConfigStore(demo: true, initial: c)
            let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true), done = CompletionStore(demo: true)
            let timer = CookTimer(), gate = AccessGate(bypass: true)
            engine.completions = done
            if open { gate.start() }
            (model.engine, model.completions, model.store, model.cook, model.gate) = (engine, done, settings, timer, gate)
            defer {
                timer.putAway()
                (model.engine, model.completions, model.store, model.cook, model.gate) = before
                Storage.demoFolder = folder
                Sounds.enabled = true
                try? FileManager.default.removeItem(at: dir)
            }
            try await body(engine, done, timer)
        }

        func add(_ text: String) async throws -> String {
            let intent = AddTaskIntent()
            intent.text = text
            return String(describing: try await intent.perform())
        }

        @Test func testSiriAddsTellsAndFinishes() async throws {
            try await withListy { engine, done, timer in
                #expect(String(describing: try await NextUpIntent().perform()).isEmpty == false, "with no tasks it still answers")
                _ = try await add("Robot essay tomorrow 3pm")
                _ = try await add("Robot later in 5 days")
                _ = try await add("Robot someday no due date")
                engine.regroup()
                let essay = try #require(engine.groups.first { $0.title == "Robot essay" })
                #expect(engine.groups.contains { $0.title.hasPrefix("Robot later") })
                #expect(engine.anytime.contains { $0.title.hasPrefix("Robot someday") })
                let next = String(describing: try await NextUpIntent().perform())
                #expect(next.contains("Robot essay"), "\(next)")

                _ = try await ServeNextIntent().perform()
                #expect(done.isDone(essay), "the next one due is done")
                #expect(engine.groups.filter { done.isDone($0) }.count == 1, "and only that one")

                _ = try await GetCookingIntent().perform()
                #expect(timer.running)
            }
        }

        /// Nothing to add, or nobody signed in: Siri says so, and nothing changes.
        @Test func testSiriSaysWhenItCant() async throws {
            try await withListy { engine, _, _ in
                await #expect(throws: (any Error).self) { _ = try await add("   ") }
                engine.regroup()
                #expect(engine.groups.isEmpty && engine.anytime.isEmpty)
            }
            try await withListy(open: false) { engine, _, timer in
                await #expect(throws: (any Error).self) { _ = try await add("Robot essay tomorrow 3pm") }
                await #expect(throws: (any Error).self) { _ = try await NextUpIntent().perform() }
                await #expect(throws: (any Error).self) { _ = try await ServeNextIntent().perform() }
                await #expect(throws: (any Error).self) { _ = try await GetCookingIntent().perform() }
                engine.regroup()
                #expect(engine.groups.isEmpty && !timer.running)
            }
        }

        // MARK: The buttons on a reminder

        /// What macOS hands over when a button on this task's reminder is pressed.
        func press(_ button: String, _ task: DeadlineGroup) {
            Notice.act(Notice.answer(button, Notice.words(["task": task.taskKey, "other": 3])))
        }

        @Test func testTheButtonsOnAReminder() async throws {
            _ = NSApplication.shared
            try await withListy { engine, done, timer in
                for t in ["Robot essay tomorrow 3pm", "Robot reading tomorrow 4pm", "Robot gym every day 5pm"] { _ = try await add(t) }
                engine.regroup()
                let essay = try #require(engine.groups.first { $0.title == "Robot essay" })
                let reading = try #require(engine.groups.first { $0.title == "Robot reading" })
                let gym = try #require(engine.groups.first { $0.title == "Robot gym" })

                press(Notice.Button.timer.rawValue, reading)
                #expect(timer.running && timer.ticketKey == reading.taskKey)
                press(Notice.Button.done.rawValue, essay)
                #expect(done.isDone(essay) && !done.isDone(reading))
                #expect(timer.ticketKey == reading.taskKey, "the timer on another task goes on")
                press(Notice.Button.done.rawValue, essay)
                #expect(done.isDone(essay), "pressed on an old notice again, it stays done")
                press(Notice.Button.done.rawValue, gym)
                #expect(done.isDone(gym))
                engine.regroup()
                #expect(engine.groups.filter { $0.title == "Robot gym" && done.isDone($0) }.count == 1, "only that day's")
                press(UNNotificationDismissActionIdentifier, reading)
                press("from another version", reading)
                #expect(!done.isDone(reading) && timer.running, "closing one does nothing")
                press(Notice.Button.done.rawValue, reading)
                #expect(done.isDone(reading) && !timer.running, "its timer stops")
            }
            try await withListy(open: false) { engine, done, timer in
                let t = try #require(NewTask.add("Robot essay tomorrow 3pm", engine: engine, store: AppModel.shared.store!))
                engine.regroup()
                let essay = try #require(engine.groups.first { $0.title == t.title })
                press(Notice.Button.done.rawValue, essay)
                press(Notice.Button.timer.rawValue, essay)
                #expect(!done.isDone(essay) && !timer.running, "nothing while nobody's signed in")
            }
        }
    }
}

import EventKit
import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Reading your calendars: your window never stands still for it, and what changes meanwhile isn't missed.
    @MainActor
    struct ReadingTests {
        /// Pretend calendars. Reading them takes until `letGo`, and what's on them says how often they've been read by then.
        final class Calendars: @unchecked Sendable {
            private let lock = NSLock(), gate = DispatchSemaphore(value: 0)
            private var times = 0, now = 0, most = 0, main = false

            func read() -> [SourceEntry] {
                lock.lock()
                times += 1
                now += 1
                most = max(most, now)
                main = main || Thread.isMainThread
                let n = times
                lock.unlock()
                _ = gate.wait(timeout: .now() + 5)
                lock.lock()
                now -= 1
                lock.unlock()
                return [SourceEntry(id: "apple:event\(n):1", source: .apple, title: "Read \(n)", start: Date().addingTimeInterval(86_400))]
            }

            func letGo(_ n: Int = 1) { for _ in 0..<n { gate.signal() } }

            /// How often they were read, how many of those at once, and whether the window had to wait for one.
            var seen: (times: Int, most: Int, main: Bool) {
                lock.lock()
                defer { lock.unlock() }
                return (times, most, main)
            }
        }

        /// Listy as it opens with your calendars on: it's reading them, and hasn't finished.
        func whileReading(_ body: (SyncEngine, ConfigStore, Calendars) async throws -> Void) async throws {
            let before = Storage.demoFolder
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-reading-\(UUID().uuidString)")
            Storage.demoFolder = folder
            defer {
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: folder)
            }
            var c = Config()
            c.soundEffects = false
            c.appleEnabled = true
            let settings = ConfigStore(demo: true, initial: c)
            defer { Sounds.enabled = true }
            let there = Calendars(), apple = AppleCalendarService()
            apple.answer = { .fullAccess }
            apple.look()
            apple.reader = { _ in there.read() }
            let engine = SyncEngine(config: settings, apple: apple)
            engine.start()
            defer {
                engine.stop()
                there.letGo(20)
            }
            try await wait { there.seen.times == 1 }
            #expect(there.seen.times == 1)
            try await body(engine, settings, there)
        }

        func wait(until done: () -> Bool) async throws {
            for _ in 0..<300 where !done() { try await Task.sleep(nanoseconds: 10_000_000) }
        }

        /// A term of classes takes a moment to read, and the window used to stand still for it, each quarter of an hour too.
        @Test func testYourWindowGoesOnMeanwhile() async throws {
            try await whileReading { engine, _, there in
                #expect(!there.seen.main)
                #expect(engine.lastSync == nil, "it says it's reading")
                #expect(engine.groups.isEmpty)
                there.letGo()
                try await wait { engine.lastSync != nil }
                #expect(engine.groups.map(\.title) == ["Read 1"])
                #expect(engine.status[.apple] == .ok(1))
            }
        }

        /// You save an event, or press Refresh, while they're being read: it may have been read too early to be in there.
        @Test func testWhoAsksMeanwhileGetsWhatIsThereNow() async throws {
            try await whileReading { engine, _, there in
                let asked = (0..<3).map { _ in
                    Task { @MainActor in
                        await engine.refresh()
                        return engine.groups.map(\.title)
                    }
                }
                try await Task.sleep(nanoseconds: 60_000_000)
                #expect(there.seen.times == 1, "never two at once")
                there.letGo(2)
                for a in asked {
                    let got = await a.value
                    #expect(got == ["Read 2"])
                }
                #expect(there.seen.times == 2, "once for all three")
                #expect(there.seen.most == 1)
            }
        }

        /// "Delete everything" turns them off first, so nothing of them comes back a moment later.
        @Test func testCalendarsYouTurnOffMeanwhileStayAway() async throws {
            try await whileReading { engine, settings, there in
                settings.config.appleEnabled = false
                there.letGo()
                try await wait { engine.status[.apple] == .off }
                #expect(engine.status[.apple] == .off)
                #expect(engine.groups.isEmpty)
                #expect(SourceCache.load()?.dated.isEmpty ?? true)
            }
        }

        /// Signed out meanwhile: what was read is thrown away.
        @Test func testNothingIsKeptAfterYouSignOut() async throws {
            try await whileReading { engine, _, there in
                engine.stop()
                there.letGo()
                try await Task.sleep(nanoseconds: 100_000_000)
                #expect(engine.groups.isEmpty)
                #expect(engine.lastSync == nil)
                #expect(SourceCache.load() == nil)
            }
        }

        /// The calendars you picked were deleted, or their account was removed. That isn't the same as nothing being on them.
        @Test func testCalendarsThatAreGoneAreMentioned() async throws {
            try await whileReading { engine, _, there in
                there.letGo()
                engine.apple.reader = { _ in nil }
                await engine.refresh()
                #expect(engine.problem?.contains("aren't on this Mac any more") == true)
            }
        }
    }
}

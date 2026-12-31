import EventKit
import Foundation
import Testing
import CryptoKit
@testable import ListyAccess
@testable import Listy

extension ListyUnitTests {
    /// Setting Listy up, changing your mind in Settings, and starting over.
    @MainActor
    struct SetupTests {
        // MARK: Which calendars show

        /// Clicks calendars one after the other, starting from all of them.
        func click(_ ids: [String], there: [String], from picked: [String] = []) -> (on: Bool, ids: [String]) {
            var now: (on: Bool, ids: [String]) = (true, picked)
            for id in ids { now = AppleCalendarService.picking(id, picked: now.ids, there: there) }
            return now
        }

        @Test func testPickingCalendars() {
            let there = ["school", "home", "birthdays"]
            #expect(click(["home"], there: there).ids == ["school", "birthdays"])
            #expect(click(["home", "home"], there: there).ids == [], "all of them again")
            #expect(click(["home", "birthdays"], there: there).ids == ["school"])
            #expect(click(["home", "birthdays"], there: there).on)
        }

        /// Hiding the last one used to bring all of them back.
        @Test func testHidingTheLastCalendarShowsNone() {
            let last = click(["school", "home"], there: ["school", "home"])
            #expect(!last.on)
            #expect(last.ids == [])
            #expect(!click(["school"], there: ["school"]).on, "the only one there is")
        }

        /// One you picked and then deleted used to count, so two of three were "all".
        @Test func testACalendarThatIsGoneDoesNotCount() {
            let there = ["school", "home", "birthdays"]
            #expect(click(["home"], there: there, from: ["school", "gone"]).ids == ["school", "home"])
            #expect(!click(["school"], there: there, from: ["school", "gone"]).on)
        }

        // MARK: Calendar access, taken back and given again

        /// Allowed again in System Settings: Listy used to go on saying it wasn't, until the next update.
        @Test func testCalendarsAreReadOnceTheyAreAllowedAgain() async throws {
            let before = Storage.demoFolder
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-setup-\(UUID().uuidString)")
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
            let apple = AppleCalendarService()
            var answer = EKAuthorizationStatus.denied
            apple.answer = { answer }
            let engine = SyncEngine(config: settings, apple: apple)
            engine.start()
            defer { engine.stop() }
            func wait(until done: () -> Bool) async throws {
                for _ in 0..<100 where !done() { try await Task.sleep(nanoseconds: 50_000_000) }
            }
            try await wait { engine.status[.apple]?.isError == true }
            #expect(engine.problem?.contains("isn't allowed") == true)
            answer = .fullAccess
            apple.look()
            try await wait { engine.problem == nil }
            #expect(engine.problem == nil)
            answer = .denied
            apple.look()
            try await wait { engine.problem != nil }
            #expect(engine.problem?.contains("isn't allowed") == true, "and it's said when it's taken back")
        }

        // MARK: Your term

        /// Another time zone used to start and end your term a day early.
        @Test func testYourTermKeepsItsDaysInAnotherTimeZone() throws {
            let manila = try #require(TimeZone(identifier: "Asia/Manila")), york = try #require(TimeZone(identifier: "America/New_York"))
            func calendar(_ tz: TimeZone) -> Calendar {
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = tz
                return cal
            }
            func day(_ m: Int, _ d: Int, _ tz: TimeZone) throws -> Date {
                try #require(calendar(tz).date(from: DateComponents(year: 2027, month: m, day: d)))
            }
            var c = Config()
            c.soundEffects = false
            c.timeZoneID = manila.identifier
            c.overviewRange = .term
            c.termStart = try day(1, 5, manila)
            c.termEnd = try day(4, 17, manila)
            let settings = ConfigStore(demo: true, initial: c)
            defer { Sounds.enabled = true }
            let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true)
            settings.config.timeZoneID = york.identifier
            engine.keepAllDay(from: manila, to: york)
            let now = try day(2, 1, york), first = try day(1, 5, york), over = try day(4, 18, york)
            let term = Overview.window(settings.config, cal: calendar(york), now: now)
            #expect(term.start == first)
            #expect(term.end == over, "the last day counts")
        }
    }
}

import Foundation
import Testing
import UserNotifications
@testable import Listy

// Tasks that are put on hold, move to another day, or cross into another time zone: nothing is lost, and nothing comes late.
extension ListyUnitTests {
    @MainActor
    struct OnTimeTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar { calendar(tz) }

        func calendar(_ zone: TimeZone) -> Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = zone
            return c
        }

        func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
        }

        /// Listy in a folder that's thrown away, without sound.
        func withListy(_ body: (SyncEngine, CompletionStore, ConfigStore) throws -> Void) throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-ontime-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: dir)
            }
            var c = Config()
            c.soundEffects = false
            let settings = ConfigStore(demo: true, initial: c)
            defer { Sounds.enabled = true }
            let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true), done = CompletionStore(demo: true)
            engine.completions = done
            try body(engine, done, settings)
        }

        // MARK: On hold

        /// When the notices about this task come up.
        func moments(_ g: DeadlineGroup, _ done: CompletionStore, _ c: Config, now: Date) -> [Date] {
            Reminders.list(groups: [g], completions: done, config: c, cal: cal, tz: tz, now: now)
                .filter { $0.content.userInfo["task"] as? String == g.taskKey }
                .compactMap { ($0.trigger as? UNCalendarNotificationTrigger).flatMap { cal.date(from: $0.dateComponents) } }
                .sorted()
        }

        /// Put off until tomorrow morning, a quiz tomorrow afternoon is still brought up an hour before, also when Listy isn't
        /// opened again until then.
        @Test func testATaskOnHoldIsStillBroughtUp() throws {
            try withListy { _, done, _ in
                var e = SourceEntry(id: "manual:quiz", source: .manual, title: "Quiz", start: at(2027, 3, 10, 15))
                e.kind = "Exam"
                let g = DeadlineGroup(entries: [e]), now = at(2027, 3, 9, 12)
                var c = Config()
                c.reminderLead = .both
                c.examHeadsUpDays = 1
                c.examHeadsUpMinute = 18 * 60
                #expect(moments(g, done, c, now: now) == [at(2027, 3, 9, 15), at(2027, 3, 9, 18), at(2027, 3, 10, 14)])
                done.hold(g, until: at(2027, 3, 10, 7))
                #expect(moments(g, done, c, now: now) == [at(2027, 3, 10, 14)], "nothing before the hold is over")
                done.release(g.taskKey)
                done.void(g)
                #expect(moments(g, done, c, now: now).isEmpty)
            }
        }
    }
}

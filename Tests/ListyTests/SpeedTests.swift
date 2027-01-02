import AppKit
import Combine
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Things that were made faster still do what they did.
    @MainActor
    struct SpeedTests {
        /// A camera's photo is made smaller to use it as the background. A small picture stays as it is.
        @Test func testABackgroundIsNoLargerThanItHasToBe() throws {
            let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 300, bitsPerSample: 8, samplesPerPixel: 4,
                                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("listy-background-\(UUID().uuidString).png")
            try png.write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            let small = try #require(Backgrounds.read(url, longest: 100)), whole = try #require(Backgrounds.read(url))
            #expect(small.size == NSSize(width: 100, height: 50))
            #expect(whole.size == NSSize(width: 600, height: 300))
            #expect(Backgrounds.read(url.appendingPathExtension("gone")) == nil)
            #expect(Backgrounds.picture("") == nil)
        }

        /// The day the clocks go back has 25 hours, and it's still one day.
        @Test func testOneTaskOnTheLongestDay() throws {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
            let first = try #require(cal.date(from: DateComponents(year: 2027, month: 11, day: 7)))
            let last = try #require(cal.date(from: DateComponents(year: 2027, month: 11, day: 7, hour: 23, minute: 59)))
            #expect(last.timeIntervalSince(first) > 24 * 3600)
            var a = SourceEntry(id: "apple:1", source: .apple, title: "Reflection journal", start: first)
            a.kind = "Assignment"
            a.allDay = true
            let b = SourceEntry(id: "manual:1", source: .manual, title: "Reflection journal", start: last)
            #expect(Grouper.group([a, b], cal: cal).count == 1)
            let next = SourceEntry(id: "manual:2", source: .manual, title: "Reflection journal", start: last.addingTimeInterval(120))
            #expect(Grouper.group([a, next], cal: cal).count == 2)
        }

        /// In Cairo the clocks jump at midnight, so that day starts at one. What's on it for the whole day isn't on the next one.
        @Test func testAWholeDayWhenTheClocksJumpAtMidnight() throws {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try #require(TimeZone(identifier: "Africa/Cairo"))
            let day = try #require(cal.date(from: DateComponents(year: 2026, month: 4, day: 24, hour: 12)))
            var trip = SourceEntry(id: "apple:1", source: .apple, title: "Field trip", start: cal.startOfDay(for: day))
            trip.allDay = true
            let g = DeadlineGroup(entries: [trip])
            #expect((-1...1).map { g.occurs(on: day.addingTimeInterval(Double($0) * 86_400), cal: cal) } == [false, true, false])
        }

        /// Where a task goes is only looked up once, until you change your stations.
        @Test func testStationsAreLookedUpAgainAfterAChange() throws {
            let quiz = DeadlineGroup(entries: [SourceEntry(id: "manual:1", source: .manual, title: "Quiz 4", start: Date())])
            var list = StationDef.defaults
            let first = Stations.station(for: quiz, in: list)
            #expect(Stations.station(for: quiz, in: list) == first)
            let i = try #require(list.firstIndex { $0.id == first.id })
            list[i].name = "Short exams"
            #expect(Stations.station(for: quiz, in: list).name == "Short exams")
            #expect(Stations.isExam(quiz, in: list) && !Stations.isExam(quiz, in: StationDef.defaults))
        }

        /// A color that's another one in Dark Mode is made once. (A new one each time would be another color to SwiftUI, and
        /// every word in it would be drawn again.)
        @Test func testAColorStaysTheSameColor() {
            let was = Theme.room
            defer { Theme.room = was }
            let places: [Room?] = [nil] + RailLook.rooms.map(\.room)
            for room in places {
                Theme.room = room
                #expect([Theme.accent, Theme.ink, Theme.quiet, Theme.late, Theme.card] == [Theme.accent, Theme.ink, Theme.quiet, Theme.late, Theme.card])
            }
            #expect(Color.adaptive(0x112233, 0x445566) != Color.adaptive(0x112233, 0x445567), "only the same two make the same one")
            #expect(Color.adaptive((0x112233, 0x445566), opacity: (1, 0.5)) != Color.adaptive(0x112233, 0x445566))
        }

        /// Pages are only drawn again when something on them is different, and once a minute for the times.
        @Test func testOnlyWhatsDifferentIsAnnounced() throws {
            let before = Storage.demoFolder
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-quiet-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                Sounds.enabled = true
                try? FileManager.default.removeItem(at: dir)
            }
            var c = Config()
            c.soundEffects = false
            let store = ConfigStore(demo: true, initial: c)
            let engine = SyncEngine(config: store, apple: AppleCalendarService(), demo: true)
            let done = CompletionStore(demo: true)
            engine.loadDemoBoard(["Essay", "Lab report"].enumerated().map { i, title in
                var t = ManualTask(due: Date().addingTimeInterval(Double(i + 1) * 86_400))
                t.title = title
                return t
            })
            let kitchen = Kitchen(engine: engine, completions: done, store: store)
            #expect(kitchen.open.count == 2)
            var told = 0
            let watch = [kitchen.objectWillChange.sink { _ in told += 1 }, engine.objectWillChange.sink { _ in told += 1 }]
            kitchen.recompute()
            engine.regroup()
            #expect(told == 0)
            kitchen.tick()
            #expect(told == 1)
            done.toggle(try #require(kitchen.open.first), cal: store.calendar)
            kitchen.recompute()
            #expect(told > 1 && kitchen.open.count == 1)
            withExtendedLifetime(watch) {}
        }

        /// Listy's own clock stands still while the Mac sleeps. In the morning the time is looked at as soon as it wakes, once,
        /// and not when last night's minute is up.
        @Test func testWakingUpLooksAtTheTime() async throws {
            let store = ConfigStore(demo: true, initial: Config())
            let engine = SyncEngine(config: store, apple: AppleCalendarService(), demo: true)
            let kitchen = Kitchen(engine: engine, completions: CompletionStore(demo: true), store: store)
            #expect(kitchen.minute == 0)
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            await Task.detached { NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil) }.value
            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
            for _ in 0..<500 where kitchen.minute == 0 { try await Task.sleep(nanoseconds: 10_000_000) }
            try await Task.sleep(nanoseconds: 300_000_000)
            #expect(kitchen.minute == 1)
        }
    }
}

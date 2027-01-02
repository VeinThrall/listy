import Combine
import EventKit
import Foundation
import SwiftUI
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

        /// An event you added in the Calendar app came up to fifteen minutes later. macOS says several times that something changed,
        /// and Listy reads once.
        @Test func testAChangeOnYourCalendarsIsReadOnce() async throws {
            let apple = AppleCalendarService()
            var times = 0
            let watch = apple.changes(quiet: 0.2).sink { times += 1 }
            defer { watch.cancel() }
            func change() { NotificationCenter.default.post(name: .EKEventStoreChanged, object: apple.store) }
            for _ in 0..<3 { change() }
            #expect(times == 0, "it waits until nothing more changes")
            for _ in 0..<100 where times == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
            try await Task.sleep(nanoseconds: 400_000_000)
            #expect(times == 1)
            change()
            for _ in 0..<100 where times == 1 { try await Task.sleep(nanoseconds: 50_000_000) }
            #expect(times == 2, "and the next change is read too")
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

        // MARK: Starting over

        /// Your data was on this Mac first and in iCloud Drive after: the prep sheets of both go. You may keep files of your
        /// own with them, so they go to the Trash.
        @Test func testDeletingPrepSheetsDeletesThemEverywhere() throws {
            let fm = FileManager.default
            let drive = fm.temporaryDirectory.appendingPathComponent("listy-drive-\(UUID().uuidString)")
            try fm.createDirectory(at: drive, withIntermediateDirectories: true)
            let before = (Storage.demoFolder, Storage.current, Storage.drivePlace)
            defer {
                (Storage.demoFolder, Storage.current, Storage.drivePlace) = before
                try? fm.removeItem(at: drive)
            }
            Storage.demoFolder = nil
            Storage.drivePlace = drive
            var sheets: [URL] = []
            for place in [DataLocation.thisMac, .iCloud] {
                Storage.current = place
                try fm.createDirectory(at: Storage.prepFolder, withIntermediateDirectories: true)
                sheets.append(Storage.prepFolder.appendingPathComponent("Quiz 1.md"))
                try Data("sheet".utf8).write(to: sheets[sheets.count - 1])
            }
            Storage.deleteAllData(includingPrep: false)
            #expect(sheets.allSatisfy { fm.fileExists(atPath: $0.path) }, "only when you ask")
            let usual = Storage.trash, bin = drive.appendingPathComponent("Trash")
            defer { Storage.trash = usual }
            try fm.createDirectory(at: bin, withIntermediateDirectories: true)
            Storage.trash = { try fm.moveItem(at: $0, to: bin.appendingPathComponent($0.lastPathComponent)) }
            Storage.deleteAllData(includingPrep: true)
            for sheet in sheets { #expect(!fm.fileExists(atPath: sheet.path), "\(sheet.path)") }
            let kept = try fm.contentsOfDirectory(atPath: bin.path)
            #expect(Set(kept) == ["Listy Prep", "Prep packs"])
            // Without a Trash they're still deleted.
            try fm.createDirectory(at: Storage.prepFolder, withIntermediateDirectories: true)
            Storage.trash = { _ in throw CocoaError(.featureUnsupported) }
            #expect(Storage.deleteAllData(includingPrep: true) == nil)
            #expect(!fm.fileExists(atPath: Storage.prepFolder.path))
            // What macOS won't let go of is named, where it is.
            Storage.current = .thisMac
            try fm.createDirectory(at: Storage.prepFolder, withIntermediateDirectories: true)
            let documents = Storage.prepFolder.deletingLastPathComponent()
            try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: documents.path)
            let said = Storage.deleteAllData(includingPrep: true)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: documents.path)
            #expect(said?.hasSuffix("/Listy Prep.") == true, "\(said ?? "nothing")")
            try fm.removeItem(at: Storage.prepFolder)
        }

        /// It said everything was gone while your tasks were still in iCloud Drive, or in a file macOS wouldn't let go.
        @Test func testDeletingEverythingSaysWhatIsLeft() throws {
            let fm = FileManager.default, before = (Storage.demoFolder, Storage.current, Storage.drivePlace)
            let drive = fm.temporaryDirectory.appendingPathComponent("listy-drive-\(UUID().uuidString)", isDirectory: true)
            let away = drive.appendingPathExtension("away")
            try fm.createDirectory(at: drive, withIntermediateDirectories: true)
            defer {
                (Storage.demoFolder, Storage.current, Storage.drivePlace) = before
                for u in [drive, away] { try? fm.removeItem(at: u) }
                UserDefaults.standard.removeObject(forKey: "filesInICloudDrive")
            }
            (Storage.demoFolder, Storage.current, Storage.drivePlace) = (nil, .iCloud, drive)
            Storage.save([String](), to: "manual-tasks.json")
            let file = Storage.url("manual-tasks.json")
            WhileOff.remember()
            try fm.moveItem(at: drive, to: away)
            #expect(Storage.deleteAllData(includingPrep: false)?.contains("iCloud Drive is turned off") == true)
            // (Your data is on this Mac now, and a copy stayed there.)
            Storage.current = .thisMac
            #expect(Storage.deleteAllData(includingPrep: false)?.contains("iCloud Drive is turned off") == true)
            try fm.moveItem(at: away, to: drive)
            #expect(fm.fileExists(atPath: file.path))
            // A folder nothing may be taken out of.
            let folder = file.deletingLastPathComponent()
            try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
            #expect(Storage.deleteAllData(includingPrep: false)?.contains("What's left is in the Listy folder in iCloud Drive.") == true)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            #expect(Storage.deleteAllData(includingPrep: false) == nil)
            #expect(!fm.fileExists(atPath: file.path))
        }

        /// A color behind the pages goes with Light when it's pale, and with Dark when it's dark. Cards are less see-through in the other look.
        @Test func testWhichLookAColorGoesWith() throws {
            for p in Backgrounds.solids + Backgrounds.gradients {
                var bright: [Double] = []
                for color in p.colors {
                    let c = try #require(NSColor(color).usingColorSpace(.sRGB))
                    bright.append(Double(0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent))
                    // A picture of it is as bright.
                    let picture = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { NSColor(color).setFill(); $0.fill(); return true }
                    #expect(abs(Backgrounds.brightness(picture) - bright[bright.count - 1]) < 0.03, "\(p.name)")
                }
                let looks = Set(bright.map(Backgrounds.look))
                #expect(p.goesWith == (looks.count == 1 ? looks.first ?? nil : nil), "\(p.name)")
            }
        }

        /// Your picture, your own stations and your term are about you too.
        @Test func testDeletingEverythingTakesWhatIsYoursOutOfTheSettings() {
            var c = Config()
            c.backgroundID = "image"
            c.backgroundImageName = "background-1.png"
            c.stations = [StationDef(id: "thesis", name: "Thesis with Ana", color: 0xD7ECE7)] + StationDef.defaults
            c.termStart = Date()
            c.termEnd = Date()
            c.school = .up
            c.reminderLead = .both
            let after = PrivacySettings.withoutSources(c)
            #expect(after.backgroundImageName.isEmpty)
            #expect(after.backgroundID == "none")
            #expect(after.stations == StationDef.defaults)
            #expect(after.termStart == nil)
            #expect(after.termEnd == nil)
            #expect(after.school == .up, "how Listy looks and works stays")
            #expect(after.reminderLead == .both)
        }

        @Test func testDeletingEverythingDeletesYourPicture() throws {
            let fm = FileManager.default, before = Storage.demoFolder
            defer { Storage.demoFolder = before }
            Storage.demoFolder = nil
            try fm.createDirectory(at: Backgrounds.folder, withIntermediateDirectories: true)
            let picture = Backgrounds.imageURL("background-1.png")
            defer { try? fm.removeItem(at: picture) }
            try Data("picture".utf8).write(to: picture)
            // (With sample data, what's outside its own folder is yours.)
            Storage.demoFolder = fm.temporaryDirectory.appendingPathComponent("listy-setup-\(UUID().uuidString)")
            Storage.deleteAllData(includingPrep: false)
            #expect(fm.fileExists(atPath: picture.path))
            Storage.demoFolder = nil
            Storage.deleteAllData(includingPrep: false)
            #expect(!fm.fileExists(atPath: picture.path))
        }

        /// A timer that was going kept the name of a task you deleted, and wrote its minutes down when it stopped.
        @Test func testTheTimerForgetsADeletedTask() {
            let before = Storage.demoFolder
            Storage.demoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-setup-\(UUID().uuidString)")
            defer { Storage.demoFolder = before }
            let done = CompletionStore(demo: true), timer = CookTimer(minutes: 50)
            timer.completions = done
            var clock = Date(timeIntervalSince1970: 1_800_000_000)
            timer.now = { clock }
            timer.begin(key: "a", title: "Case study")
            clock.addTimeInterval(20 * 60)
            timer.forget()
            #expect(timer.ticketTitle == nil)
            #expect(timer.isIdle)
            #expect(timer.left == 50 * 60)
            #expect(done.extras.cooked.isEmpty)
        }

        // MARK: Open at login

        /// Turned off in System Settings, Listy said to move the app to Applications, where it already was.
        @Test func testOpenAtLoginSaysWhatToDo() {
            func words(_ wanted: Bool, _ isOn: Bool, _ app: String) -> String? {
                LoginItem.trouble(wanted: wanted, isOn: isOn, app: app, home: "/Users/juan")
            }
            #expect(words(true, true, "/Applications/Listy.app") == nil)
            #expect(words(false, false, "/Applications/Listy.app") == nil)
            #expect(words(true, false, "/Applications/Listy.app")?.contains("System Settings") == true)
            #expect(words(true, false, "/Users/juan/Applications/Listy.app")?.contains("System Settings") == true)
            #expect(words(true, false, "/Users/juan/Downloads/Listy.app")?.contains("Move the app") == true)
            #expect(words(false, true, "/Applications/Listy.app")?.contains("Turn Listy off") == true)
        }

        /// A pretend macOS that answers only when it may, and doesn't always do what you ask.
        final class SlowMac: @unchecked Sendable {
            private let lock = NSLock(), may = DispatchSemaphore(value: 0)
            private var on = false, main = 0, answers = 0
            let does: Bool
            init(does: Bool = true) { self.does = does }

            func letItAnswer(_ times: Int = 1) { for _ in 0..<times { may.signal() } }
            func turn(_ to: Bool) { lock.withLock { if does { on = to } } }
            func answer() -> Bool {
                _ = may.wait(timeout: .now() + 10)
                return lock.withLock {
                    answers += 1
                    if Thread.isMainThread { main += 1 }
                    return on
                }
            }
            /// How often it was asked, and how often the window had to wait for that.
            var asked: (times: Int, onMain: Int) { lock.withLock { (answers, main) } }
        }

        func login(_ mac: SlowMac) -> AtLogin { AtLogin(turnIt: { mac.turn($0) }, answer: { mac.answer() }) }

        func soon(_ done: () -> Bool) async -> Bool {
            for _ in 0..<500 where !done() { try? await Task.sleep(nanoseconds: 10_000_000) }
            return done()
        }

        /// General asked macOS each time it was drawn, and the window stood still for a third of a second.
        @Test func testNoPageWaitsForOpenAtLogin() async {
            let mac = SlowMac(), it = login(mac)
            mac.letItAnswer(2)
            #expect(await it.turn(true) == true)
            #expect(it.isOn)
            mac.turn(false)   // In System Settings.
            await it.look()
            #expect(!it.isOn)
            #expect(mac.asked == (2, 0))
        }

        /// The switch moves at once, and goes back when macOS didn't do it.
        @Test func testOpenAtLoginGoesBackWhenMacOSDoesnt() async {
            let mac = SlowMac(does: false), it = login(mac)
            let turning = Task { await it.turn(true) }
            #expect(await soon { it.isOn }, "before macOS has said anything")
            mac.letItAnswer()
            #expect(await turning.value == false)
            #expect(!it.isOn)
        }

        @Test func testPressingOpenAtLoginTwiceEndsWithTheLastPress() async {
            let mac = SlowMac(), it = login(mac)
            let first = Task { await it.turn(true) }
            #expect(await soon { it.isOn })
            let second = Task { await it.turn(false) }
            #expect(await soon { !it.isOn })
            mac.letItAnswer(2)
            #expect(await first.value == nil, "you've changed your mind")
            #expect(await second.value == false)
            #expect(!it.isOn)
        }

        // MARK: The next invite

        /// Pasting an older invite that still works used to take days away.
        @Test func testAnInviteThatEndsSoonerIsNotTaken() throws {
            let key = Curve25519.Signing.PrivateKey(), release = "1.2.0-beta.1"
            func invite(_ days: Double) throws -> String {
                try Signed.invite(AccessCodes.Code(name: "Juan Dela Cruz", release: release, expires: Date().addingTimeInterval(days * 86_400)), key: key)
            }
            let name = "listy-setup-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            let gate = AccessGate(release: release, publicKey: key.publicKey, readsNotice: false, defaults: defaults)
            let four = try invite(4), one = try invite(1), month = try invite(30)
            #expect(gate.submit(four) == nil)
            let end = gate.inviteEnds
            #expect(gate.renew(one) != nil)
            #expect(gate.isOpen)
            #expect(gate.inviteEnds == end)
            #expect(gate.renew(month) == nil)
        }
    }
}

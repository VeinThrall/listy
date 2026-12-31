import AppIntents
import CryptoKit
import Foundation
import Testing
import UserNotifications
@testable import ListyAccess
@testable import Listy

extension ListyUnitTests {
    /// Keeping what's yours to yourself, and not losing what you've written. Throwaway folders, never yours.
    @MainActor
    struct SafetyTests {
        func withFolder(_ body: (URL) throws -> Void) throws {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("listy-safety-\(UUID().uuidString)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? fm.removeItem(at: dir)
            }
            try body(dir)
        }

        // MARK: Yours stays yours

        /// These tests run on Macs with somebody's own Listy on them. A test that forgets its throwaway folder doesn't reach it.
        @Test func testTestsNeverSeeYourFiles() {
            #expect(!Storage.isTheApp)
            let before = (Storage.demoFolder, Storage.current)
            Storage.demoFolder = nil
            defer { (Storage.demoFolder, Storage.current) = before }
            let away = FileManager.default.temporaryDirectory.path
            for place in DataLocation.allCases {
                Storage.current = place
                for file in Storage.dataFiles { #expect(Storage.url(file).path.hasPrefix(away), "\(file)") }
                #expect(Storage.prepFolder.path.hasPrefix(away))
            }
            #expect(Backgrounds.folder.path.hasPrefix(away))
            #expect(Storage.drivePlace.path.hasPrefix(away))
        }

        // MARK: What was read stays here

        @Test func testWhatWasReadFromSchoolAndMailNeverGoesToICloud() {
            let before = (Storage.demoFolder, Storage.current)
            Storage.demoFolder = nil
            defer { (Storage.demoFolder, Storage.current) = before }
            for place in DataLocation.allCases {
                Storage.current = place
                #expect(Storage.url(SourceCache.file).deletingLastPathComponent().path == Storage.applicationSupport.path)
                #expect(Storage.url("notes.json").deletingLastPathComponent().path == Storage.folder(for: place).path)
            }
        }

        // MARK: Saying what went wrong

        @Test func testAFileThatCantBeReadIsSaidOutLoud() throws {
            try withFolder { dir in
                defer { Storage.deleteAllData(includingPrep: false) }
                #expect(Storage.load([StickyNote].self, from: "notes.json") == nil)
                #expect(Storage.trouble == nil, "no file yet is nothing wrong")
                try Data("not a list".utf8).write(to: dir.appendingPathComponent("notes.json"))
                #expect(Storage.load([StickyNote].self, from: "notes.json") == nil)
                #expect(Storage.trouble?.contains("couldn't read your sticky notes") == true)
                #expect(Storage.save([StickyNote](), to: "notes.json"))
                #expect(Storage.trouble?.contains(".kept") == true, "the old one was set aside, which is still said")
                #expect(Storage.save([StickyNote](), to: "notes.json"))
                #expect(Storage.trouble?.contains(".kept") == true)
                #expect(Storage.load([StickyNote].self, from: "notes.json") != nil)
                #expect(Storage.trouble == nil)
                try Data("junk".utf8).write(to: dir.appendingPathComponent(SourceCache.file))
                #expect(Storage.load(SourceCache.self, from: SourceCache.file) == nil)
                #expect(Storage.trouble == nil, "what was read from school is only read again")
            }
        }

        /// A damaged tasks file makes an empty list say so. One with only your receipts in it doesn't.
        @Test func testOnlyTheTasksFileExplainsAnEmptyList() async throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-safety-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.deleteAllData(includingPrep: false)
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: dir)
            }
            func told() async { await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } } }
            try Data("junk".utf8).write(to: dir.appendingPathComponent("receipt.json"))
            #expect(Storage.load(ReceiptBook.self, from: "receipt.json") == nil)
            await told()
            #expect(StorageTrouble.shared.words?.contains("receipts") == true)
            #expect(StorageTrouble.shared.tasks == nil)
            try Data("junk".utf8).write(to: dir.appendingPathComponent(ManualTaskFile.name))
            #expect(Storage.load([ManualTask].self, from: ManualTaskFile.name) == nil)
            await told()
            #expect(StorageTrouble.shared.tasks?.contains("the tasks you added") == true)
        }

        // MARK: Over the internet

        @Test func testRepliesAreNeverWrittenToDisk() {
            let c = HTTP.session.configuration
            #expect(c.urlCache == nil)
            #expect(c.httpCookieStorage == nil)
            #expect(!c.httpShouldSetCookies)
        }

        /// A server that sends a letter now and then doesn't keep Listy waiting for a week.
        @Test func testAReplyHasToComeSometime() {
            #expect(HTTP.session.configuration.timeoutIntervalForResource <= 300)
        }

        @Test func testWhatARequestCarriesStaysWithTheAddressItWasFor() throws {
            let first = URL(string: "https://service.example/token")
            func post(_ to: String) -> URLRequest {
                var r = URLRequest(url: URL(string: to)!)
                r.httpMethod = "POST"
                r.httpBody = Data("code=secret".utf8)
                return r
            }
            #expect(SafeRedirects.next(post("https://elsewhere.example/token"), from: first) == nil)
            #expect(SafeRedirects.next(post("https://service.example/token2"), from: first) != nil)
        }

        // MARK: The lock

        @Test func testListySaysOnceThatItsLocked() throws {
            let name = "listy-safety-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            let key = Curve25519.Signing.PrivateKey().publicKey
            let gate = AccessGate(release: "1.2.0", publicKey: key, defaults: defaults)
            var locked = 0, closed = 0
            gate.onLocked = { locked += 1 }
            gate.onClose = { closed += 1 }
            gate.evaluate()
            gate.evaluate()
            #expect(locked == 1, "also when it was never open")
            #expect(closed == 0)
        }

        // MARK: Your files

        @Test func testAFileThatCantBeReadIsKept() throws {
            try withFolder { dir in
                let broken = Data("[{\"title\": \"Case stu".utf8)
                try broken.write(to: dir.appendingPathComponent(ManualTaskFile.name))
                #expect(ManualTaskFile.load().isEmpty)
                let aside = dir.appendingPathComponent(ManualTaskFile.name + Storage.kept)
                #expect(!FileManager.default.fileExists(atPath: aside.path), "nothing moves until something would replace it")
                ManualTaskFile.save([])
                let kept = try Data(contentsOf: aside)
                #expect(kept == broken, "the save after it doesn't take it away")
                ManualTaskFile.save([])
                #expect(!FileManager.default.fileExists(atPath: aside.path + "-2"), "once is enough")
                Storage.deleteAllData(includingPrep: false)
                #expect(!FileManager.default.fileExists(atPath: aside.path), "unless you delete everything")
            }
        }

        @Test func testKeptFilesNeverReplaceEachOther() throws {
            try withFolder { dir in
                let file = dir.appendingPathComponent("notes.json")
                let first = Storage.keptURL(for: file)
                #expect(first.lastPathComponent == "notes.json.kept")
                try Data("1".utf8).write(to: first)
                #expect(Storage.keptURL(for: file).lastPathComponent == "notes.json.kept-2")
            }
        }

        /// A tick on one Mac stays when you tick something else on the other.
        @Test func testATickFromAnotherMacIsntLost() throws {
            try withFolder { dir in
                Sounds.enabled = false
                defer { Sounds.enabled = true }
                func done(_ id: String) -> CompletedTask {
                    CompletedTask(id: id, title: id, course: nil, due: Date(), completedAt: Date())
                }
                Storage.save([done("here")], to: "completed.json")
                let store = CompletionStore(demo: true)
                #expect(store.isDone(key: "here"))
                Storage.save([done("here"), done("there")], to: "completed.json")
                let file = dir.appendingPathComponent("completed.json").path
                try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: file)
                store.undo("here")
                #expect(!store.isDone(key: "here"))
                #expect(store.isDone(key: "there"))
                let saved = (Storage.load([CompletedTask].self, from: "completed.json") ?? []).map { $0.id }
                #expect(saved == ["there"])
            }
        }

        @Test func testNotesFromTwoMacsComeTogether() {
            func note(_ id: String, _ text: String) -> StickyNote {
                var n = StickyNote(content: .text, style: NoteStyle(paper: 0xFFF1B8), text: text)
                n.id = id
                return n
            }
            let base = [note("a", "a"), note("b", "b"), note("c", "c"), note("d", "d")]
            // Here: a is rewritten, b thrown away, e is new. There: c is rewritten, d thrown away, f is new.
            let mine = [note("a", "a here"), note("c", "c"), note("d", "d"), note("e", "e")]
            let theirs = [note("a", "a"), note("b", "b"), note("c", "c there"), note("f", "f")]
            let both = StickyNote.merged(base: base, mine: mine, theirs: theirs).map { $0.text }
            #expect(both == ["a here", "c there", "f", "e"])
            let same = StickyNote.merged(base: base, mine: base, theirs: base)
            #expect(same == base)
        }

        /// A note you throw away here stays away, unless words were written on it on your other Mac.
        @Test func testWordsWrittenOnAnotherMacAreNotThrownAway() {
            let note = StickyNote(content: .text, style: NoteStyle(paper: 0xFFF1B8), text: "old words")
            var moved = note, written = note
            moved.frame = NoteFrame(NSRect(x: 500, y: 300, width: 260, height: 230))
            written.text = "new words"
            #expect(StickyNote.merged(base: [note], mine: [], theirs: [moved]).isEmpty)
            #expect(StickyNote.merged(base: [note], mine: [], theirs: [written]) == [written])
        }

        /// Moving a note on one Mac doesn't take back what you wrote on it on the other.
        @Test func testANotesPartsComeTogether() {
            var note = StickyNote(content: .text, style: NoteStyle(paper: 0xFFF1B8), text: "old words")
            note.frame = NoteFrame(NSRect(x: 0, y: 0, width: 260, height: 230))
            var moved = note, written = note
            moved.frame = NoteFrame(NSRect(x: 500, y: 300, width: 260, height: 230))
            moved.style.tilt = 2
            written.text = "new words"
            written.onDesktop = false
            let both = StickyNote.merged(base: [note], mine: [moved], theirs: [written])
            #expect(both.count == 1)
            #expect(both.first?.text == "new words")
            #expect(both.first?.onDesktop == false)
            #expect(both.first?.frame == moved.frame)
            #expect(both.first?.style == moved.style)
        }

        /// Two Macs with one iCloud Drive: what you add on one is still there after you change something on the other.
        @Test func testATaskFromAnotherMacIsntLost() throws {
            try withFolder { dir in
                var c = Config()
                c.soundEffects = false
                let settings = ConfigStore(demo: true, initial: c)
                defer { Sounds.enabled = true }
                let engine = SyncEngine(config: settings, apple: AppleCalendarService())
                func task(_ title: String) -> ManualTask {
                    var t = ManualTask(due: Date().addingTimeInterval(86_400))
                    t.title = title
                    return t
                }
                let here = task("Here"), there = task("There")
                engine.saveManual(here)
                // The other Mac saves its own, a moment later.
                Storage.save([here, there], to: ManualTaskFile.name)
                let file = dir.appendingPathComponent(ManualTaskFile.name).path
                try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: file)
                engine.saveManual(task("Later"))
                let saved = Set((Storage.load([ManualTask].self, from: ManualTaskFile.name) ?? []).map { $0.title })
                #expect(saved == ["Here", "There", "Later"])
            }
        }

        /// What you add is there to be done, even when you've just finished one that looks the same.
        @Test func testATaskYouAddIsNeverDoneAlready() throws {
            try withFolder { _ in
                var c = Config()
                c.soundEffects = false
                let settings = ConfigStore(demo: true, initial: c)
                defer { Sounds.enabled = true }
                let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true)
                let done = CompletionStore(demo: true)
                engine.completions = done
                let due = Date().addingTimeInterval(2 * 86_400)
                var school = SourceEntry(id: "canvas:quiz:4", source: .canvas, title: "Quiz 4: Ratio Analysis", start: due)
                school.course = "FDNACCT"
                school.kind = "Quiz"
                func mine(_ title: String) -> ManualTask {
                    var t = ManualTask(due: due)
                    t.title = title
                    t.course = "FDNACCT"
                    t.kind = "Quiz"
                    return t
                }
                engine.loadDemo(dated: [school], undated: [])

                // While it's still to be done, the one you add goes with it.
                let first = mine("Quiz")
                engine.saveManual(first)
                #expect(engine.groups.count == 1)
                done.toggle(engine.groups[0], cal: settings.calendar, spike: false)
                engine.regroup()
                #expect(engine.groups.count == 1, "finished together")
                #expect(done.isDone(engine.groups[0]))

                let second = mine("Quiz")
                engine.saveManual(second)
                let open = engine.groups.filter { !done.isDone($0) }
                #expect(open.map(\.title) == ["Quiz"])
                #expect(open.first?.taskKey == second.id)
                engine.regroup()
                #expect(engine.groups.count == 2, "it stays that way")
                // Changing the one that's finished doesn't bring it back.
                engine.saveManual(first)
                #expect(engine.groups.filter { !done.isDone($0) }.count == 1)
            }
        }

        /// Renaming a station keeps your tasks in it, and shows what another Mac added meanwhile.
        @Test func testRenamingAStationKeepsItsTasks() throws {
            try withFolder { dir in
                var c = Config()
                c.soundEffects = false
                c.stations = [StationDef(id: "lab", name: "Lab", color: 0xD7ECE7)] + StationDef.defaults
                let settings = ConfigStore(demo: true, initial: c)
                defer { Sounds.enabled = true }
                let engine = SyncEngine(config: settings, apple: AppleCalendarService())
                func task(_ title: String, _ station: String?) -> ManualTask {
                    var t = ManualTask(due: Date().addingTimeInterval(86_400))
                    t.title = title
                    t.stationID = station
                    return t
                }
                @MainActor func rename(_ id: String, _ name: String) {
                    for i in settings.config.stations.indices where settings.config.stations[i].id == id {
                        settings.config.stations[i].name = name
                    }
                    engine.renameStation(id: id, to: name)
                }
                @MainActor func station(_ title: String) -> String? {
                    engine.groups.first { $0.title == title }.map { Rail.station($0, Stations.list(settings.config)).id }
                }
                let here = task("Chapter 4", "lab")
                engine.saveManual(here)
                #expect(station("Chapter 4") == "lab")
                rename("lab", "Practical")
                #expect(station("Chapter 4") == "lab", "it stays where you put it")

                // The other Mac adds one, and here a station with nothing in it is renamed.
                Storage.save([here, task("From there", nil)], to: ManualTaskFile.name)
                let file = dir.appendingPathComponent(ManualTaskFile.name).path
                try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: file)
                rename("discussion", "Forum")
                #expect(station("From there") != nil, "it shows straight away")
            }
        }

        // MARK: How long is left

        @Test func testDaysLeftGoByTheCalendar() throws {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try #require(TimeZone(identifier: "Asia/Manila"))
            func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
                cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
            }
            let now = at(23, 11, 50)
            func left(_ to: Date) -> String { Countdown.text(to: to, now: now, cal: cal) }
            #expect(left(at(23, 23, 59)) == "in 12 hours")
            #expect(left(at(24, 23, 59)) == "in 1 day", "tomorrow night")
            #expect(left(at(27, 10)) == "in 4 days")
            #expect(left(at(28, 23, 59)) == "in 5 days")
            #expect(left(at(23, 10, 50)) == "1 hour late")
            #expect(left(at(22, 9)) == "1 day late")
        }

        // MARK: "All clear" only when it is

        @Test func testAFailedConnectionNeverLooksLikeNothingToDo() {
            func why(_ any: Bool = true, everRead: Bool = true, problem: String? = nil) -> EmptyReason {
                EmptyReason.of(anySource: any, everRead: everRead, problem: problem)
            }
            #expect(why() == .clear)
            #expect(why(false, everRead: false) == .clear, "only tasks of your own: nothing can go wrong")
            #expect(why(problem: "Offline") == .trouble("Offline"))
            #expect(why(everRead: false) == .reading)
            #expect(EmptyReason.trouble("Offline").detail == "Offline")
        }

        @Test func testYourCalendarsAreAllThatsRead() {
            var c = Config()
            #expect(!c.readsAnything)
            c.appleEnabled = true
            #expect(c.readsAnything)
            #expect(SourceKind.services == [.apple])
        }

        /// macOS runs these from the lock screen too, unless they say not to.
        @Test func testNothingAboutYourTasksWorksFromTheLockScreen() {
            let intents: [any AppIntent.Type] = [AddTaskIntent.self, NextUpIntent.self, ServeNextIntent.self, GetCookingIntent.self]
            for i in intents { #expect(i.authenticationPolicy == .requiresAuthentication, "\(i)") }
            for b in Notice.Button.allCases {
                #expect(Notice.options(b).contains(.authenticationRequired) == (b != .again), "\(b)")
            }
        }
    }
}

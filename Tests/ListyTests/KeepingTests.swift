import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Your files when you change where they're kept.
    @MainActor
    struct KeepingTests {
        // MARK: Where your files are

        /// Two empty folders, thrown away afterwards. (And nothing is known of an iCloud Drive yet.)
        func withFolders(_ body: (URL, URL) throws -> Void) throws {
            let fm = FileManager.default
            let top = fm.temporaryDirectory.appendingPathComponent("listy-keeping-\(UUID().uuidString)")
            let a = top.appendingPathComponent("a"), b = top.appendingPathComponent("b")
            for folder in [a, b] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
            UserDefaults.standard.removeObject(forKey: "filesInICloudDrive")
            defer { try? fm.removeItem(at: top) }
            try body(a, b)
        }

        func text(_ folder: URL, _ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }

        func write(_ words: String, _ folder: URL, _ name: String, daysAgo: Double = 0) throws {
            let file = folder.appendingPathComponent(name)
            try Data(words.utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-daysAgo * 86_400)], ofItemAtPath: file.path)
        }

        /// Leaving iCloud Drive on one Mac used to take the only copy away from the others.
        @Test func testLeavingICloudLeavesACopyForYourOtherMacs() throws {
            try withFolders { drive, mac in
                try write("notes", drive, "notes.json")
                try Storage.bring(["notes.json", "tickets.json"], from: drive, to: mac, leaving: true)
                #expect(text(mac, "notes.json") == "notes")
                #expect(text(drive, "notes.json") == "notes")
                #expect(text(mac, "tickets.json") == nil)
                // The other way nothing stays behind.
                try write("steps", mac, "tickets.json")
                try Storage.bring(["tickets.json"], from: mac, to: drive, leaving: false)
                #expect(text(drive, "tickets.json") == "steps")
                #expect(text(mac, "tickets.json") == nil)
            }
        }

        @Test func testTheNewerOneIsUsedAndTheOtherKept() throws {
            try withFolders { from, to in
                try write("new", from, "notes.json")
                try write("old", to, "notes.json", daysAgo: 2)
                try write("old", from, "tickets.json", daysAgo: 2)
                try write("new", to, "tickets.json")
                try Storage.bring(["notes.json", "tickets.json"], from: from, to: to, leaving: false)
                for name in ["notes.json", "tickets.json"] {
                    #expect(text(to, name) == "new")
                    #expect(text(to, name + Storage.kept) == "old")
                    #expect(text(from, name) == nil)
                }
            }
        }

        /// One that can't be copied used to leave the ones before it in the new place, where nothing looked for them.
        @Test func testWhenOneCannotBeCopiedAllStayWhereTheyWere() throws {
            try withFolders { from, to in
                try write("new notes", from, "notes.json")
                try write("old notes", to, "notes.json", daysAgo: 2)
                try write("steps", from, "tickets.json")
                let locked = from.appendingPathComponent("tickets.json").path
                try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
                defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked) }
                #expect(throws: (any Error).self) { try Storage.bring(["notes.json", "tickets.json"], from: from, to: to, leaving: false) }
                #expect(text(from, "notes.json") == "new notes")
                #expect(text(to, "notes.json") == "old notes")
                #expect(try FileManager.default.contentsOfDirectory(atPath: to.path) == ["notes.json"])
            }
        }

        /// What you add while iCloud Drive is off is on this Mac. It used to be gone from your list once it was back on.
        @Test func testWhatYouDidWhileICloudDriveWasOffGoesThere() throws {
            try withFolders { drive, _ in
                let before = (Storage.demoFolder, Storage.current, Storage.drivePlace), fm = FileManager.default
                let here = Storage.applicationSupport
                defer {
                    (Storage.demoFolder, Storage.current, Storage.drivePlace) = before
                    for name in Storage.dataFiles { try? fm.removeItem(at: here.appendingPathComponent(name)) }
                }
                Storage.demoFolder = nil
                Storage.current = .iCloud
                Storage.drivePlace = drive
                let due = Date(timeIntervalSince1970: 1_800_000_000)
                let old = ManualTask(title: "Before", due: due), new = ManualTask(title: "Meanwhile", due: due)
                func slip(_ id: String, _ after: Double) -> SpikeSlip {
                    SpikeSlip(id: id, title: id, course: nil, kind: "Quiz", at: due.addingTimeInterval(after), angle: 0)
                }
                var there = TicketExtras(), meanwhile = TicketExtras()
                there.spike = [slip("earlier", 0), slip("on your other Mac", 20)]
                meanwhile.spike = [slip("earlier", 0), slip("burned on your other Mac", 5), slip(new.id, 10)]
                ManualTaskFile.save([old])
                Storage.save(there, to: "tickets.json")
                Storage.drivePlace = drive.appendingPathComponent("gone")
                ManualTaskFile.save([new])
                Storage.save(meanwhile, to: "tickets.json")
                Storage.save([CompletedTask(id: new.id, title: new.title, due: due, completedAt: due)], to: "completed.json")
                #expect(fm.fileExists(atPath: here.appendingPathComponent(ManualTaskFile.name).path))

                Storage.drivePlace = drive
                let store = ConfigStore(demo: true, initial: { var c = Config(); c.dataLocation = .iCloud; return c }())
                let engine = SyncEngine(config: store, apple: AppleCalendarService()), done = CompletionStore(demo: true)
                engine.completions = done
                #expect(WhileOff.bring(into: engine))
                #expect(engine.manualTasks.map(\.title) == ["Before", "Meanwhile"])
                #expect(ManualTaskFile.load().map(\.title) == ["Before", "Meanwhile"], "in iCloud Drive")
                #expect(engine.manualTasks.allSatisfy { $0.board == nil }, "none of them is pinned up by this")
                #expect(done.isDone(key: new.id))
                #expect(done.spike.map(\.id) == ["earlier", new.id, "on your other Mac"], "its ticket is on the spike")
                #expect(!fm.fileExists(atPath: here.appendingPathComponent(ManualTaskFile.name).path), "and not here any more")
                #expect(!WhileOff.bring(into: engine), "only once")
            }
        }

        /// What you changed on a task that's in iCloud Drive already, and what you wrote on it, comes along too. Nothing that was
        /// there goes.
        @Test func testWhatYouChangedWhileICloudDriveWasOffGoesThere() throws {
            try withFolders { drive, _ in
                let before = (Storage.demoFolder, Storage.current, Storage.drivePlace), fm = FileManager.default
                let here = Storage.applicationSupport
                defer {
                    (Storage.demoFolder, Storage.current, Storage.drivePlace) = before
                    for name in Storage.dataFiles { try? fm.removeItem(at: here.appendingPathComponent(name)) }
                }
                Storage.demoFolder = nil
                Storage.current = .iCloud
                Storage.drivePlace = drive
                let due = Date(timeIntervalSince1970: 1_800_000_000)
                let old = ManualTask(title: "Essay", due: due)
                var changed = old
                changed.title = "Final essay"
                changed.due = due.addingTimeInterval(86_400)
                var there = TicketExtras(), meanwhile = TicketExtras()
                there.steps[old.id] = [TicketStep(text: "Outline")]
                there.notes[old.id] = "Ask for the rubric"
                meanwhile.steps[old.id] = [TicketStep(text: "Outline", done: true), TicketStep(text: "Sources")]
                meanwhile.notes[old.id] = "Room 302"
                ManualTaskFile.save([old])
                Storage.save(there, to: "tickets.json")
                try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: Storage.url(ManualTaskFile.name).path)
                Storage.drivePlace = drive.appendingPathComponent("gone")
                ManualTaskFile.save([changed])
                Storage.save(meanwhile, to: "tickets.json")

                Storage.drivePlace = drive
                let store = ConfigStore(demo: true, initial: { var c = Config(); c.dataLocation = .iCloud; return c }())
                let engine = SyncEngine(config: store, apple: AppleCalendarService()), done = CompletionStore(demo: true)
                engine.reloadManual()
                engine.completions = done
                done.catchUp()
                #expect(engine.manualTasks.map(\.title) == ["Essay"])
                #expect(WhileOff.bring(into: engine))
                #expect(engine.manualTasks.map(\.title) == ["Final essay"])
                #expect(ManualTaskFile.load().map(\.due) == [changed.due])
                #expect(done.extras.steps[old.id]?.map(\.text) == ["Outline", "Sources"])
                #expect(done.extras.steps[old.id]?.first?.done == true)
                #expect(done.extras.notes[old.id] == "Ask for the rubric\nRoom 302")
            }
        }

        /// With only your calendars' tasks in iCloud Drive there's no file with your own in it. One you added while it was off
        /// never got there. One that's only late is waited for.
        @Test func testTheFirstTaskYouAddWhileICloudDriveIsOffGoesThereToo() throws {
            try withFolders { drive, _ in
                let before = (Storage.demoFolder, Storage.current, Storage.drivePlace), fm = FileManager.default
                let here = Storage.applicationSupport
                defer {
                    (Storage.demoFolder, Storage.current, Storage.drivePlace) = before
                    for name in Storage.dataFiles { try? fm.removeItem(at: here.appendingPathComponent(name)) }
                }
                Storage.demoFolder = nil
                Storage.current = .iCloud
                Storage.drivePlace = drive
                let due = Date(timeIntervalSince1970: 1_800_000_000), away = drive.appendingPathComponent("gone")
                Storage.save([CompletedTask(id: "quiz", title: "Quiz", due: due, completedAt: due)], to: "completed.json")
                let store = ConfigStore(demo: true, initial: { var c = Config(); c.dataLocation = .iCloud; return c }())
                let engine = SyncEngine(config: store, apple: AppleCalendarService()), done = CompletionStore(demo: true)
                engine.reloadManual()
                engine.completions = done
                #expect(!WhileOff.bring(into: engine), "nothing is waiting")

                // Listy stays open all the time.
                Storage.drivePlace = away
                engine.saveManual(ManualTask(title: "First", due: due))
                #expect(fm.fileExists(atPath: here.appendingPathComponent(ManualTaskFile.name).path))
                Storage.drivePlace = drive
                let ticks = Storage.url("completed.json"), late = drive.appendingPathComponent("late")
                try fm.moveItem(at: ticks, to: late)
                #expect(!WhileOff.bring(into: engine), "what was there before isn't here yet")
                #expect(!fm.fileExists(atPath: Storage.url(ManualTaskFile.name).path) && !fm.fileExists(atPath: ticks.path))
                try fm.moveItem(at: late, to: ticks)
                #expect(WhileOff.bring(into: engine))
                #expect(engine.manualTasks.map(\.title) == ["First"])
                #expect(ManualTaskFile.load().map(\.title) == ["First"], "in iCloud Drive")
                #expect(done.isDone(key: "quiz"))
                #expect(!fm.fileExists(atPath: here.appendingPathComponent(ManualTaskFile.name).path), "and not here any more")

                // From now on there is one, so it's waited for.
                #expect(!WhileOff.bring(into: engine), "only once")
                Storage.drivePlace = away
                engine.saveManual(ManualTask(title: "Second", due: due))
                Storage.drivePlace = drive
                let file = Storage.url(ManualTaskFile.name)
                try fm.moveItem(at: file, to: late)
                #expect(!WhileOff.bring(into: engine))
                #expect(!fm.fileExists(atPath: file.path), "nothing is written in its place")
                try fm.moveItem(at: late, to: file)
                try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: file.path)
                engine.reloadManual()
                #expect(WhileOff.bring(into: engine))
                #expect(ManualTaskFile.load().map(\.title) == ["First", "Second"])
            }
        }

        /// Right after you choose iCloud Drive it may go off, before Listy has looked there again.
        @Test func testICloudDriveGoesOffRightAfterYouChooseIt() throws {
            try withFolders { drive, _ in
                let before = (Storage.demoFolder, Storage.current, Storage.drivePlace), fm = FileManager.default
                let here = Storage.applicationSupport
                defer {
                    (Storage.demoFolder, Storage.current, Storage.drivePlace) = before
                    for name in Storage.dataFiles { try? fm.removeItem(at: here.appendingPathComponent(name)) }
                }
                Storage.demoFolder = nil
                Storage.current = .thisMac
                Storage.drivePlace = drive
                let due = Date(timeIntervalSince1970: 1_800_000_000)
                Storage.save([CompletedTask(id: "quiz", title: "Quiz", due: due, completedAt: due)], to: "completed.json")
                try Storage.move(from: .thisMac, to: .iCloud)
                Storage.current = .iCloud
                let store = ConfigStore(demo: true, initial: { var c = Config(); c.dataLocation = .iCloud; return c }())
                let engine = SyncEngine(config: store, apple: AppleCalendarService()), done = CompletionStore(demo: true)
                engine.completions = done

                Storage.drivePlace = drive.appendingPathComponent("gone")
                engine.saveManual(ManualTask(title: "First", due: due))
                Storage.drivePlace = drive
                #expect(WhileOff.bring(into: engine))
                #expect(ManualTaskFile.load().map(\.title) == ["First"], "in iCloud Drive")
                #expect(done.isDone(key: "quiz") || Storage.load([CompletedTask].self, from: "completed.json")?.map(\.id) == ["quiz"])
            }
        }

        /// What you deleted or took back while iCloud Drive was off used to come back with it.
        @Test func testWhatYouDeletedWhileICloudDriveWasOffStaysAway() throws {
            try withFolders { drive, _ in
                let before = (Storage.demoFolder, Storage.current, Storage.drivePlace), fm = FileManager.default
                let here = Storage.applicationSupport
                defer {
                    (Storage.demoFolder, Storage.current, Storage.drivePlace) = before
                    for name in Storage.dataFiles { try? fm.removeItem(at: here.appendingPathComponent(name)) }
                }
                Storage.demoFolder = nil
                Storage.current = .iCloud
                Storage.drivePlace = drive
                let due = Date(timeIntervalSince1970: 1_800_000_000), long = Date().addingTimeInterval(-3600)
                let names = ["Stays", "Deleted", "Back with Undo", "Changed on the other Mac", "Ticked by mistake", "Skipped"]
                let all = names.map { ManualTask(id: "manual:" + $0, title: $0, due: due) }
                func id(_ name: String) -> String { "manual:" + name }
                var there = TicketExtras()
                there.voided[id("Skipped")] = long
                there.spike = [SpikeSlip(id: id("Ticked by mistake"), title: "", course: nil, kind: "Quiz", at: long, angle: 0)]
                ManualTaskFile.save(all)
                Storage.save(there, to: "tickets.json")
                Storage.save([CompletedTask(id: id("Ticked by mistake"), title: "", due: due, completedAt: long)], to: "completed.json")

                let store = ConfigStore(demo: true, initial: { var c = Config(); c.dataLocation = .iCloud; return c }())
                let engine = SyncEngine(config: store, apple: AppleCalendarService()), done = CompletionStore(demo: true)
                engine.reloadManual()
                engine.completions = done

                // With iCloud Drive on, nothing is written down.
                engine.saveManual(ManualTask(id: "manual:x", title: "x", due: due))
                engine.deleteManual(id: "manual:x")
                #expect(!fm.fileExists(atPath: here.appendingPathComponent(WhileOff.name).path))

                Storage.drivePlace = drive.appendingPathComponent("gone")
                for name in ["Deleted", "Back with Undo", "Changed on the other Mac"] { engine.deleteManual(id: id(name)) }
                engine.saveManual(all[2])
                done.undo(id("Ticked by mistake"))
                done.release(id("Skipped"))

                // Meanwhile on the other Mac.
                Storage.drivePlace = drive
                var theirs = all
                theirs[3].title = "Changed there"
                let file = Storage.url(ManualTaskFile.name), coder = JSONEncoder()
                coder.dateEncodingStrategy = .iso8601
                try coder.encode(theirs).write(to: file)
                try fm.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: file.path)

                engine.reloadManual()
                done.reload()
                #expect(engine.manualTasks.count == 6 && done.isDone(key: id("Ticked by mistake")), "that's how it is in iCloud Drive")
                #expect(WhileOff.bring(into: engine))
                #expect(Set(engine.manualTasks.map(\.title)) == ["Stays", "Back with Undo", "Changed there", "Ticked by mistake", "Skipped"])
                #expect(Set(ManualTaskFile.load().map(\.title)) == Set(engine.manualTasks.map(\.title)), "in iCloud Drive too")
                #expect(!done.isDone(key: id("Ticked by mistake")))
                #expect(done.spike.isEmpty)
                #expect(done.extras.voided.isEmpty)
                #expect(!fm.fileExists(atPath: here.appendingPathComponent(WhileOff.name).path))
                #expect(!WhileOff.bring(into: engine), "only once")
            }
        }

        /// Opened from the .dmg and then from Applications, the last one stays.
        @Test func testOnlyTheListyYouOpenedLastStays() {
            func copy(_ pid: pid_t, _ path: String, _ at: Double?) -> OneListy.Copy {
                OneListy.Copy(pid: pid, path: path, since: at.map { Date(timeIntervalSince1970: $0) })
            }
            let me = copy(50, "/Applications/Listy.app", 100), disk = copy(40, "/Volumes/Listy/Listy.app", 90)
            #expect(OneListy.older([me, disk], than: me) == [disk])
            #expect(OneListy.older([me, disk], than: disk).isEmpty)
            #expect(OneListy.older([me, copy(40, "/Applications/Listy.app", 90)], than: me).isEmpty, "the same one")
            #expect(OneListy.older([me, copy(40, "/Volumes/Listy/Listy.app", nil)], than: me).count == 1)
        }

        /// With iCloud Drive turned off, the lists are empty for a reason.
        @Test func testICloudDriveTurnedOffIsSaid() throws {
            try withFolders { drive, _ in
                let before = (Storage.demoFolder, Storage.current, Storage.drivePlace)
                defer { (Storage.demoFolder, Storage.current, Storage.drivePlace) = before }
                Storage.demoFolder = nil
                Storage.current = .iCloud
                Storage.drivePlace = drive
                #expect(!Storage.driveIsOff)
                Storage.drivePlace = drive.appendingPathComponent("gone")
                #expect(Storage.driveIsOff)
                #expect(Storage.trouble?.contains("iCloud Drive, which is turned off") == true)
                Storage.current = .thisMac
                #expect(!Storage.driveIsOff)
            }
        }
    }
}

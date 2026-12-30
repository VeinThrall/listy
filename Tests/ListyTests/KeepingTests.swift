import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Your files when you change where they're kept.
    @MainActor
    struct KeepingTests {
        // MARK: Where your files are

        /// Two empty folders, thrown away afterwards.
        func withFolders(_ body: (URL, URL) throws -> Void) throws {
            let fm = FileManager.default
            let top = fm.temporaryDirectory.appendingPathComponent("listy-keeping-\(UUID().uuidString)")
            let a = top.appendingPathComponent("a"), b = top.appendingPathComponent("b")
            for folder in [a, b] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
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

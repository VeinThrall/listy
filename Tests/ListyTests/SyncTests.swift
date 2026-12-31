import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The launch cache, and the Tasks page view setting.
    @MainActor
    struct SyncTests {
        func entry(_ id: String, _ source: SourceKind, course: String?, title: String = "Task") -> SourceEntry {
            var e = SourceEntry(id: id, source: source, title: title, start: Date(timeIntervalSince1970: 1_800_000_000))
            e.course = course
            return e
        }

        // MARK: Launch cache

        @Test func testSourceEntriesSaveAndLoadExactly() throws {
            var e = entry("apple:1", .apple, course: "FDNACCT", title: "Problem set 2")
            e.end = Date(timeIntervalSince1970: 1_800_003_600)
            e.kind = "Assignment"
            e.detail = "Read chapter 4"
            e.undated = false
            let cache = SourceCache(dated: [e], saved: Date(timeIntervalSince1970: 1_800_000_000))
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let back = try dec.decode(SourceCache.self, from: enc.encode(cache))
            #expect(back.dated == [e])
            #expect(back.saved == cache.saved)
        }

        /// One line from a place Listy doesn't know never takes the rest of the list with it.
        @Test func testTheCacheLeavesOutWhatItDoesntKnow() throws {
            let cache = SourceCache(dated: [entry("apple:1", .apple, course: nil), entry("apple:2", .apple, course: nil)], saved: Date())
            let saved = String(decoding: try JSONEncoder().encode(cache), as: UTF8.self)
            let first = try #require(saved.range(of: "\"source\":\"apple\""))
            let odd = saved.replacingCharacters(in: first, with: "\"source\":\"somewhere\"")
            #expect(try JSONDecoder().decode(SourceCache.self, from: Data(odd.utf8)).dated.count == 1)
        }

        /// What's written on your calendar's events stays with macOS, which guards it. The file has only what's due and when.
        @Test func testNotesOnYourCalendarArentWrittenToAFile() {
            var mine = entry("apple:1", .apple, course: nil, title: "Quiz 4")
            mine.note = "Room 204, bring your ID"
            let bare = SourceCache(dated: [mine], saved: Date()).bare
            #expect(bare.dated.map(\.title) == ["Quiz 4"])
            #expect(bare.dated.allSatisfy { $0.note == nil })
        }

        @Test func testTheCacheIsADataFile() {
            #expect(Storage.dataFiles.contains(SourceCache.file), "deleted by Delete all my data")
        }

        // MARK: Following redirects

        @Test func testSignInsStayBehindWhenARequestIsSentOn() throws {
            let school = URL(string: "https://dlsu.instructure.com/files/1/download")
            func request(_ to: String) -> URLRequest {
                var r = URLRequest(url: URL(string: to)!)
                r.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
                r.setValue("canvas_session=secret", forHTTPHeaderField: "Cookie")
                r.setValue("application/json", forHTTPHeaderField: "Accept")
                return r
            }
            let away = try #require(SafeRedirects.next(request("https://files.example.net/signed?x=1"), from: school))
            #expect(away.value(forHTTPHeaderField: "Authorization") == nil)
            #expect(away.value(forHTTPHeaderField: "Cookie") == nil)
            #expect(away.value(forHTTPHeaderField: "Accept") == "application/json")
            let same = try #require(SafeRedirects.next(request("https://DLSU.instructure.com/files/1"), from: school))
            #expect(same.value(forHTTPHeaderField: "Cookie") != nil, "the school's own address still gets it")
            #expect(SafeRedirects.next(request("http://dlsu.instructure.com/files/1"), from: school) == nil, "never over plain http")
            let asked = #selector(URLSessionTaskDelegate.urlSession(_:task:willPerformHTTPRedirection:newRequest:completionHandler:))
            #expect(SafeRedirects.shared.responds(to: asked), "macOS asks it before following one")
        }

        // MARK: Settings

        @Test func testNewSettingsHaveSafeDefaults() throws {
            let c = Config()
            #expect(c.tasksView == .rail)
            #expect(!c.tasksViewAsked, "asked the first time you open Tasks")
            let old = try JSONDecoder().decode(Config.self, from: Data("{\"cookMinutes\":30}".utf8))
            #expect(old.tasksView == .rail)
            var changed = Config()
            changed.tasksView = .both
            changed.tasksViewAsked = true
            let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(changed))
            #expect(back.tasksView == .both)
            #expect(back.tasksViewAsked)
            #expect(TasksView.allCases.map(\.rawValue) == ["rail", "notes", "both"])
        }

        @MainActor
        @Test func testYourOwnTasksGoToTheNotesInRailPlusNotes() {
            let mine = DeadlineGroup(entries: [entry("manual:1", .manual, course: nil)])
            let school = DeadlineGroup(entries: [entry("apple:1", .apple, course: "FDNACCT")])
            let both = DeadlineGroup(entries: [entry("manual:2", .manual, course: nil), entry("apple:2", .apple, course: "FDNACCT")])
            #expect(RailView.isMine(mine))
            #expect(!RailView.isMine(school))
            #expect(!RailView.isMine(both), "a task also on a calendar stays on the rail")
        }
    }
}

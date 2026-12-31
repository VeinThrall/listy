import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Courses you can hide, the launch cache, and the Tasks page view setting.
    @MainActor
    struct SyncTests {
        func entry(_ id: String, _ source: SourceKind, course: String?, title: String = "Task") -> SourceEntry {
            var e = SourceEntry(id: id, source: source, title: title, start: Date(timeIntervalSince1970: 1_800_000_000))
            e.course = course
            return e
        }

        // MARK: Courses

        @Test func testCoursesAreFoundOncePerName() {
            let list = [
                entry("1", .canvas, course: "FDNACCT"), entry("2", .canvas, course: "FDNACCT"),
                entry("3", .gmail, course: "FDNACCT"), entry("4", .canvas, course: "NSTP101"),
                entry("5", .canvas, course: nil), entry("6", .manual, course: "MY OWN"), entry("7", .classroom, course: "  ")
            ]
            let found = CourseInfo.found(in: list)
            #expect(found.map(\.name) == ["FDNACCT", "NSTP101"], "A to Z, no blanks, not your own tasks")
            #expect(found.first?.count == 3)
            #expect(found.first?.sources == [.canvas, .gmail])
            #expect(found.first?.from.contains("AnimoSpace") == true)
        }

        @Test func testHiddenCoursesLeaveEverywhereButYourOwnTasksStay() {
            let list = [
                entry("1", .canvas, course: "FDNACCT"), entry("2", .classroom, course: "FDNACCT"),
                entry("3", .canvas, course: "NSTP101"), entry("4", .canvas, course: nil),
                entry("5", .manual, course: "FDNACCT")
            ]
            let shown = CourseInfo.visible(list, hiding: ["FDNACCT"])
            #expect(shown.map(\.id) == ["3", "4", "5"])
            #expect(CourseInfo.visible(list, hiding: []).count == 5, "nothing hidden: everything shows")
        }

        // MARK: Launch cache

        @Test func testSourceEntriesSaveAndLoadExactly() throws {
            var e = entry("canvas:1", .canvas, course: "FDNACCT", title: "Problem set 2")
            e.end = Date(timeIntervalSince1970: 1_800_003_600)
            e.kind = "Assignment"
            e.webURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/2")
            e.detail = "Read chapter 4"
            e.done = true
            e.undated = false
            let cache = SourceCache(dated: [e], undated: [entry("canvas:u", .canvas, course: "NSTP101")], saved: Date(timeIntervalSince1970: 1_800_000_000))
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let back = try dec.decode(SourceCache.self, from: enc.encode(cache))
            #expect(back.dated == [e])
            #expect(back.undated.first?.course == "NSTP101")
            #expect(back.saved == cache.saved)
        }

        /// What's written on your calendar's events stays with macOS, which guards it. The file has only what's due and when.
        @Test func testNotesOnYourCalendarArentWrittenToAFile() {
            var mine = entry("apple:1", .apple, course: nil, title: "Quiz 4")
            mine.note = "Room 204, bring your ID"
            let bare = SourceCache(dated: [mine], undated: [mine], saved: Date()).bare
            #expect(bare.dated.map(\.title) == ["Quiz 4"])
            #expect(bare.dated.allSatisfy { $0.note == nil } && bare.undated.allSatisfy { $0.note == nil })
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
            #expect(c.hiddenCourses.isEmpty)
            #expect(c.knownCourses.isEmpty)
            let old = try JSONDecoder().decode(Config.self, from: Data("{\"cookMinutes\":30}".utf8))
            #expect(old.tasksView == .rail)
            #expect(old.hiddenCourses.isEmpty)
            var changed = Config()
            changed.tasksView = .both
            changed.tasksViewAsked = true
            changed.hiddenCourses = ["NSTP101"]
            changed.knownCourses = ["FDNACCT", "NSTP101"]
            let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(changed))
            #expect(back.tasksView == .both)
            #expect(back.tasksViewAsked)
            #expect(back.hiddenCourses == ["NSTP101"])
            #expect(back.knownCourses == ["FDNACCT", "NSTP101"])
            #expect(TasksView.allCases.map(\.rawValue) == ["rail", "notes", "both"])
        }

        @MainActor
        @Test func testYourOwnTasksGoToTheNotesInRailPlusNotes() {
            let mine = DeadlineGroup(entries: [entry("manual:1", .manual, course: nil)])
            let school = DeadlineGroup(entries: [entry("canvas:1", .canvas, course: "FDNACCT")])
            let both = DeadlineGroup(entries: [entry("manual:2", .manual, course: nil), entry("canvas:2", .canvas, course: "FDNACCT")])
            #expect(RailView.isMine(mine))
            #expect(!RailView.isMine(school))
            #expect(!RailView.isMine(both), "a task also on AnimoSpace stays on the rail")
        }
    }
}

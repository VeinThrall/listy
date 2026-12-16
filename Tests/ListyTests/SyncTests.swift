import XCTest
@testable import Listy

/// Courses you can hide, the launch cache, and the Tasks page view setting.
final class SyncTests: XCTestCase {
    func entry(_ id: String, _ source: SourceKind, course: String?, title: String = "Task") -> SourceEntry {
        var e = SourceEntry(id: id, source: source, title: title, start: Date(timeIntervalSince1970: 1_800_000_000))
        e.course = course
        return e
    }

    // MARK: Courses

    func testCoursesAreFoundOncePerName() {
        let list = [
            entry("1", .canvas, course: "FDNACCT"), entry("2", .canvas, course: "FDNACCT"),
            entry("3", .gmail, course: "FDNACCT"), entry("4", .canvas, course: "NSTP101"),
            entry("5", .canvas, course: nil), entry("6", .manual, course: "MY OWN"), entry("7", .classroom, course: "  ")
        ]
        let found = CourseInfo.found(in: list)
        XCTAssertEqual(found.map(\.name), ["FDNACCT", "NSTP101"], "A to Z, no blanks, not your own tasks")
        XCTAssertEqual(found.first?.count, 3)
        XCTAssertEqual(found.first?.sources, [.canvas, .gmail])
        XCTAssertTrue(found.first?.from.contains("AnimoSpace") == true)
    }

    func testHiddenCoursesLeaveEverywhereButYourOwnTasksStay() {
        let list = [
            entry("1", .canvas, course: "FDNACCT"), entry("2", .classroom, course: "FDNACCT"),
            entry("3", .canvas, course: "NSTP101"), entry("4", .canvas, course: nil),
            entry("5", .manual, course: "FDNACCT")
        ]
        let shown = CourseInfo.visible(list, hiding: ["FDNACCT"])
        XCTAssertEqual(shown.map(\.id), ["3", "4", "5"])
        XCTAssertEqual(CourseInfo.visible(list, hiding: []).count, 5, "nothing hidden: everything shows")
    }

    // MARK: Launch cache

    func testSourceEntriesSaveAndLoadExactly() throws {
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
        XCTAssertEqual(back.dated, [e])
        XCTAssertEqual(back.undated.first?.course, "NSTP101")
        XCTAssertEqual(back.saved, cache.saved)
    }

    func testTheCacheIsADataFile() {
        XCTAssertTrue(Storage.dataFiles.contains(SourceCache.file), "moved with your data and deleted by Delete all my data")
    }

    func testFailureNoteSaysWhatIsStillShown() {
        XCTAssertEqual(SyncEngine.failureNote("Offline.", keeping: nil), "Offline.")
        XCTAssertEqual(SyncEngine.failureNote("Offline.", keeping: []), "Offline.")
        let kept = [entry("1", .canvas, course: nil), entry("2", .canvas, course: nil)]
        XCTAssertEqual(SyncEngine.failureNote("Offline.", keeping: kept), "Offline. Showing the 2 from the last update.")
    }

    // MARK: Settings

    func testNewSettingsHaveSafeDefaults() throws {
        let c = Config()
        XCTAssertEqual(c.tasksView, .rail)
        XCTAssertFalse(c.tasksViewAsked, "asked the first time you open Tasks")
        XCTAssertTrue(c.hiddenCourses.isEmpty)
        XCTAssertTrue(c.knownCourses.isEmpty)
        let old = try JSONDecoder().decode(Config.self, from: Data("{\"notesOnDesktop\":true}".utf8))
        XCTAssertEqual(old.tasksView, .rail)
        XCTAssertTrue(old.hiddenCourses.isEmpty)
        var changed = Config()
        changed.tasksView = .both
        changed.tasksViewAsked = true
        changed.hiddenCourses = ["NSTP101"]
        changed.knownCourses = ["FDNACCT", "NSTP101"]
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(back.tasksView, .both)
        XCTAssertTrue(back.tasksViewAsked)
        XCTAssertEqual(back.hiddenCourses, ["NSTP101"])
        XCTAssertEqual(back.knownCourses, ["FDNACCT", "NSTP101"])
        XCTAssertEqual(TasksView.allCases.map(\.rawValue), ["rail", "notes", "both"])
    }

    @MainActor
    func testYourOwnTasksGoToTheNotesInRailPlusNotes() {
        let mine = DeadlineGroup(entries: [entry("manual:1", .manual, course: nil)])
        let school = DeadlineGroup(entries: [entry("canvas:1", .canvas, course: "FDNACCT")])
        let both = DeadlineGroup(entries: [entry("manual:2", .manual, course: nil), entry("canvas:2", .canvas, course: "FDNACCT")])
        XCTAssertTrue(RailView.isMine(mine))
        XCTAssertFalse(RailView.isMine(school))
        XCTAssertFalse(RailView.isMine(both), "a task also on AnimoSpace stays on the rail")
    }
}

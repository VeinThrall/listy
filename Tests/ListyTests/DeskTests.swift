import XCTest
@testable import Listy

/// Your tasks on your Mac's desktop: sticky notes, a rail, or both.
final class DeskTests: XCTestCase {
    let school = (1...5).map { i in
        DeadlineGroup(entries: [SourceEntry(id: "s\(i)", source: .canvas, title: "School \(i)", start: Date())])
    }
    let own = (1...2).map { i in
        DeadlineGroup(entries: [SourceEntry(id: "manual:m\(i)", source: .manual, title: "Mine \(i)", start: Date())])
    }

    func config(_ choice: DeskChoice, count: Int = 8) -> Config {
        var c = Config()
        c.deskChoice = choice
        c.deskNoteCount = count
        return c
    }

    // MARK: Where things start

    @MainActor
    func testStickyNotesNeverStartInTheSameSpotEvenOnASmallScreen() {
        for screen in [NSRect(x: 0, y: 0, width: 1024, height: 743), NSRect(x: 0, y: 0, width: 800, height: 575),
                       NSRect(x: 0, y: 25, width: 1920, height: 1055)] {
            let r = (0..<14).map { NoteWindows.defaultRect(index: $0, screen: screen) }
            XCTAssertEqual(Set(r.map { "\($0.minX),\($0.minY)" }).count, 14, "\(screen.size)")
            XCTAssertTrue(r.allSatisfy { screen.insetBy(dx: -1, dy: -1).contains($0) }, "\(screen.size)")
        }
    }

    // MARK: The choice

    func testChoiceRoundTrip() {
        for choice in DeskChoice.allCases {
            var c = Config()
            c.deskChoice = choice
            XCTAssertEqual(c.deskChoice, choice)
            XCTAssertEqual(c.taskNotesOnDesktop, choice != .off)
        }
    }

    func testTurningOffKeepsTheLookForNextTime() {
        var c = Config()
        c.deskChoice = .both
        c.deskChoice = .off
        XCTAssertEqual(c.deskView, .both)
        XCTAssertFalse(c.taskNotesOnDesktop)
    }

    func testOldSettingsLoadWithDesktopDefaults() throws {
        let c = try JSONDecoder().decode(Config.self, from: Data("{\"taskNotesOnDesktop\":true}".utf8))
        XCTAssertEqual(c.deskChoice, .notes)
        XCTAssertFalse(c.deskAsked)
        XCTAssertEqual(c.deskNoteCount, 8)
        XCTAssertFalse(c.deskDoneSpike)
    }

    func testDesktopSettingsSaveAndLoad() throws {
        var c = Config()
        c.deskChoice = .rail
        c.deskAsked = true
        c.deskNoteCount = 0
        c.deskDoneSpike = true
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.deskChoice, .rail)
        XCTAssertTrue(back.deskAsked)
        XCTAssertEqual(back.deskNoteCount, 0)
        XCTAssertTrue(back.deskDoneSpike)
    }

    // MARK: Which tasks go where

    func testStickyNotesAreTheNextSchoolTasksAndAllOfYours() {
        let ids = DeskPick.notes(school + own, config: config(.notes, count: 3)).map(\.id)
        XCTAssertEqual(ids, ["s1", "s2", "s3", "manual:m1", "manual:m2"])
        XCTAssertTrue(DeskPick.rail(school + own, config: config(.notes)).isEmpty)
    }

    func testAllSchoolTasksWhenCountIsZero() {
        XCTAssertEqual(DeskPick.notes(school + own, config: config(.notes, count: 0)).count, 7)
        XCTAssertEqual(DeskPick.notes(school + own, config: config(.notes, count: 99)).count, 7)
    }

    func testRailHoldsEverythingAndNoNotes() {
        XCTAssertTrue(DeskPick.notes(school + own, config: config(.rail)).isEmpty)
        XCTAssertEqual(DeskPick.rail(school + own, config: config(.rail)).count, 7)
    }

    func testRailPlusNotesSplitsSchoolAndYours() {
        XCTAssertEqual(DeskPick.notes(school + own, config: config(.both)).map(\.id), ["manual:m1", "manual:m2"])
        XCTAssertEqual(DeskPick.rail(school + own, config: config(.both)).map(\.id), ["s1", "s2", "s3", "s4", "s5"])
    }

    func testOffShowsNothing() {
        XCTAssertTrue(DeskPick.notes(school + own, config: config(.off)).isEmpty)
        XCTAssertTrue(DeskPick.rail(school + own, config: config(.off)).isEmpty)
    }

    func testMixedTaskIsNotYours() {
        var g = school[0]
        g.entries.append(SourceEntry(id: "manual:x", source: .manual, title: "Copy", start: Date()))
        XCTAssertFalse(DeskPick.isMine(g))
        XCTAssertTrue(DeskPick.isMine(own[0]))
    }

    // MARK: Paper

    func testDueStampsAndInk() {
        let now = Date()
        XCTAssertEqual(PaperDue.stamp(due: now.addingTimeInterval(-60), undated: false, now: now), "LATE")
        XCTAssertEqual(PaperDue.stamp(due: now.addingTimeInterval(3600), undated: false, now: now), "RUSH")
        XCTAssertNil(PaperDue.stamp(due: now.addingTimeInterval(5 * 86_400), undated: false, now: now))
        XCTAssertNil(PaperDue.stamp(due: now, undated: true, now: now))
    }

    func testStationsBecomeRealStickyNoteColors() {
        let paper = Dictionary(uniqueKeysWithValues: StationDef.defaults.map { ($0.id, PostIt.paper(for: $0.color)) })
        XCTAssertEqual(paper["exam"], PostIt.pink)
        XCTAssertEqual(paper["quiz"], PostIt.blue)
        XCTAssertEqual(paper["assignment"], PostIt.canary)
        XCTAssertEqual(paper["discussion"], PostIt.green)
        XCTAssertEqual(paper["deadline"], PostIt.canary)
        XCTAssertEqual(paper["other"], PostIt.lilac)
        XCTAssertEqual(PostIt.paper(for: 0xF7E1CF), PostIt.orange)
        XCTAssertEqual(PostIt.paper(for: 0xFFFFFF), PostIt.canary)
        XCTAssertEqual(PostIt.paper(for: 0x000000), PostIt.canary)
    }

    func testPaperSeedIsStableAndNeverNegative() {
        XCTAssertEqual(PaperTone.seed("url:https://x/1"), PaperTone.seed("url:https://x/1"))
        for key in ["", "a", "manual:demo-waiver", String(repeating: "z", count: 300)] {
            XCTAssertGreaterThanOrEqual(PaperTone.seed(key), 0)
        }
    }
}

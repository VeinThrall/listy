import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Your tasks on your Mac's desktop: sticky notes, a rail, or both.
    @MainActor
    struct DeskTests {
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
        @Test func testStickyNotesNeverStartInTheSameSpotEvenOnASmallScreen() {
            for screen in [NSRect(x: 0, y: 0, width: 1024, height: 743), NSRect(x: 0, y: 0, width: 800, height: 575),
                           NSRect(x: 0, y: 25, width: 1920, height: 1055)] {
                let r = (0..<14).map { NoteWindows.defaultRect(index: $0, screen: screen) }
                #expect(Set(r.map { "\($0.minX),\($0.minY)" }).count == 14, "\(screen.size)")
                #expect(r.allSatisfy { screen.insetBy(dx: -1, dy: -1).contains($0) }, "\(screen.size)")
            }
        }

        // MARK: The choice

        @Test func testChoiceRoundTrip() {
            for choice in DeskChoice.allCases {
                var c = Config()
                c.deskChoice = choice
                #expect(c.deskChoice == choice)
                #expect(c.taskNotesOnDesktop == (choice != .off))
            }
        }

        @Test func testTurningOffKeepsTheLookForNextTime() {
            var c = Config()
            c.deskChoice = .both
            c.deskChoice = .off
            #expect(c.deskView == .both)
            #expect(!c.taskNotesOnDesktop)
        }

        @Test func testOldSettingsLoadWithDesktopDefaults() throws {
            let c = try JSONDecoder().decode(Config.self, from: Data("{\"taskNotesOnDesktop\":true}".utf8))
            #expect(c.deskChoice == .notes)
            #expect(!c.deskAsked)
            #expect(c.deskNoteCount == 8)
            #expect(!c.deskDoneSpike)
        }

        @Test func testDesktopSettingsSaveAndLoad() throws {
            var c = Config()
            c.deskChoice = .rail
            c.deskAsked = true
            c.deskNoteCount = 0
            c.deskDoneSpike = true
            let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
            #expect(back.deskChoice == .rail)
            #expect(back.deskAsked)
            #expect(back.deskNoteCount == 0)
            #expect(back.deskDoneSpike)
        }

        // MARK: Which tasks go where

        @Test func testStickyNotesAreTheNextSchoolTasksAndAllOfYours() {
            let ids = DeskPick.notes(school + own, config: config(.notes, count: 3)).map(\.id)
            #expect(ids == ["s1", "s2", "s3", "manual:m1", "manual:m2"])
            #expect(DeskPick.rail(school + own, config: config(.notes)).isEmpty)
        }

        @Test func testAllSchoolTasksWhenCountIsZero() {
            #expect(DeskPick.notes(school + own, config: config(.notes, count: 0)).count == 7)
            #expect(DeskPick.notes(school + own, config: config(.notes, count: 99)).count == 7)
        }

        @Test func testRailHoldsEverythingAndNoNotes() {
            #expect(DeskPick.notes(school + own, config: config(.rail)).isEmpty)
            #expect(DeskPick.rail(school + own, config: config(.rail)).count == 7)
        }

        @Test func testRailPlusNotesSplitsSchoolAndYours() {
            #expect(DeskPick.notes(school + own, config: config(.both)).map(\.id) == ["manual:m1", "manual:m2"])
            #expect(DeskPick.rail(school + own, config: config(.both)).map(\.id) == ["s1", "s2", "s3", "s4", "s5"])
        }

        @Test func testOffShowsNothing() {
            #expect(DeskPick.notes(school + own, config: config(.off)).isEmpty)
            #expect(DeskPick.rail(school + own, config: config(.off)).isEmpty)
        }

        @Test func testMixedTaskIsNotYours() {
            var g = school[0]
            g.entries.append(SourceEntry(id: "manual:x", source: .manual, title: "Copy", start: Date()))
            #expect(!DeskPick.isMine(g))
            #expect(DeskPick.isMine(own[0]))
        }

        // MARK: Paper

        @Test func testDueStampsAndInk() {
            let now = Date()
            #expect(PaperDue.stamp(due: now.addingTimeInterval(-60), undated: false, now: now) == "LATE")
            #expect(PaperDue.stamp(due: now.addingTimeInterval(3600), undated: false, now: now) == "RUSH")
            #expect(PaperDue.stamp(due: now.addingTimeInterval(5 * 86_400), undated: false, now: now) == nil)
            #expect(PaperDue.stamp(due: now, undated: true, now: now) == nil)
        }

        @Test func testStationsBecomeRealStickyNoteColors() {
            let paper = Dictionary(uniqueKeysWithValues: StationDef.defaults.map { ($0.id, PostIt.paper(for: $0.color)) })
            #expect(paper["exam"] == PostIt.pink)
            #expect(paper["quiz"] == PostIt.blue)
            #expect(paper["assignment"] == PostIt.canary)
            #expect(paper["discussion"] == PostIt.green)
            #expect(paper["deadline"] == PostIt.canary)
            #expect(paper["other"] == PostIt.lilac)
            #expect(PostIt.paper(for: 0xF7E1CF) == PostIt.orange)
            #expect(PostIt.paper(for: 0xFFFFFF) == PostIt.canary)
            #expect(PostIt.paper(for: 0x000000) == PostIt.canary)
        }

        @Test func testPaperSeedIsStableAndNeverNegative() {
            #expect(PaperTone.seed("url:https://x/1") == PaperTone.seed("url:https://x/1"))
            for key in ["", "a", "manual:demo-waiver", String(repeating: "z", count: 300)] {
                #expect(PaperTone.seed(key) >= 0)
            }
        }
    }
}

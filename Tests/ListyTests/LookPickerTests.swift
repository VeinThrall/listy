import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Picking how your tasks look: one choice for the Tasks page and the desktop, asked once.
    @MainActor
    struct LookPickerTests {
        func loaded(_ json: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(json.utf8)) }

        // MARK: One choice

        @Test func testPaperSetsTheTasksPageAndTheDesktop() {
            for look in TasksView.allCases {
                var c = Config()
                c.paper = look
                #expect(c.paper == look)
                #expect(c.tasksView == look)
                #expect(c.deskView == look)
            }
        }

        @Test func testTwoDifferentChoicesFromBeforeStayUntilYouPick() throws {
            var c = try loaded("{\"tasksView\":\"both\",\"deskView\":\"rail\",\"taskNotesOnDesktop\":true}")
            #expect(c.paper == .both, "the Tasks page's choice is the one that shows")
            #expect(c.deskView == .rail, "and the desktop is left alone")
            #expect(c.deskPaper == .rail, "the desktop's own menu says what's on the desktop")
            c.paper = .notes
            #expect(c.tasksView == .notes)
            #expect(c.deskView == .notes)
        }

        @Test func testTheDesktopSwitchBringsBackWhatTheTasksPageShows() {
            var c = Config()
            c.paper = .both
            c.paperOnDesktop = false
            #expect(!c.taskNotesOnDesktop)
            #expect(c.tasksView == .both)
            c.tasksView = .rail
            c.paperOnDesktop = true
            #expect(c.taskNotesOnDesktop)
            #expect(c.deskView == .rail)
            #expect(c.deskChoice == .rail)
        }

        @Test func testTheDesktopsMenuChangesTheTasksPageToo() {
            var c = Config()
            for choice in [DeskChoice.notes, .rail, .both] {
                c.deskPaper = choice
                #expect(c.deskPaper == choice)
                #expect(c.tasksView == c.deskView)
            }
            c.deskPaper = .off
            #expect(c.deskPaper == .off)
            #expect(!c.taskNotesOnDesktop)
            #expect(c.tasksView == .both, "taking them off the desktop leaves the Tasks page as it is")
        }

        @Test func testNamesAreShort() {
            let systems = TasksView.allCases.map { $0.short }
            let looks = RailLook.allCases.map { $0.title }
            #expect(systems == ["Rail", "Sticky notes", "Both"])
            #expect(looks == ["Kitchen", "Chef's board", "Chef's whites", "Corner café", "Green kitchen", "Pastry case", "Evening café"])
        }

        // MARK: The rail's look

        @Test func testTheRailsLookOnlyShowsWhenThereIsARail() {
            var c = Config()
            c.paper = .rail
            #expect(c.hasRail)
            c.paper = .both
            #expect(c.hasRail)
            c.paper = .notes
            #expect(!c.hasRail)
            c.taskNotesOnDesktop = false
            #expect(!c.hasRail)
        }

        @Test func testARailOnTheDesktopAloneCounts() {
            var c = Config()
            c.tasksView = .notes
            c.deskView = .rail
            c.taskNotesOnDesktop = true
            #expect(c.hasRail)
            c.taskNotesOnDesktop = false
            #expect(!c.hasRail, "a rail that isn't up doesn't")
        }

        @Test func testThereIsASpikeToBurnWithARailOrThePrinter() {
            var c = Config()
            c.paper = .notes
            c.deskPrinter = false
            #expect(!c.hasSpike, "sticky notes alone have none")
            c.deskPrinter = true
            #expect(c.hasSpike)
            c.deskPrinter = false
            c.paper = .rail
            #expect(c.hasSpike)
        }

        // MARK: Asked once

        @Test func testAskedOnceInTotal() throws {
            #expect(LookQuestion.due(Config(), demo: false))
            var c = Config()
            LookQuestion.answer(&c)
            #expect(c.tasksViewAsked)
            #expect(c.deskAsked)
            #expect(!LookQuestion.due(c, demo: false))
            let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
            #expect(!LookQuestion.due(back, demo: false), "nor the next time Listy opens")
        }

        @Test func testAnAnswerToEitherOldQuestionCounts() throws {
            let page = try loaded("{\"tasksViewAsked\":true}")
            let desk = try loaded("{\"deskAsked\":true}")
            #expect(!LookQuestion.due(page, demo: false))
            #expect(!LookQuestion.due(desk, demo: false))
        }

        @Test func testTheCheckMarkMakesWhatIsShownTrueInBothPlaces() throws {
            var c = try loaded("{\"tasksView\":\"both\",\"deskView\":\"notes\"}")
            LookQuestion.answer(&c)
            #expect(c.tasksView == .both)
            #expect(c.deskView == .both)
        }

        @Test func testSampleDataIsNeverAsked() {
            #expect(!LookQuestion.due(Config(), demo: true))
        }

        // MARK: Settings from before

        @Test func testOldSettingsStillLoad() throws {
            let old = try loaded("{\"tasksView\":\"notes\",\"deskView\":\"notes\",\"taskNotesOnDesktop\":false,\"deskDoneSpike\":true}")
            #expect(old.paper == .notes)
            #expect(old.railLook == .kitchen)
            #expect(old.peekKey == .space)
            #expect(old.peekTab)
            let odd = try loaded("{\"railLook\":\"marble\",\"peekKey\":\"f13\"}")
            #expect(odd.railLook == .kitchen, "a look this version doesn't have")
            #expect(odd.peekKey == .space)
        }

        @Test func testEveryLookSavesAndLoads() throws {
            for look in RailLook.allCases {
                var c = Config()
                c.railLook = look
                let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
                #expect(back.railLook == look)
            }
        }

        // MARK: The setup

        /// Whatever you pick there, the setup's title and arrows stay where they are.
        @Test func testTheSetupFitsItsFullestPage() {
            defer { _ = ConfigStore(demo: true, initial: Config()) }
            var tallest: CGFloat = 0
            for paper in TasksView.allCases {
                for notes in NotesStyle.allCases {
                    for look in [RailLook.kitchen, .cafe] {
                        var c = Config()
                        c.paper = paper
                        c.notesStyle = notes
                        c.railLook = look
                        let store = ConfigStore(demo: true, initial: c)
                        let page = LookPicker().padding(.horizontal, Space.xxl).frame(width: OnboardingView.size.width)
                        let tall = NSHostingView(rootView: page.environmentObject(store)).fittingSize.height
                        #expect(tall <= OnboardingView.page, "\(paper.short), \(notes.title), \(look.title)")
                        tallest = max(tallest, tall)
                    }
                }
            }
            #expect(tallest > OnboardingView.page - 30, "and it's no taller than it has to be")
        }

        // MARK: Settings' tabs

        @Test func testSettingsOpensTheTabThatHasThem() {
            for tab in SettingsView.tabs { #expect(SettingsView.tab(for: tab) == tab) }
            #expect(SettingsView.tab(for: "desktop") == "look")
            #expect(SettingsView.tab(for: "advanced") == "general")
            #expect(SettingsView.tab(for: "accounts") == "general")
        }

        @Test func testSettingsSaysWhenOtherKeysWork() {
            #expect(PeekKey.space.instead(.space) == nil)
            #expect(PeekKey.off.instead(.space) == nil)
            #expect(PeekKey.space.instead(.letter)?.contains(PeekKey.letter.title) == true)
            #expect(PeekKey.space.instead(.off)?.contains(PeekKey.space.title) == true)
        }

        @Test func testTheSetupShowsTheKeysToPress() {
            #expect(PeekKey.off.caps.isEmpty)
            for key in PeekKey.allCases where key != .off {
                let ids = Set(key.caps.map { $0.id })
                #expect(ids.count == 3, "three different keys for \(key.title)")
            }
        }

        // MARK: Starting fresh

        @Test func testDeletingEverythingDisconnectsEverything() {
            var c = Config()
            c.appleEnabled = true
            c.appleWriteEnabled = true
            c.appleCalendarIDs = ["b"]
            c.school = .up
            c.paper = .notes
            var want = Config()
            want.school = .up
            want.paper = .notes
            #expect(PrivacySettings.withoutSources(c) == want, "how it looks stays, everything about you goes")
        }
    }
}

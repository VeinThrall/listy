import EventKit
import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Listy doesn't connect to AnimoSpace or Google any more: the sign-ins it kept go, and so do the tasks it had read.
    /// A pretend Keychain and throwaway folders here, never yours.
    @MainActor
    struct OldConnectionsTests {
        /// What an earlier version kept in the Keychain.
        let old = ["sign-ins": "all of them", "sign-ins-saving": "a copy", "canvasFeedURL": "link", "canvasSession": "cookie", "canvasToken": "token",
                   "googleClientSecret": "secret", "googleRefreshToken": "token", "googleICSURL": "link", "accessCode": "LISTY1-x"]

        final class Asked: @unchecked Sendable {
            var reads = 0
        }

        // MARK: The old sign-ins

        /// Reading one could make macOS ask for your password. Deleting never does.
        @Test func testOldSignInsAreDeletedUnread() {
            for service in [Keychain.service, OldSignIns.firstService] {
                let asked = Asked(), inner = KeychainStore.memory(old, service: service)
                let items = KeychainStore(exists: inner.exists, read: { s, a in
                    asked.reads += 1
                    return inner.read(s, a)
                }, delete: inner.delete)
                OldSignIns.forget(in: items)
                #expect(old.keys.filter { items.exists(service, $0) } == ["accessCode"], "\(service): the old invite waits until you ask for it")
                #expect(asked.reads == 0)
            }
        }

        @Test func testDeletingEverythingTakesTheOldInviteToo() {
            let items = KeychainStore.memory(old)
            OldSignIns.forget(in: items, codeToo: true)
            #expect(!old.keys.contains { items.exists(Keychain.service, $0) })
        }

        /// macOS can refuse to delete one. Then "Delete all my data" says so instead of looking finished.
        @Test func testOneThatWontGoIsSaid() {
            let items = KeychainStore.memory(old)
            #expect(OldSignIns.forget(in: items))
            #expect(OldSignIns.forget(in: items), "nothing there is fine")
            let stuck = KeychainStore(exists: items.exists, read: items.read, delete: { _, name in name != "canvasFeedURL" })
            #expect(!OldSignIns.forget(in: stuck))
        }

        /// The real Keychain, with an item another program made (Listy had another name at first, so to macOS its old items
        /// aren't its own). Only on GitHub's Macs: on yours the tests stay out of your Keychain.
        @Test(.enabled(if: ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"), .timeLimit(.minutes(1)))
        func testAnItemFromAnotherAppCanBeDeleted() throws {
            let service = "ListyTest-\(UUID().uuidString)", store = KeychainStore.system
            let add = Process()
            add.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            add.arguments = ["add-generic-password", "-s", service, "-a", "sample", "-w", "sample"]
            try add.run()
            add.waitUntilExit()
            try #require(add.terminationStatus == 0)
            #expect(store.exists(service, "sample"))
            #expect(store.delete(service, "sample"))
            #expect(!store.exists(service, "sample"))
            #expect(store.delete(service, "sample"), "gone is gone")
        }

        /// Something else's items are never touched.
        @Test func testOnlyListysOwnItemsGo() {
            let items = KeychainStore.memory(old, service: "Someone else")
            OldSignIns.forget(in: items, codeToo: true)
            #expect(old.keys.allSatisfy { items.exists("Someone else", $0) })
        }

        @Test func testTestsNeverSeeYourKeychain() {
            #expect(!SecretKey.allCases.contains { Keychain.hasSeparate($0) })
            #expect(Keychain.separate(.accessCode) == nil)
        }

        // MARK: The old settings

        @Test func testSettingsFromBeforeStillLoad() throws {
            let before = #"{"canvasEnabled":true,"canvasMode":"signIn","canvasBaseURL":"https://dlsu.instructure.com","gmailEnabled":true,"googleClientID":"key","googleGrantedScopes":["scope"],"appleEnabled":true,"cookMinutes":30}"#
            let c = try JSONDecoder().decode(Config.self, from: Data(before.utf8))
            #expect(c.appleEnabled)
            #expect(c.cookMinutes == 30)
            let after = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
            for word in ["canvas", "gmail", "google", "classroom"] { #expect(!after.lowercased().contains(word), "\(word) isn't kept") }
        }

        // MARK: The tasks that were read

        func entry(_ source: SourceKind, daysAway: Double) -> SourceEntry {
            var e = SourceEntry(id: "\(source):1", source: source, title: "Work from \(source)", start: Date().addingTimeInterval(daysAway * 86_400))
            e.writable = true
            return e
        }

        /// After an update macOS can ask again whether Listy may read your calendars. What was on them stays meanwhile.
        @Test func testYourCalendarsStayWhileMacOSAsksAgain() {
            let read = [entry(.apple, daysAway: 3), entry(.manual, daysAway: 3), entry(.apple, daysAway: -40)]
            let kept = SyncEngine.lastRead(read, since: Date().addingTimeInterval(-14 * 86_400))
            #expect(kept.map(\.source) == [.apple], "your own tasks are kept on their own")
            #expect(kept.count == 1)
            #expect(!kept.contains { $0.writable })
        }

        /// Listy lets macOS ask by itself only when your calendars were on and there's no answer. After a no it never does.
        @Test func testMacOSAsksByItselfOnlyAfterAnUpdate() {
            #expect(AppleCalendarService.asksAtOnce(on: true, status: .notDetermined))
            #expect(!AppleCalendarService.asksAtOnce(on: false, status: .notDetermined), "you never turned them on")
            for answered: EKAuthorizationStatus in [.denied, .restricted, .fullAccess, .writeOnly] {
                #expect(!AppleCalendarService.asksAtOnce(on: true, status: answered))
            }
        }

        @Test func testDeletingEverythingTakesThemAway() {
            let settings = ConfigStore(demo: true, initial: Config())
            let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true)
            engine.loadDemo(dated: SourceKind.allCases.map { entry($0, daysAway: 2) })
            #expect(!engine.groups.isEmpty)
            engine.forgetEverything()
            #expect(engine.groups.isEmpty)
            #expect(engine.anytime.isEmpty)
        }
    }
}

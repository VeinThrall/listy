import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// AnimoSpace's calendar link, and what's left of the sign-in earlier versions had. No network, and a pretend Keychain.
    @MainActor
    struct SignInTests {
        // MARK: The link

        @Test func testWhatYouPaste() {
            func link(_ typed: String) -> String? { SchoolCalendar.link(typed: typed) }
            let feed = "https://dlsu.instructure.com/feeds/calendars/user_abc.ics"
            #expect(link(feed) == feed)
            #expect(link("  \(feed)\n") == feed)
            #expect(link("webcal://dlsu.instructure.com/feeds/calendars/user_abc.ics") == feed)
            #expect(link("https://canvas.school.example/feeds/calendars/user_abc.ics") != nil, "a school can run it at an address of its own")
            #expect(link("http://dlsu.instructure.com/feeds/calendars/user_abc.ics") == nil, "never over plain http")
            #expect(link("https://someone:secret@dlsu.instructure.com/feeds/calendars/user_abc.ics") == nil)
            #expect(link("https://dlsu.instructure.com/calendar") == nil, "the calendar's page isn't its link")
            #expect(link("https://calendar.google.com/calendar/ical/me/private-abc/basic.ics") == nil)
            #expect(link("feeds/calendars/user_abc.ics") == nil)
            #expect(link("") == nil)
        }

        @Test func testTheSchoolALinkIsFrom() {
            #expect(SchoolCalendar.school(of: "https://DLSU.instructure.com/feeds/calendars/user_abc.ics") == "https://dlsu.instructure.com")
            #expect(SchoolCalendar.school(of: "https://school.example.edu:8443/feeds/calendars/a.ics") == "https://school.example.edu:8443")
            #expect(SchoolCalendar.school(of: nil) == nil)
        }

        // MARK: The sign-in Listy used to have

        /// It goes when the new version opens. The calendar link and Google stay.
        @Test func testTheOldSignInIsDeleted() async {
            let service = "listy-tests", old = LegacyMigration.oldKeychainService
            let items = KeychainStore.memory([:], service: service)
            let before = SecretVault(service: service, items: items)
            for key in ["canvasSession", "canvasToken", "canvasFeedURL", "googleRefreshToken"] { before.set("kept", for: key) }
            _ = items.write(Data("older".utf8), service, "canvasSession")
            _ = items.write(Data("oldest".utf8), old, "canvasToken")
            await SignIns(vault: SecretVault(service: service, items: items), moment: 30).open()
            let next = SecretVault(service: service, items: items)
            #expect(next.get("canvasSession") == nil)
            #expect(next.get("canvasToken") == nil)
            #expect(next.get("canvasFeedURL") == "kept")
            #expect(next.get("googleRefreshToken") == "kept")
            #expect(!items.exists(service, "canvasSession") && !items.exists(old, "canvasToken"))
        }

        /// macOS never asks about a sign-in that's only going to be deleted.
        @Test func testTheOldSignInIsDeletedUnread() {
            let service = "listy-tests"
            let inner = KeychainStore.memory(["canvasSession": "cookies", "googleRefreshToken": "token"], service: service)
            let asked = VaultTests.Asked()
            let items = KeychainStore(exists: inner.exists, read: { s, a in
                if a == "canvasSession" { asked.reads += 1 }
                return inner.read(s, a)
            }, write: inner.write, delete: inner.delete)
            let vault = SecretVault(service: service, items: items)
            OldSchoolSignIn.forget(in: vault)
            #expect(asked.reads == 0)
            #expect(!inner.exists(service, "canvasSession"))
            #expect(vault.get("googleRefreshToken") == "token")
        }

        /// After Deny, Listy can't open the item it's in. It goes as soon as it can.
        @Test func testTheOldSignInGoesAfterDenyToo() async {
            let service = "listy-tests"
            let real = KeychainStore.memory([:], service: service)
            SecretVault(service: service, items: real).set("cookies", for: "canvasSession")
            let asked = VaultTests.Asked()
            asked.refusing = [SecretVault.account]
            let shy = KeychainStore(exists: real.exists, read: { s, a in asked.refusing.contains(a) ? .refused : real.read(s, a) },
                                    write: real.write, delete: real.delete)
            let signIns = SignIns(vault: SecretVault(service: service, items: shy), moment: 30)
            await signIns.open()
            #expect(signIns.state == .refused)
            asked.refusing = []
            await signIns.askAgain()
            #expect(signIns.state == .open)
            #expect(SecretVault(service: service, items: real).get("canvasSession") == nil)
        }

        /// Settings from a version that could sign in still load.
        @Test func testSettingsFromTheSignInLoad() throws {
            let c = try JSONDecoder().decode(Config.self, from: Data(#"{"canvasEnabled":true,"canvasMode":"signIn","canvasBaseURL":"https://dlsu.instructure.com"}"#.utf8))
            #expect(c.canvasEnabled)
            #expect(c.canvasBaseURL == "https://dlsu.instructure.com")
        }

        // MARK: The printer's pad

        /// A time the way people type it. One without end doesn't stop Listy.
        @Test func testTypedTimes() {
            func minutes(_ typed: String) -> Int? { ReceiptFormat.minutes(from: typed) }
            #expect(minutes("30 min") == 30)
            #expect(minutes("1.5h") == 90)
            #expect(minutes("1 hr 30 mins") == 90)
            #expect(minutes("2 hours") == 120)
            #expect(minutes("999999999999999999h") == nil)
            #expect(minutes("99999999999999999999") == nil)
            #expect(minutes("30:00") == nil, "more than a day")
            #expect(minutes("25.5h") == nil)
            #expect(minutes("half an hour") == nil)
        }
    }
}

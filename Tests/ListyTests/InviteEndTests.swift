import Foundation
import Testing
import CryptoKit
@testable import ListyAccess
@testable import Listy

extension ListyUnitTests {
    /// Listy without an update notice: nothing is looked up online, and an invite's end date is what stops it.
    @MainActor
    struct InviteEndTests {
        static let testKey = Curve25519.Signing.PrivateKey()
        var key: Curve25519.Signing.PrivateKey { Self.testKey }
        var release: String { "1.2.0-beta.1" }
        let day: TimeInterval = 86_400

        func invite(_ release: String = "1.2.0-beta.1", days: Double?) throws -> String {
            let c = AccessCodes.Code(name: "Juan Dela Cruz", release: release, expires: days.map { Date().addingTimeInterval($0 * day) })
            return try Signed.invite(c, key: key)
        }

        func withGate(readsNotice: Bool = false, _ body: (AccessGate, UserDefaults) throws -> Void) throws {
            let name = "listy-ends-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            try body(AccessGate(release: release, publicKey: key.publicKey, readsNotice: readsNotice, defaults: defaults), defaults)
        }

        @Test func testAnInviteOpensListyWithoutAnyNotice() throws {
            let month = try invite(days: 30)
            try withGate { gate, _ in
                #expect(gate.submit(month) == nil)
                #expect(gate.isOpen, "there's no notice to wait for")
                gate.evaluate(now: Date().addingTimeInterval(29 * day))
                #expect(gate.isOpen, "a month offline is fine")
                gate.evaluate(now: Date().addingTimeInterval(31 * day))
                #expect(gate.state == .signedOut(AccessCodes.Problem.expired.message))
            }
        }

        @Test func testAnInviteThatNeverEndsIsNotTaken() throws {
            let forever = try invite(days: nil)
            try withGate { gate, defaults in
                #expect(gate.submit(forever) == AccessCodes.Problem.noEnd.message)
                #expect(!gate.isOpen)
                // One an earlier version kept on this Mac.
                defaults.set(forever, forKey: "testerCode")
                gate.evaluate()
                #expect(gate.state == .signedOut(AccessCodes.Problem.noEnd.message))
            }
            // With a notice it can be switched off, so there it still counts.
            try withGate(readsNotice: true) { gate, _ in
                #expect(gate.submit(forever) == nil)
                #expect(gate.state == .mustGoOnline)
            }
        }

        /// Without a notice nothing else would notice: the clock may only go on from the latest time Listy has seen.
        @Test func testAClockSetBackNeverMakesAnInviteLast() throws {
            let month = try invite(days: 30)
            let web = DateFormatter()
            web.locale = Locale(identifier: "en_US_POSIX")
            web.timeZone = TimeZone(identifier: "GMT")
            web.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            try withGate { gate, defaults in
                #expect(gate.submit(month) == nil)
                #expect(gate.isOpen)
                #expect(!gate.clockIsOff)
                // Ten days on, the clock is set back to today.
                defaults.set(Date().addingTimeInterval(10 * day).timeIntervalSince1970, forKey: "accessLatestTime")
                #expect(gate.clockIsOff)
                gate.evaluate()
                #expect(gate.state == .mustGoOnline)
                // The real date is past the invite's end.
                gate.setClock(by: web.string(from: Date().addingTimeInterval(31 * day)))
                gate.evaluate()
                #expect(gate.state == .signedOut(AccessCodes.Problem.expired.message))
                // The clock was only wrong (far ahead for a while), and is right again.
                gate.setClock(by: web.string(from: Date()))
                gate.evaluate()
                #expect(gate.isOpen)
                #expect(!gate.clockIsOff)
            }
        }

        @Test func testAnotherVersionsInviteSaysWhatToDo() throws {
            let next = try invite("1.2.0-beta.2", days: 30), last = try invite("1.2.0-alpha.1", days: 30)
            try withGate { gate, _ in
                let words = gate.submit(next) ?? ""
                #expect(words.contains("newer Listy, 1.2.0-beta.2"))
                #expect(gate.submit(last) == AccessCodes.Problem.wrongRelease("1.2.0-alpha.1").message)
                #expect(!gate.isOpen)
            }
        }

        @Test func testYouHearAboutItBeforeAnInviteEnds() throws {
            let text = try invite(days: 20)
            try withGate { gate, _ in
                #expect(gate.endsSoon() == nil, "nobody's signed in")
                #expect(gate.submit(text) == nil)
                #expect(gate.endsSoon() == nil)
                #expect(gate.endsSoon(now: Date().addingTimeInterval(14 * day)) == nil)
                #expect(gate.endsSoon(now: Date().addingTimeInterval(16 * day)) == gate.inviteEnds)
                #expect(gate.inviteEnds != nil)
            }
        }

        /// The next invite can be pasted while the old one still works, and a wrong paste never takes the old one away.
        @Test func testANewInviteTakesOverFromOneThatEndsSoon() throws {
            let old = try invite(days: 2), ended = try invite(days: -1), new = try invite(days: 30)
            try withGate { gate, _ in
                #expect(gate.submit(old) == nil)
                let end = gate.inviteEnds
                #expect(gate.endsSoon() == end)
                #expect(gate.renew("hello") == AccessCodes.Problem.notACode.message)
                #expect(gate.renew(ended) == AccessCodes.Problem.expired.message)
                #expect(gate.isOpen)
                #expect(gate.inviteEnds == end)
                #expect(gate.renew(old) != nil, "the same one again doesn't help")
                #expect(gate.isOpen)
                #expect(gate.renew("Hi Juan! Here's your next invite:\n\n\(new)\n\nSee you!") == nil, "the whole message can be pasted")
                #expect(gate.isOpen)
                #expect(gate.endsSoon() == nil)
            }
        }
    }
}

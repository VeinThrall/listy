import Foundation
import Testing
import CryptoKit
import ListyAccess
import ListySigning

/// What Listy Admin signs, read back by the very code Listy checks it with. Throwaway keys only, never the real one.
struct SigningTests {
    let key = Curve25519.Signing.PrivateKey()

    func half(_ k: Curve25519.Signing.PrivateKey) -> String { k.publicKey.rawRepresentation.base64EncodedString() }

    @Test func testListyAcceptsAnInviteMadeHere() throws {
        for expires in [nil, Date().addingTimeInterval(86_400.5)] {
            let code = AccessCodes.Code(name: "Juan Dela Cruz", release: "1.2.0-beta.1", expires: expires)
            let text = try Signing.invite(code, key: key)
            #expect(text.hasPrefix("LISTY1-"))
            #expect(try AccessCodes.read(text, publicKey: key.publicKey) == code)
            #expect(throws: (any Error).self) { try AccessCodes.read(text, publicKey: Curve25519.Signing.PrivateKey().publicKey) }
        }
    }

    @Test func testTheWholeMessageCanBePastedIntoListy() throws {
        let code = AccessCodes.Code(name: "Juan Dela Cruz", release: "1.2.0-beta.1")
        let text = try Signing.invite(code, key: key)
        let message = Signing.message(name: code.name, code: text, release: code.release, download: "https://example.com/listy")
        #expect(message.hasPrefix("Hi Juan!"))
        #expect(message.contains("https://example.com/listy"))
        #expect(AccessCodes.find(in: message + "\n\nSee you!") == text)
    }

    @Test func testWithoutALinkTheMessagesTellThemToUseTheFileYouSent() throws {
        let text = try Signing.invite(AccessCodes.Code(name: "Juan", release: "1.2.0-beta.1", expires: Signing.end(in: 30)), key: key)
        for message in [Signing.message(name: "Juan", code: text, release: "1.2.0-beta.1", download: " "), Signing.question(download: "")] {
            #expect(message.contains("Listy.dmg I sent you"))
            #expect(!message.contains("Download"))
            #expect(!message.contains("http"))
        }
        #expect(AccessCodes.find(in: Signing.message(name: "Juan", code: text, release: "1.2.0-beta.1", download: "")) == text)
        #expect(Signing.question(download: "https://example.com/listy").contains("Download Listy: https://example.com/listy"))
    }

    @Test func testAnInviteWorksAllThroughItsLastDay() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "Asia/Manila"))
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 17)))
        let end = Signing.end(in: 30, from: now, calendar: cal)
        #expect(cal.dateComponents([.year, .month, .day, .hour, .minute], from: end) == DateComponents(year: 2027, month: 1, day: 23, hour: 23, minute: 59))
        let code = AccessCodes.Code(name: "Juan", release: "1.2.0-beta.1", expires: end)
        func problem(_ at: Date) -> AccessCodes.Problem? { AccessCodes.problem(with: code, release: "1.2.0-beta.1", mac: nil, status: nil, now: at, mustEnd: true) }
        #expect(problem(end.addingTimeInterval(-60)) == nil)
        #expect(problem(end.addingTimeInterval(60)) == .expired)
    }

    @Test func testListyAcceptsANoticeMadeHere() throws {
        let status = AccessCodes.Status(latest: "1.2.0-beta.2", minimum: "1.2.0-beta.1", download: "https://example.com", revoked: ["ABC234"], message: "Please update")
        let data = try Signing.notice(status, key: key)
        #expect(try AccessCodes.readStatus(data, publicKey: key.publicKey) == status)
        #expect(throws: (any Error).self) { try AccessCodes.readStatus(data, publicKey: Curve25519.Signing.PrivateKey().publicKey) }
    }

    @Test func testALostListLetsNobodyBackIn() throws {
        let invite = AccessCodes.Code(id: "GONE22", name: "Juan Dela Cruz", release: "1.2.0-beta.1")
        func next(_ listed: [String: Bool], after last: AccessCodes.Status?) -> AccessCodes.Status {
            AccessCodes.Status(latest: "1.2.0-beta.1", minimum: "1.2.0-beta.1", download: "https://example.com",
                               revoked: Signing.switchedOff(listed: listed, last: last))
        }
        let first = next(["GONE22": true, "FINE22": false], after: nil)
        #expect(first.revoked == ["GONE22"])
        // The list is lost, and someone new is switched off.
        let second = next(["NEW222": true], after: first)
        #expect(second.revoked == ["GONE22", "NEW222"])
        #expect(AccessCodes.problem(with: invite, release: "1.2.0-beta.1", mac: nil, status: second) == .switchedOff)
        // Switched back on in the list, it works again.
        #expect(next(["GONE22": false], after: first).revoked.isEmpty)
    }

    @Test @MainActor func testItLocksWhileYouAreStillAway() async throws {
        var locked = 0
        let away = AwayLock(after: 0.2) { locked += 1 }
        away.left()
        away.back()
        try await Task.sleep(for: .seconds(0.6))
        #expect(locked == 0, "back in time")
        away.left()
        try await Task.sleep(for: .seconds(1))
        #expect(locked == 1, "without coming back")
    }

    @Test func testAKeyListyDoesNotTrustIsNoticed() {
        let mine = half(key), other = half(Curve25519.Signing.PrivateKey())
        #expect(Signing.standing(mine: mine, trusted: mine + "\n") == .trusted)
        #expect(Signing.standing(mine: other, trusted: mine) == .notTrusted)
        #expect(Signing.standing(mine: nil, trusted: mine) == .missing)
        #expect(Signing.standing(mine: nil, trusted: "") == .first)
        #expect(Signing.standing(mine: mine, trusted: nil) == .first)
    }

    @Test func testABackupReadsBack() {
        let raw = key.rawRepresentation.base64EncodedString()
        #expect(Signing.key(fromBackup: "Listy signing key. KEEP SECRET.\n\(raw)\n\n")?.rawRepresentation == key.rawRepresentation)
        #expect(Signing.key(fromBackup: "just some text") == nil)
        #expect(Signing.key(fromBackup: "") == nil)
    }
}

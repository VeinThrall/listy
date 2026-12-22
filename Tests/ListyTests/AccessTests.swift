import Foundation
import Testing
import CryptoKit
@testable import ListyAccess
@testable import Listy

extension ListyUnitTests {
    /// Invites, the admin's pass and the update notice: made with a throwaway key here, never the real one.
    @MainActor
    struct AccessTests {
        static let testKey = Curve25519.Signing.PrivateKey()
        var key: Curve25519.Signing.PrivateKey { Self.testKey }
        /// The release these tests pretend to be.
        var thisRelease: String { "1.2.0-alpha.1" }

        /// The problem a call throws, or nil when it throws none.
        func problem<T>(_ call: () throws -> T) -> AccessCodes.Problem? {
            do {
                _ = try call()
                return nil
            } catch {
                return error as? AccessCodes.Problem
            }
        }

        func code(_ release: String = "1.2.0-alpha.1", expires: Date? = nil) throws -> (AccessCodes.Code, String) {
            let c = AccessCodes.Code(name: "Juan Dela Cruz", release: release, expires: expires)
            return (c, try AccessCodes.make(c, key: key))
        }

        @Test func testCodeRoundTrip() throws {
            let (c, text) = try code()
            #expect(text.hasPrefix("LISTY1-"))
            let back = try AccessCodes.read(text, publicKey: key.publicKey)
            #expect(back.id == c.id)
            #expect(back.name == "Juan Dela Cruz")
            #expect(back.release == thisRelease)
            #expect(AccessCodes.problem(with: back, release: thisRelease, status: nil) == nil)
        }

        @Test func testCodeCanBeUsedAgainAndAgain() throws {
            let (_, text) = try code()
            for _ in 0..<5 { #expect(throws: Never.self) { try AccessCodes.read(text, publicKey: key.publicKey) } }
        }

        @Test func testPastedWithSpacesAndLineBreaks() throws {
            let (_, text) = try code()
            let messy = "  " + text.prefix(40) + "\n" + text.dropFirst(40) + " \n"
            #expect(throws: Never.self) { try AccessCodes.read(messy, publicKey: key.publicKey) }
        }

        @Test func testChangedCodeIsRejected() throws {
            let (_, text) = try code()
            var chars = Array(text)
            let i = AccessCodes.prefix.count + 5
            chars[i] = chars[i] == "A" ? "B" : "A"
            #expect(throws: (any Error).self) { try AccessCodes.read(String(chars), publicKey: key.publicKey) }
        }

        @Test func testCodeFromAnotherKeyIsRejected() throws {
            let other = Curve25519.Signing.PrivateKey()
            let fake = try AccessCodes.make(AccessCodes.Code(name: "Someone", release: thisRelease), key: other)
            let found = problem { try AccessCodes.read(fake, publicKey: key.publicKey) }
            #expect(found == .badSignature)
        }

        @Test func testNotACode() {
            let found = problem { try AccessCodes.read("hello", publicKey: key.publicKey) }
            #expect(found == .notACode)
            #expect(throws: (any Error).self) { try AccessCodes.read("LISTY1-abc", publicKey: key.publicKey) }
        }

        @Test func testEachUpdateNeedsItsOwnCode() throws {
            let (c, _) = try code("1.2.0-alpha.1")
            #expect(AccessCodes.problem(with: c, release: "1.2.0-alpha.2", status: nil) == .wrongRelease("1.2.0-alpha.1"))
        }

        @Test func testExpiredCode() throws {
            let (c, _) = try code(expires: Date().addingTimeInterval(-60))
            #expect(AccessCodes.problem(with: c, release: thisRelease, status: nil) == .expired)
        }

        @Test func testSwitchedOffCode() throws {
            let (c, _) = try code()
            let s = AccessCodes.Status(latest: thisRelease, minimum: thisRelease, download: "https://example.com", revoked: [c.id])
            #expect(AccessCodes.problem(with: c, release: thisRelease, status: s) == .switchedOff)
        }

        @Test func testStatusRoundTripAndTampering() throws {
            let s = AccessCodes.Status(latest: "1.2.0-alpha.2", minimum: "1.2.0-alpha.2", download: "https://github.com/x/y", revoked: ["ABC234"], message: "Please update")
            let data = try AccessCodes.signedStatus(s, key: key)
            let back = try AccessCodes.readStatus(data, publicKey: key.publicKey)
            #expect(back.latest == s.latest)
            #expect(back.minimum == s.minimum)
            #expect(back.revoked == ["ABC234"])
            #expect(back.message == "Please update")
            #expect(back == s, "reads back exactly, dates included")
            for _ in 0..<50 {
                let c = AccessCodes.Code(name: "Round trip", release: thisRelease, issued: Date(), expires: Date().addingTimeInterval(86_400.5))
                #expect(try AccessCodes.read(AccessCodes.make(c, key: key), publicKey: key.publicKey) == c)
            }
            // Someone edits the notice to let an old version in again: the signature no longer matches.
            var text = String(data: data, encoding: .utf8)!
            let payload = String(data: try JSONEncoder().encode(["x": 1]), encoding: .utf8)!
            text = text.replacingOccurrences(of: "\"status\" : \"", with: "\"status\" : \"" + Data(payload.utf8).base64EncodedString())
            #expect(throws: (any Error).self) { try AccessCodes.readStatus(Data(text.utf8), publicKey: key.publicKey) }
            #expect(throws: (any Error).self) { try AccessCodes.readStatus(data, publicKey: Curve25519.Signing.PrivateKey().publicKey) }
        }

        @Test func testReleaseOrder() {
            let order = ["1.1.0", "1.2.0-alpha.1", "1.2.0-alpha.2", "1.2.0-alpha.10", "1.2.0-beta.1", "1.2.0", "1.2.1", "1.10.0"]
            for i in 0..<order.count {
                for j in 0..<order.count {
                    let expected: ComparisonResult = i < j ? .orderedAscending : (i > j ? .orderedDescending : .orderedSame)
                    #expect(AccessCodes.compare(order[i], order[j]) == expected, "\(order[i]) vs \(order[j])")
                }
            }
        }

        @Test func testPublicKeyText() {
            let text = key.publicKey.rawRepresentation.base64EncodedString()
            #expect(AccessCodes.publicKey(base64: text + "\n") != nil)
            #expect(AccessCodes.publicKey(base64: "") == nil)
            #expect(AccessCodes.publicKey(base64: "not a key") == nil)
        }

        @Test func testIDsAreShortAndVaried() {
            let ids = Set((0..<200).map { _ in AccessCodes.newID() })
            #expect(ids.count > 195)
            #expect(ids.allSatisfy { $0.count == 6 })
        }

        @Test func testReleaseBadge() {
            #expect(AccessCodes.badge(for: "1.2.0-alpha.1") == "ALPHA 1")
            #expect(AccessCodes.badge(for: "1.3.0-beta.2") == "BETA 2")
            #expect(AccessCodes.badge(for: "1.2.0") == nil)
        }

        // MARK: Pasting an invite

        @Test func testTheWholeMessageCanBePasted() throws {
            let (c, text) = try code()
            let message = AccessCodes.invite(name: "Juan Dela Cruz", code: text, release: thisRelease, download: "https://example.com/listy")
            #expect(message.hasPrefix("Hi Juan!"))
            #expect(message.contains("https://example.com/listy"))
            #expect(message.contains(thisRelease))
            for around in [message, message + "\n\nSee you! - Ana", "> " + message.replacingOccurrences(of: "\n", with: "\n> "), "Fwd:\r\n" + message, text + "."] {
                #expect(AccessCodes.find(in: around) == text)
            }
            let back = try AccessCodes.read(message, publicKey: key.publicKey)
            #expect(back.id == c.id)
        }

        @Test func testTheNewestInviteInAForwardedMessageCounts() throws {
            let (_, old) = try code("1.1.0")
            let (_, new) = try code()
            #expect(AccessCodes.find(in: "Old: \(old)\nNew: \(new)\nCodes start with LISTY1-.") == new)
        }

        @Test func testHalfAnInviteIsNotAnInvite() throws {
            let (_, text) = try code()
            #expect(AccessCodes.find(in: String(text.dropLast(3))) == nil)
            #expect(AccessCodes.find(in: "LISTY1-") == nil)
            #expect(AccessCodes.find(in: "") == nil)
            #expect(AccessCodes.find(in: String(repeating: "LISTY1-", count: 2000)) == nil, "nonsense is turned away quickly")
        }

        // MARK: The admin

        @Test func testAdminPassRoundTrip() throws {
            let pass = AccessCodes.AdminPass(name: "Ana", mac: "mac-1")
            let text = try AccessCodes.make(pass, key: key)
            #expect(text.hasPrefix("LISTYADMIN1-"))
            #expect(try AccessCodes.readAdmin(text, publicKey: key.publicKey) == pass)
            #expect(AccessCodes.problem(with: pass, mac: "mac-1", status: nil) == nil)
        }

        @Test func testAnAdminPassWorksOnItsOwnMacOnly() {
            let pass = AccessCodes.AdminPass(name: "Ana", mac: "mac-1")
            #expect(AccessCodes.problem(with: pass, mac: "mac-2", status: nil) == .wrongMac)
            #expect(AccessCodes.problem(with: pass, mac: nil, status: nil) == .wrongMac, "a Mac that won't say which it is")
            #expect(AccessCodes.problem(with: AccessCodes.AdminPass(name: "Ana", mac: ""), mac: "", status: nil) == .wrongMac)
            #expect(AccessCodes.problem(with: pass, mac: "mac-1", status: nil, now: Date().addingTimeInterval(366 * 86_400)) == .expired)
        }

        /// A tester must never get in as the admin, whatever they do to their invite.
        @Test func testAnInviteIsNeverAnAdminPass() throws {
            let (_, invite) = try code()
            let dressedUp = invite.replacingOccurrences(of: "LISTY1-", with: "LISTYADMIN1-")
            #expect(throws: (any Error).self) { try AccessCodes.readAdmin(invite, publicKey: key.publicKey) }
            #expect(problem { try AccessCodes.readAdmin(dressedUp, publicKey: key.publicKey) } == .badSignature)
            let pass = try AccessCodes.make(AccessCodes.AdminPass(name: "Ana", mac: "mac-1"), key: key)
            let dressedDown = pass.replacingOccurrences(of: "LISTYADMIN1-", with: "LISTY1-")
            #expect(problem { try AccessCodes.read(dressedDown, publicKey: key.publicKey) } == .badSignature)
            let forged = try AccessCodes.make(AccessCodes.AdminPass(name: "Ana", mac: "mac-1"), key: Curve25519.Signing.PrivateKey())
            #expect(problem { try AccessCodes.readAdmin(forged, publicKey: key.publicKey) } == .badSignature)
        }

        @Test func testTheMacsFingerprintHidesItsId() {
            let a = AccessCodes.fingerprint("11111111-2222-3333-4444-555555555555")
            #expect(a == AccessCodes.fingerprint("11111111-2222-3333-4444-555555555555"))
            #expect(a != AccessCodes.fingerprint("11111111-2222-3333-4444-555555555556"))
            #expect(a.count == 22)
            #expect(!a.contains("1111"))
        }

        // MARK: The gate

        /// A gate with its own settings, thrown away afterwards.
        func withGate(release: String = "1.2.0-beta.1", alsoOpens: [String] = [], mac: String? = "mac-1", _ body: (AccessGate, UserDefaults) throws -> Void) throws {
            let name = "listy-gate-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            try body(AccessGate(release: release, alsoOpens: alsoOpens, publicKey: key.publicKey, mac: mac, defaults: defaults), defaults)
        }

        func notice(latest: String = "1.2.0-beta.1", minimum: String = "1.2.0-beta.1", revoked: [String] = [], issued: Date = Date()) throws -> Data {
            try AccessCodes.signedStatus(AccessCodes.Status(latest: latest, minimum: minimum, download: "https://example.com", revoked: revoked, issued: issued), key: key)
        }

        @Test func testATesterPastesAnInviteAndIsIn() throws {
            try withGate { gate, _ in
                var opened = 0, closed = 0
                gate.onOpen = { opened += 1 }
                gate.onClose = { closed += 1 }
                gate.evaluate()
                #expect(gate.state == .signedOut(nil))
                #expect(gate.submit("hello") == AccessCodes.Problem.notACode.message)
                let (c, text) = try code("1.2.0-beta.1")
                #expect(gate.submit("Here's your invite:\n" + text) == nil)
                #expect(gate.state == .mustGoOnline, "the notice hasn't been read yet")
                gate.keep(notice: try notice(), key: key.publicKey)
                gate.evaluate()
                #expect(gate.isOpen)
                #expect(gate.person == .tester(c))
                #expect(!gate.isAdmin)
                gate.evaluate()
                #expect(opened == 1)
                gate.signOut()
                #expect(gate.state == .signedOut(nil))
                #expect(gate.person == nil)
                #expect(closed == 1, "the desktop paper goes away")
            }
        }

        @Test func testARenamedReleaseStillTakesItsOldInvites() throws {
            let (_, alpha) = try code("1.2.0-alpha.1")
            try withGate { gate, _ in
                #expect(gate.submit(alpha) == AccessCodes.Problem.wrongRelease("1.2.0-alpha.1").message)
            }
            try withGate(alsoOpens: ["1.2.0-alpha.1"]) { gate, _ in
                gate.keep(notice: try notice(), key: key.publicKey)
                #expect(gate.submit(alpha) == nil)
                #expect(gate.isOpen)
            }
        }

        @Test func testAnUpdateOrASwitchedOffInviteClosesTheDoor() throws {
            try withGate { gate, _ in
                let (c, text) = try code("1.2.0-beta.1")
                gate.keep(notice: try notice(issued: Date().addingTimeInterval(-60)), key: key.publicKey)
                #expect(gate.submit(text) == nil)
                #expect(gate.isOpen)
                gate.keep(notice: try notice(revoked: [c.id], issued: Date().addingTimeInterval(-30)), key: key.publicKey)
                gate.evaluate()
                #expect(gate.state == .signedOut(AccessCodes.Problem.switchedOff.message))
                gate.keep(notice: try notice(latest: "1.2.0-beta.2", minimum: "1.2.0-beta.2"), key: key.publicKey)
                gate.evaluate()
                #expect(gate.state == .updateRequired(latest: "1.2.0-beta.2", download: "https://example.com", message: nil))
            }
        }

        /// Handing Listy an older notice must not bring back an old release or a switched-off invite.
        @Test func testAnOlderNoticeIsIgnored() throws {
            try withGate { gate, _ in
                gate.keep(notice: try notice(revoked: ["ABC234"]), key: key.publicKey)
                gate.keep(notice: try notice(issued: Date().addingTimeInterval(-86_400)), key: key.publicKey)
                #expect(gate.cachedStatus?.revoked == ["ABC234"])
                gate.keep(notice: Data("junk".utf8), key: key.publicKey)
                #expect(gate.cachedStatus?.revoked == ["ABC234"])
            }
        }

        @Test func testOfflineForTooLongAsksToGoOnline() throws {
            try withGate { gate, _ in
                gate.keep(notice: try notice(), key: key.publicKey)
                let (_, text) = try code("1.2.0-beta.1")
                #expect(gate.submit(text) == nil)
                gate.evaluate(now: Date().addingTimeInterval(2 * 86_400))
                #expect(gate.isOpen)
                gate.evaluate(now: Date().addingTimeInterval(4 * 86_400))
                #expect(gate.state == .mustGoOnline)
                gate.evaluate(now: Date().addingTimeInterval(-3 * 86_400))
                #expect(gate.state == .mustGoOnline, "a clock set back doesn't help")
            }
        }

        @Test func testTheAdminOpensEveryReleaseOnTheirOwnMac() throws {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("listy-admin-\(UUID().uuidString).txt")
            defer { try? FileManager.default.removeItem(at: file) }
            try withGate(release: "0.9.0") { gate, _ in
                #expect(gate.takeAdminPass(from: file) != nil, "Listy Admin hasn't set up this Mac")
                let pass = AccessCodes.AdminPass(name: "Ana", mac: "mac-1")
                try Data(AccessCodes.make(pass, key: key).utf8).write(to: file)
                #expect(gate.takeAdminPass(from: file) == nil)
                #expect(gate.isOpen, "no invite, no notice, an old release: still in")
                #expect(gate.isAdmin)
                #expect(gate.person?.name == "Ana")
                gate.signOut()
                #expect(!gate.isOpen)
                #expect(!gate.isAdmin)
            }
            try withGate(mac: "mac-2") { gate, _ in
                #expect(gate.takeAdminPass(from: file) == AccessCodes.Problem.wrongMac.message, "copied to another Mac, it's worthless")
                #expect(!gate.isOpen)
            }
        }
    }
}

import Foundation
import Testing
import CryptoKit
@testable import ListyAccess
@testable import Listy

extension ListyUnitTests {
    /// Invites and the update notice: made with a throwaway key here (see `Signed` below), never the real one.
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
            return (c, try Signed.invite(c, key: key))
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
            let quoted = "> Your invite:\n> " + text.prefix(40) + "\n> " + text.dropFirst(40) + "\n> See you"
            #expect(AccessCodes.find(in: quoted) == text)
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
            let fake = try Signed.invite(AccessCodes.Code(name: "Someone", release: thisRelease), key: other)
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
            let data = try Signed.notice(s, key: key)
            let back = try AccessCodes.readStatus(data, publicKey: key.publicKey)
            #expect(back.latest == s.latest)
            #expect(back.minimum == s.minimum)
            #expect(back.revoked == ["ABC234"])
            #expect(back.message == "Please update")
            #expect(back == s, "reads back exactly, dates included")
            for _ in 0..<50 {
                let c = AccessCodes.Code(name: "Round trip", release: thisRelease, issued: Date(), expires: Date().addingTimeInterval(86_400.5))
                #expect(try AccessCodes.read(Signed.invite(c, key: key), publicKey: key.publicKey) == c)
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
            let message = "Hi Juan! You're invited.\n\n1. Download Listy: https://example.com/listy\n\nYour invite (only for you, for Listy \(thisRelease)):\n" + text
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
            #expect(AccessCodes.find(in: String(repeating: "LISTY1- ", count: 24_000)) == nil, "also as much as can be pasted")
        }

        // MARK: One Mac

        @Test func testAnInviteForOneMacOpensNoOther() throws {
            let mine = "MAC-ABCD-EFGH-JKLM-NPQR", other = "MAC-2345-6789-ABCD-EFGH"
            let c = AccessCodes.Code(name: "Ana", release: "1.2.0-beta.1", mac: mine)
            let text = try Signed.invite(c, key: key)
            #expect(try AccessCodes.read(text, publicKey: key.publicKey) == c)
            for (mac, works) in [(mine, true), (other, false), (nil, false)] as [(String?, Bool)] {
                try withGate(mac: mac) { gate, _ in
                    gate.keep(notice: try notice(), key: key.publicKey)
                    #expect(gate.submit(text) == (works ? nil : AccessCodes.Problem.anotherMac.message))
                    #expect(gate.isOpen == works)
                }
            }
            // The settings of a Mac it works on, copied to another one.
            try withGate(mac: other) { gate, defaults in
                gate.keep(notice: try notice(), key: key.publicKey)
                defaults.set(text, forKey: "testerCode")
                gate.evaluate()
                #expect(gate.state == .signedOut(AccessCodes.Problem.anotherMac.message))
            }
        }

        @Test func testAMacsIDHidesItsHardwareAndReadsBack() throws {
            let id = AccessCodes.macID(hardware: "11111111-2222-3333-4444-555555555555")
            #expect(id == AccessCodes.macID(hardware: "11111111-2222-3333-4444-555555555555"))
            #expect(id != AccessCodes.macID(hardware: "11111111-2222-3333-4444-555555555556"))
            #expect(id.count == 23)
            #expect(AccessCodes.macID(in: "Here you go: \(id.lowercased())\n thanks!") == id)
            #expect(AccessCodes.macID(in: "Is it the MAC- one? (MAC-1234) This: \(id)") == id, "the first MAC- needn't be the ID")
            #expect(AccessCodes.macID(in: String(id.dropLast())) == nil)
            #expect(AccessCodes.macID(in: "hello") == nil)
        }

        // MARK: The gate

        /// A gate with its own settings, thrown away afterwards.
        func withGate(release: String = "1.2.0-beta.1", alsoOpens: [String] = [], mac: String? = "MAC-TEST-TEST-TEST-TEST", _ body: (AccessGate, UserDefaults) throws -> Void) throws {
            let name = "listy-gate-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            try body(AccessGate(release: release, alsoOpens: alsoOpens, publicKey: key.publicKey, mac: mac, defaults: defaults), defaults)
        }

        func notice(latest: String = "1.2.0-beta.1", minimum: String = "1.2.0-beta.1", revoked: [String] = [], issued: Date = Date()) throws -> Data {
            try Signed.notice(AccessCodes.Status(latest: latest, minimum: minimum, download: "https://example.com", revoked: revoked, issued: issued), key: key)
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
                #expect(gate.person == c)
                gate.evaluate()
                #expect(opened == 1)
                gate.signOut()
                #expect(gate.state == .signedOut(nil))
                #expect(gate.person == nil)
                #expect(closed == 1, "the desktop paper goes away")
            }
        }

        /// Opened straight from the .dmg, Listy would be gone once that's ejected, so the sign-in window says so.
        @Test func testListyOnItsDiskImageIsntInPlaceYet() {
            #expect(AppPlace.isPassing("/Volumes/Listy/Listy.app"))
            #expect(AppPlace.isPassing("/Volumes/Listy 1/Listy.app"))
            #expect(AppPlace.isPassing("/private/var/folders/ab/cd/T/AppTranslocation/0F2A/d/Listy.app"))
            #expect(!AppPlace.isPassing("/Applications/Listy.app"))
            #expect(!AppPlace.isPassing("/Users/ana/Applications/Listy.app"))
            #expect(!AppPlace.isPassing("/Volumes/Work/Applications/Listy.app"))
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

        /// Someone who was stopped could keep Listy away from the notice and set the clock back every day.
        @Test func testAClockSetBackDoesNotReplaceTheNotice() throws {
            try withGate { gate, defaults in
                let web = DateFormatter()
                web.locale = Locale(identifier: "en_US_POSIX")
                web.timeZone = TimeZone(identifier: "GMT")
                web.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
                gate.keep(notice: try notice(), key: key.publicKey)
                let (_, text) = try code("1.2.0-beta.1")
                #expect(gate.submit(text) == nil)
                #expect(gate.isOpen)
                // Two days on, the clock is set back to today: the notice looks new again.
                let later = Date().addingTimeInterval(2 * 86_400)
                defaults.set(later.timeIntervalSince1970, forKey: "accessLatestTime")
                gate.evaluate()
                #expect(gate.state == .mustGoOnline)
                // Online again, the real date counts, and the notice is still recent enough.
                gate.setClock(by: web.string(from: later))
                gate.evaluate()
                #expect(gate.isOpen)
            }
        }

        /// It used to count the minutes the Mac was awake, so a laptop could take days to hear that an invite was stopped.
        @Test func testItLooksForANewNoticeByTheClock() async throws {
            let name = "listy-gate-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            let gate = AccessGate(release: "1.2.0-beta.1", publicKey: key.publicKey, defaults: defaults)
            #expect(gate.lookIsDue())
            await gate.refresh()
            #expect(!gate.lookIsDue())
            #expect(!gate.lookIsDue(Date().addingTimeInterval(5 * 3600)))
            #expect(gate.lookIsDue(Date().addingTimeInterval(6 * 3600)), "also when the Mac slept through them")
            #expect(gate.lookIsDue(Date().addingTimeInterval(-86_400)), "a clock set back doesn't put it off")
        }

        /// Setting the Mac's clock back must not bring an invite back that ran out: GitHub's date counts.
        @Test func testTheTimeIsGitHubsWhenTheClockIsWrong() throws {
            try withGate { gate, _ in
                let web = DateFormatter()
                web.locale = Locale(identifier: "en_US_POSIX")
                web.timeZone = TimeZone(identifier: "GMT")
                web.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
                gate.setClock(by: web.string(from: Date().addingTimeInterval(10 * 86_400)))
                #expect(abs(gate.time.timeIntervalSinceNow - 10 * 86_400) < 5)
                gate.setClock(by: "not a date")
                #expect(abs(gate.time.timeIntervalSinceNow - 10 * 86_400) < 5, "nothing to go by, so nothing changes")
                gate.setClock(by: web.string(from: Date().addingTimeInterval(60)))
                #expect(abs(gate.time.timeIntervalSinceNow) < 5, "a minute is nothing")
            }
        }

        /// Listy Admin used to open Listy with a pass of its own. Nothing but an invite may open it now.
        @Test func testAnAdminPassFromAnEarlierBuildOpensNothing() throws {
            try withGate { gate, defaults in
                gate.keep(notice: try notice(), key: key.publicKey)
                let (_, invite) = try code("1.2.0-beta.1")
                let pass = invite.replacingOccurrences(of: "LISTY1-", with: "LISTYADMIN1-")
                defaults.set(pass, forKey: "adminPass")
                gate.start()
                #expect(!gate.isOpen)
                #expect(defaults.string(forKey: "adminPass") == nil, "and it's cleared away")
                #expect(gate.submit(pass) == AccessCodes.Problem.notACode.message)
                #expect(!gate.isOpen)
            }
        }
    }
}

/// Signs invites and notices for the tests. Listy itself has no code that can, and Listy Admin's own tests
/// (in listy-admin) check that what it really makes can be read here.
enum Signed {
    static func invite(_ code: AccessCodes.Code, key: Curve25519.Signing.PrivateKey) throws -> String {
        let payload = try encoder.encode(code)
        return AccessCodes.prefix + url(payload) + "." + url(try key.signature(for: payload))
    }

    static func notice(_ status: AccessCodes.Status, key: Curve25519.Signing.PrivateKey) throws -> Data {
        let payload = try encoder.encode(status)
        let out = JSONEncoder()
        out.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try out.encode(["status": payload.base64EncodedString(), "sig": try key.signature(for: payload).base64EncodedString()])
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    private static func url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

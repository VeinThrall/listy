import Foundation
import Testing
import CryptoKit
import ListyAccess
@testable import Listy

extension ListyUnitTests {
    /// Tester codes and the update notice: made with a throwaway key here, never the real one.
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

        @Test func testAlphaBadge() {
            #expect(AccessCodes.badge(for: "1.2.0-alpha.1") == "ALPHA 1")
            #expect(AccessCodes.badge(for: "1.3.0-beta.2") == "BETA 2")
            #expect(AccessCodes.badge(for: "1.2.0") == nil)
        }
    }
}

import XCTest
import CryptoKit
import ListyAccess
@testable import Listy

/// Tester codes and the update notice: made with a throwaway key here, never the real one.
/// (No @MainActor on the class and no stored properties: XCTest makes one of these per test, off the main actor.)
final class AccessTests: XCTestCase {
    static let testKey = Curve25519.Signing.PrivateKey()
    var key: Curve25519.Signing.PrivateKey { Self.testKey }
    /// (Not called `release`: on an XCTestCase that name would replace Objective-C's memory-management method.)
    var thisRelease: String { "1.2.0-alpha.1" }

    func code(_ release: String = "1.2.0-alpha.1", expires: Date? = nil) throws -> (AccessCodes.Code, String) {
        let c = AccessCodes.Code(name: "Juan Dela Cruz", release: release, expires: expires)
        return (c, try AccessCodes.make(c, key: key))
    }

    func testCodeRoundTrip() throws {
        let (c, text) = try code()
        XCTAssertTrue(text.hasPrefix("LISTY1-"))
        let back = try AccessCodes.read(text, publicKey: key.publicKey)
        XCTAssertEqual(back.id, c.id)
        XCTAssertEqual(back.name, "Juan Dela Cruz")
        XCTAssertEqual(back.release, thisRelease)
        XCTAssertNil(AccessCodes.problem(with: back, release: thisRelease, status: nil))
    }

    func testCodeCanBeUsedAgainAndAgain() throws {
        let (_, text) = try code()
        for _ in 0..<5 { XCTAssertNoThrow(try AccessCodes.read(text, publicKey: key.publicKey)) }
    }

    func testPastedWithSpacesAndLineBreaks() throws {
        let (_, text) = try code()
        let messy = "  " + text.prefix(40) + "\n" + text.dropFirst(40) + " \n"
        XCTAssertNoThrow(try AccessCodes.read(messy, publicKey: key.publicKey))
    }

    func testChangedCodeIsRejected() throws {
        let (_, text) = try code()
        var chars = Array(text)
        let i = AccessCodes.prefix.count + 5
        chars[i] = chars[i] == "A" ? "B" : "A"
        XCTAssertThrowsError(try AccessCodes.read(String(chars), publicKey: key.publicKey))
    }

    func testCodeFromAnotherKeyIsRejected() throws {
        let other = Curve25519.Signing.PrivateKey()
        let fake = try AccessCodes.make(AccessCodes.Code(name: "Someone", release: thisRelease), key: other)
        XCTAssertThrowsError(try AccessCodes.read(fake, publicKey: key.publicKey)) { e in
            XCTAssertEqual(e as? AccessCodes.Problem, .badSignature)
        }
    }

    func testNotACode() {
        XCTAssertThrowsError(try AccessCodes.read("hello", publicKey: key.publicKey)) { e in
            XCTAssertEqual(e as? AccessCodes.Problem, .notACode)
        }
        XCTAssertThrowsError(try AccessCodes.read("LISTY1-abc", publicKey: key.publicKey))
    }

    func testEachUpdateNeedsItsOwnCode() throws {
        let (c, _) = try code("1.2.0-alpha.1")
        XCTAssertEqual(AccessCodes.problem(with: c, release: "1.2.0-alpha.2", status: nil), .wrongRelease("1.2.0-alpha.1"))
    }

    func testExpiredCode() throws {
        let (c, _) = try code(expires: Date().addingTimeInterval(-60))
        XCTAssertEqual(AccessCodes.problem(with: c, release: thisRelease, status: nil), .expired)
    }

    func testSwitchedOffCode() throws {
        let (c, _) = try code()
        let s = AccessCodes.Status(latest: thisRelease, minimum: thisRelease, download: "https://example.com", revoked: [c.id])
        XCTAssertEqual(AccessCodes.problem(with: c, release: thisRelease, status: s), .switchedOff)
    }

    func testStatusRoundTripAndTampering() throws {
        let s = AccessCodes.Status(latest: "1.2.0-alpha.2", minimum: "1.2.0-alpha.2", download: "https://github.com/x/y", revoked: ["ABC234"], message: "Please update")
        let data = try AccessCodes.signedStatus(s, key: key)
        let back = try AccessCodes.readStatus(data, publicKey: key.publicKey)
        XCTAssertEqual(back.latest, s.latest)
        XCTAssertEqual(back.minimum, s.minimum)
        XCTAssertEqual(back.revoked, ["ABC234"])
        XCTAssertEqual(back.message, "Please update")
        XCTAssertEqual(back, s, "reads back exactly, dates included")
        for _ in 0..<50 {
            let c = AccessCodes.Code(name: "Round trip", release: thisRelease, issued: Date(), expires: Date().addingTimeInterval(86_400.5))
            XCTAssertEqual(try AccessCodes.read(AccessCodes.make(c, key: key), publicKey: key.publicKey), c)
        }
        // Someone edits the notice to let an old version in again: the signature no longer matches.
        var text = String(data: data, encoding: .utf8)!
        let payload = String(data: try JSONEncoder().encode(["x": 1]), encoding: .utf8)!
        text = text.replacingOccurrences(of: "\"status\" : \"", with: "\"status\" : \"" + Data(payload.utf8).base64EncodedString())
        XCTAssertThrowsError(try AccessCodes.readStatus(Data(text.utf8), publicKey: key.publicKey))
        XCTAssertThrowsError(try AccessCodes.readStatus(data, publicKey: Curve25519.Signing.PrivateKey().publicKey))
    }

    func testReleaseOrder() {
        let order = ["1.1.0", "1.2.0-alpha.1", "1.2.0-alpha.2", "1.2.0-alpha.10", "1.2.0-beta.1", "1.2.0", "1.2.1", "1.10.0"]
        for i in 0..<order.count {
            for j in 0..<order.count {
                let expected: ComparisonResult = i < j ? .orderedAscending : (i > j ? .orderedDescending : .orderedSame)
                XCTAssertEqual(AccessCodes.compare(order[i], order[j]), expected, "\(order[i]) vs \(order[j])")
            }
        }
    }

    func testPublicKeyText() {
        let text = key.publicKey.rawRepresentation.base64EncodedString()
        XCTAssertNotNil(AccessCodes.publicKey(base64: text + "\n"))
        XCTAssertNil(AccessCodes.publicKey(base64: ""))
        XCTAssertNil(AccessCodes.publicKey(base64: "not a key"))
    }

    func testIDsAreShortAndVaried() {
        let ids = Set((0..<200).map { _ in AccessCodes.newID() })
        XCTAssertGreaterThan(ids.count, 195)
        XCTAssertTrue(ids.allSatisfy { $0.count == 6 })
    }

    func testAlphaBadge() {
        XCTAssertEqual(AccessCodes.badge(for: "1.2.0-alpha.1"), "ALPHA 1")
        XCTAssertEqual(AccessCodes.badge(for: "1.3.0-beta.2"), "BETA 2")
        XCTAssertNil(AccessCodes.badge(for: "1.2.0"))
    }
}

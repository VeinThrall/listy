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

    @Test func testListyAcceptsANoticeMadeHere() throws {
        let status = AccessCodes.Status(latest: "1.2.0-beta.2", minimum: "1.2.0-beta.1", download: "https://example.com", revoked: ["ABC234"], message: "Please update")
        let data = try Signing.notice(status, key: key)
        #expect(try AccessCodes.readStatus(data, publicKey: key.publicKey) == status)
        #expect(throws: (any Error).self) { try AccessCodes.readStatus(data, publicKey: Curve25519.Signing.PrivateKey().publicKey) }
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

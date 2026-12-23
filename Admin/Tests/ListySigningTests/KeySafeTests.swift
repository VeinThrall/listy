import Foundation
import Testing
import CryptoKit
import LocalAuthentication
@testable import ListySigning

/// Keeping the signing key safe, with throwaway keys.
struct KeySafeTests {
    let key = Curve25519.Signing.PrivateKey()

    @Test func testASealedKeyOpensOnlyWithTheRightKey() throws {
        let mine = P256.KeyAgreement.PrivateKey(), other = P256.KeyAgreement.PrivateKey()
        let sealed = try SealedKey.seal(key, enclave: Data(), receiver: mine.publicKey)
        #expect(try sealed.open { try mine.sharedSecretFromKeyAgreement(with: $0) }.rawRepresentation == key.rawRepresentation)
        #expect(throws: (any Error).self) { try sealed.open { try other.sharedSecretFromKeyAgreement(with: $0) } }
        var bent = sealed
        bent.box[bent.box.count - 1] ^= 1
        #expect(throws: (any Error).self) { try bent.open { try mine.sharedSecretFromKeyAgreement(with: $0) } }
        let file = try JSONEncoder().encode(sealed)
        #expect(file.range(of: key.rawRepresentation) == nil)
        #expect(!String(decoding: file, as: UTF8.self).contains(key.rawRepresentation.base64EncodedString()))
        #expect(try JSONDecoder().decode(SealedKey.self, from: file) == sealed)
    }

    /// With this Mac's own Secure Enclave, where it has one (GitHub's Macs don't), and no Touch ID so nobody has to be there.
    @Test(.enabled(if: SealedKey.isAvailable)) func testThisMacsSecureEnclaveLocksAndUnlocks() throws {
        let sealed = try SealedKey.lock(key, context: LAContext(), asks: false)
        let again = try JSONDecoder().decode(SealedKey.self, from: JSONEncoder().encode(sealed))
        #expect(try again.unlock(context: LAContext()).rawRepresentation == key.rawRepresentation)
    }

    @Test func testABackupNeedsItsPassword() throws {
        let text = try KeyBackup.make(key, password: "correct horse é battery")
        #expect(KeyBackup.needsPassword(text))
        #expect(!text.contains(key.rawRepresentation.base64EncodedString()))
        #expect(try KeyBackup.read(text, password: "correct horse e\u{301} battery").rawRepresentation == key.rawRepresentation, "however é was typed")
        #expect(throws: KeyBackup.Problem.wrongPassword) { try KeyBackup.read(text, password: "correct horse") }
        #expect(throws: KeyBackup.Problem.notABackup) { try KeyBackup.read(KeyBackup.prefix + "abc", password: "x") }
        #expect(throws: KeyBackup.Problem.notABackup) { try KeyBackup.read("hello", password: "") }
    }

    @Test func testAnOldBackupStillReads() throws {
        let old = "Listy signing key. KEEP SECRET.\n" + key.rawRepresentation.base64EncodedString() + "\n"
        #expect(!KeyBackup.needsPassword(old))
        #expect(try KeyBackup.read(old, password: "").rawRepresentation == key.rawRepresentation)
    }
}

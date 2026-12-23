import Foundation
import CryptoKit
import CommonCrypto
import LocalAuthentication
import Security

/// Where the signing key is kept: locked with a second key that lives inside this Mac's Secure Enclave. That one can't be
/// copied out, not even by macOS, and only works after Touch ID or this Mac's password. So the file alone is worthless,
/// on this Mac and on any other.
public struct SealedKey: Codable, Equatable, Sendable {
    /// The Secure Enclave's own, encrypted, way of finding its key again. Only this Mac's Secure Enclave can use it.
    var enclave: Data
    /// The other half of the key exchange, made for this one sealing.
    var sender: Data
    /// The signing key, encrypted.
    var box: Data

    private static func boxKey(_ secret: SharedSecret, sender: Data) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: sender, sharedInfo: Data("Listy signing key 1".utf8), outputByteCount: 32)
    }

    /// Locks a signing key for whoever holds the private half of `receiver`.
    static func seal(_ key: Curve25519.Signing.PrivateKey, enclave: Data, receiver: P256.KeyAgreement.PublicKey) throws -> SealedKey {
        let once = P256.KeyAgreement.PrivateKey()
        let sender = once.publicKey.x963Representation
        let secret = try once.sharedSecretFromKeyAgreement(with: receiver)
        guard let box = try AES.GCM.seal(key.rawRepresentation, using: boxKey(secret, sender: sender)).combined else { throw CryptoKitError.incorrectParameterSize }
        return SealedKey(enclave: enclave, sender: sender, box: box)
    }

    /// Unlocks it. `agree` is the private half's part in it.
    func open(_ agree: (P256.KeyAgreement.PublicKey) throws -> SharedSecret) throws -> Curve25519.Signing.PrivateKey {
        let secret = try agree(P256.KeyAgreement.PublicKey(x963Representation: sender))
        let raw = try AES.GCM.open(AES.GCM.SealedBox(combined: box), using: Self.boxKey(secret, sender: sender))
        return try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    }

    // MARK: The Secure Enclave

    public static var isAvailable: Bool { SecureEnclave.isAvailable }

    /// Locks a key to this Mac, and makes sure it opens again before anything relies on it. `context` is the Touch ID (or
    /// password) you just gave. `asks: false` is only for tests: a key that needs no Touch ID.
    public static func lock(_ key: Curve25519.Signing.PrivateKey, context: LAContext, asks: Bool = true) throws -> SealedKey {
        var problem: Unmanaged<CFError>?
        let flags: SecAccessControlCreateFlags = asks ? [.privateKeyUsage, .userPresence] : .privateKeyUsage
        guard let rules = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, flags, &problem) else {
            throw problem!.takeRetainedValue()
        }
        let mine = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: rules, authenticationContext: context)
        let sealed = try seal(key, enclave: mine.dataRepresentation, receiver: mine.publicKey)
        guard try sealed.unlock(context: context).rawRepresentation == key.rawRepresentation else { throw CryptoKitError.authenticationFailure }
        return sealed
    }

    /// Opens it with this Mac's Secure Enclave. (It may show Touch ID, so never call it on the main thread.)
    public func unlock(context: LAContext) throws -> Curve25519.Signing.PrivateKey {
        let mine = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: enclave, authenticationContext: context)
        return try open { try mine.sharedSecretFromKeyAgreement(with: $0) }
    }
}

/// A backup of the signing key, as text, that only opens with its password.
public enum KeyBackup {
    public static let prefix = "LISTYKEY1-"
    public static let shortestPassword = 12
    /// How often the password is worked through, which is what makes guessing it slow.
    static let rounds: UInt32 = 600_000

    public enum Problem: Error, Equatable {
        case notABackup
        case wrongPassword
        case failed
    }

    struct Contents: Codable {
        var salt: Data
        var rounds: UInt32
        var box: Data
    }

    public static func needsPassword(_ text: String) -> Bool { text.contains(prefix) }

    public static func make(_ key: Curve25519.Signing.PrivateKey, password: String) throws -> String {
        var salt = Data(count: 16)
        guard salt.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }) == errSecSuccess else { throw Problem.failed }
        guard let box = try AES.GCM.seal(key.rawRepresentation, using: derived(password, salt: salt, rounds: rounds)).combined else { throw Problem.failed }
        let code = try JSONEncoder().encode(Contents(salt: salt, rounds: rounds, box: box)).base64EncodedString()
        return "Backup of the Listy signing key. It opens in Listy Admin, with the password you chose.\n" + prefix + code + "\n"
    }

    /// Reads a backup, also the ones Listy Admin made before they had a password.
    public static func read(_ text: String, password: String) throws -> Curve25519.Signing.PrivateKey {
        guard let start = text.range(of: prefix) else {
            guard let key = Signing.key(fromBackup: text) else { throw Problem.notABackup }
            return key
        }
        let code = text[start.upperBound...].prefix { !$0.isWhitespace }
        // (The rounds come from the file, so a doctored one mustn't make this take forever.)
        guard let data = Data(base64Encoded: String(code)), let c = try? JSONDecoder().decode(Contents.self, from: data),
              (100_000...5_000_000).contains(c.rounds), let box = try? AES.GCM.SealedBox(combined: c.box) else { throw Problem.notABackup }
        guard let raw = try? AES.GCM.open(box, using: derived(password, salt: c.salt, rounds: c.rounds)) else { throw Problem.wrongPassword }
        guard let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { throw Problem.notABackup }
        return key
    }

    private static func derived(_ password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        let words = Array(password.precomposedStringWithCanonicalMapping.utf8).map { Int8(bitPattern: $0) }
        let salt = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), words, words.count, salt, salt.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
        guard status == Int32(kCCSuccess) else { throw Problem.failed }
        return SymmetricKey(data: out)
    }
}

import Foundation
import CryptoKit

/// Tester access codes and the update notice, shared by Listy and the Listy Codes tool.
///
/// How it works:
/// - The developer's private signing key lives only in the Keychain of the developer's Mac (Listy Codes makes it).
///   The app carries only the matching public key, which can check codes but can't make them.
/// - A code says who it's for and which release it unlocks. It can be used again and again, but only for that
///   release: every update needs new codes.
/// - The update notice (status.json, published on GitHub) is signed the same way. It names the newest release,
///   the oldest one still allowed (older ones stop opening) and any codes that were switched off.
public enum AccessCodes {
    public static let prefix = "LISTY1-"

    /// What a tester code says. Short JSON keys keep codes shorter.
    public struct Code: Codable, Equatable, Sendable {
        /// A short random id, so one code can be switched off without touching the others.
        public var id: String
        /// Who the code is for.
        public var name: String
        /// The release it unlocks, like 1.2.0-alpha.1.
        public var release: String
        public var issued: Date
        public var expires: Date?

        public init(id: String = AccessCodes.newID(), name: String, release: String, issued: Date = Date(), expires: Date? = nil) {
            self.id = id
            self.name = name
            self.release = release
            // Whole seconds, so a code reads back exactly as it was made.
            self.issued = AccessCodes.wholeSeconds(issued)
            self.expires = expires.map(AccessCodes.wholeSeconds)
        }

        enum CodingKeys: String, CodingKey {
            case id = "i", name = "n", release = "v", issued = "t", expires = "x"
        }
    }

    /// The signed update notice.
    public struct Status: Codable, Equatable, Sendable {
        /// The newest release.
        public var latest: String
        /// The oldest release still allowed to open.
        public var minimum: String
        /// Where testers get the newest release.
        public var download: String
        /// Codes that were switched off.
        public var revoked: [String]
        public var issued: Date
        /// An optional line shown to testers.
        public var message: String?

        public init(latest: String, minimum: String, download: String, revoked: [String] = [], issued: Date = Date(), message: String? = nil) {
            self.latest = latest
            self.minimum = minimum
            self.download = download
            self.revoked = revoked
            self.issued = AccessCodes.wholeSeconds(issued)
            self.message = message
        }
    }

    public enum Problem: Error, Equatable, Sendable {
        case notACode
        case badSignature
        case wrongRelease(String)
        case expired
        case switchedOff
        case noKey
    }

    // MARK: Making (Listy Codes only: needs the private key)

    public static func make(_ code: Code, key: Curve25519.Signing.PrivateKey) throws -> String {
        let payload = try encoder.encode(code)
        let signature = try key.signature(for: payload)
        return prefix + base64URL(payload) + "." + base64URL(signature)
    }

    public static func signedStatus(_ status: Status, key: Curve25519.Signing.PrivateKey) throws -> Data {
        let payload = try encoder.encode(status)
        let signature = try key.signature(for: payload)
        let envelope = Envelope(status: payload.base64EncodedString(), sig: signature.base64EncodedString())
        let out = JSONEncoder()
        out.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try out.encode(envelope)
    }

    // MARK: Checking (the app: needs only the public key)

    /// Reads a code and checks its signature. It doesn't check the release or the date: see `problem(with:...)`.
    public static func read(_ text: String, publicKey: Curve25519.Signing.PublicKey) throws -> Code {
        let clean = text.components(separatedBy: .whitespacesAndNewlines).joined()
        guard clean.hasPrefix(prefix) else { throw Problem.notACode }
        let parts = clean.dropFirst(prefix.count).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let payload = fromBase64URL(String(parts[0])), let signature = fromBase64URL(String(parts[1])) else {
            throw Problem.notACode
        }
        guard publicKey.isValidSignature(signature, for: payload) else { throw Problem.badSignature }
        guard let code = try? decoder.decode(Code.self, from: payload) else { throw Problem.notACode }
        return code
    }

    public static func readStatus(_ data: Data, publicKey: Curve25519.Signing.PublicKey) throws -> Status {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              let payload = Data(base64Encoded: envelope.status),
              let signature = Data(base64Encoded: envelope.sig) else { throw Problem.notACode }
        guard publicKey.isValidSignature(signature, for: payload) else { throw Problem.badSignature }
        guard let status = try? decoder.decode(Status.self, from: payload) else { throw Problem.notACode }
        return status
    }

    /// Whether a (signed, already read) code may open this release now.
    public static func problem(with code: Code, release: String, status: Status?, now: Date = Date()) -> Problem? {
        if code.release != release { return .wrongRelease(code.release) }
        if let x = code.expires, x < now { return .expired }
        if let s = status, s.revoked.contains(code.id) { return .switchedOff }
        return nil
    }

    public static func publicKey(base64: String) -> Curve25519.Signing.PublicKey? {
        let clean = base64.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let raw = Data(base64Encoded: clean) else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    /// A short id like "K7QX2M" (no look-alike letters).
    public static func newID() -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in letters[Int.random(in: 0..<letters.count)] })
    }

    // MARK: Release numbers

    /// "ALPHA 1" for 1.2.0-alpha.1, nothing for a normal release.
    public static func badge(for release: String) -> String? {
        let parts = release.split(separator: "-", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        return parts[1].replacingOccurrences(of: ".", with: " ").uppercased()
    }

    /// Compares releases like 1.2.0-alpha.1 < 1.2.0-alpha.2 < 1.2.0-beta.1 < 1.2.0 < 1.2.1.
    public static func compare(_ a: String, _ b: String) -> ComparisonResult {
        func pieces(_ s: String) -> (main: [Int], pre: [String]) {
            let parts = s.trimmingCharacters(in: .whitespaces).split(separator: "-", maxSplits: 1).map(String.init)
            let main = (parts.first ?? "").split(separator: ".").map { Int($0) ?? 0 }
            let pre = parts.count > 1 ? parts[1].split(separator: ".").map(String.init) : []
            return (main, pre)
        }
        let x = pieces(a), y = pieces(b)
        for i in 0..<max(x.main.count, y.main.count) {
            let p = i < x.main.count ? x.main[i] : 0
            let q = i < y.main.count ? y.main[i] : 0
            if p != q { return p < q ? .orderedAscending : .orderedDescending }
        }
        // A release without a pre-release tag comes after its alphas and betas.
        if x.pre.isEmpty && y.pre.isEmpty { return .orderedSame }
        if x.pre.isEmpty { return .orderedDescending }
        if y.pre.isEmpty { return .orderedAscending }
        for i in 0..<max(x.pre.count, y.pre.count) {
            guard i < x.pre.count else { return .orderedAscending }
            guard i < y.pre.count else { return .orderedDescending }
            let p = x.pre[i], q = y.pre[i]
            if p == q { continue }
            if let m = Int(p), let n = Int(q) { return m < n ? .orderedAscending : .orderedDescending }
            return p < q ? .orderedAscending : .orderedDescending
        }
        return .orderedSame
    }

    // MARK: Plumbing

    /// Dates are saved as seconds; dropping the fraction keeps them exactly equal after a round trip.
    public static func wholeSeconds(_ d: Date) -> Date {
        Date(timeIntervalSince1970: d.timeIntervalSince1970.rounded(.down))
    }

    struct Envelope: Codable {
        var status: String
        var sig: String
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func fromBase64URL(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }
}

extension AccessCodes.Problem {
    /// What a tester sees.
    public var message: String {
        switch self {
        case .notACode: return "That doesn't look like a Listy tester code. Copy the whole code, starting with LISTY1-."
        case .badSignature: return "That code isn't valid. Ask for a new one."
        case .wrongRelease(let r): return "That code is for Listy \(r). Each update needs a new code; ask for this version's."
        case .expired: return "That code has expired. Ask for a new one."
        case .switchedOff: return "That code has been switched off. Ask for a new one."
        case .noKey: return "This copy of Listy can't check codes. Download Listy again from the official link."
        }
    }
}

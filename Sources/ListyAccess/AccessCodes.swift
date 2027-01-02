import Foundation
import CryptoKit
import IOKit

/// Who may open Listy. Everyone pastes an invite. It carries a code that says who it's for and which release it unlocks.
/// A code can be used again and again, but only for that release: every update needs new invites.
///
/// This only reads and checks. Invites are made and signed by Listy Admin, a separate app for the person who makes Listy
/// (the Admin folder), with a private key that never leaves their Mac. Listy carries the matching public key, which can
/// check a signature but can't make one.
///
/// The update notice (status.json, published on GitHub) is signed the same way. It names the newest release, the oldest
/// one still allowed (older ones stop opening) and any invites that were switched off.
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
        /// The one Mac it opens Listy on (see `thisMac`), or nil for any.
        public var mac: String?
        public var issued: Date
        public var expires: Date?

        public init(id: String = AccessCodes.newID(), name: String, release: String, mac: String? = nil, issued: Date = Date(), expires: Date? = nil) {
            self.id = id
            self.name = name
            self.release = release
            self.mac = mac
            // Whole seconds, so a code reads back exactly as it was made.
            self.issued = AccessCodes.wholeSeconds(issued)
            self.expires = expires.map(AccessCodes.wholeSeconds)
        }

        enum CodingKeys: String, CodingKey {
            case id = "i", name = "n", release = "v", mac = "m", issued = "t", expires = "x"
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
        /// It never ends, and this Listy has no other way to stop it.
        case noEnd
        case switchedOff
        case noKey
        case anotherMac
    }

    // MARK: Checking (the app: needs only the public key)

    /// Finds the code in whatever was pasted: the code alone, a line of it, or the whole invite message, with any
    /// spaces, line breaks and ">" marks an email or chat put inside it. Nil if there's no complete code.
    public static func find(in text: String) -> String? {
        guard text.utf8.count < 200_000 else { return nil }
        // From the end: a forwarded message can have an older invite above the new one.
        var end = text.endIndex
        while let start = text.range(of: prefix, options: .backwards, range: text.startIndex..<end) {
            // (Only as far as the one after it. So a cut-off code takes nothing from the next, and long texts are quick.)
            if let code = complete(text[start.upperBound..<end]) { return code }
            end = start.lowerBound
        }
        return nil
    }

    private static func complete(_ rest: Substring) -> String? {
        var payload = "", signature = ""
        var afterDot = false
        for ch in rest {
            if ch.isWhitespace || ch == "\u{200B}" || ch == "\u{FEFF}" || ch == ">" { continue }
            if ch == ".", !afterDot {
                afterDot = true
                continue
            }
            guard ch.isASCII, ch.isLetter || ch.isNumber || ch == "-" || ch == "_" else { break }
            if afterDot { signature.append(ch) } else { payload.append(ch) }
            // A signature is always 64 bytes, which is 86 letters: whatever comes after it is just the message.
            if signature.count == 86 { return prefix + payload + "." + signature }
        }
        return nil
    }

    /// Splits a code into what it says and its signature.
    private static func parts(of text: String) throws -> (payload: Data, signature: Data) {
        guard let clean = find(in: text) else { throw Problem.notACode }
        let pieces = clean.dropFirst(prefix.count).split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 2, let payload = fromBase64URL(String(pieces[0])), let signature = fromBase64URL(String(pieces[1])) else {
            throw Problem.notACode
        }
        return (payload, signature)
    }

    /// Reads a tester's code and checks its signature. It doesn't check the release or the date: see `problem(with:...)`.
    public static func read(_ text: String, publicKey: Curve25519.Signing.PublicKey) throws -> Code {
        let (payload, signature) = try parts(of: text)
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

    /// Whether a (signed, already read) code may open this release now. `alsoOpens` names earlier releases whose codes
    /// still count (a release that was only renamed). `mustEnd`: an invite without an end date isn't taken.
    public static func problem(with code: Code, release: String, alsoOpens: [String] = [], mac: String? = AccessCodes.thisMac, status: Status?, now: Date = Date(), mustEnd: Bool = false) -> Problem? {
        if let only = code.mac, only != mac { return .anotherMac }
        if code.release != release && !alsoOpens.contains(code.release) { return .wrongRelease(code.release) }
        if let x = code.expires, x < now { return .expired }
        if mustEnd && code.expires == nil { return .noEnd }
        if let s = status, s.revoked.contains(code.id) { return .switchedOff }
        return nil
    }

    public static func publicKey(base64: String) -> Curve25519.Signing.PublicKey? {
        let clean = base64.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let raw = Data(base64Encoded: clean) else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
    }

    // MARK: One Mac

    /// This Mac's ID, like MAC-7KQ2-…: a one-way hash of its hardware id, never the id itself. Nil if macOS won't say.
    public static let thisMac: String? = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let id = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String else { return nil }
        return AccessCodes.macID(hardware: id)
    }()

    private static let macLetters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func macID(hardware id: String) -> String {
        // 16 letters out of 32: 80 bits.
        let letters = SHA256.hash(data: Data(("Listy tester's Mac\n" + id).utf8)).prefix(16).map { macLetters[Int($0) % 32] }
        return "MAC-" + stride(from: 0, to: 16, by: 4).map { String(letters[$0..<$0 + 4]) }.joined(separator: "-")
    }

    /// Finds a Mac's ID in what someone sent you, however they typed it.
    public static func macID(in text: String) -> String? {
        let upper = text.uppercased()
        var rest = upper.startIndex..<upper.endIndex
        // (Not just the first "MAC-": they may have written something about it before the ID itself.)
        while let start = upper.range(of: "MAC-", range: rest) {
            let letters = Array(upper[start.upperBound...].lazy.filter { !$0.isWhitespace && $0 != "-" }.prefix(16))
            if letters.count == 16, letters.allSatisfy(macLetters.contains) {
                return "MAC-" + stride(from: 0, to: 16, by: 4).map { String(letters[$0..<$0 + 4]) }.joined(separator: "-")
            }
            rest = start.upperBound..<upper.endIndex
        }
        return nil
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

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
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
        case .notACode: return "There's no Listy invite in that. Copy the whole message you got and paste it again."
        case .badSignature: return "That invite isn't valid. Ask for a new one."
        case .wrongRelease(let r): return "That invite is for Listy \(r). Each update comes with a new invite; ask for this version's."
        case .expired: return "That invite has ended. Ask the person who invited you for a new one."
        case .noEnd: return "That invite is an older kind, without an end date. Ask for a new one."
        case .switchedOff: return "That invite has been switched off. Ask for a new one."
        case .noKey: return "This copy of Listy can't check invites. Ask the person who invited you for a new copy."
        case .anotherMac: return "That invite is for another Mac. Click “Copy this Mac's ID” below and send it to the person who invited you."
        }
    }
}

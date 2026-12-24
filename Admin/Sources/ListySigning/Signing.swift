import Foundation
import CryptoKit
import ListyAccess

/// Makes and signs what Listy checks: invites and the update notice. It all needs the private key, so it lives here,
/// in Listy Admin's own package, and is never part of Listy.
public enum Signing {
    public static func invite(_ code: AccessCodes.Code, key: Curve25519.Signing.PrivateKey) throws -> String {
        let payload = try encoder.encode(code)
        let signature = try key.signature(for: payload)
        return AccessCodes.prefix + base64URL(payload) + "." + base64URL(signature)
    }

    /// The signed update notice, status.json.
    public static func notice(_ status: AccessCodes.Status, key: Curve25519.Signing.PrivateKey) throws -> Data {
        let payload = try encoder.encode(status)
        let signature = try key.signature(for: payload)
        let out = JSONEncoder()
        out.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try out.encode(["status": payload.base64EncodedString(), "sig": signature.base64EncodedString()])
    }

    /// The invites a new notice switches off, by id: those switched off in your list, and those the last notice switched off
    /// that aren't in the list any more. (Listy goes by the newest notice alone, so a lost list would let them all back in.)
    /// `listed` says for each invite in your list whether it's off.
    public static func switchedOff(listed: [String: Bool], last: AccessCodes.Status?) -> [String] {
        let off = listed.filter(\.value).map(\.key)
        let gone = (last?.revoked ?? []).filter { listed[$0] == nil }
        return Set(off + gone).sorted()
    }

    // MARK: When an invite ends

    /// The end of the day this many days from now. Every invite ends: a Listy without an update notice has no other way
    /// to stop one.
    public static func end(in days: Int, from now: Date = Date(), calendar: Calendar = .current) -> Date {
        endOfDay(calendar.date(byAdding: .day, value: days, to: now) ?? now.addingTimeInterval(Double(days) * 86_400), calendar: calendar)
    }

    /// Its last second, so an invite still works all through its last day.
    public static func endOfDay(_ day: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .day, for: day).map { $0.end.addingTimeInterval(-1) } ?? day
    }

    // MARK: Messages

    /// Where they get Listy: a link, or the file you send along.
    private static func getting(_ download: String) -> String {
        let link = download.trimmingCharacters(in: .whitespacesAndNewlines)
        return link.isEmpty ? "Save the Listy.dmg I sent you." : "Download Listy: \(link)"
    }

    private static let installing = "Quit Listy if it's open. Open Listy.dmg, drag Listy onto Applications (choose Replace if it asks), then open it from there. If your Mac says it can't check Listy, go to System Settings > Privacy & Security and click Open Anyway."

    /// What to send someone before their invite, to get their Mac's ID.
    public static func question(download: String) -> String {
        """
        Hi! To get into the Listy beta:

        1. \(getting(download))
        2. \(installing)
        3. Click "Copy this Mac's ID" at the bottom of Listy's window, and send it to me. I'll send your invite back.
        """
    }

    /// The message to send a tester: three steps and their code. Listy reads the whole message, so they can paste it all.
    public static func message(name: String, code: String, release: String, download: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return """
        Hi \(first)! You're invited to the Listy beta.

        1. \(getting(download))
        2. \(installing)
        3. Copy this whole message, then click Paste in Listy.

        Your invite (only for you, for Listy \(release)):
        \(code)
        """
    }

    // MARK: The key

    /// How the key on this Mac compares with the public half built into Listy.
    public enum KeyStanding: Equatable, Sendable {
        /// Listy accepts what this key signs.
        case trusted
        /// There's no key on this Mac, but Listy already trusts one: it has to come from a backup.
        case missing
        /// Another key than the one Listy trusts: Listy would refuse every invite made with it.
        case notTrusted
        /// Listy has no key yet, so this is the first one (or there's none at all).
        case first
    }

    /// Both are public halves, in base64.
    public static func standing(mine: String?, trusted: String?) -> KeyStanding {
        guard let trusted = trusted.flatMap({ AccessCodes.publicKey(base64: $0) }) else { return .first }
        guard let mine = mine.flatMap({ AccessCodes.publicKey(base64: $0) }) else { return .missing }
        return mine.rawRepresentation == trusted.rawRepresentation ? .trusted : .notTrusted
    }

    /// Reads a key backup: the key is on its last line.
    public static func key(fromBackup text: String) -> Curve25519.Signing.PrivateKey? {
        let line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
        return Data(base64Encoded: line).flatMap { try? Curve25519.Signing.PrivateKey(rawRepresentation: $0) }
    }

    // MARK: Plumbing

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

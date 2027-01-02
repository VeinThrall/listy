import Foundation
import Security
import WebKit

// What earlier versions of Listy kept in this Mac's Keychain.
//
// Listy has no sign-ins any more: nothing it reads needs one. The ones that earlier versions kept are deleted, unread, so
// macOS never has to ask for your password.

/// What earlier versions kept in the Keychain, each under its own name.
enum SecretKey: String, CaseIterable {
    /// AnimoSpace's calendar link, and before that its sign-in.
    case canvasFeedURL, canvasSession, canvasToken
    case googleClientSecret, googleRefreshToken, googleICSURL
    /// The tester code of builds before 1.2.0-beta.1. It's only read again if you ask (see AccessGate).
    case accessCode
}

enum Keychain {
    static let service = "Listy"

    static let items: KeychainStore = usesReal ? .system : .memory()

    /// Only Listy itself, with your own data, uses the real Keychain. Sample-data mode, the self-test and the unit tests
    /// get a pretend one, so they can never touch what's yours.
    private static var usesReal: Bool {
        !Demo.isOn && !CommandLine.arguments.contains("--self-test") && Storage.isTheApp
    }

    /// Whether there's an item (finding out never makes macOS ask).
    static func hasSeparate(_ key: SecretKey) -> Bool { items.exists(service, key.rawValue) }

    /// Reads one (macOS may ask).
    static func separate(_ key: SecretKey) -> String? {
        guard case .value(let d) = items.read(service, key.rawValue), let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    static func deleteSeparate(_ key: SecretKey) { _ = items.delete(service, key.rawValue) }
}

/// The sign-ins to AnimoSpace and Google that earlier versions kept: what's left of them on this Mac goes.
enum OldSignIns {
    /// The one item they were all in, and the copy that was there while it was being saved.
    static let together = ["sign-ins", "sign-ins-saving"]
    static let pagesKey = "forgotSchoolPages"
    /// The name they were under at first, before Listy was called Listy.
    static let firstService = "AnimoDeadlines"
    /// What earlier versions noted down about that item, and about moving over from the app's first name.
    private static let notes = ["keychainBuild", "keychainLeaving", "movedSignInsFromAnimoDeadlines", "movedFromAnimoDeadlines", "skipOldAppCleanup"]

    /// Each time Listy opens. (The Keychain can be slow, so not on the main thread.)
    static func clear() {
        DispatchQueue.global(qos: .utility).async { forget(in: Keychain.items) }
        for key in notes { UserDefaults.standard.removeObject(forKey: key) }
        Task { @MainActor in forgetPages() }
    }

    /// Deleted without being read. (Deleting never makes macOS ask.) An earlier tester code stays until it's used, unless
    /// you delete everything. Says whether they're all gone.
    @discardableResult
    static func forget(in items: KeychainStore, codeToo: Bool = false) -> Bool {
        let names = together + SecretKey.allCases.filter { codeToo || $0 != .accessCode }.map(\.rawValue)
        var gone = true
        for service in [Keychain.service, firstService] {
            for name in names where !items.delete(service, name) { gone = false }
        }
        return gone
    }

    /// When macOS wouldn't let one go.
    static let stillThere = "An old sign-in is still in your Keychain. Open Keychain Access, search for \(firstService) and for \(Keychain.service), and delete what you find."

    /// The cookies and pages of the sign-in window, once. (Listy shows no websites, so all of it is from signing in.)
    @MainActor private static func forgetPages() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: pagesKey) else { return }
        Task { @MainActor in
            await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            defaults.set(true, forKey: pagesKey)
        }
    }
}

/// Reading and deleting Keychain items: the real Keychain, or a pretend one for tests and sample data.
struct KeychainStore: Sendable {
    enum Answer: Equatable, Sendable {
        case value(Data)
        case missing
        /// You pressed Deny (or the Keychain is locked).
        case refused
    }

    var exists: @Sendable (_ service: String, _ account: String) -> Bool
    var read: @Sendable (_ service: String, _ account: String) -> Answer
    /// Says whether it's gone. (It is when it was never there.)
    var delete: @Sendable (_ service: String, _ account: String) -> Bool

    private static func query(_ service: String, _ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static let system = KeychainStore(
        exists: { service, account in
            // Only the item's name and dates, which macOS gives without asking.
            var q = query(service, account)
            q[kSecReturnAttributes as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess
        },
        read: { service, account in
            var q = query(service, account)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            let status = SecItemCopyMatching(q as CFDictionary, &out)
            if status == errSecSuccess, let d = out as? Data { return .value(d) }
            return status == errSecItemNotFound ? .missing : .refused
        },
        delete: { service, account in
            let status = SecItemDelete(query(service, account) as CFDictionary)
            if status == errSecSuccess || status == errSecItemNotFound { return true }
            // macOS won't do that for an item made by an app with another name (errSecInvalidOwnerEdit), and Listy had
            // another name at first. Handed the item itself, it does.
            var q = query(service, account)
            q[kSecReturnRef as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let item = out,
                  CFGetTypeID(item) == SecKeychainItemGetTypeID() else { return false }
            return SecKeychainItemDelete(item as! SecKeychainItem) == errSecSuccess
        }
    )

    /// Keeps items in memory only.
    static func memory(_ items: [String: String] = [:], service: String = Keychain.service) -> KeychainStore {
        let box = MemoryItems(Dictionary(uniqueKeysWithValues: items.map { (service + "/" + $0.key, Data($0.value.utf8)) }))
        return KeychainStore(exists: { box.get($0 + "/" + $1) != nil },
                             read: { s, a in box.get(s + "/" + a).map { .value($0) } ?? .missing },
                             delete: {
                                 box.set($0 + "/" + $1, nil)
                                 return true
                             })
    }
}

private final class MemoryItems: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data]

    init(_ items: [String: Data]) { self.items = items }

    func get(_ k: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return items[k]
    }

    func set(_ k: String, _ d: Data?) {
        lock.lock()
        defer { lock.unlock() }
        items[k] = d
    }
}

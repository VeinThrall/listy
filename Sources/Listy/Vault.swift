import Foundation
import Security

// Your sign-ins and keys, in this Mac's Keychain.
//
// They're kept together in one Keychain item. macOS guards each item separately and asks for your password again after
// every update of an app, so one item means one question (there used to be one for each sign-in and key). It's read
// once while Listy is open.

/// What Listy keeps in the Keychain.
enum SecretKey: String, CaseIterable {
    /// AnimoSpace's calendar link.
    case canvasFeedURL
    case googleClientSecret, googleRefreshToken, googleICSURL
    /// The AnimoSpace sign-in and access token of builds that had them. They're only here to be deleted: see `OldSchoolSignIn`.
    case canvasSession, canvasToken
    /// The tester code of builds before 1.2.0-beta.1. It's only read again if you ask (see AccessGate).
    case accessCode

    /// What Listy doesn't use any more.
    static let retired: [SecretKey] = [.canvasSession, .canvasToken]
}

enum Keychain {
    static let service = "Listy"

    static let vault = usesReal ? SecretVault(service: service, items: .system, build: thisBuild) : SecretVault(service: service, items: .memory())

    /// Only Listy itself, with your own data, uses the real Keychain. Sample-data mode, the self-test and the unit tests
    /// get a pretend one, so they can never see your sign-ins (or make macOS ask about them).
    private static var usesReal: Bool {
        !Demo.isOn && !CommandLine.arguments.contains("--self-test") && Bundle.main.bundlePath.hasSuffix(".app")
            && (Bundle.main.bundleIdentifier ?? "").hasPrefix("local.listy.app")
    }

    /// Which build this is: macOS treats every build of Listy as a new app when it guards the Keychain.
    private static var thisBuild: String {
        let file = Bundle.main.executableURL
        let made = file.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(version)-\(Int(made?.timeIntervalSince1970 ?? 0))"
    }

    static func get(_ key: SecretKey) -> String? { vault.get(key.rawValue) }
    static func set(_ value: String?, for key: SecretKey) { vault.set(value, for: key.rawValue) }
    /// You signed out.
    static func forget(_ key: SecretKey) { vault.forget(key.rawValue) }

    // MARK: Separate items, the way earlier builds kept them

    /// Whether there's an item (finding out never makes macOS ask).
    static func hasSeparate(_ key: SecretKey, service: String = Keychain.service) -> Bool {
        vault.items.exists(service, key.rawValue)
    }

    /// Reads one (macOS may ask).
    static func separate(_ key: SecretKey, service: String = Keychain.service) -> String? {
        guard case .value(let d) = vault.items.read(service, key.rawValue), let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    static func deleteSeparate(_ key: SecretKey, service: String = Keychain.service) {
        vault.items.delete(service, key.rawValue)
    }
}

/// Your sign-ins, read once Listy is open to you and never on the main thread: after an update macOS asks for your Mac's
/// password before it shares them, and that can take a while. Meanwhile Listy's window is there with your tasks from
/// last time, and says what macOS is asking about.
@MainActor
final class SignIns: ObservableObject {
    static let shared = SignIns(vault: Keychain.vault)

    enum State: Equatable {
        /// Not read yet, or only just asked for.
        case closed
        /// macOS is showing its question.
        case asking
        case open
        /// You pressed Deny.
        case refused
    }

    @Published private(set) var state: State = .closed
    private let vault: SecretVault
    /// Reading takes a moment. Longer than this and macOS must be asking.
    private let moment: TimeInterval
    private var opening: Task<Void, Never>?

    init(vault: SecretVault, moment: TimeInterval = 0.8) {
        self.vault = vault
        self.moment = moment
        // (For looking at the note with sample data.)
        if Demo.argument("--demo-keychain") == "asking" { state = .asking }
        if Demo.argument("--demo-keychain") == "refused" { state = .refused }
    }

    /// Whether they can be read and changed without macOS having to ask first.
    var ready: Bool { state == .open }

    /// Waits until they've been read, or refused.
    func open() async {
        guard state == .closed || state == .asking else { return }
        if opening == nil {
            opening = Task {
                let note = Task {
                    try? await Task.sleep(nanoseconds: UInt64(moment * 1_000_000_000))
                    if !Task.isCancelled, state == .closed { state = .asking }
                }
                let shared = await vault.load {
                    OldSchoolSignIn.forget(in: $0)
                    LegacyMigration.signIns(into: $0)
                }
                // (After Deny it's only noted down, and goes once Listy may read them.)
                if !shared { OldSchoolSignIn.forget(in: vault) }
                note.cancel()
                state = shared ? .open : .refused
                opening = nil
            }
        }
        await opening?.value
    }

    /// After Deny: macOS asks once more.
    func askAgain() async {
        guard state == .refused else { return }
        vault.forgetRefusal()
        state = .closed
        await open()
    }

    /// Before keeping something new: after Deny, macOS asks once more, so what's already there isn't lost.
    func openToKeep() async {
        if state == .refused { await askAgain() } else { await open() }
    }

    /// Forgets every sign-in, whether or not macOS let Listy read them.
    func eraseAll() async {
        await open()
        vault.erase()
        state = .open
    }
}

/// Reading and writing Keychain items: the real Keychain, or a pretend one for tests and sample data.
struct KeychainStore: Sendable {
    enum Answer: Equatable, Sendable {
        case value(Data)
        case missing
        /// You pressed Deny (or the Keychain is locked).
        case refused
    }

    var exists: @Sendable (_ service: String, _ account: String) -> Bool
    var read: @Sendable (_ service: String, _ account: String) -> Answer
    var write: @Sendable (_ data: Data, _ service: String, _ account: String) -> Bool
    var delete: @Sendable (_ service: String, _ account: String) -> Void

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
        write: { data, service, account in
            let q = query(service, account)
            SecItemDelete(q as CFDictionary)
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecAttrLabel as String] = "Listy sign-ins"
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        },
        delete: { service, account in
            SecItemDelete(query(service, account) as CFDictionary)
        }
    )

    /// Keeps items in memory only.
    static func memory(_ items: [String: String] = [:], service: String = Keychain.service) -> KeychainStore {
        let box = MemoryItems(Dictionary(uniqueKeysWithValues: items.map { (service + "/" + $0.key, Data($0.value.utf8)) }))
        return KeychainStore(exists: { box.get($0 + "/" + $1) != nil },
                             read: { s, a in box.get(s + "/" + a).map { .value($0) } ?? .missing },
                             write: { d, s, a in
                                 box.set(s + "/" + a, d)
                                 return true
                             },
                             delete: { box.set($0 + "/" + $1, nil) })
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

/// Every secret in one Keychain item, read once and then remembered while Listy is open.
final class SecretVault: @unchecked Sendable {
    static let account = "sign-ins"
    /// A copy that's only there while the item is being replaced (replacing one is deleting it and adding it again), so
    /// your sign-ins are still somewhere if that's cut short.
    static let spare = "sign-ins-saving"
    let service: String
    let items: KeychainStore
    /// The build that's running and where the last one to save is remembered (nil in tests and sample data).
    private let build: String?
    private let buildKey = "keychainBuild"
    private let lock = NSLock()
    private var values: [String: String]?
    /// macOS didn't let Listy read it this time: don't ask again on every sync, and don't lose what's in there.
    private var refused = false
    /// What you signed out of while Listy couldn't read them. They go as soon as it can. (Names only; remembered between
    /// starts.)
    private var leaving: Set<String> = []
    private let leavingKey = "keychainLeaving"

    init(service: String, items: KeychainStore, build: String? = nil) {
        self.service = service
        self.items = items
        self.build = build
        if build != nil { leaving = Set(UserDefaults.standard.stringArray(forKey: leavingKey) ?? []) }
    }

    private func leave(_ keys: Set<String>) {
        guard keys != leaving else { return }
        leaving = keys
        if build != nil { UserDefaults.standard.set(keys.isEmpty ? nil : keys.sorted(), forKey: leavingKey) }
    }

    func get(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return loaded()[key]
    }

    /// Reads everything now, on another thread: macOS may be asking for your Mac's password meanwhile. False if you
    /// pressed Deny. (`then` is for anything else that has to be read before Listy carries on.)
    func load(then more: @escaping @Sendable (SecretVault) -> Void = { _ in }) async -> Bool {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                self.lock.lock()
                _ = self.loaded()
                let shared = !self.refused
                self.lock.unlock()
                if shared { more(self) }
                done.resume(returning: shared)
            }
        }
    }

    /// You pressed Deny last time; the next read asks again.
    func forgetRefusal() {
        lock.lock()
        defer { lock.unlock() }
        guard refused else { return }
        values = nil
        refused = false
    }

    /// Forgets everything, even what Listy may not read. (Deleting never makes macOS ask.)
    func erase() {
        lock.lock()
        defer { lock.unlock() }
        items.delete(service, Self.account)
        items.delete(service, Self.spare)
        for key in SecretKey.allCases {
            items.delete(service, key.rawValue)
            // (And any it had under its old name.)
            items.delete(LegacyMigration.oldKeychainService, key.rawValue)
        }
        values = [:]
        refused = false
        leave([])
    }

    /// Says whether it's kept. (Not when macOS won't let Listy read what's already in there: that stays as it is.)
    @discardableResult
    func set(_ value: String?, for key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let new = (value?.isEmpty ?? true) ? nil : value
        var all = loaded()
        if refused {
            // Nothing to forget in something Listy can't read. (Signing out does: see `forget`.) To keep something new, ask
            // once more, so what's already in there isn't lost.
            guard new != nil else { return true }
            values = nil
            refused = false
            all = loaded()
            // Denied again: writing now would put this one in place of all of them.
            guard !refused else { return false }
        }
        if new != nil { leave(leaving.subtracting([key])) }
        guard all[key] != new else { return true }
        all[key] = new
        values = all
        return save(all)
    }

    /// You signed out. One that Listy may not read now goes the next time it may.
    func forget(_ key: String) {
        set(nil, for: key)
        lock.lock()
        defer { lock.unlock() }
        if refused { leave(leaving.union([key])) }
    }

    private func loaded() -> [String: String] {
        if let values { return values }
        var all: [String: String] = [:]
        switch items.read(service, Self.account) {
        case .value(let d):
            all = (try? JSONDecoder().decode([String: String].self, from: d)) ?? [:]
            // Saved by an earlier build: saved again by this one, so macOS never asks about it twice.
            if let build, !all.isEmpty, UserDefaults.standard.string(forKey: buildKey) != build { save(all) }
        case .refused: refused = true
        case .missing:
            switch items.read(service, Self.spare) {
            case .value(let d):
                // Listy was stopped while it was replacing them.
                all = (try? JSONDecoder().decode([String: String].self, from: d)) ?? [:]
                if !all.isEmpty { save(all) }
            case .refused: refused = true
            case .missing: all = gathered()
            }
        }
        if !refused, !leaving.isEmpty {
            let stay = all.filter { !leaving.contains($0.key) }
            if stay.count == all.count || save(stay) { leave([]) }
            all = stay
        }
        values = all
        return all
    }

    @discardableResult
    private func save(_ all: [String: String]) -> Bool {
        if all.isEmpty {
            items.delete(service, Self.account)
            items.delete(service, Self.spare)
            return true
        }
        guard let d = try? JSONEncoder().encode(all), items.write(d, service, Self.spare),
              items.write(d, service, Self.account) else { return false }
        items.delete(service, Self.spare)
        if let build { UserDefaults.standard.set(build, forKey: buildKey) }
        return true
    }

    /// The separate items earlier builds kept, brought together (once). Any you don't allow stay where they are. (Those Listy
    /// doesn't use any more aren't worth a question: `OldSchoolSignIn` deletes them unread.)
    private func gathered() -> [String: String] {
        var all: [String: String] = [:]
        for key in SecretKey.allCases where key != .accessCode && !SecretKey.retired.contains(key) && items.exists(service, key.rawValue) {
            if case .value(let d) = items.read(service, key.rawValue), let s = String(data: d, encoding: .utf8), !s.isEmpty {
                all[key.rawValue] = s
            }
        }
        if !all.isEmpty, save(all) {
            for key in all.keys { items.delete(service, key) }
        }
        return all
    }
}

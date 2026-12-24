import SwiftUI
import AppKit
import CryptoKit
import LocalAuthentication
import Security
import ListyAccess
import ListySigning

/// Listy Admin: for the person who makes Listy, on their own Mac. Never give it to testers. (Earlier versions were
/// called Listy Codes; it still uses the same key and list.)
/// - It opens with Touch ID or your Mac's password.
/// - It makes invites for testers, and switches them off.
/// - It makes your own invite. You open Listy with one like everybody else: Listy has no way in for an admin.
/// - It signs the update notice (status.json) that tells old versions to stop opening.
/// Your signing key is made here once. It's locked to this Mac's Secure Enclave and Touch ID (see KeySafe.swift), and a
/// backup only opens with the password you give it.
@main
struct ListyAdminApp: App {
    @StateObject private var model = AdminModel(demo: CommandLine.arguments.contains("--demo"))

    var body: some Scene {
        Window("Listy Admin", id: "admin") {
            Group {
                if model.unlocked { AdminView() } else { LockView() }
            }
            .environmentObject(model)
            .frame(minWidth: 620, idealWidth: 660, minHeight: 620, idealHeight: 720)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Lock") { model.lock() }
                    .keyboardShortcut("l")
                    .disabled(!model.unlocked)
            }
        }
    }
}

/// An invite you've made.
struct IssuedCode: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var release: String
    var issued: Date
    var expires: Date?
    var switchedOff: Bool
    var code: String
    /// The one Mac it opens Listy on. (Older invites have none.)
    var mac: String?
}

@MainActor
final class AdminModel: ObservableObject {
    @Published private(set) var unlocked = false
    @Published private(set) var publicKey: String?
    @Published private(set) var issued: [IssuedCode] = []
    /// The release new invites are for.
    @Published var release: String { didSet { if !demo { UserDefaults.standard.set(release, forKey: "release") } } }
    @Published var download: String { didSet { if !demo { UserDefaults.standard.set(download, forKey: "download") } } }
    /// What just happened, or what went wrong.
    @Published var note: String?
    @Published private(set) var problem = false
    /// An invite was switched on or off since the last update notice was saved.
    @Published private(set) var noticeIsStale = false

    /// Sample data and a throwaway key, for screenshots and checks. It never touches your real key.
    let demo: Bool
    private var key: Curve25519.Signing.PrivateKey?
    private let service = "Listy Codes"
    private let account = "signing-key"
    private var away: AwayLock?
    private var watching: [NSObjectProtocol] = []

    init(demo: Bool) {
        self.demo = demo
        let built = Bundle.main.object(forInfoDictionaryKey: "ListyRelease") as? String ?? "1.2.0-beta.1"
        let saved = demo ? nil : UserDefaults.standard.string(forKey: "release")
        // The newer of the release this was built with and the one you last used.
        release = saved.map { AccessCodes.compare($0, built) == .orderedDescending ? $0 : built } ?? built
        // (Empty: you send Listy.dmg along yourself. Earlier versions filled in a page that testers can't use.)
        let link = demo ? nil : UserDefaults.standard.string(forKey: "download")
        download = link == "https://github.com/VeinThrall/listy/releases" ? "" : link ?? ""
        if demo {
            if !CommandLine.arguments.contains("--demo-locked") { startDemo() }
            return
        }
        lockWhenAway()
    }

    // MARK: Files

    /// (Still named after Listy Codes, so your list carries over.)
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Listy Codes", isDirectory: true)
    }
    static var issuedFile: URL { folder.appendingPathComponent("issued.json") }
    /// A copy of the last update notice you saved, which knows what was switched off even if the list gets lost.
    static var noticeFile: URL { folder.appendingPathComponent("last-notice.json") }
    /// Your signing key, locked to this Mac.
    static var keyFile: URL { folder.appendingPathComponent("signing-key.sealed") }

    /// Everything you might need to find goes to Documents → Project Listy (made if it isn't there).
    static var projectFolder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Project Listy", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Only you can read what's kept here.
    private func writePrivately(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func say(_ text: String, problem bad: Bool = false) {
        note = text
        problem = bad
    }

    // MARK: Locking

    /// Touch ID, or this Mac's password.
    func unlock() async {
        guard !demo else { startDemo(); return }
        guard let you = await askForYou("open Listy Admin") else { return }
        note = nil
        guard await loadKey(you) else { return }
        loadIssued()
        // (Switched off last time, but not in a notice yet: that's said again.)
        noticeIsStale = isNoticeStale
        // Earlier versions left a pass here that opened Listy by itself. Listy doesn't take it any more.
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent("admin-pass.txt"))
        unlocked = true
    }

    /// Touch ID, or this Mac's password. Nil if it wasn't you, or you pressed Cancel.
    private func askForYou(_ why: String) async -> LAContext? {
        let check = LAContext()
        do {
            return try await check.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: why) ? check : nil
        } catch let e as LAError where e.code == .userCancel || e.code == .appCancel || e.code == .systemCancel {
            return nil
        } catch let e as LAError where e.code == .passcodeNotSet {
            say("Set a password for your Mac first (System Settings, Users & Groups). Listy Admin needs one to lock with.", problem: true)
        } catch {
            say(error.localizedDescription, problem: true)
        }
        return nil
    }

    func lock() {
        key = nil
        publicKey = nil
        issued = []
        note = nil
        unlocked = false
    }

    /// Locks when the screen locks, or when you've been in other apps for five minutes.
    private func lockWhenAway() {
        let center = NotificationCenter.default
        // (At five minutes, not once you're back: the window with everyone's names may still be in sight.)
        away = AwayLock(after: 300) { [weak self] in self?.lock() }
        watching.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.away?.left() }
        })
        watching.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.away?.back() }
        })
        watching.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.lock() }
        })
    }

    private func startDemo() {
        let k = Curve25519.Signing.PrivateKey()
        key = k
        publicKey = k.publicKey.rawRepresentation.base64EncodedString()
        let people: [(name: String, release: String, daysAgo: Double, off: Bool)] = [
            ("Ana Reyes", release, 1, false), ("Juan Dela Cruz", release, 2, false),
            ("Miguel Santos", release, 2, true), ("Bea Lim", "1.2.0-alpha.1", 9, false)
        ]
        for p in people {
            let c = AccessCodes.Code(name: p.name, release: p.release, issued: Date().addingTimeInterval(-p.daysAgo * 86_400), expires: Signing.end(in: 30))
            guard let text = try? Signing.invite(c, key: k) else { continue }
            issued.append(IssuedCode(id: c.id, name: c.name, release: c.release, issued: c.issued, expires: c.expires, switchedOff: p.off, code: text))
        }
        unlocked = true
    }

    // MARK: Signing key

    var hasKey: Bool { key != nil }

    /// The key is also still in the Keychain, where it was kept before it was locked to this Mac. That copy goes once
    /// there's a backup, so the key can't be lost.
    @Published private(set) var needsBackup = false

    private var keychainItem: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Whether the Keychain has a copy. (Finding out never makes macOS ask.)
    private var inKeychain: Bool {
        var q = keychainItem
        q[kSecReturnAttributes as String] = true
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess
    }

    /// Reads your key. Returns false if that didn't work. No key yet is fine: you'll make one.
    private func loadKey(_ you: LAContext) async -> Bool {
        if FileManager.default.fileExists(atPath: Self.keyFile.path) {
            do {
                let sealed = try JSONDecoder().decode(SealedKey.self, from: Data(contentsOf: Self.keyFile))
                use(try await Task.detached { try sealed.unlock(context: you) }.value)
                needsBackup = inKeychain
                return true
            } catch {
                // (Another Mac's file, say, or a repaired Mac. The copy in the Keychain is tried next, if it's still there.)
                guard inKeychain else {
                    say("This Mac couldn't open your signing key (\(error.localizedDescription)). Try again, or restore it from your backup below.", problem: true)
                    return true
                }
            }
        }
        var q = keychainItem
        q[kSecReturnData as String] = true
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return true }
        guard status == errSecSuccess, let data = out as? Data, let raw = Data(base64Encoded: data),
              let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
            say("macOS didn't share your signing key (\(Self.words(status))). Unlock again, type your Mac's password when it asks about “Listy Codes signing key”, and press Always Allow.", problem: true)
            return false
        }
        use(k)
        needsBackup = await lockToThisMac(k, you)
        return true
    }

    /// Keeps the key locked to this Mac's Secure Enclave. False if this Mac has none, or it didn't work: the key then
    /// stays in the Keychain, as before.
    private func lockToThisMac(_ k: Curve25519.Signing.PrivateKey, _ you: LAContext) async -> Bool {
        guard SealedKey.isAvailable else { return false }
        do {
            let sealed = try await Task.detached { try SealedKey.lock(k, context: you) }.value
            // (One that's there already is kept: it may only have failed to open this once.)
            try setAsideKeyFile()
            try writePrivately(JSONEncoder().encode(sealed), to: Self.keyFile)
            return true
        } catch {
            say("Your key works, but it couldn't be locked to this Mac (\(error.localizedDescription)). It's still in your Keychain.", problem: true)
            return false
        }
    }

    /// Moves the locked key that's there out of the way, without losing it.
    private func setAsideKeyFile() throws {
        guard FileManager.default.fileExists(atPath: Self.keyFile.path) else { return }
        let kept = Self.folder.appendingPathComponent("signing-key.sealed.kept-\(Int(Date().timeIntervalSince1970))")
        try FileManager.default.moveItem(at: Self.keyFile, to: kept)
    }

    /// What macOS says about a Keychain problem, with its number.
    private static func words(_ status: OSStatus) -> String {
        "\(SecCopyErrorMessageString(status, nil) as String? ?? "Keychain"), \(status)"
    }

    /// The public half built into Listy, so an invite Listy would refuse never goes out.
    let trusted = Bundle.main.object(forInfoDictionaryKey: "ListyAccessKey") as? String

    var keyStanding: Signing.KeyStanding { demo ? .trusted : Signing.standing(mine: publicKey, trusted: trusted) }

    private func use(_ k: Curve25519.Signing.PrivateKey) {
        key = k
        publicKey = k.publicKey.rawRepresentation.base64EncodedString()
    }

    func createKey() async {
        guard key == nil, !demo, let you = await askForYou("make a signing key") else { return }
        let k = Curve25519.Signing.PrivateKey()
        // (In the Keychain too, until there's a backup.)
        guard keepInKeychain(k) else { say("Couldn't save the key in your Keychain.", problem: true); return }
        use(k)
        needsBackup = await lockToThisMac(k, you)
        savePublicKey()
        say("Your signing key is made. Back it up now. Its public half is in Documents, Project Listy: Listy is built with it.")
    }

    private func keepInKeychain(_ k: Curve25519.Signing.PrivateKey) -> Bool {
        let secret: [String: Any] = [
            kSecValueData as String: Data(k.rawRepresentation.base64EncodedString().utf8),
            kSecAttrLabel as String: "Listy Codes signing key"
        ]
        var add = keychainItem.merging(secret) { $1 }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        // (Changed in place, never deleted first: the key that's there must not get lost halfway.)
        return status == errSecSuccess
            || (status == errSecDuplicateItem && SecItemUpdate(keychainItem as CFDictionary, secret as CFDictionary) == errSecSuccess)
    }

    /// The public half goes into the app (Support/access-public-key.txt). It can check invites but not make them.
    func savePublicKey() {
        guard let p = publicKey, !demo else { return }
        do {
            try Data((p + "\n").utf8).write(to: Self.projectFolder.appendingPathComponent("listy-public-key.txt"), options: .atomic)
            say("Saved listy-public-key.txt in Documents, Project Listy. It's safe to share: it can't make invites.")
        } catch {
            say("Couldn't save to Documents, Project Listy: \(error.localizedDescription)", problem: true)
        }
    }

    /// A copy of the private key, for a USB stick or password manager. It only opens with the password you choose.
    func backUpKey() async {
        guard !demo, let k = key, await askForYou("back up your signing key") != nil else { return }
        guard let password = newPassword() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Listy signing key backup.txt"
        panel.message = "Keep it away from this Mac, like on a USB stick. You need its password to open it."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(KeyBackup.make(k, password: password).utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            // Read back from the file, so a backup that doesn't work is noticed now.
            let back = try KeyBackup.read(String(contentsOf: url, encoding: .utf8), password: password)
            guard back.rawRepresentation == k.rawRepresentation else { throw KeyBackup.Problem.failed }
        } catch {
            say("Couldn't save the backup: \(error.localizedDescription)", problem: true)
            return
        }
        // The key is locked to this Mac and there's a backup: the plain copy in the Keychain isn't needed any more.
        if needsBackup, FileManager.default.fileExists(atPath: Self.keyFile.path) {
            SecItemDelete(keychainItem as CFDictionary)
            needsBackup = inKeychain
        }
        say("Backup saved, and it opens with your password. Nobody can recover that password, so keep it somewhere safe.")
    }

    func restoreKey() async {
        guard !demo else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose your Listy signing key backup."
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        var password = ""
        if KeyBackup.needsPassword(text) {
            guard let typed = Self.askPassword("Open the backup", "Type the password you gave it.", fields: ["Password"])?.first else { return }
            password = typed
        }
        let k: Curve25519.Signing.PrivateKey
        do {
            k = try KeyBackup.read(text, password: password)
        } catch KeyBackup.Problem.wrongPassword {
            say("That's not this backup's password. Nothing was changed.", problem: true)
            return
        } catch {
            say("That file isn't a Listy signing key backup.", problem: true)
            return
        }
        guard Signing.standing(mine: k.publicKey.rawRepresentation.base64EncodedString(), trusted: trusted) != .notTrusted else {
            say("That's a backup of another key, not the one Listy trusts. Nothing was changed.", problem: true)
            return
        }
        guard let you = await askForYou("keep your signing key on this Mac") else { return }
        if await lockToThisMac(k, you) {
            needsBackup = inKeychain
        } else {
            guard keepInKeychain(k) else { say("Couldn't save the key in your Keychain.", problem: true); return }
            // (The locked file is read first, so an older key in it would come back the next time.)
            do { try setAsideKeyFile() } catch {
                say("The key is in your Keychain, but the older one couldn't be moved out of the way (\(error.localizedDescription)). Try restoring again.", problem: true)
                return
            }
        }
        use(k)
        noticeIsStale = isNoticeStale
        say(lastNotice(documents: true) == nil
            ? "Signing key restored. If you had switched invites off, put your last status.json in Documents, Project Listy, before you save a new notice. Without it they'd work again."
            : "Signing key restored.")
    }

    private func newPassword() -> String? {
        var why = "At least \(KeyBackup.shortestPassword) characters. You need it to open the backup, and nobody can recover it."
        while true {
            guard let typed = Self.askPassword("Choose a password for the backup", why, fields: ["Password", "The same again"]) else { return nil }
            if typed[0].count < KeyBackup.shortestPassword { why = "That was too short. Use at least \(KeyBackup.shortestPassword) characters." }
            else if typed[0] != typed[1] { why = "Those two weren't the same. Try again." }
            else { return typed[0] }
        }
    }

    private static func askPassword(_ title: String, _ why: String, fields names: [String]) -> [String]? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = why
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let fields = names.map { name in
            let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            f.placeholderString = name
            f.setAccessibilityLabel(name)
            f.widthAnchor.constraint(equalToConstant: 260).isActive = true
            return f
        }
        let stack = NSStackView(views: fields)
        stack.orientation = .vertical
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: CGFloat(fields.count) * 32 - 8)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = fields.first
        return alert.runModal() == .alertFirstButtonReturn ? fields.map(\.stringValue) : nil
    }

    // MARK: Invites

    /// `mac` is the tester's Mac's ID, when the invite may open Listy on that one Mac only.
    func makeInvite(name: String, mac: String?, expires: Date) -> IssuedCode? {
        guard let k = key else { say("Make your signing key first.", problem: true); return nil }
        guard keyStanding != .notTrusted else { say("Listy would refuse this invite: it trusts another key. See “Your signing key” below.", problem: true); return nil }
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rel = release.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !who.isEmpty, !rel.isEmpty else { say("Who's it for?", problem: true); return nil }
        let c = AccessCodes.Code(name: String(who.prefix(60)), release: rel, mac: mac, expires: expires)
        guard let text = try? Signing.invite(c, key: k) else { say("Couldn't make the invite.", problem: true); return nil }
        let made = IssuedCode(id: c.id, name: c.name, release: rel, issued: c.issued, expires: expires, switchedOff: false, code: text, mac: mac)
        issued.insert(made, at: 0)
        saveIssued()
        return made
    }

    func message(for c: IssuedCode) -> String {
        Signing.message(name: c.name, code: c.code, release: c.release, download: download)
    }

    /// Copies an invite, marked so apps that keep a clipboard history leave it out. `hereOnly`: your iPhone doesn't get it either.
    private func copyQuietly(_ text: String, hereOnly: Bool) {
        NSPasteboard.general.prepareForNewContents(with: hereOnly ? .currentHostOnly : [])
        NSPasteboard.general.setString(text, forType: .string)
        NSPasteboard.general.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    }

    func copyInvite(_ c: IssuedCode) {
        copyQuietly(message(for: c), hereOnly: false)
        say("Copied \(c.name)'s invite. Paste it in a message to them, with Listy.dmg. (Never “Install Listy.command”: Listy's code is in it.)")
    }

    /// Your own invite for this version: the one you have, or a new one. It only works on this Mac.
    func copyMyInvite() {
        let me = NSFullUserName().isEmpty ? "Me" : String(NSFullUserName().prefix(60))
        let soon = Date().addingTimeInterval(30 * 86_400)
        let have = issued.first { $0.name == me && $0.mac == AccessCodes.thisMac && standing($0) == .works && ($0.expires ?? .distantPast) > soon }
        guard let c = have ?? makeInvite(name: me, mac: AccessCodes.thisMac, expires: Signing.end(in: 365)) else { return }
        copyQuietly(c.code, hereOnly: true)
        say("Your invite for Listy \(c.release) is copied. Open Listy and press Paste.")
    }

    /// What to send someone before their invite, to get their Mac's ID.
    func copyQuestion() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Signing.question(download: download), forType: .string)
        say("Copied. Send it to them with Listy.dmg, and paste the ID they send back here.")
    }

    func setSwitchedOff(_ id: String, _ off: Bool) {
        guard let i = issued.firstIndex(where: { $0.id == id }), issued[i].switchedOff != off else { return }
        issued[i].switchedOff = off
        saveIssued()
        noticeIsStale = isNoticeStale
        say(off ? "\(issued[i].name)'s invite is switched off. It counts once you save and upload the update notice below."
                : "\(issued[i].name)'s invite is back on once you save and upload the update notice below.")
    }

    enum Standing { case works, off, expired, olderVersion }

    func standing(_ c: IssuedCode) -> Standing {
        if c.switchedOff { return .off }
        if let x = c.expires, x < Date() { return .expired }
        return c.release == release ? .works : .olderVersion
    }

    private func loadIssued() {
        issued = []
        guard FileManager.default.fileExists(atPath: Self.issuedFile.path) else { return }
        // Listy Codes left the list readable by other accounts on this Mac.
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.folder.path)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.issuedFile.path)
        if let list = try? JSONDecoder.codes.decode([IssuedCode].self, from: Data(contentsOf: Self.issuedFile)) {
            issued = list
            return
        }
        // Keep a list that can't be read, so the next invite doesn't replace it.
        let kept = Self.folder.appendingPathComponent("issued.json.kept-\(Int(Date().timeIntervalSince1970))")
        try? FileManager.default.moveItem(at: Self.issuedFile, to: kept)
        say("Your list of invites couldn't be read. It's kept as \(kept.lastPathComponent), and invites you already sent still work.", problem: true)
    }

    private func saveIssued() {
        guard !demo, let data = try? JSONEncoder.codes.encode(issued) else { return }
        do {
            try writePrivately(data, to: Self.issuedFile)
        } catch {
            say("Couldn't save the list of invites: \(error.localizedDescription)", problem: true)
        }
    }

    // MARK: Update notice

    /// The newest notice that's still here, if your key signed it. `documents`: looks in Documents, Project Listy too (which
    /// may make macOS ask, so not each time you unlock).
    private func lastNotice(documents: Bool) -> AccessCodes.Status? {
        guard !demo, let key else { return nil }
        return ([Self.noticeFile] + (documents ? [Self.projectFolder.appendingPathComponent("status.json")] : []))
            .compactMap { try? AccessCodes.readStatus(Data(contentsOf: $0), publicKey: key.publicKey) }
            .max { $0.issued < $1.issued }
    }

    private func switchedOff(since last: AccessCodes.Status?) -> [String] {
        Signing.switchedOff(listed: Dictionary(issued.map { ($0.id, $0.switchedOff) }) { a, b in a || b }, last: last)
    }

    /// Whether the last notice says something else about who's switched off than your list does.
    private var isNoticeStale: Bool {
        let last = lastNotice(documents: false)
        return Set(switchedOff(since: last)) != Set(last?.revoked ?? [])
    }

    /// Saves a signed status.json in Documents → Project Listy. Upload it to the "access" release on GitHub.
    func saveNotice(latest: String, minimum: String, message: String) {
        guard let k = key else { say("Make your signing key first.", problem: true); return }
        guard keyStanding != .notTrusted else { say("Listy would ignore this notice: it trusts another key. See “Your signing key” below.", problem: true); return }
        let s = AccessCodes.Status(
            latest: latest.trimmingCharacters(in: .whitespaces),
            minimum: minimum.trimmingCharacters(in: .whitespaces),
            download: download.trimmingCharacters(in: .whitespaces),
            revoked: switchedOff(since: lastNotice(documents: true)),
            message: message.isEmpty ? nil : message
        )
        guard s.download.isEmpty || s.download.hasPrefix("https://") else { say("The download link has to start with https://.", problem: true); return }
        guard AccessCodes.compare(s.minimum, s.latest) != .orderedDescending else {
            say("The oldest version that still opens can't be newer than the newest one.", problem: true)
            return
        }
        guard !demo else { return }
        do {
            let data = try Signing.notice(s, key: k)
            try data.write(to: Self.projectFolder.appendingPathComponent("status.json"), options: .atomic)
            try writePrivately(data, to: Self.noticeFile)
            noticeIsStale = false
            say("Saved status.json in Documents, Project Listy. Now upload it: open github.com/VeinThrall/listy-notice, then Add file, Upload files. Or ask Claude to.")
        } catch {
            say("Couldn't save status.json: \(error.localizedDescription)", problem: true)
        }
    }
}

extension JSONEncoder {
    static var codes: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}

extension JSONDecoder {
    static var codes: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

// MARK: - Looks

private let green = Color(red: 0, green: 0.44, blue: 0.24)

private struct AdminPill: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: prominent ? .semibold : .medium))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .background(prominent ? green : Color.primary.opacity(0.06), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

private struct Card<Content: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold))
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}

private struct Field: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Locked

struct LockView: View {
    @EnvironmentObject var model: AdminModel
    @State private var asking = false

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: BundledIcon.image ?? NSImage())
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("Listy Admin").font(.system(size: 28, weight: .bold))
                Text("Invites and updates for Listy's testers. Only for the person who makes Listy.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                asking = true
                Task { @MainActor in
                    await model.unlock()
                    asking = false
                }
            } label: {
                Label("Unlock with Touch ID or password", systemImage: "touchid")
            }
            .buttonStyle(AdminPill(prominent: true))
            .disabled(asking)
            .keyboardShortcut(.defaultAction)
            Text(model.problem ? (model.note ?? "") : "The first time, macOS may also ask for your Mac's password to use “Listy Codes signing key”. Press Always Allow.")
                .font(.caption)
                .foregroundStyle(model.problem ? Color.red : Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Unlocked

struct AdminView: View {
    @EnvironmentObject var model: AdminModel
    @State private var name = ""
    @State private var macID = ""
    /// (Not remembered: turned off for one person, it must not stay off for the next.)
    @State private var oneMac = true
    @State private var expiry = Signing.end(in: 30)
    @State private var made: IssuedCode?
    @State private var latest = ""
    @State private var minimum = ""
    @State private var message = ""
    @State private var showOptions = false
    @State private var showNotice = false
    @State private var showKey = false
    @State private var confirmNewKey = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let n = model.note { banner(n) }
                if model.hasKey {
                    invite
                    testers
                    notice
                }
                key
            }
            .padding(24)
        }
        .onAppear {
            if latest.isEmpty { latest = model.release }
            if minimum.isEmpty { minimum = model.release }
        }
    }

    var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Listy Admin").font(.system(size: 26, weight: .bold))
                Text("Listy \(model.release)").foregroundStyle(.secondary)
            }
            Spacer()
            if model.hasKey {
                Button { model.copyMyInvite() } label: { Label("Copy my own invite", systemImage: "doc.on.doc") }
                    .buttonStyle(AdminPill(prominent: true))
                    .disabled(model.keyStanding == .notTrusted)
                    .help("Your invite for this version. Paste it in Listy to open it.")
            }
            Button { model.lock() } label: { Image(systemName: "lock.fill") }
                .buttonStyle(AdminPill())
                .help("Lock (⌘L)")
                .accessibilityLabel("Lock")
        }
    }

    func banner(_ text: String) -> some View {
        Label(text, systemImage: model.problem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.callout)
            .foregroundStyle(model.problem ? Color.red : green)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((model.problem ? Color.red : green).opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Inviting

    var invite: some View {
        Card(title: "Invite a tester", detail: "Makes a message to send them, with everything they need. It opens only Listy \(model.release).") {
            HStack(spacing: 8) {
                TextField("Their name", text: $name)
                    .modifier(Field())
                    .onSubmit(make)
                Button("Make invite", action: make)
                    .buttonStyle(AdminPill(prominent: true))
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (oneMac && AccessCodes.macID(in: macID) == nil))
            }
            if oneMac {
                HStack(spacing: 8) {
                    TextField("Their Mac's ID, from Listy's first window", text: $macID)
                        .modifier(Field())
                        .onSubmit(make)
                    Button("Copy how to get it") { model.copyQuestion() }
                        .buttonStyle(AdminPill())
                        .help("A message for them: install Listy, and send you their Mac's ID")
                }
                if !macID.isEmpty, AccessCodes.macID(in: macID) == nil {
                    Text("That isn't a Mac's ID. It starts with MAC-.").font(.caption).foregroundStyle(.red)
                }
            }
            if let m = made {
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.message(for: m))
                        .font(.system(size: 11.5))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { model.copyInvite(m) } label: { Label("Copy \(m.name)'s invite", systemImage: "doc.on.doc") }
                        .buttonStyle(AdminPill(prominent: true))
                }
                .padding(12)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            DisclosureGroup("Options", isExpanded: $showOptions) {
                VStack(alignment: .leading, spacing: 8) {
                    labelled("For version") { TextField("1.2.0-beta.1", text: $model.release).modifier(Field()) }
                    labelled("Download link") { TextField("Optional: empty if you send Listy.dmg yourself", text: $model.download).modifier(Field()) }
                    Toggle("Works on one Mac only, so it can't be passed on", isOn: $oneMac)
                    labelled("Last day") {
                        DatePicker("Last day", selection: $expiry, in: Date()...Signing.end(in: 365), displayedComponents: .date).labelsHidden()
                        Spacer(minLength: 0)
                    }
                }
                .padding(.top, 8)
            }
            .font(.callout)
        }
    }

    func make() {
        let mac = oneMac ? AccessCodes.macID(in: macID) : nil
        if oneMac, mac == nil { return }
        guard let m = model.makeInvite(name: name, mac: mac, expires: Signing.endOfDay(expiry)) else { return }
        withAnimation(.easeOut(duration: 0.18)) { made = m }
        name = ""
        macID = ""
        // The next invite starts strict again.
        oneMac = true
        expiry = Signing.end(in: 30)
        model.copyInvite(m)
    }

    func labelled<Control: View>(_ title: String, @ViewBuilder _ control: () -> Control) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
            control()
        }
    }

    // MARK: Who's been invited

    var testers: some View {
        Card(title: "Testers", detail: model.issued.isEmpty ? "Nobody yet." : nil) {
            if !model.issued.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.issued) { c in
                        if c.id != model.issued.first?.id { Divider() }
                        row(c)
                    }
                }
            }
        }
    }

    func row(_ c: IssuedCode) -> some View {
        let standing = model.standing(c)
        return HStack(spacing: 10) {
            Circle().fill(color(standing)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.name).fontWeight(.medium).strikethrough(standing == .off)
                Text("\(words(standing, c)) · made \(c.issued.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy invite") { model.copyInvite(c) }
                .buttonStyle(AdminPill())
                .disabled(standing != .works)
            Toggle("Works", isOn: Binding(get: { !c.switchedOff }, set: { model.setSwitchedOff(c.id, !$0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .tint(green)
                .help(c.switchedOff ? "Switched off" : "Working")
                .accessibilityLabel("\(c.name)'s invite works")
        }
        .padding(.vertical, 8)
    }

    func color(_ s: AdminModel.Standing) -> Color {
        switch s {
        case .works: return green
        case .off: return Color.secondary.opacity(0.4)
        case .expired, .olderVersion: return .orange
        }
    }

    func words(_ s: AdminModel.Standing, _ c: IssuedCode) -> String {
        switch s {
        case .works: return "Opens \(c.release)" + (c.mac == nil ? " on any Mac" : " on one Mac") + (c.expires.map { " until \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ", with no end date")
        case .off: return "Switched off"
        case .expired: return "Expired"
        case .olderVersion: return "For \(c.release)"
        }
    }

    // MARK: Updates

    var notice: some View {
        Card(title: "Update notice", detail: "Save a new one when you ship an update or switch an invite off, then upload it to listy-notice on GitHub. Every copy of Listy reads it, and versions older than the oldest one here stop opening.") {
            if model.noticeIsStale {
                Label("Something changed since the last one.", systemImage: "circle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            DisclosureGroup("Details", isExpanded: $showNotice) {
                VStack(alignment: .leading, spacing: 8) {
                    labelled("Newest version") { TextField("1.2.0-beta.1", text: $latest).modifier(Field()) }
                    labelled("Oldest that opens") { TextField("1.2.0-beta.1", text: $minimum).modifier(Field()) }
                    labelled("Message") { TextField("Optional, shown to testers who need to update", text: $message).modifier(Field()) }
                }
                .padding(.top, 8)
            }
            .font(.callout)
            Button("Save update notice") { model.saveNotice(latest: latest, minimum: minimum, message: message) }
                .buttonStyle(AdminPill(prominent: model.noticeIsStale))
        }
    }

    // MARK: The key

    var keyTitle: String {
        switch model.keyStanding {
        case .trusted: return "Your signing key"
        case .missing: return "Your signing key isn't on this Mac"
        case .notTrusted: return "Listy trusts another key"
        case .first: return model.hasKey ? "Your signing key" : "Make your signing key"
        }
    }

    var keyDetail: String {
        switch model.keyStanding {
        case .missing:
            return "Listy already trusts a key, so restore that one from your backup. With a new key, nobody can open Listy with an invite until Listy is built again with its public half."
        case .notTrusted:
            return "Invites made with the key on this Mac don't open this version of Listy. Restore the right key from your backup, or build Listy again with this one's public half."
        case .trusted, .first:
            if model.needsBackup { return "It's locked to this Mac and Touch ID. Back it up to finish: then the older copy in your Keychain goes, and the backup is your way back if this Mac breaks." }
            return model.hasKey ? "Only this Mac can open it, with you there. Without it you can't make invites that work, so keep a backup somewhere else."
                                : "Once, on this Mac. Listy only trusts invites signed with it."
        }
    }

    var key: some View {
        Card(title: keyTitle, detail: keyDetail) {
            if model.hasKey {
                HStack(spacing: 8) {
                    if model.keyStanding == .notTrusted {
                        Button("Restore from a backup…") { Task { await model.restoreKey() } }.buttonStyle(AdminPill(prominent: true))
                    }
                    Button("Back up…") { Task { await model.backUpKey() } }.buttonStyle(AdminPill(prominent: model.needsBackup))
                    Button("Save public half") { model.savePublicKey() }.buttonStyle(AdminPill())
                        .help("The half that goes into Listy. It can check invites but not make them.")
                    Spacer()
                }
                if let p = model.publicKey {
                    DisclosureGroup("Public half", isExpanded: $showKey) {
                        Text(p).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                    }
                    .font(.callout)
                }
            } else if model.keyStanding == .missing {
                HStack(spacing: 8) {
                    Button("Restore from a backup…") { Task { await model.restoreKey() } }.buttonStyle(AdminPill(prominent: true))
                    Button("Make a new key…") { confirmNewKey = true }.buttonStyle(AdminPill())
                }
                .confirmationDialog("Make a new signing key?", isPresented: $confirmNewKey) {
                    Button("Make a new key") { Task { await model.createKey() } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Every invite you've sent stops working in the next version, and Listy has to be built again before new ones work.")
                }
            } else {
                HStack(spacing: 8) {
                    Button("Make it") { Task { await model.createKey() } }.buttonStyle(AdminPill(prominent: true))
                    Button("Restore from a backup…") { Task { await model.restoreKey() } }.buttonStyle(AdminPill())
                }
            }
        }
    }
}

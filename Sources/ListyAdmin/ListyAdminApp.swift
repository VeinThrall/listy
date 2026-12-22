import SwiftUI
import AppKit
import CryptoKit
import LocalAuthentication
import Security
import ListyAccess

/// Listy Admin: for the person who makes Listy, on their own Mac. Never give it to testers. (Earlier versions were
/// called Listy Codes; it still uses the same key, list and hidden names.)
/// - It opens with Touch ID or your Mac's password.
/// - It makes invites for testers, and switches them off.
/// - It signs you in to Listy as the admin.
/// - It signs the update notice (status.json) that tells old versions to stop opening.
/// Your signing key is made here once and stays in this Mac's Keychain, unless you back it up.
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
    private var leftAt: Date?
    private var watching: [NSObjectProtocol] = []

    init(demo: Bool) {
        self.demo = demo
        let built = Bundle.main.object(forInfoDictionaryKey: "ListyRelease") as? String ?? "1.2.0-beta.1"
        let saved = demo ? nil : UserDefaults.standard.string(forKey: "release")
        // The newer of the release this was built with and the one you last used.
        release = saved.map { AccessCodes.compare($0, built) == .orderedDescending ? $0 : built } ?? built
        download = (demo ? nil : UserDefaults.standard.string(forKey: "download")) ?? "https://github.com/VeinThrall/listy/releases"
        if demo {
            if !CommandLine.arguments.contains("--demo-locked") { startDemo() }
            return
        }
        lockWhenAway()
    }

    // MARK: Files

    static var folder: URL { AccessCodes.adminPassFile.deletingLastPathComponent() }
    static var issuedFile: URL { folder.appendingPathComponent("issued.json") }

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
        let check = LAContext()
        do {
            guard try await check.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "open Listy Admin") else { return }
        } catch let e as LAError where e.code == .userCancel || e.code == .appCancel || e.code == .systemCancel {
            return
        } catch let e as LAError where e.code == .passcodeNotSet {
            say("Set a password for your Mac first (System Settings, Users & Groups). Listy Admin needs one to lock with.", problem: true)
            return
        } catch {
            say(error.localizedDescription, problem: true)
            return
        }
        note = nil
        guard loadKey() else { return }
        issued = (try? JSONDecoder.codes.decode([IssuedCode].self, from: Data(contentsOf: Self.issuedFile))) ?? []
        unlocked = true
    }

    func lock() {
        key = nil
        publicKey = nil
        issued = []
        note = nil
        unlocked = false
    }

    /// Locks when the screen locks, or when you've been in other apps for ten minutes.
    private func lockWhenAway() {
        let center = NotificationCenter.default
        watching.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.leftAt = Date() }
        })
        watching.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let left = self.leftAt, Date().timeIntervalSince(left) > 600 { self.lock() }
                self.leftAt = nil
            }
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
            let c = AccessCodes.Code(name: p.name, release: p.release, issued: Date().addingTimeInterval(-p.daysAgo * 86_400))
            guard let text = try? AccessCodes.make(c, key: k) else { continue }
            issued.append(IssuedCode(id: c.id, name: c.name, release: c.release, issued: c.issued, expires: nil, switchedOff: p.off, code: text))
        }
        unlocked = true
    }

    // MARK: Signing key

    var hasKey: Bool { key != nil }

    /// Reads your key. Returns false if macOS didn't share it (you pressed Deny). No key yet is fine: you'll make one.
    private func loadKey() -> Bool {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true
        ]
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return true }
        guard status == errSecSuccess, let data = out as? Data, let raw = Data(base64Encoded: data),
              let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
            say("macOS didn't share your signing key. Unlock again, type your Mac's password when it asks about “Listy Codes signing key”, and press Always Allow.", problem: true)
            return false
        }
        use(k)
        return true
    }

    private func use(_ k: Curve25519.Signing.PrivateKey) {
        key = k
        publicKey = k.publicKey.rawRepresentation.base64EncodedString()
    }

    func createKey() {
        guard key == nil else { return }
        let k = Curve25519.Signing.PrivateKey()
        guard store(k) else { say("Couldn't save the key in your Keychain.", problem: true); return }
        use(k)
        savePublicKey()
        say("Your signing key is made and kept in your Keychain. Its public half is in Documents, Project Listy: Listy is built with it.")
    }

    private func store(_ k: Curve25519.Signing.PrivateKey) -> Bool {
        guard !demo else { return true }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(k.rawRepresentation.base64EncodedString().utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        add[kSecAttrLabel as String] = "Listy Codes signing key"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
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

    /// A copy of the private key, for a USB stick or password manager. Anyone with it can make invites.
    func backUpKey() {
        guard let k = key, !demo else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Listy signing key (keep secret).txt"
        panel.message = "Anyone with this file can make Listy invites. Keep it somewhere private."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = "Listy signing key. KEEP SECRET: anyone with this can make Listy invites.\n" + k.rawRepresentation.base64EncodedString() + "\n"
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            say("Backup saved. Keep it private.")
        } catch {
            say("Couldn't save the backup: \(error.localizedDescription)", problem: true)
        }
    }

    func restoreKey() {
        guard !demo else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose your Listy signing key backup."
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
        guard let raw = Data(base64Encoded: line), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
            say("That file isn't a Listy signing key backup.", problem: true)
            return
        }
        guard store(k) else { say("Couldn't save the key in your Keychain.", problem: true); return }
        use(k)
        say("Signing key restored.")
    }

    // MARK: Invites

    func makeInvite(name: String, expires: Date?) -> IssuedCode? {
        guard let k = key else { say("Make your signing key first.", problem: true); return nil }
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rel = release.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !who.isEmpty, !rel.isEmpty else { say("Who's it for?", problem: true); return nil }
        let c = AccessCodes.Code(name: String(who.prefix(60)), release: rel, expires: expires)
        guard let text = try? AccessCodes.make(c, key: k) else { say("Couldn't make the invite.", problem: true); return nil }
        let made = IssuedCode(id: c.id, name: c.name, release: rel, issued: c.issued, expires: expires, switchedOff: false, code: text)
        issued.insert(made, at: 0)
        saveIssued()
        return made
    }

    func message(for c: IssuedCode) -> String {
        AccessCodes.invite(name: c.name, code: c.code, release: c.release, download: download)
    }

    func copyInvite(_ c: IssuedCode) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message(for: c), forType: .string)
        say("Copied \(c.name)'s invite. Paste it in a message to them, with Listy.dmg.")
    }

    func setSwitchedOff(_ id: String, _ off: Bool) {
        guard let i = issued.firstIndex(where: { $0.id == id }), issued[i].switchedOff != off else { return }
        issued[i].switchedOff = off
        saveIssued()
        noticeIsStale = true
        say(off ? "\(issued[i].name)'s invite is switched off. It counts once you save and upload the update notice below."
                : "\(issued[i].name)'s invite is back on once you save and upload the update notice below.")
    }

    enum Standing { case works, off, expired, olderVersion }

    func standing(_ c: IssuedCode) -> Standing {
        if c.switchedOff { return .off }
        if let x = c.expires, x < Date() { return .expired }
        return c.release == release ? .works : .olderVersion
    }

    private func saveIssued() {
        guard !demo, let data = try? JSONEncoder.codes.encode(issued) else { return }
        do {
            try writePrivately(data, to: Self.issuedFile)
        } catch {
            say("Couldn't save the list of invites: \(error.localizedDescription)", problem: true)
        }
    }

    // MARK: You, in Listy

    /// Signs a pass for this Mac and opens Listy with it.
    func openListyAsAdmin() {
        guard let k = key else { say("Make your signing key first.", problem: true); return }
        guard !demo else { say("You're signed in to Listy as the admin."); return }
        guard let mac = AccessCodes.thisMac else { say("macOS wouldn't say which Mac this is, so a pass can't be made for it.", problem: true); return }
        do {
            let pass = AccessCodes.AdminPass(name: NSFullUserName().isEmpty ? "Admin" : NSFullUserName(), mac: mac)
            try writePrivately(Data((AccessCodes.make(pass, key: k) + "\n").utf8), to: AccessCodes.adminPassFile)
        } catch {
            say("Couldn't make your admin pass: \(error.localizedDescription)", problem: true)
            return
        }
        // A Listy that's open hears this; one that's opening looks for a fresh pass by itself.
        DistributedNotificationCenter.default().postNotificationName(AccessCodes.adminReady, object: nil, userInfo: nil, deliverImmediately: true)
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: "local.listy.app").first {
            running.activate()
            say("You're signed in to Listy as the admin.")
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "local.listy.app") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            say("Opening Listy as the admin.")
        } else {
            say("Listy isn't on this Mac yet. Install it, then press this again.", problem: true)
        }
    }

    // MARK: Update notice

    /// Saves a signed status.json in Documents → Project Listy. Upload it to the "access" release on GitHub.
    func saveNotice(latest: String, minimum: String, message: String) {
        guard let k = key else { say("Make your signing key first.", problem: true); return }
        let s = AccessCodes.Status(
            latest: latest.trimmingCharacters(in: .whitespaces),
            minimum: minimum.trimmingCharacters(in: .whitespaces),
            download: download.trimmingCharacters(in: .whitespaces),
            revoked: issued.filter(\.switchedOff).map(\.id),
            message: message.isEmpty ? nil : message
        )
        guard s.download.hasPrefix("https://") else { say("The download link has to start with https://.", problem: true); return }
        guard AccessCodes.compare(s.minimum, s.latest) != .orderedDescending else {
            say("The oldest version that still opens can't be newer than the newest one.", problem: true)
            return
        }
        guard !demo else { return }
        do {
            let data = try AccessCodes.signedStatus(s, key: k)
            try data.write(to: Self.projectFolder.appendingPathComponent("status.json"), options: .atomic)
            noticeIsStale = false
            say("Saved status.json in Documents, Project Listy. Upload it to the “access” release on GitHub, or ask Claude to.")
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
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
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
            Text(model.problem ? (model.note ?? "") : "After an update, macOS also asks once for your Mac's password to use “Listy Codes signing key”. Press Always Allow.")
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
    @State private var expires = false
    @State private var expiry = Date().addingTimeInterval(30 * 86_400)
    @State private var made: IssuedCode?
    @State private var latest = ""
    @State private var minimum = ""
    @State private var message = ""
    @State private var showOptions = false
    @State private var showNotice = false
    @State private var showKey = false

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
                Button { model.openListyAsAdmin() } label: { Label("Open Listy as admin", systemImage: "person.badge.key.fill") }
                    .buttonStyle(AdminPill(prominent: true))
                    .help("Signs you in to Listy on this Mac. No invite needed.")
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
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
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
                    labelled("Download link") { TextField("https://…", text: $model.download).modifier(Field()) }
                    HStack {
                        Toggle("Stops working on", isOn: $expires)
                        DatePicker("", selection: $expiry, in: Date()..., displayedComponents: .date).labelsHidden().disabled(!expires)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.top, 8)
            }
            .font(.callout)
        }
    }

    func make() {
        guard let m = model.makeInvite(name: name, expires: expires ? expiry : nil) else { return }
        withAnimation(.easeOut(duration: 0.18)) { made = m }
        name = ""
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
                Text("\(words(standing, c)) · \(c.issued.formatted(date: .abbreviated, time: .omitted))")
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
        case .works: return "Opens \(c.release)"
        case .off: return "Switched off"
        case .expired: return "Expired"
        case .olderVersion: return "For \(c.release)"
        }
    }

    // MARK: Updates

    var notice: some View {
        Card(title: "Update notice", detail: "Save a new one when you ship an update or switch an invite off, then upload it to GitHub. Every copy of Listy reads it, and versions older than the oldest one here stop opening.") {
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

    var key: some View {
        Card(title: model.hasKey ? "Your signing key" : "Make your signing key",
             detail: model.hasKey ? "It's in this Mac's Keychain. Without it you can't make invites that work, so keep a backup somewhere private."
                                  : "Once, on this Mac. Listy only trusts invites signed with it.") {
            if model.hasKey {
                HStack(spacing: 8) {
                    Button("Back up…") { model.backUpKey() }.buttonStyle(AdminPill())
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
            } else {
                HStack(spacing: 8) {
                    Button("Make it") { model.createKey() }.buttonStyle(AdminPill(prominent: true))
                    Button("Restore from a backup…") { model.restoreKey() }.buttonStyle(AdminPill())
                }
            }
        }
    }
}

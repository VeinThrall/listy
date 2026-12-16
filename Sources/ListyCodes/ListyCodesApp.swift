import SwiftUI
import AppKit
import CryptoKit
import Security
import ListyAccess

/// Listy Codes: the developer's tool for the alpha. Keep it on your own Mac; never give it to testers.
/// - makes your signing key once and keeps it in your Mac's Keychain (it never leaves this Mac unless you back it up),
/// - makes tester codes for a release,
/// - signs the update notice (status.json) that tells old versions to stop opening and switches codes off.
@main
struct ListyCodesApp: App {
    @StateObject private var model = CodesModel()

    var body: some Scene {
        WindowGroup("Listy Codes") {
            CodesView()
                .environmentObject(model)
                .frame(minWidth: 680, minHeight: 700)
        }
    }
}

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
final class CodesModel: ObservableObject {
    @Published private(set) var publicKey: String?
    @Published private(set) var issued: [IssuedCode] = []
    @Published var release: String { didSet { UserDefaults.standard.set(release, forKey: "release") } }
    @Published var note: String?

    private var key: Curve25519.Signing.PrivateKey?
    private let service = "Listy Codes"
    private let account = "signing-key"

    init() {
        release = UserDefaults.standard.string(forKey: "release") ?? "1.2.0-alpha.1"
        loadKey()
        issued = (try? JSONDecoder.codes.decode([IssuedCode].self, from: Data(contentsOf: Self.issuedFile))) ?? []
    }

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Listy Codes", isDirectory: true)
    }
    static var issuedFile: URL { folder.appendingPathComponent("issued.json") }
    /// Everything Listy Codes saves goes to Documents → Project Listy (made if it isn't there).
    static var projectFolder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Project Listy", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: Signing key

    var hasKey: Bool { key != nil }

    func createKey() {
        guard key == nil else { return }
        let k = Curve25519.Signing.PrivateKey()
        guard store(k) else { note = "Couldn't save the key in your Keychain."; return }
        key = k
        publicKey = k.publicKey.rawRepresentation.base64EncodedString()
        note = "Signing key made and kept in your Keychain. Next: save the public key for the app."
    }

    private func loadKey() {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data,
              let raw = Data(base64Encoded: data),
              let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { return }
        key = k
        publicKey = k.publicKey.rawRepresentation.base64EncodedString()
    }

    private func store(_ k: Curve25519.Signing.PrivateKey) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(k.rawRepresentation.base64EncodedString().utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        add[kSecAttrLabel as String] = "Listy Codes signing key"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// The public half goes into the app (Support/access-public-key.txt). It can check codes but not make them.
    func savePublicKey() {
        guard let p = publicKey else { return }
        let url = Self.projectFolder.appendingPathComponent("listy-public-key.txt")
        do {
            try (p + "\n").write(to: url, atomically: true, encoding: .utf8)
            note = "Saved listy-public-key.txt in Documents → Project Listy. It's safe to share: it can't make codes."
        } catch {
            note = "Couldn't save to Documents → Project Listy: \(error.localizedDescription)"
        }
    }

    /// A copy of the private key, for a USB stick or password manager. Anyone with it can make codes.
    func backUpKey() {
        guard let k = key else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Listy signing key (keep secret).txt"
        panel.message = "Anyone with this file can make Listy codes. Keep it somewhere private."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = "Listy Codes signing key. KEEP SECRET: anyone with this can make tester codes.\n" + k.rawRepresentation.base64EncodedString() + "\n"
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            note = "Backup saved. Keep it private."
        } catch {
            note = "Couldn't save the backup: \(error.localizedDescription)"
        }
    }

    func restoreKey() {
        let panel = NSOpenPanel()
        panel.message = "Choose your Listy signing key backup."
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
        guard let raw = Data(base64Encoded: line), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
            note = "That file isn't a Listy signing key backup."
            return
        }
        guard store(k) else { note = "Couldn't save the key in your Keychain."; return }
        key = k
        publicKey = k.publicKey.rawRepresentation.base64EncodedString()
        note = "Signing key restored."
    }

    // MARK: Codes

    func makeCode(name: String, expires: Date?) -> String? {
        guard let k = key else { note = "Make your signing key first."; return nil }
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rel = release.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !who.isEmpty, !rel.isEmpty else { note = "Fill in the tester's name and the release."; return nil }
        let c = AccessCodes.Code(name: who, release: rel, expires: expires)
        guard let text = try? AccessCodes.make(c, key: k) else { note = "Couldn't make the code."; return nil }
        issued.insert(IssuedCode(id: c.id, name: who, release: rel, issued: c.issued, expires: expires, switchedOff: false, code: text), at: 0)
        saveIssued()
        note = "Code made for \(who). Copy it and send it with the download."
        return text
    }

    func setSwitchedOff(_ id: String, _ off: Bool) {
        guard let i = issued.firstIndex(where: { $0.id == id }) else { return }
        issued[i].switchedOff = off
        saveIssued()
        note = off ? "Switched off. It stops working once you save and upload a new update notice."
                   : "Switched back on once you save and upload a new update notice."
    }

    private func saveIssued() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.codes.encode(issued) {
            try? data.write(to: Self.issuedFile, options: .atomic)
        }
    }

    // MARK: Update notice

    /// Saves a signed status.json in Documents → Project Listy. Upload it to the "access" release on GitHub.
    func saveStatus(latest: String, minimum: String, download: String, message: String) {
        guard let k = key else { note = "Make your signing key first."; return }
        let s = AccessCodes.Status(
            latest: latest.trimmingCharacters(in: .whitespaces),
            minimum: minimum.trimmingCharacters(in: .whitespaces),
            download: download.trimmingCharacters(in: .whitespaces),
            revoked: issued.filter(\.switchedOff).map(\.id),
            message: message.isEmpty ? nil : message
        )
        guard AccessCodes.compare(s.minimum, s.latest) != .orderedDescending else {
            note = "The oldest allowed release can't be newer than the latest one."
            return
        }
        do {
            let data = try AccessCodes.signedStatus(s, key: k)
            try data.write(to: Self.projectFolder.appendingPathComponent("status.json"), options: .atomic)
            note = "Saved status.json in Documents → Project Listy. Upload it to the \"access\" release on GitHub (or ask Claude to)."
        } catch {
            note = "Couldn't save status.json: \(error.localizedDescription)"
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

// MARK: - The window

struct CodesView: View {
    @EnvironmentObject var model: CodesModel
    @State private var name = ""
    @State private var expires = false
    @State private var expiry = Date().addingTimeInterval(30 * 86_400)
    @State private var made: String?
    @State private var latest = ""
    @State private var minimum = ""
    @State private var download = "https://github.com/VeinThrall/listy/releases"
    @State private var message = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Listy Codes").font(.system(size: 26, weight: .bold))
                    Text("Tester codes for the Listy alpha. Keep this app on your Mac only.")
                        .foregroundStyle(.secondary)
                }
                if let n = model.note {
                    Label(n, systemImage: "info.circle")
                        .font(.callout)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                }
                keyBox
                codeBox
                listBox
                statusBox
            }
            .padding(24)
        }
        .onAppear {
            if latest.isEmpty { latest = model.release }
            if minimum.isEmpty { minimum = model.release }
        }
    }

    var keyBox: some View {
        GroupBox("1. Your signing key") {
            VStack(alignment: .leading, spacing: 10) {
                if let p = model.publicKey {
                    Text("Kept in your Keychain. Public half (safe to share):").font(.callout).foregroundStyle(.secondary)
                    Text(p).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    HStack {
                        Button("Save public key") { model.savePublicKey() }
                        Button("Back up key…") { model.backUpKey() }
                        Spacer()
                    }
                } else {
                    Text("Make it once. Codes only work with the app built with its public half.").font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("Make signing key") { model.createKey() }.buttonStyle(.borderedProminent)
                        Button("Restore from backup…") { model.restoreKey() }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    var codeBox: some View {
        GroupBox("2. Make a tester code") {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Tester's name", text: $name)
                TextField("Release it unlocks", text: $model.release)
                HStack {
                    Toggle("Expires", isOn: $expires)
                    if expires { DatePicker("", selection: $expiry, displayedComponents: .date).labelsHidden() }
                    Spacer()
                    Button("Make code") {
                        made = model.makeCode(name: name, expires: expires ? expiry : nil)
                        if made != nil { name = "" }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.hasKey)
                }
                if let m = made {
                    Text(m).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Button("Copy code") { copy(m) }
                }
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    var listBox: some View {
        GroupBox("Codes you've made") {
            VStack(alignment: .leading, spacing: 8) {
                if model.issued.isEmpty {
                    Text("None yet.").foregroundStyle(.secondary)
                }
                ForEach(model.issued) { c in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).fontWeight(.medium).strikethrough(c.switchedOff)
                            Text("\(c.release) · \(c.id) · \(c.issued.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Copy") { copy(c.code) }
                        Toggle("Switched off", isOn: Binding(get: { c.switchedOff }, set: { model.setSwitchedOff(c.id, $0) }))
                            .toggleStyle(.checkbox)
                    }
                    Divider()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    var statusBox: some View {
        GroupBox("3. Update notice (status.json)") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Save a new one each time you ship an update or switch a code off, then upload it to the \"access\" release on GitHub. Versions older than \"oldest allowed\" stop opening.")
                    .font(.callout).foregroundStyle(.secondary)
                TextField("Latest release", text: $latest)
                TextField("Oldest allowed release", text: $minimum)
                TextField("Download link", text: $download)
                TextField("Message to testers (optional)", text: $message)
                Button("Save status.json") {
                    model.saveStatus(latest: latest, minimum: minimum, download: download, message: message)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.hasKey)
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        model.note = "Copied."
    }
}

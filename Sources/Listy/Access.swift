import SwiftUI
import AppKit
import CryptoKit
import LocalAuthentication
import ListyAccess

// Who may open Listy. Two separate ways in (see ListyAccess/AccessCodes.swift for how each is signed and checked):
// - Testers paste the invite they were sent, once for each update.
// - The admin signs in with Touch ID or their Mac's password, on the Mac Listy Admin set up. It opens every release.

/// Who's using this copy of Listy.
enum Person: Equatable {
    case tester(AccessCodes.Code)
    case admin(AccessCodes.AdminPass)

    var name: String {
        switch self {
        case .tester(let c): return c.name
        case .admin(let p): return p.name
        }
    }

    var isAdmin: Bool {
        if case .admin = self { return true }
        return false
    }
}

@MainActor
final class AccessGate: ObservableObject {
    enum State: Equatable {
        case checking
        /// Nobody's signed in, with what went wrong (if anything did).
        case signedOut(String?)
        case updateRequired(latest: String, download: String, message: String?)
        case mustGoOnline
        case open
    }

    /// What the admin's sign-in needs next.
    enum AdminAnswer: Equatable {
        case signedIn
        /// Listy Admin hasn't set up this Mac (or its pass ran out).
        case needsListyAdmin(String)
        case cancelled
        case failed(String)
    }

    @Published private(set) var state: State = .checking
    @Published private(set) var person: Person?
    @Published private(set) var busy = false

    /// The release this copy is, like 1.2.0-beta.1.
    let release: String
    /// Earlier releases whose invites still open this one (it was only renamed).
    let alsoOpens: [String]
    let publicKey: Curve25519.Signing.PublicKey?
    let statusURL: URL?
    /// Whether this Listy goes by the update notice. Without one (no ListyStatusURL in Info.plist) nothing is looked up
    /// online: an invite's end date is what stops it, so an invite without one isn't taken.
    let readsNotice: Bool
    /// How long a tester's copy keeps working without reaching the update notice.
    static let offlineDays = 3
    /// Sample-data mode and the self-test show no real data, so they need no sign-in.
    let bypass: Bool
    /// Runs each time Listy opens (starts the desktop paper and syncing) and each time someone signs out.
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    /// Runs each time Listy turns out to be locked, also when it was already locked as it started.
    var onLocked: (() -> Void)?
    private var opened = false

    private let defaults: UserDefaults
    private let mac: String?
    private let statusKey = "accessStatus"
    private let checkedKey = "accessChecked"
    private let testerKey = "testerCode"
    private let adminKey = "adminPass"

    init(bundle: Bundle = .main, bypass: Bool, defaults: UserDefaults = .standard) {
        let info = bundle.infoDictionary ?? [:]
        release = (info["ListyRelease"] as? String) ?? (info["CFBundleShortVersionString"] as? String) ?? "0"
        alsoOpens = (info["ListyAlsoOpensWith"] as? [String]) ?? []
        publicKey = AccessCodes.publicKey(base64: (info["ListyAccessKey"] as? String) ?? "")
        statusURL = (info["ListyStatusURL"] as? String).flatMap(URL.init(string:))
        readsNotice = statusURL != nil
        mac = AccessCodes.thisMac
        self.bypass = bypass
        self.defaults = defaults
    }

    /// For tests: a gate with its own key, release and settings, that never goes online.
    init(release: String, alsoOpens: [String] = [], publicKey: Curve25519.Signing.PublicKey, mac: String?, readsNotice: Bool = true, defaults: UserDefaults) {
        self.release = release
        self.alsoOpens = alsoOpens
        self.publicKey = publicKey
        self.mac = mac
        self.readsNotice = readsNotice
        self.defaults = defaults
        statusURL = nil
        bypass = false
    }

    var isOpen: Bool { state == .open }
    var isAdmin: Bool { person?.isAdmin ?? false }

    /// Called once at launch.
    func start() {
        if bypass { setOpen(); return }
        // (Checking from the start, so an older notice shows "Checking…" for a moment and not "Connect to the internet".)
        busy = statusURL != nil
        if freshAdminPass { takeAdminPass() }
        evaluate()
        Task { await refresh() }
        // Look for a newer notice now and then while Listy is running.
        Task { [weak self] in
            var minutes = 0
            while true {
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                guard let self else { return }
                minutes += 1
                // (An invite stops on time, not at the next look.)
                if let end = self.inviteEnds, end < Date() { self.evaluate() }
                // (Every minute while it's locked for want of the internet, so it opens by itself once you're back online.)
                guard self.state == .mustGoOnline || minutes >= 6 * 60 else { continue }
                minutes = 0
                await self.refresh()
            }
        }
        // Listy Admin says this Mac is ready: the admin's already unlocked it there, so come straight in.
        DistributedNotificationCenter.default().addObserver(forName: AccessCodes.adminReady, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                // (Any program can say so, so the pass itself has to be new.)
                guard let self, self.freshAdminPass, self.takeAdminPass() == nil else { return }
                NSApp.activate()
            }
        }
    }

    // MARK: Testers

    /// A tester pasted their invite (the whole message or just the code). Returns what's wrong, or nil when it's fine.
    @discardableResult
    func submit(_ text: String) -> String? {
        guard let key = publicKey else { return AccessCodes.Problem.noKey.message }
        do {
            let c = try AccessCodes.read(text, publicKey: key)
            if let p = AccessCodes.problem(with: c, release: release, alsoOpens: alsoOpens, status: cachedStatus, mustEnd: !readsNotice) {
                if case .wrongRelease(let r) = p, AccessCodes.compare(r, release) == .orderedDescending {
                    return "That invite is for a newer Listy, \(r). Open the Listy.dmg that came with it, then paste the invite there."
                }
                return p.message
            }
            // (Not a password: it only opens this release, and only for this tester. Your sign-ins are in the Keychain.)
            defaults.set(AccessCodes.find(in: text), forKey: testerKey)
            evaluate()
            if !isOpen { Task { await refresh() } }
            return nil
        } catch let p as AccessCodes.Problem {
            return p.message
        } catch {
            return AccessCodes.Problem.notACode.message
        }
    }

    /// Builds before 1.2.0-beta.1 kept the code in the Keychain. Finding out never makes macOS ask for your password…
    var hasEarlierCode: Bool { defaults.string(forKey: testerKey) == nil && Keychain.hasSeparate(.accessCode) }

    /// …reading it does, so that waits until you press the button.
    func useEarlierCode() async -> String? {
        let text = await Task.detached { Keychain.separate(.accessCode) }.value
        guard let text else { return "macOS didn't share it. Paste your invite instead." }
        let problem = submit(text)
        if problem == nil { Keychain.deleteSeparate(.accessCode) }
        return problem
    }

    // MARK: The admin

    /// Whether Listy Admin has set up this Mac.
    var adminIsReady: Bool {
        guard let key = publicKey, let text = try? String(contentsOf: AccessCodes.adminPassFile, encoding: .utf8),
              let pass = try? AccessCodes.readAdmin(text, publicKey: key) else { return false }
        return AccessCodes.problem(with: pass, mac: mac, status: cachedStatus) == nil
    }

    /// Listy Admin just made a pass (in the last two minutes) and opened Listy: the admin's already unlocked it there.
    private var freshAdminPass: Bool {
        guard let key = publicKey, let text = try? String(contentsOf: AccessCodes.adminPassFile, encoding: .utf8),
              let pass = try? AccessCodes.readAdmin(text, publicKey: key) else { return false }
        return Self.isFresh(pass)
    }

    /// Goes by the time signed into the pass. (The file's own date is easy to change.)
    static func isFresh(_ pass: AccessCodes.AdminPass, now: Date = Date()) -> Bool {
        abs(now.timeIntervalSince(pass.issued)) < 120
    }

    /// The admin's way in: Touch ID or this Mac's password, then the pass Listy Admin signed for this Mac.
    func signInAsAdmin() async -> AdminAnswer {
        guard adminIsReady else { return .needsListyAdmin("Listy Admin sets this up. Open it, unlock it, and press “Open Listy as admin”.") }
        let check = LAContext()
        check.localizedCancelTitle = "Cancel"
        do {
            guard try await check.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "sign in as Listy's admin") else { return .cancelled }
        } catch let e as LAError where e.code == .userCancel || e.code == .appCancel || e.code == .systemCancel {
            return .cancelled
        } catch {
            return .failed(error.localizedDescription)
        }
        if let problem = takeAdminPass() { return .needsListyAdmin(problem) }
        return .signedIn
    }

    /// Reads the pass Listy Admin left on this Mac. Returns what's wrong with it, or nil when the admin's in.
    @discardableResult
    func takeAdminPass(from file: URL = AccessCodes.adminPassFile) -> String? {
        guard let key = publicKey else { return AccessCodes.Problem.noKey.message }
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return "Listy Admin hasn't set up this Mac yet." }
        do {
            let pass = try AccessCodes.readAdmin(text, publicKey: key)
            if let p = AccessCodes.problem(with: pass, mac: mac, status: cachedStatus) { return p.message }
            defaults.set(AccessCodes.find(in: text, prefix: AccessCodes.adminPrefix), forKey: adminKey)
            evaluate()
            return nil
        } catch {
            return "The admin pass on this Mac isn't valid. Make a new one in Listy Admin."
        }
    }

    // MARK: Signing out

    /// Forgets who's signed in on this Mac. Your tasks and settings stay.
    func signOut() {
        defaults.removeObject(forKey: testerKey)
        defaults.removeObject(forKey: adminKey)
        evaluate()
    }

    // MARK: The update notice

    /// Reads the update notice from GitHub.
    func refresh() async {
        guard !bypass, let url = statusURL, let key = publicKey else { evaluate(); return }
        busy = true
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("Listy/\(release)", forHTTPHeaderField: "User-Agent")
        if let reply = try? await HTTP.session.data(for: req, delegate: SafeRedirects.shared),
           (reply.1 as? HTTPURLResponse)?.statusCode == 200 {
            keep(notice: reply.0, key: key)
        }
        // (No longer checking, so if that failed it says to go online instead of checking forever.)
        busy = false
        evaluate()
    }

    /// Keeps a notice once its signature checks out, unless it's older than the one Listy already has (so nobody can
    /// bring back an old release, or a switched-off invite, by handing Listy an old notice).
    func keep(notice data: Data, key: Curve25519.Signing.PublicKey, now: Date = Date()) {
        guard let new = try? AccessCodes.readStatus(data, publicKey: key) else { return }
        if let old = cachedStatus, new.issued < old.issued { return }
        defaults.set(data, forKey: statusKey)
        defaults.set(now.timeIntervalSince1970, forKey: checkedKey)
    }

    var cachedStatus: AccessCodes.Status? {
        guard let key = publicKey, let data = defaults.data(forKey: statusKey) else { return nil }
        return try? AccessCodes.readStatus(data, publicKey: key)
    }

    var lastChecked: Date? {
        let t = defaults.double(forKey: checkedKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    // MARK: Deciding

    /// Decides what the window shows.
    func evaluate(now: Date = Date()) {
        if bypass { setOpen(); return }
        guard let key = publicKey else { close(.signedOut(AccessCodes.Problem.noKey.message)); return }
        let status = cachedStatus
        // The admin first: every release opens, online or not.
        if let text = defaults.string(forKey: adminKey), let pass = try? AccessCodes.readAdmin(text, publicKey: key),
           AccessCodes.problem(with: pass, mac: mac, status: status, now: now) == nil {
            person = .admin(pass)
            setOpen()
            return
        }
        guard let text = defaults.string(forKey: testerKey) else { close(.signedOut(nil)); return }
        guard let c = try? AccessCodes.read(text, publicKey: key) else {
            close(.signedOut(AccessCodes.Problem.badSignature.message))
            return
        }
        if let s = status, AccessCodes.compare(release, s.minimum) == .orderedAscending {
            close(.updateRequired(latest: s.latest, download: s.download, message: s.message))
            return
        }
        if let p = AccessCodes.problem(with: c, release: release, alsoOpens: alsoOpens, status: status, now: now, mustEnd: !readsNotice) {
            close(.signedOut(p.message))
            return
        }
        person = .tester(c)
        if readsNotice, !noticeIsRecent(now) {
            close(busy ? .checking : .mustGoOnline, person: person)
            return
        }
        setOpen()
    }

    /// The notice must have been read recently (and not "in the future", if the clock was moved back).
    private func noticeIsRecent(_ now: Date) -> Bool {
        guard let checked = lastChecked else { return false }
        return checked <= now.addingTimeInterval(86_400) && now.timeIntervalSince(checked) < Double(Self.offlineDays) * 86_400
    }

    // MARK: When an invite ends

    /// When the invite in use ends. (The admin has a pass instead.)
    var inviteEnds: Date? {
        guard case .tester(let c)? = person else { return nil }
        return c.expires
    }

    /// The same, once it's less than five days away: time to ask for the next one, before Listy locks.
    func endsSoon(now: Date = Date()) -> Date? {
        guard isOpen, let end = inviteEnds, end.timeIntervalSince(now) < 5 * 86_400 else { return nil }
        return end
    }

    /// The next invite, pasted while this one still works. Returns what's wrong, or nil when it lasts longer.
    func renew(_ text: String, now: Date = Date()) -> String? {
        if let problem = submit(text) { return problem }
        return endsSoon(now: now) == nil ? nil : "That one ends soon too. Ask the person who invited you for a new one."
    }

    private func setOpen() {
        if state != .open { state = .open }
        if !opened {
            opened = true
            onOpen?()
        }
    }

    private func close(_ why: State, person who: Person? = nil) {
        person = who
        let isNew = state != why
        if isNew { state = why }
        if opened {
            opened = false
            onClose?()
        }
        // (Still checking isn't locked yet.)
        if isNew, why != .checking { onLocked?() }
    }
}

// MARK: - The gate

/// Shows the app once someone's signed in, and the sign-in screen until then.
struct GateView<Content: View>: View {
    @ObservedObject var gate: AccessGate
    /// The menu bar panel and Settings just say Listy is locked; the main window asks for the invite.
    var compact = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        if gate.isOpen {
            content()
        } else if compact {
            LockedNote()
        } else {
            SignInView(gate: gate)
                .frame(minWidth: 720, minHeight: 560)
        }
    }
}

struct LockedNote: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: Space.s) {
            Image(systemName: "lock.fill").font(.system(size: 22)).foregroundStyle(.secondary)
            Text("Listy is locked").font(.headline)
            Text("Sign in from the Listy window.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Open Listy") {
                if AppModel.shared.openMain == nil {
                    openWindow(id: "main")
                    NSApp.activate()
                } else {
                    AppModel.shared.open()
                }
            }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(Space.xl)
        .frame(width: 280)
    }
}

// MARK: - Signing in

/// The first thing a tester sees: one box to paste their invite into. The admin's way in is a separate screen.
struct SignInView: View {
    @ObservedObject var gate: AccessGate
    @State private var adminDoor = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: Space.xl)
            VStack(spacing: Space.l) {
                Image(nsImage: BundledIcon.image ?? NSImage())
                    .resizable()
                    .frame(width: 88, height: 88)
                    .accessibilityHidden(true)
                HStack(spacing: Space.s) {
                    Text("Listy").font(.system(size: 30, weight: .bold))
                    if adminDoor { AccessBadge(text: "ADMIN", admin: true) } else { ReleaseBadge(release: gate.release) }
                }
                Group {
                    if adminDoor {
                        AdminSignIn(gate: gate)
                    } else {
                        TesterSignIn(gate: gate)
                    }
                }
                .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: Space.xl)
            HStack(alignment: .firstTextBaseline) {
                Text(adminDoor ? "Testers don't need this. They only need their invite."
                               : "For invited testers. Please keep Listy and your invite to yourself.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(adminDoor ? "I'm a tester" : "Admin sign-in") {
                    withAnimation(.easeOut(duration: 0.18)) { adminDoor.toggle() }
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.ink)
                .help(adminDoor ? "Back to pasting an invite" : "For the person who makes Listy")
            }
            .padding(.horizontal, Space.xl)
            .padding(.bottom, Space.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
        .onAppear { if Demo.argument("--demo-sign-in") == "admin" { adminDoor = true } }
    }
}

/// Paste your invite: the whole message is fine. A good one opens Listy straight away.
struct TesterSignIn: View {
    @ObservedObject var gate: AccessGate
    @State private var text = ""
    @State private var problem: String?
    /// An invite an earlier version kept on this Mac.
    @State private var hasEarlier = false
    /// macOS is asking whether Listy may read it.
    @State private var asking = false

    var body: some View {
        VStack(spacing: Space.l) {
            switch gate.state {
            case .checking, .open:
                ProgressView().controlSize(.small)
                Text("Checking your invite…").foregroundStyle(.secondary)
            case .signedOut(let why):
                invite(why)
            case .updateRequired(let latest, let download, let message):
                heading("There's a new Listy", "Listy \(latest) is out, and this one (\(gate.release)) no longer opens. Download the new one and ask for its invite.")
                if let m = message, !m.isEmpty { Text(m).font(.callout).multilineTextAlignment(.center) }
                if let url = URL(string: download), url.scheme == "https" {
                    Link(destination: url) { Label("Download the update", systemImage: "arrow.down.circle.fill") }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
            case .mustGoOnline:
                heading("Connect to the internet", "The Listy beta checks for updates at least every \(AccessGate.offlineDays) days. Connect, then try again.")
                Button {
                    Task { await gate.refresh() }
                } label: {
                    if gate.busy { ProgressView().controlSize(.small) } else { Text("Try again") }
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                // If the check keeps failing, the newest version may live somewhere new: offer the last known download.
                if let s = gate.cachedStatus, let url = URL(string: s.download), url.scheme == "https" {
                    Link("Get the newest version", destination: url)
                        .font(.callout)
                        .foregroundStyle(Theme.ink)
                }
            }
        }
        .onAppear { hasEarlier = gate.hasEarlierCode }
    }

    func heading(_ title: String, _ detail: String) -> some View {
        VStack(spacing: Space.xs) {
            Text(title).font(.title3.weight(.semibold))
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder func invite(_ why: String?) -> some View {
        heading("Paste your invite", "It's the message that came with Listy. Copy all of it, then press Paste.")
        HStack(spacing: Space.s) {
            TextField("Your invite", text: $text)
                .textFieldStyle(.plain)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .onSubmit { useInvite(text) }
                .padding(.horizontal, Space.m)
                .frame(height: 38)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(shown(why) == nil ? Theme.hairline : Theme.late.opacity(0.7), lineWidth: 1))
            // macOS's own Paste button, so it never has to ask whether Listy may read the clipboard.
            PasteButton(payloadType: String.self) { pasted in
                Task { @MainActor in
                    text = pasted.first ?? ""
                    useInvite(text)
                }
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        if let p = shown(why) {
            Label(p, systemImage: "exclamationmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Theme.late)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        Button("Open Listy") { useInvite(text) }
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || gate.busy)
            .keyboardShortcut(.defaultAction)
        if hasEarlier {
            if asking {
                Label("Type your Mac's password, then press Always Allow", systemImage: "key.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Button("Use the invite already on this Mac") {
                    asking = true
                    Task {
                        problem = await gate.useEarlierCode()
                        hasEarlier = gate.hasEarlierCode
                        asking = false
                    }
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .help("From an earlier version of Listy. macOS may ask for your Mac's password.")
            }
        }
    }

    /// The newest problem: this paste's, or what's wrong with the invite saved before.
    func shown(_ why: String?) -> String? { problem ?? why }

    func useInvite(_ pasted: String) {
        problem = gate.submit(pasted)
        if problem == nil {
            text = ""
            Sounds.play(.toggleOn)
        } else {
            Sounds.play(.error)
        }
    }
}

/// The admin's way in: Touch ID or this Mac's password.
struct AdminSignIn: View {
    @ObservedObject var gate: AccessGate
    @State private var note: String?
    @State private var needsApp = false
    @State private var asking = false

    var body: some View {
        VStack(spacing: Space.l) {
            VStack(spacing: Space.xs) {
                Text("Admin sign-in").font(.title3.weight(.semibold))
                Text("For the person who makes Listy, on their own Mac. It opens every version and never needs an invite.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                signIn()
            } label: {
                Label("Sign in with Touch ID or password", systemImage: "touchid")
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(asking)
            .keyboardShortcut(.defaultAction)
            if let note {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if needsApp, let app = AdminApp.url {
                Button("Open Listy Admin") { AdminApp.open(app) }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }

    func signIn() {
        asking = true
        Task { @MainActor in
            let answer = await gate.signInAsAdmin()
            asking = false
            switch answer {
            case .signedIn:
                Sounds.play(.toggleOn)
            case .cancelled:
                note = nil
            case .failed(let why):
                note = why
                Sounds.play(.error)
            case .needsListyAdmin(let why):
                note = AdminApp.url == nil ? "This Mac doesn't have Listy Admin, so it can't sign in as the admin." : why
                needsApp = true
            }
        }
    }
}

/// Finding and opening Listy Admin (only on the admin's Mac).
@MainActor
enum AdminApp {
    static let bundleID = "local.listy.codes"

    static var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static func open(_ app: URL) {
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

// MARK: - Badges, and who's signed in

/// A small tag next to the app's name.
struct AccessBadge: View {
    let text: String
    var admin = false

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(admin ? Theme.accent : Theme.soon, in: Capsule())
    }
}

/// "BETA 1" for 1.2.0-beta.1, nothing for a normal release.
struct ReleaseBadge: View {
    let release: String

    var body: some View {
        if let label { AccessBadge(text: label).help("Listy \(release)") }
    }

    var label: String? { AccessCodes.badge(for: release) }
}

/// The badge at the top of the sidebar: which release this is, or that you're the admin. Click it for who's signed in.
struct AccessMenu: View {
    @ObservedObject var gate: AccessGate
    @State private var showing = false

    var body: some View {
        if gate.isAdmin || ReleaseBadge(release: gate.release).label != nil {
            Button { showing.toggle() } label: {
                HStack(spacing: Space.xs) {
                    if gate.isAdmin {
                        AccessBadge(text: "ADMIN", admin: true)
                    } else {
                        ReleaseBadge(release: gate.release)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Who's signed in")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                AccessCard(gate: gate)
                    .padding(Space.l)
                    .frame(width: 300)
            }
        }
    }
}

/// Who's signed in, what that opens, and signing out.
struct AccessCard: View {
    @ObservedObject var gate: AccessGate
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Image(systemName: gate.isAdmin ? "person.badge.key.fill" : "person.crop.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(gate.isAdmin ? Theme.accent : Theme.soon)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(gate.person?.name ?? "Sample data").font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if gate.person != nil {
                HStack(spacing: Space.s) {
                    if gate.isAdmin, let app = AdminApp.url {
                        Button("Invite a tester…") { AdminApp.open(app) }
                            .help("Opens Listy Admin")
                    }
                    Spacer(minLength: 0)
                    Button("Sign out") { confirming = true }
                }
                .controlSize(.small)
            }
        }
        .confirmationDialog("Sign out of Listy on this Mac?", isPresented: $confirming) {
            Button("Sign out") { gate.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(gate.isAdmin ? "You can sign in again with Touch ID. Your tasks and settings stay on this Mac."
                              : "You'll need your invite to open Listy again. Your tasks and settings stay on this Mac.")
        }
    }

    var detail: String {
        switch gate.person {
        case .admin: return "Admin on this Mac · Listy \(gate.release)"
        case .tester: return "Beta tester · Listy \(gate.release)" + (gate.inviteEnds.map { " · until \($0.formatted(date: .long, time: .omitted))" } ?? "")
        case nil: return "Listy \(gate.release)"
        }
    }
}

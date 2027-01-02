import SwiftUI
import AppKit
import CryptoKit
import ListyAccess

// Who may open Listy: you paste the invite you were sent, once for each update (see ListyAccess/AccessCodes.swift for how
// it's signed and checked). Making invites is another app altogether, Listy Admin, and none of it is in here.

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

    @Published private(set) var state: State = .checking
    /// The invite that's in use, with who it's for.
    @Published private(set) var person: AccessCodes.Code?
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
    /// Where Listy asks the time when this Mac's clock was changed. (With a notice, GitHub's answer says it.)
    private let timeURL: URL?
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
    /// How many times the notice is being read right now (opening, the timer and Try again can come together).
    private var reading = 0
    /// How often Listy looks for a newer notice while it's running, and how soon again when it got no answer.
    static let lookEvery: TimeInterval = 6 * 3600, tryAgainAfter: TimeInterval = 600
    /// When the next look is due.
    private var nextLook = Date.distantPast

    private let defaults: UserDefaults
    /// This Mac's ID, for invites that open Listy on one Mac only.
    let mac: String?
    private let statusKey = "accessStatus"
    private let checkedKey = "accessChecked"
    private let testerKey = "testerCode"
    private let clockKey = "accessClockOff"
    private let seenKey = "accessLatestTime"

    init(bundle: Bundle = .main, bypass: Bool, defaults: UserDefaults = .standard) {
        let info = bundle.infoDictionary ?? [:]
        release = (info["ListyRelease"] as? String) ?? (info["CFBundleShortVersionString"] as? String) ?? "0"
        alsoOpens = (info["ListyAlsoOpensWith"] as? [String]) ?? []
        publicKey = AccessCodes.publicKey(base64: (info["ListyAccessKey"] as? String) ?? "")
        statusURL = (info["ListyStatusURL"] as? String).flatMap(URL.init(string:))
        readsNotice = statusURL != nil
        timeURL = readsNotice ? nil : URL(string: "https://www.apple.com/")
        self.bypass = bypass
        mac = AccessCodes.thisMac
        self.defaults = defaults
    }

    /// For tests: a gate with its own key, release and settings, that never goes online.
    init(release: String, alsoOpens: [String] = [], publicKey: Curve25519.Signing.PublicKey, mac: String? = "MAC-TEST-TEST-TEST-TEST",
         readsNotice: Bool = true, defaults: UserDefaults) {
        self.release = release
        self.alsoOpens = alsoOpens
        self.publicKey = publicKey
        self.readsNotice = readsNotice
        timeURL = nil
        self.defaults = defaults
        self.mac = mac
        statusURL = nil
        bypass = false
    }

    var isOpen: Bool { state == .open }

    /// Called once at launch.
    func start() {
        if bypass { setOpen(); return }
        // (Checking from the start, so an older notice shows "Checking…" for a moment and not "Connect to the internet".)
        busy = statusURL != nil || (timeURL != nil && clockIsOff)
        // (Test builds before 1.2.0-beta.1 came out could be opened with a pass from Listy Admin. Nothing reads it now.)
        defaults.removeObject(forKey: "adminPass")
        evaluate()
        Task { await refresh() }
        // (An invite's end is by the real time, so a changed clock is looked into straight away.)
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.clockIsOff || self.state == .mustGoOnline else { return }
                await self.refresh()
            }
        }
        // Look for a newer notice now and then while Listy is running.
        Task { [weak self] in
            var minutes = 0
            while true {
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                guard let self else { return }
                minutes += 1
                // (An invite stops on time, not at the next look.)
                if minutes % 30 == 0 || (self.inviteEnds.map { $0 < self.time } ?? false) { self.evaluate() }
                // (Every minute while it's locked for want of the internet, so it opens by itself once you're back online.)
                guard self.state == .mustGoOnline || self.lookIsDue() else { continue }
                await self.refresh()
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
            if let p = AccessCodes.problem(with: c, release: release, alsoOpens: alsoOpens, mac: mac, status: cachedStatus, now: time, mustEnd: !readsNotice) {
                if case .wrongRelease(let r) = p, AccessCodes.compare(r, release) == .orderedDescending {
                    return "That invite is for a newer Listy, \(r). Open the Listy.dmg that came with it, then paste the invite there."
                }
                return p.message
            }
            // (Not a password: it only opens this release, and only for this tester.)
            defaults.set(AccessCodes.find(in: text), forKey: testerKey)
            evaluate()
            // (Also when it opens: the notice on this Mac can be six hours old, and this invite newer than that.)
            Task { await refresh() }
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

    // MARK: Signing out

    /// Forgets who's signed in on this Mac. Your tasks and settings stay.
    func signOut() {
        defaults.removeObject(forKey: testerKey)
        evaluate()
    }

    // MARK: The update notice

    /// Reads the update notice from GitHub. In a Listy without one, only asks the time, and only if this Mac's clock was changed.
    func refresh() async {
        nextLook = Date().addingTimeInterval(Self.lookEvery)
        guard !bypass, let key = publicKey, let url = statusURL ?? (clockIsOff ? timeURL : nil) else { evaluate(); return }
        reading += 1
        busy = true
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        if readsNotice {
            req.setValue("Listy/\(release)", forHTTPHeaderField: "User-Agent")
        } else {
            req.httpMethod = "HEAD"
        }
        if let reply = try? await HTTP.session.data(for: req, delegate: SafeRedirects.shared),
           let answer = reply.1 as? HTTPURLResponse, answer.statusCode == 200 {
            setClock(by: answer.value(forHTTPHeaderField: "Date"))
            if readsNotice { keep(notice: reply.0, key: key, now: time) }
        } else {
            nextLook = Date().addingTimeInterval(Self.tryAgainAfter)
        }
        // (No longer checking, so if that failed it says to go online instead of checking forever.)
        reading -= 1
        busy = reading > 0
        evaluate()
    }

    /// Whether it's time to look again. By the clock, not by counting minutes: those stand still while the Mac sleeps, so
    /// on a laptop a switched-off invite could go on for days. (A clock that was set back doesn't put it off.)
    func lookIsDue(_ now: Date = Date()) -> Bool {
        now >= nextLook || nextLook.timeIntervalSince(now) > Self.lookEvery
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

    // MARK: The time

    /// The time by a web server's clock, so an invite that ran out can't be brought back by setting this Mac's clock back.
    var time: Date { Date().addingTimeInterval(defaults.double(forKey: clockKey)) }

    /// The latest time Listy has seen. A clock that says it's earlier than that was set back.
    private var latestSeen: Date { Date(timeIntervalSince1970: defaults.double(forKey: seenKey)) }

    func clockWentBack(_ now: Date) -> Bool { now < latestSeen.addingTimeInterval(-3600) }

    /// Whether this Mac's clock was changed, now or the last time Listy asked.
    var clockIsOff: Bool { defaults.double(forKey: clockKey) != 0 || clockWentBack(time) }

    /// Compares this Mac's clock with the date a web server answered with. (An hour either way is nothing to worry about.)
    func setClock(by header: String?, now: Date = Date()) {
        guard let header, let there = Self.webDate.date(from: header) else { return }
        let off = there.timeIntervalSince(now)
        defaults.set(abs(off) > 3600 ? off : 0, forKey: clockKey)
        // (It counts from here, also if the clock was far ahead for a while.)
        defaults.set(there.timeIntervalSince1970, forKey: seenKey)
    }

    /// Dates as web servers write them, like "Wed, 23 Dec 2026 12:00:00 GMT".
    private static let webDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    // MARK: Deciding

    /// Decides what the window shows.
    func evaluate(now at: Date? = nil) {
        let now = at ?? time
        if bypass { setOpen(); return }
        if at == nil, defaults.double(forKey: clockKey) == 0, now > latestSeen { defaults.set(now.timeIntervalSince1970, forKey: seenKey) }
        guard let key = publicKey else { close(.signedOut(AccessCodes.Problem.noKey.message)); return }
        let status = cachedStatus
        guard let text = defaults.string(forKey: testerKey) else { close(.signedOut(nil)); return }
        guard let c = try? AccessCodes.read(text, publicKey: key) else {
            close(.signedOut(AccessCodes.Problem.badSignature.message))
            return
        }
        if let s = status, AccessCodes.compare(release, s.minimum) == .orderedAscending {
            close(.updateRequired(latest: s.latest, download: s.download, message: s.message))
            return
        }
        if let p = AccessCodes.problem(with: c, release: release, alsoOpens: alsoOpens, mac: mac, status: status, now: now, mustEnd: !readsNotice) {
            close(.signedOut(p.message))
            return
        }
        person = c
        // (Also with a notice: cut off from it, a clock set back every day would keep an invite going for good.)
        if clockWentBack(now) || (readsNotice && !noticeIsRecent(now)) {
            close(busy ? .checking : .mustGoOnline, person: person)
            return
        }
        setOpen()
    }

    /// The notice must have been read recently (and not "in the future", if the clock was moved back).
    private func noticeIsRecent(_ now: Date) -> Bool {
        guard cachedStatus != nil, let checked = lastChecked else { return false }
        return checked <= now.addingTimeInterval(86_400) && now.timeIntervalSince(checked) < Double(Self.offlineDays) * 86_400
    }

    // MARK: When an invite ends

    /// When the invite in use ends.
    var inviteEnds: Date? {
        person?.expires
    }

    /// The same, once it's less than five days away: time to ask for the next one, before Listy locks.
    func endsSoon(now: Date? = nil) -> Date? {
        guard isOpen, let end = inviteEnds, end.timeIntervalSince(now ?? time) < 5 * 86_400 else { return nil }
        return end
    }

    /// The next invite, pasted while this one still works. Returns what's wrong, or nil when it lasts longer.
    func renew(_ text: String, now: Date? = nil) -> String? {
        let mine = defaults.string(forKey: testerKey), end = inviteEnds
        if let problem = submit(text) { return problem }
        // (One that ends sooner never takes the place of the one you have.)
        if let mine, let end, let next = inviteEnds, next < end {
            defaults.set(mine, forKey: testerKey)
            evaluate()
        }
        return endsSoon(now: now) == nil ? nil : "That one ends soon too. Ask the person who invited you for a new one."
    }

    private func setOpen() {
        if state != .open { state = .open }
        if !opened {
            opened = true
            onOpen?()
        }
    }

    private func close(_ why: State, person who: AccessCodes.Code? = nil) {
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
                    NSApp.comeForward()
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

/// The first thing you see: one box to paste your invite into.
struct SignInView: View {
    @ObservedObject var gate: AccessGate
    @State private var copied = false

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
                    ReleaseBadge(release: gate.release)
                }
                TesterSignIn(gate: gate)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: Space.xl)
            HStack(alignment: .firstTextBaseline) {
                Text("For invited testers. Please keep Listy and your invite to yourself.")
                    .foregroundStyle(.secondary)
                Spacer()
                if let mac = gate.mac {
                    Button(copied ? "Copied" : "Copy this Mac's ID") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(mac, forType: .string)
                        copied = true
                    }
                    .buttonStyle(.plain)
                    .fontWeight(.medium)
                    .foregroundStyle(Theme.ink)
                    .help("Send it to the person who invites you: your invite is then made for this Mac")
                }
            }
                .font(.caption)
                .padding(.horizontal, Space.xl)
                .padding(.bottom, Space.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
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
                heading("There's a new Listy", "Listy \(latest) is out, and this one (\(gate.release)) no longer opens. Ask the person who invited you for the new one and its invite.")
                if let m = message, !m.isEmpty { Text(m).font(.callout).multilineTextAlignment(.center) }
                if let url = URL(string: download), url.scheme == "https" {
                    Link(destination: url) { Label("Download the update", systemImage: "arrow.down.circle.fill") }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
            case .mustGoOnline:
                heading("Connect to the internet", gate.readsNotice && !gate.clockIsOff
                        ? "The Listy beta checks for updates at least every \(AccessGate.offlineDays) days. Connect, then try again."
                        : "This Mac's clock was set back, so Listy has to check the time. Connect, then try again.")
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
        if AppPlace.isPassing(Bundle.main.bundlePath) {
            Label("Listy isn't in Applications yet. Quit it, drag it onto Applications, then open it from there.", systemImage: "arrow.down.circle.fill")
                .font(.callout)
                .foregroundStyle(Theme.gold)
                .fixedSize(horizontal: false, vertical: true)
        }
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

/// Where this copy of Listy is.
enum AppPlace {
    /// Whether it's somewhere it can't stay: on the disk image it came on, which goes when you eject it, or in the hidden
    /// place macOS runs a download from until you've moved it.
    nonisolated static func isPassing(_ app: String) -> Bool {
        if app.contains("/AppTranslocation/") { return true }
        // (An Applications folder on another disk is fine. On a disk image the app is right at the top.)
        let parts = app.split(separator: "/")
        return parts.count == 3 && parts[0] == "Volumes"
    }
}

// MARK: - Badges, and who's signed in

/// A small tag next to the app's name.
struct AccessBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(Theme.onFill)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.soonFill, in: Capsule())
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

/// Who's signed in, what that opens, and signing out.
struct AccessCard: View {
    @ObservedObject var gate: AccessGate
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.soon)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(gate.person?.name ?? "Sample data").font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if gate.person != nil {
                HStack(spacing: Space.s) {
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
            Text("You'll need your invite to open Listy again. Your tasks and settings stay on this Mac.")
        }
    }

    var detail: String {
        guard gate.person != nil else { return "Listy \(gate.release)" }
        return "Beta tester · Listy \(gate.release)" + (gate.inviteEnds.map { " · until \($0.formatted(date: .long, time: .omitted))" } ?? "")
    }
}

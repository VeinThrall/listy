import SwiftUI
import CryptoKit
import ListyAccess

/// The alpha lock: Listy opens only with a tester code for this exact release, and only while the developer's
/// update notice still allows this release. See ListyAccess/AccessCodes.swift for how codes are made and checked.
@MainActor
final class AccessGate: ObservableObject {
    enum State: Equatable {
        case checking
        case needCode(String?)
        case updateRequired(latest: String, download: String, message: String?)
        case mustGoOnline
        case open
    }

    @Published private(set) var state: State = .checking
    @Published private(set) var code: AccessCodes.Code?
    @Published private(set) var busy = false

    /// The release this copy is, like 1.2.0-alpha.1.
    let release: String
    let publicKey: Curve25519.Signing.PublicKey?
    let statusURL: URL?
    /// How long the alpha keeps working without reaching the update notice.
    static let offlineDays = 3
    /// Sample-data mode and the self-test show no real data, so they don't need a code.
    let bypass: Bool
    /// Runs once, the first time the gate opens (starts the desktop notes and syncing).
    var onOpen: (() -> Void)?
    private var opened = false

    private let defaults: UserDefaults
    private let statusKey = "accessStatus"
    private let checkedKey = "accessChecked"

    init(bundle: Bundle = .main, bypass: Bool, defaults: UserDefaults = .standard) {
        let info = bundle.infoDictionary ?? [:]
        release = (info["ListyRelease"] as? String) ?? (info["CFBundleShortVersionString"] as? String) ?? "0"
        publicKey = AccessCodes.publicKey(base64: (info["ListyAccessKey"] as? String) ?? "")
        statusURL = (info["ListyStatusURL"] as? String).flatMap(URL.init(string:))
        self.bypass = bypass
        self.defaults = defaults
    }

    var isOpen: Bool { state == .open }
    var isAlpha: Bool { release.contains("-") }

    /// Called once at launch.
    func start() {
        if bypass { setOpen(); return }
        evaluate()
        Task { await refresh() }
        // Look for a newer notice now and then while the app is running.
        Task { [weak self] in
            while true {
                try? await Task.sleep(nanoseconds: 6 * 3600 * 1_000_000_000)
                await self?.refresh()
            }
        }
    }

    /// A tester typed or pasted a code.
    @discardableResult
    func submit(_ text: String) -> String? {
        guard let key = publicKey else { return AccessCodes.Problem.noKey.message }
        do {
            let c = try AccessCodes.read(text, publicKey: key)
            if let p = AccessCodes.problem(with: c, release: release, status: cachedStatus) { return p.message }
            Keychain.set(text.components(separatedBy: .whitespacesAndNewlines).joined(), for: .accessCode)
            evaluate()
            if !isOpen { Task { await refresh() } }
            return nil
        } catch let p as AccessCodes.Problem {
            return p.message
        } catch {
            return AccessCodes.Problem.notACode.message
        }
    }

    func forgetCode() {
        Keychain.set(nil, for: .accessCode)
        evaluate()
    }

    /// Reads the developer's update notice from GitHub.
    func refresh() async {
        guard !bypass, let url = statusURL, let key = publicKey else { evaluate(); return }
        busy = true
        defer { busy = false }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("Listy/\(release)", forHTTPHeaderField: "User-Agent")
        if let reply = try? await URLSession.shared.data(for: req),
           (reply.1 as? HTTPURLResponse)?.statusCode == 200,
           (try? AccessCodes.readStatus(reply.0, publicKey: key)) != nil {
            defaults.set(reply.0, forKey: statusKey)
            defaults.set(Date().timeIntervalSince1970, forKey: checkedKey)
        }
        evaluate()
    }

    var cachedStatus: AccessCodes.Status? {
        guard let key = publicKey, let data = defaults.data(forKey: statusKey) else { return nil }
        return try? AccessCodes.readStatus(data, publicKey: key)
    }

    var lastChecked: Date? {
        let t = defaults.double(forKey: checkedKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// Decides what the window shows.
    func evaluate(now: Date = Date()) {
        if bypass { setOpen(); return }
        guard let key = publicKey else { state = .needCode(AccessCodes.Problem.noKey.message); return }
        guard let text = Keychain.get(.accessCode) else { code = nil; state = .needCode(nil); return }
        guard let c = try? AccessCodes.read(text, publicKey: key) else {
            code = nil
            state = .needCode(AccessCodes.Problem.badSignature.message)
            return
        }
        code = c
        let status = cachedStatus
        if let s = status, AccessCodes.compare(release, s.minimum) == .orderedAscending {
            state = .updateRequired(latest: s.latest, download: s.download, message: s.message)
            return
        }
        if let p = AccessCodes.problem(with: c, release: release, status: status, now: now) {
            state = .needCode(p.message)
            return
        }
        // The notice must have been read recently (and not "in the future", if the clock was moved back).
        guard let checked = lastChecked,
              checked <= now.addingTimeInterval(86_400),
              now.timeIntervalSince(checked) < Double(Self.offlineDays) * 86_400 else {
            state = busy ? .checking : .mustGoOnline
            return
        }
        setOpen()
    }

    private func setOpen() {
        state = .open
        if !opened {
            opened = true
            onOpen?()
        }
    }
}

/// Shows the app once the gate is open, and the unlock screen until then.
struct GateView<Content: View>: View {
    @ObservedObject var gate: AccessGate
    /// The menu bar panel and Settings just say Listy is locked; the main window asks for the code.
    var compact = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        if gate.isOpen {
            content()
        } else if compact {
            LockedNote()
        } else {
            UnlockView(gate: gate)
                .frame(minWidth: 720, minHeight: 520)
        }
    }
}

struct LockedNote: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: Space.s) {
            Image(systemName: "lock.fill").font(.system(size: 22)).foregroundStyle(.secondary)
            Text("Listy is locked").font(.headline)
            Text("Enter your tester code in the Listy window.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Open Listy") {
                openWindow(id: "main")
                NSApp.activate()
            }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(Space.xl)
        .frame(width: 280)
    }
}

struct UnlockView: View {
    @ObservedObject var gate: AccessGate
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: Space.l) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .frame(width: 84, height: 84)
            HStack(spacing: Space.s) {
                Text("Listy").font(.system(size: 30, weight: .bold))
                AlphaBadge(release: gate.release)
            }
            content
                .frame(maxWidth: 440)
            Spacer()
            Text("For invited testers only. Please don't share your code, the app or screenshots of unreleased features.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .padding(.bottom, Space.l)
        }
        .padding(Space.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
    }

    @ViewBuilder var content: some View {
        switch gate.state {
        case .checking, .open:
            ProgressView().controlSize(.small)
            Text("Checking your access…").foregroundStyle(.secondary)
        case .needCode(let problem):
            Text("Enter your tester code").font(.title3.weight(.semibold))
            Text("Every update has its own code. You'll get it with the download.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            TextField("LISTY1-…", text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
                .font(.system(.body, design: .monospaced))
                .onSubmit(unlock)
            if let e = error ?? problem {
                Label(e, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(Theme.late)
                    .multilineTextAlignment(.leading)
            }
            Button("Unlock", action: unlock)
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || gate.busy)
                .keyboardShortcut(.defaultAction)
        case .updateRequired(let latest, let download, let message):
            Text("Please update Listy").font(.title3.weight(.semibold))
            Text("Listy \(latest) is out, and this version (\(gate.release)) no longer opens. Download the update and ask for its tester code.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let m = message, !m.isEmpty {
                Text(m).font(.callout).multilineTextAlignment(.center)
            }
            if let url = URL(string: download), url.scheme == "https" {
                Link(destination: url) { Label("Download the update", systemImage: "arrow.down.circle.fill") }
                    .buttonStyle(PillButtonStyle(prominent: true))
            }
        case .mustGoOnline:
            Text("Connect to the internet").font(.title3.weight(.semibold))
            Text("The Listy alpha checks for updates at least every \(AccessGate.offlineDays) days. Connect, then try again.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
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

    func unlock() {
        error = gate.submit(text)
        if error == nil {
            text = ""
            Sounds.play(.toggleOn)
        } else {
            Sounds.play(.error)
        }
    }
}

/// A small "ALPHA" tag next to the app name.
struct AlphaBadge: View {
    let release: String

    var body: some View {
        if let tag = label {
            Text(tag)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Theme.soon, in: Capsule())
                .help("Listy \(release)")
        }
    }

    /// "ALPHA 1" for 1.2.0-alpha.1, nothing for a normal release.
    var label: String? { AccessCodes.badge(for: release) }
}

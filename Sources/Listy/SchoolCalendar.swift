import SwiftUI
import WebKit

/// AnimoSpace's calendar link: the private address Canvas gives you for other calendar apps. You copy it, and Listy keeps it in
/// this Mac's Keychain.
@MainActor
final class SchoolCalendar: ObservableObject {
    enum State: Equatable {
        /// The Keychain hasn't been read yet.
        case checking
        case missing
        case ready
    }

    @Published private(set) var state: State
    /// The sheet for pasting it.
    @Published var showingLink = false
    private(set) var link: String?
    let store: ConfigStore
    let demo: Bool

    init(store: ConfigStore, demo: Bool = false) {
        self.store = store
        self.demo = demo
        state = demo ? .ready : .checking
    }

    /// Your sign-ins have been read.
    func wake() {
        guard !demo else { return }
        // (After Deny, a link you've just pasted works until Listy closes.)
        if let saved = Keychain.get(.canvasFeedURL) { link = saved }
        let now: State = link == nil ? .missing : .ready
        if state != now { state = now }
    }

    /// Whether you still have to paste it. (Not while the Keychain is being read, right after Listy opens.)
    var isMissing: Bool { state == .missing }
    var isReady: Bool { state == .ready }

    /// Where you copy it.
    var page: URL? { URL(string: store.config.canvasBaseURL)?.appendingPathComponent("calendar") }

    /// What you pasted, the way it's fetched. Nil when it isn't a Canvas calendar link.
    nonisolated static func link(typed: String) -> String? {
        var c = URLComponents(string: typed.trimmed)
        if c?.scheme?.lowercased() == "webcal" { c?.scheme = "https" }
        guard let c, c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty, c.user == nil, c.password == nil,
              c.path.contains("/feeds/calendars/"), c.path.hasSuffix(".ics") else { return nil }
        return c.string
    }

    /// The school a link is from: "https://dlsu.instructure.com".
    nonisolated static func school(of link: String?) -> String? {
        guard let link, let c = URLComponents(string: link), let host = c.host else { return nil }
        return "https://" + host.lowercased() + (c.port.map { ":\($0)" } ?? "")
    }

    /// Tries the link you pasted, and keeps it when it opens a calendar.
    func connect(_ typed: String) async throws {
        guard let new = Self.link(typed: typed) else {
            throw AppError.setup("That isn't a calendar link. It ends in .ics and has /feeds/calendars/ in it.")
        }
        do {
            _ = try await ICS.fetch(new)
        } catch let e as HTTPError where [401, 403, 404, 410].contains(e.status) {
            throw AppError.setup("AnimoSpace doesn't know that link. Copy it again.")
        }
        await SignIns.shared.openToKeep()
        // (You closed the sheet meanwhile.)
        try Task.checkCancellation()
        keep(new)
    }

    func keep(_ new: String) {
        let before = Self.school(of: link), now = Self.school(of: new)
        if SignIns.shared.ready { Keychain.set(new, for: .canvasFeedURL) }
        link = new
        state = .ready
        if let now, store.config.canvasBaseURL != now { store.config.canvasBaseURL = now }
        if !store.config.canvasEnabled { store.config.canvasEnabled = true }
        // Another school's tasks don't mix with this one's.
        if let before, before != now { AppModel.shared.engine?.forgetSchool() }
    }

    /// You disconnected it.
    func forget() async {
        await SignIns.shared.open()
        Keychain.forget(.canvasFeedURL)
        link = nil
        state = .missing
    }
}

/// Earlier versions could sign in to AnimoSpace. What's left of that on this Mac goes.
enum OldSchoolSignIn {
    static let pagesKey = "forgotSchoolPages"

    /// The sign-in and the access token, wherever an earlier build kept them. After Deny they go as soon as Listy may read your
    /// sign-ins. (Deleting never makes macOS ask.)
    static func forget(in vault: SecretVault) {
        for key in SecretKey.retired {
            vault.items.delete(vault.service, key.rawValue)
            vault.items.delete(LegacyMigration.oldKeychainService, key.rawValue)
            vault.forget(key.rawValue)
        }
    }

    /// The cookies and pages of the sign-in window, once. (Listy shows no other website, so all of it is from signing in.)
    @MainActor static func forgetPages() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: pagesKey) else { return }
        Task { @MainActor in
            await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            defaults.set(true, forKey: pagesKey)
        }
    }
}

// MARK: - Pasting it

struct SchoolLinkSheet: View {
    @EnvironmentObject var school: SchoolCalendar
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var typed = ""
    @State private var problem: String?
    @State private var trying: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack {
                Text("Connect AnimoSpace").font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "xmark", name: "Cancel", size: 28) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            Instructions(items: [
                "Open AnimoSpace's calendar in your browser, and sign in there if it asks.",
                "Click Calendar Feed, at the bottom right, and copy the link.",
                "Paste it here."
            ])
            if let page = safeLink(school.page) {
                Button { openURL(page) } label: { Label("Open the calendar", systemImage: "arrow.up.right") }
                    .buttonStyle(PillButtonStyle(prominent: typed.isEmpty))
            }
            HStack(spacing: Space.s) {
                SecureField("Calendar link", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(connect)
                // (macOS's own Paste button, so it never has to ask whether Listy may read the clipboard.)
                PasteButton(payloadType: String.self) { pasted in
                    Task { @MainActor in
                        typed = pasted.first?.trimmed ?? ""
                        connect()
                    }
                }
                .buttonBorderShape(.capsule)
            }
            if let problem {
                HelpText(problem, tint: Theme.red)
            } else {
                HelpText("Another school on Canvas? Copy the link from its calendar the same way. Keep the link to yourself: whoever has it can see your calendar.")
            }
            HStack {
                Label("Listy only reads this calendar. The link stays on this Mac.", systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(Theme.quiet)
                Spacer(minLength: Space.s)
                if trying != nil { ProgressView().controlSize(.small) }
                Button("Connect", action: connect)
                    .buttonStyle(PillButtonStyle(prominent: !typed.isEmpty))
                    .disabled(typed.trimmed.isEmpty || trying != nil)
            }
        }
        .padding(Space.xl)
        .frame(width: 520)
        .onDisappear { trying?.cancel() }
    }

    private func connect() {
        guard trying == nil, !typed.trimmed.isEmpty else { return }
        problem = nil
        trying = Task {
            do {
                try await school.connect(typed)
                trying = nil
                dismiss()
                // (Your tasks come now, not at the next sync.)
                AppModel.shared.refresh()
            } catch is CancellationError {
                trying = nil
            } catch {
                trying = nil
                problem = error.localizedDescription
            }
        }
    }
}

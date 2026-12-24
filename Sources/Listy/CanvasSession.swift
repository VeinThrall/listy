import SwiftUI
import WebKit

/// Signing in to AnimoSpace with your normal school account, inside the app.
///
/// You sign in on the real AnimoSpace / school sign-in page (its address is shown at the top). Once you're in,
/// the app reads AnimoSpace through the same read-only API the website itself uses. It never posts, submits,
/// or changes anything. Your sign-in is kept in this Mac's Keychain only, and Sign out removes it.
@MainActor
final class CanvasSession: ObservableObject {
    enum State: Equatable {
        case signedOut
        case checking
        case signedIn(String)
        case expired
    }

    @Published private(set) var state: State = .signedOut
    @Published var showingSignIn = false
    let store: ConfigStore
    let demo: Bool
    private(set) var cookies: String?
    /// The school the sign-in is for. It never goes to another address, whatever is typed in Options.
    private(set) var site: URL?
    /// Goes up when you sign out or pick another school: a sign-in that was still being checked then isn't wanted any more.
    private(set) var round = 0

    init(store: ConfigStore, demo: Bool = false) {
        self.store = store
        self.demo = demo
        if demo {
            state = .signedIn("Demo Student")
            return
        }
        // (The sign-in itself is read a moment later: see `wake`.)
        state = .checking
    }

    /// Your sign-ins have been read.
    func wake() {
        guard !demo, cookies == nil else { return }
        if let saved = Keychain.get(.canvasSession) {
            let kept = SavedSignIn(saved)
            cookies = kept.cookies
            site = kept.site ?? base
            // (Saved before Listy wrote down which school it's for: that's the one in Options now.)
            if kept.site == nil, let site { Keychain.set(SavedSignIn(site: site, cookies: kept.cookies).text, for: .canvasSession) }
        }
        let now: State = cookies == nil ? .signedOut : .checking
        if state != now { state = now }
    }

    /// Whether AnimoSpace needs you to sign in. (Not while the saved sign-in is still being checked, right after Listy
    /// opens.)
    var needsSignIn: Bool { state == .signedOut || state == .expired }

    var base: URL? { Self.site(store.config.canvasBaseURL) }

    /// Only the site of an address: "https://DLSU.instructure.com/courses/12", copied from the browser, is
    /// https://dlsu.instructure.com. Nil when it isn't an https one.
    nonisolated static func site(_ typed: String) -> URL? {
        guard let c = URLComponents(string: typed.trimmed), c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty else { return nil }
        var site = URLComponents()
        site.scheme = "https"
        site.host = host.lowercased()
        site.port = c.port
        return site.url
    }

    /// An address you typed, the way it's kept: "dlsu.instructure.com/" is https://dlsu.instructure.com. One that can't be
    /// used stays as it is, so you can see what's wrong with it. Nil when there's nothing.
    nonisolated static func address(typed: String) -> String? {
        let typed = typed.trimmed
        guard !typed.isEmpty else { return nil }
        return site(typed.contains("://") ? typed : "https://" + typed)?.absoluteString ?? typed
    }

    /// Your sign-in, for the address in Options. Nil when it's for another school, or when you're signed out.
    var signIn: SavedSignIn? {
        guard let cookies, let site, site == base, state != .signedOut, state != .expired else { return nil }
        return SavedSignIn(site: site, cookies: cookies)
    }

    /// The address in Options changed: a sign-in for another school doesn't count here. (It's back with its own address.)
    func addressChanged() {
        round += 1
        guard !demo, cookies != nil else { return }
        state = site == base ? .checking : .signedOut
    }

    var isSignedIn: Bool {
        if case .signedIn = state { return true }
        return false
    }

    var displayName: String? {
        if case .signedIn(let n) = state { return n }
        return nil
    }

    var statusText: String {
        switch state {
        case .signedOut: return "Not signed in"
        case .checking: return "Checking your sign-in…"
        case .signedIn(let n): return "Signed in as \(n)"
        case .expired: return "Signed out by AnimoSpace. Sign in again."
        }
    }

    /// A reader for AnimoSpace, while you're signed in.
    func client() -> CanvasClient? {
        guard let signIn, let site = signIn.site else { return nil }
        return CanvasClient(base: site, auth: .session(cookies: signIn.cookies))
    }

    struct Me: Decodable {
        let name: String?
        let short_name: String?
    }

    struct Profile: Decodable {
        struct Cal: Decodable { let ics: String? }
        let calendar: Cal?
    }

    /// Checks that the saved sign-in still works. If AnimoSpace ended it, tries once to sign in again quietly
    /// (works when your school sign-in remembers you); otherwise asks you to sign in again.
    func verify() async {
        guard !demo else { return }
        guard let base, let cookies, site == base else {
            state = .signedOut
            return
        }
        let c = CanvasClient(base: base, auth: .session(cookies: cookies))
        do {
            let me = try await c.getOne(Me.self, path: "api/v1/users/self")
            // (You may have signed out, or in again, while this was on its way.)
            guard self.cookies == cookies else { return }
            state = .signedIn(me.short_name ?? me.name ?? "you")
        } catch let e as HTTPError where e.isRefused {
            guard self.cookies == cookies else { return }
            if await SilentSignIn.run(base: base, session: self) { return }
            guard self.cookies == cookies else { return }
            state = .expired
        } catch {
            // Offline or AnimoSpace busy: keep the sign-in and try again at the next sync.
            if self.cookies == cookies, state == .checking { state = .signedIn("you") }
        }
    }

    /// Takes over the sign-in made in the sign-in window. Only cookies for the AnimoSpace address are kept.
    /// `still`: whether it's still wanted once AnimoSpace has answered.
    @discardableResult
    func adopt(_ all: [HTTPCookie], if still: () -> Bool = { true }) async -> Bool {
        guard let base, let host = base.host else { return false }
        let mine = all.filter { cookie in
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            return host == domain || host.hasSuffix("." + domain)
        }
        guard !mine.isEmpty else { return false }
        let header = mine.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        let c = CanvasClient(base: base, auth: .session(cookies: header))
        let asked = round
        guard let me = try? await c.getOne(Me.self, path: "api/v1/users/self") else { return false }
        await SignIns.shared.openToKeep()
        guard still(), keep(SavedSignIn(site: base, cookies: header), as: me.short_name ?? me.name ?? "you", asked: asked) else { return false }
        // Your calendar feed link, found for you: a backup if the sign-in ever ends.
        if let p = try? await c.getOne(Profile.self, path: "api/v1/users/self/profile"),
           let ics = p.calendar?.ics, ics.hasPrefix("https://"), cookies == header, SignIns.shared.ready {
            Keychain.set(ics, for: .canvasFeedURL)
        }
        if store.config.canvasMode != .signIn { store.config.canvasMode = .signIn }
        if !store.config.canvasEnabled { store.config.canvasEnabled = true }
        return true
    }

    /// AnimoSpace said who this sign-in is. False, and nothing's kept, when you signed out or picked another school meanwhile.
    func keep(_ new: SavedSignIn, as name: String, asked: Int) -> Bool {
        guard asked == round else { return false }
        cookies = new.cookies
        site = new.site
        // (After Deny it works until Listy closes. Trying to keep it would only make macOS ask yet again.)
        if SignIns.shared.ready { Keychain.set(new.text, for: .canvasSession) }
        state = .signedIn(name)
        return true
    }

    /// Removes your AnimoSpace sign-in from this Mac: the calendar feed link that came with it, and everything the sign-in
    /// window kept (your school's own sign-in page too, so the next person has to sign in).
    func signOut() async {
        round += 1
        await SignIns.shared.open()
        Keychain.forget(.canvasSession)
        // (A link you pasted yourself, for reading only the calendar, stays.)
        if store.config.canvasMode != .icsFeed { Keychain.forget(.canvasFeedURL) }
        cookies = nil
        site = nil
        state = .signedOut
        // (Listy shows no other website, so all of it is from signing in.)
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}

/// A sign-in the way it's kept: the school it's for on the first line, and its cookies on the next. Before 1.2.0 it was only
/// the cookies.
struct SavedSignIn: Equatable, Sendable {
    var site: URL?
    var cookies: String

    init(site: URL?, cookies: String) {
        self.site = site
        self.cookies = cookies
    }

    init(_ saved: String) {
        let lines = saved.split(separator: "\n", maxSplits: 1).map(String.init)
        if lines.count == 2, let site = CanvasSession.site(lines[0]) {
            self.init(site: site, cookies: lines[1])
        } else {
            self.init(site: nil, cookies: saved)
        }
    }

    var text: String { (site.map { $0.absoluteString + "\n" } ?? "") + cookies }
}

// MARK: - The sign-in window

struct CanvasSignInSheet: View {
    @EnvironmentObject var session: CanvasSession
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var secure = true
    @State private var working = false
    @State private var note: String?
    /// The page couldn't be loaded.
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.s) {
                Image(systemName: secure ? "lock.fill" : "lock.open")
                    .foregroundStyle(secure ? Theme.green : Theme.red)
                Text(address.isEmpty ? (failed ? "Not loaded" : "Loading…") : address)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help("The page you're signing in on")
                Spacer()
                if working { ProgressView().controlSize(.small) }
                IconButton(symbol: "xmark", name: "Cancel", size: 28) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, Space.l)
            .frame(height: 44)
            Divider()
            if let base = session.base {
                WebSignIn(start: base.appendingPathComponent("login"), host: base.host ?? "", address: $address, secure: $secure, onFailed: { why in
                    failed = true
                    note = why
                }) { cookies in
                    guard !working else { return }
                    working = true
                    Task {
                        let ok = await session.adopt(cookies)
                        working = false
                        if ok {
                            dismiss()
                            // (Your tasks come now, not at the next sync.)
                            AppModel.shared.refresh()
                        } else {
                            note = "Almost there: finish signing in on the page above."
                        }
                    }
                }
                .id(attempt)
            } else {
                EmptyState(symbol: "exclamationmark.triangle", title: "Check the AnimoSpace address",
                           message: "It should start with https://, like https://dlsu.instructure.com. Fix it in Connections → Options.")
                    .frame(maxHeight: .infinity)
            }
            Divider()
            HStack(spacing: Space.s) {
                Image(systemName: "hand.raised.fill").foregroundStyle(Theme.ink)
                Text(note ?? "Listy only reads AnimoSpace. It can't post or submit anything, and your sign-in stays on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if failed {
                    Button("Try again") {
                        failed = false
                        note = nil
                        attempt += 1
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.m)
        }
        .frame(width: 600, height: 720)
        // (Another page came up after all.)
        .onChange(of: address) { _, _ in
            failed = false
            note = nil
        }
    }
}

/// The real sign-in page, in a web view. Reports the cookies once AnimoSpace itself has loaded (not the login page).
struct WebSignIn: NSViewRepresentable {
    let start: URL
    let host: String
    @Binding var address: String
    @Binding var secure: Bool
    var onFailed: (String) -> Void = { _ in }
    let onSignedIn: ([HTTPCookie]) -> Void

    /// Whether a page that stopped loading is the end of it. A page that sends you on before it's done is cut off too.
    nonisolated static func isOver(_ error: Error) -> Bool {
        let e = error as NSError
        return !(e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: start))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebSignIn

        init(_ parent: WebSignIn) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let url = webView.url else { return }
            parent.address = url.host ?? url.absoluteString
            parent.secure = url.scheme == "https"
            guard url.host == parent.host, !url.path.hasPrefix("/login") else { return }
            let store = webView.configuration.websiteDataStore.httpCookieStore
            let report = parent.onSignedIn
            Task { @MainActor in
                let cookies = await store.allCookies()
                report(cookies)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard WebSignIn.isOver(error) else { return }
            parent.onFailed("The page didn't load. " + error.localizedDescription)
        }
    }
}

/// Signs in again without showing anything, when your school sign-in still remembers you. Gives up after 20 seconds.
@MainActor
final class SilentSignIn: NSObject, WKNavigationDelegate {
    private var web: WKWebView?
    private var waiting: CheckedContinuation<[HTTPCookie]?, Never>?
    private let host: String

    private init(host: String) {
        self.host = host
    }

    static func run(base: URL, session: CanvasSession) async -> Bool {
        // (You may sign out, or in as someone else, while this is on its way. Then it mustn't undo that.)
        let before = session.cookies
        let s = SilentSignIn(host: base.host ?? "")
        guard let cookies = await s.load(base), session.cookies == before else { return false }
        return await session.adopt(cookies) { session.cookies == before }
    }

    private func load(_ url: URL) async -> [HTTPCookie]? {
        await withCheckedContinuation { (c: CheckedContinuation<[HTTPCookie]?, Never>) in
            waiting = c
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: config)
            w.navigationDelegate = self
            web = w
            w.load(URLRequest(url: url))
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                self?.finish(nil)
            }
        }
    }

    private func finish(_ cookies: [HTTPCookie]?) {
        guard let c = waiting else { return }
        waiting = nil
        web?.stopLoading()
        web = nil
        c.resume(returning: cookies)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor [weak self] in
            guard let self, let url = webView.url, url.host == self.host, !url.path.hasPrefix("/login") else { return }
            let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            self.finish(cookies)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard WebSignIn.isOver(error) else { return }
        Task { @MainActor [weak self] in self?.finish(nil) }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard WebSignIn.isOver(error) else { return }
        Task { @MainActor [weak self] in self?.finish(nil) }
    }
}

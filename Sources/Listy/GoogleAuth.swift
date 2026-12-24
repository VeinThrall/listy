import Foundation
import AppKit
import Network

/// Google OAuth for installed apps: PKCE + a one-time loopback listener on 127.0.0.1.
/// Uses the client ID/secret the user created in their own Google Cloud project.
@MainActor
final class GoogleAuth: ObservableObject {
    static let gmailScope = "https://www.googleapis.com/auth/gmail.readonly"
    static let calendarReadScope = "https://www.googleapis.com/auth/calendar.readonly"
    static let calendarEventsScope = "https://www.googleapis.com/auth/calendar.events"
    static let calendarListScope = "https://www.googleapis.com/auth/calendar.calendarlist.readonly"
    static let classroomCoursesScope = "https://www.googleapis.com/auth/classroom.courses.readonly"
    static let classroomWorkScope = "https://www.googleapis.com/auth/classroom.coursework.me.readonly"

    @Published private(set) var isConnected: Bool
    @Published private(set) var email: String?
    @Published private(set) var grantedScopes: [String]
    @Published private(set) var busy = false

    let store: ConfigStore
    private var accessTokenValue: String?
    private var expiry = Date.distantPast
    private var server: LoopbackServer?
    private let signIns: SignIns
    /// Goes up when you disconnect, so a sign-in that was still under way doesn't connect you again after all.
    private var disconnects = 0
    /// Asks Google for a token. (The tests answer for it.)
    var askGoogle: ([String: String]) async throws -> TokenResponse = GoogleAuth.tokenRequest

    init(config: ConfigStore, signIns: SignIns? = nil) {
        store = config
        self.signIns = signIns ?? .shared
        // (As it was last time. The sign-in itself is read a moment later: see `wake`.)
        isConnected = !config.config.googleGrantedScopes.isEmpty
        grantedScopes = config.config.googleGrantedScopes
        email = config.config.googleEmail
    }

    var canWrite: Bool { grantedScopes.contains(Self.calendarEventsScope) }

    /// Your sign-ins have been read.
    func wake() {
        // (After Deny nobody knows, so it stays as it was.)
        guard signIns.state != .refused else { return }
        let has = Keychain.get(.googleRefreshToken) != nil
        if isConnected != has { isConnected = has }
    }

    func neededScopes() -> [String] {
        let c = store.config
        var s: [String] = []
        if c.gmailEnabled { s.append(Self.gmailScope) }
        if c.classroomEnabled { s += [Self.classroomCoursesScope, Self.classroomWorkScope] }
        if c.googleCalendarEnabled && !c.googleICSFallback {
            if c.googleWriteEnabled {
                s += [Self.calendarEventsScope, Self.calendarListScope]
            } else {
                s.append(Self.calendarReadScope)
            }
        }
        return s
    }

    var needsReconnect: Bool {
        guard isConnected else { return false }
        let granted = Set(grantedScopes)
        return neededScopes().contains { scope in
            if scope == Self.calendarReadScope { return !granted.contains(scope) && !granted.contains(Self.calendarEventsScope) }
            return !granted.contains(scope)
        }
    }

    struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int?
        let refresh_token: String?
        let scope: String?
    }

    func connect() async throws {
        await signIns.openToKeep()
        let before = disconnects
        let clientID = store.config.googleClientID.trimmed
        guard !clientID.isEmpty, let secret = Keychain.get(.googleClientSecret) else {
            throw AppError.setup("Enter your Google OAuth client ID and client secret first.")
        }
        let scopes = neededScopes()
        guard !scopes.isEmpty else { throw AppError.setup("Turn on Gmail, Google Classroom or Google Calendar first.") }

        busy = true
        defer {
            busy = false
            self.server = nil
        }

        let verifier = PKCE.verifier()
        let state = UUID().uuidString
        let server = LoopbackServer(state: state)
        self.server = server
        let port = try await server.start()
        let redirect = "http://127.0.0.1:\(port)"

        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "include_granted_scopes", value: "true")
        ]
        guard let authURL = c.url else { throw AppError.setup("Couldn't build the Google sign-in link.") }
        NSWorkspace.shared.open(authURL)

        let params = try await server.waitForCallback(timeout: 300)
        self.server = nil
        if let err = params["error"] { throw AppError.auth("Google sign-in stopped: \(err)") }
        guard params["state"] == state, let code = params["code"] else {
            throw AppError.auth("The sign-in response didn't match. Please try again.")
        }

        guard disconnects == before else { throw CancellationError() }
        let tok = try await askGoogle([
            "code": code,
            "client_id": clientID,
            "client_secret": secret,
            "redirect_uri": redirect,
            "grant_type": "authorization_code",
            "code_verifier": verifier
        ])
        guard disconnects == before else { throw CancellationError() }
        guard let refresh = tok.refresh_token else {
            throw AppError.auth("Google didn't return a long-lived token. Remove this app at myaccount.google.com/permissions, then connect again.")
        }
        Keychain.set(refresh, for: .googleRefreshToken)
        accessTokenValue = tok.access_token
        expiry = Date().addingTimeInterval(Double(tok.expires_in ?? 3600) - 60)
        grantedScopes = (tok.scope ?? scopes.joined(separator: " ")).split(separator: " ").map(String.init)
        store.config.googleGrantedScopes = grantedScopes
        isConnected = true

        if grantedScopes.contains(Self.gmailScope) {
            let found = try? await GmailClient(token: tok.access_token).profileEmail()
            guard disconnects == before else { return }
            email = found
            store.config.googleEmail = found
        }
    }

    /// You closed Google's page: Listy stops waiting for it.
    func cancelConnect() { server?.cancel() }

    func accessToken() async throws -> String {
        if let t = accessTokenValue, Date() < expiry { return t }
        await signIns.open()
        guard signIns.state != .refused else {
            throw AppError.auth("Listy can't read your sign-ins. Try again, then press Always Allow.")
        }
        guard let refresh = Keychain.get(.googleRefreshToken) else {
            throw AppError.setup("Connect your Google account in Connections.")
        }
        let clientID = store.config.googleClientID.trimmed
        let secret = Keychain.get(.googleClientSecret) ?? ""
        do {
            let tok = try await askGoogle([
                "client_id": clientID,
                "client_secret": secret,
                "refresh_token": refresh,
                "grant_type": "refresh_token"
            ])
            // (You may have disconnected, or connected again, while Google was answering.)
            guard Keychain.get(.googleRefreshToken) == refresh else { throw Self.changed }
            accessTokenValue = tok.access_token
            expiry = Date().addingTimeInterval(Double(tok.expires_in ?? 3600) - 60)
            return tok.access_token
        } catch let e as HTTPError where e.status == 400 || e.status == 401 {
            guard Keychain.get(.googleRefreshToken) == refresh else { throw Self.changed }
            Keychain.set(nil, for: .googleRefreshToken)
            isConnected = false
            throw AppError.auth("Google access expired or was removed. Reconnect in Connections.")
        }
    }

    func disconnect() async {
        disconnects += 1
        cancelConnect()
        await signIns.open()
        if let refresh = Keychain.get(.googleRefreshToken) {
            var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            r.httpMethod = "POST"
            r.timeoutInterval = 10
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            r.httpBody = FormEncoding.encode(["token": refresh]).data(using: .utf8)
            _ = try? await HTTP.data(r)
        }
        Keychain.forget(.googleRefreshToken)
        accessTokenValue = nil
        expiry = .distantPast
        isConnected = false
        email = nil
        grantedScopes = []
        store.config.googleGrantedScopes = []
        store.config.googleEmail = nil
    }

    private static var changed: AppError { .auth("Your Google account was changed while Listy was reading it. Refresh to read it again.") }

    private static func tokenRequest(_ form: [String: String]) async throws -> TokenResponse {
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = FormEncoding.encode(form).data(using: .utf8)
        return try await HTTP.json(r)
    }
}

/// Makes sure a continuation is resumed only once. Used on the main queue only.
final class ResumeOnce: @unchecked Sendable {
    private var done = false
    func claim() -> Bool {
        if done { return false }
        done = true
        return true
    }
}

/// Listens once on 127.0.0.1 for Google's redirect, then shuts down.
/// Everything it does runs on the main queue, which is what makes sharing it between closures safe.
final class LoopbackServer: @unchecked Sendable {
    private var listener: NWListener?
    private var continuation: CheckedContinuation<[String: String], Error>?
    private var pending: [String: String]?
    /// What Google sends back with its answer, so nothing else on this Mac (or a web page) can answer for it.
    private let state: String

    init(state: String) { self.state = state }

    /// What a request says, when it's Google's answer to this sign-in. Anything else is nil and changes nothing.
    static func answer(_ request: String, state: String) -> [String: String]? {
        let parts = (request.components(separatedBy: "\r\n").first ?? "").split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET", let link = URLComponents(string: "http://127.0.0.1" + String(parts[1])) else { return nil }
        var said: [String: String] = [:]
        for q in link.queryItems ?? [] { said[q.name] = q.value ?? "" }
        guard said["state"] == state, said["code"] != nil || said["error"] != nil else { return nil }
        return said
    }

    func start() async throws -> UInt16 {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        let l = try NWListener(using: params)
        listener = l
        l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            // A small box rather than a captured var: the handler may be a @Sendable closure.
            let once = ResumeOnce()
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let p = l.port?.rawValue, once.claim() {
                        cont.resume(returning: p)
                    }
                case .failed(let err):
                    if once.claim() {
                        cont.resume(throwing: err)
                    }
                case .cancelled:
                    if once.claim() {
                        cont.resume(throwing: CancellationError())
                    }
                default:
                    break
                }
            }
            l.start(queue: .main)
        }
    }

    private var cancelled = false

    /// Stops waiting for Google's answer.
    func cancel() {
        cancelled = true
        listener?.cancel()
        let waiting = continuation
        continuation = nil
        waiting?.resume(throwing: CancellationError())
    }

    func waitForCallback(timeout: TimeInterval) async throws -> [String: String] {
        if let p = pending { return p }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self, let c = self.continuation else { return }
            self.continuation = nil
            self.listener?.cancel()
            c.resume(throwing: AppError.auth("Sign-in timed out. Please try again."))
        }
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.main.async {
                if let p = self.pending {
                    cont.resume(returning: p)
                } else if self.cancelled {
                    cont.resume(throwing: CancellationError())
                } else {
                    self.continuation = cont
                }
            }
        }
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let text = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            guard let result = Self.answer(text, state: self.state) else {
                let resp = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
                return
            }
            let ok = result["code"] != nil
            let heading = ok ? "Listy is connected" : "Sign-in was not completed"
            let html = "<!doctype html><meta charset=utf-8><body style=\"font:16px -apple-system,sans-serif;padding:48px;color:#10231a\"><h2 style=\"color:#00703c\">\(heading)</h2><p>You can close this tab and go back to the app.</p></body>"
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n" + html
            conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
            self.listener?.cancel()
            if let c = self.continuation {
                self.continuation = nil
                c.resume(returning: result)
            } else {
                self.pending = result
            }
        }
    }
}

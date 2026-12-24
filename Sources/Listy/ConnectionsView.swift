import SwiftUI
import EventKit

/// One page to connect everything. Each source is one row: its symbol, how it's doing, and one button. The rest of what you
/// can change about it is behind the sliders.
struct ConnectionsView: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    /// The settings as they were when you came here.
    @State private var before: Config?

    /// Listy only reads, unless you let it add events.
    private var promise: String {
        let writes = store.config.appleWriteEnabled || store.config.googleWriteEnabled
        return writes ? "Listy reads these, and adds events when you ask it to. Everything stays on this Mac."
                      : "Listy only reads these. Everything stays on this Mac."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(spacing: 0) {
                    SchoolRow()
                    line
                    CalendarsRow()
                    line
                    GoogleRow()
                }
                .card(padding: 0)
                Label(promise, systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .readable()
                    .padding(.horizontal, Space.l)
            }
            .padding(Space.page)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { before = store.config }
        // What you changed here shows when you leave, not at the next sync.
        .onDisappear {
            guard let before, before != store.config else { return }
            Task { await engine.refresh() }
        }
    }

    /// (It starts where the names do.)
    private var line: some View { Divider().padding(.leading, Space.l + 36 + Space.m) }
}

// MARK: - A row

/// How a source is doing: a symbol, and a word or two.
private struct SourceMood {
    let symbol: String
    let name: String
    let color: Color

    static func on(_ name: String) -> SourceMood { SourceMood(symbol: "checkmark.circle.fill", name: name, color: Theme.accent) }
    static func off(_ name: String) -> SourceMood { SourceMood(symbol: "circle.dashed", name: name, color: Theme.quiet) }
    static func checking() -> SourceMood { SourceMood(symbol: "arrow.triangle.2.circlepath", name: "Checking", color: Theme.quiet) }
    static func trouble(_ name: String) -> SourceMood { SourceMood(symbol: "exclamationmark.circle.fill", name: name, color: Theme.late) }
}

private extension SourceStatus {
    /// What went wrong the last time it was read, if anything did.
    var trouble: String? {
        switch self {
        case .warning(let s), .error(let s): return s
        case .off, .ok: return nil
        }
    }
}

/// A source as one row: what it is, how it's doing, the one thing to do next, and the sliders for its options.
private struct ConnectionRow<Action: View, Options: View>: View {
    let symbol: String
    let title: String
    let state: SourceMood
    /// What's going on right now, and what went wrong.
    var note: String? = nil
    var problem: String? = nil
    @Binding var open: Bool
    @ViewBuilder let action: () -> Action
    @ViewBuilder let options: () -> Options

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 5) {
                        Image(systemName: state.symbol).foregroundStyle(state.color)
                        Text(state.name).foregroundStyle(Theme.quiet)
                    }
                    .font(.system(size: 12.5))
                    .accessibilityElement(children: .combine)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.m)
                action()
                IconButton(symbol: "slider.horizontal.3", name: open ? "Hide the options" : "Options", tint: open ? Theme.accent : nil) {
                    withAnimation(.easeOut(duration: 0.18)) { open.toggle() }
                }
            }
            if let note { line(note, Theme.quiet) }
            if let problem { line(problem, Theme.gold) }
            if open {
                options()
                    .font(.callout)
                    .padding(.top, Space.xs)
                    .transition(.opacity)
            }
        }
        .padding(Space.l)
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// An option you turn on or off: its symbol, its name, and one line about it when there's something to know.
private struct OptionSwitch: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    @Binding var on: Bool

    var body: some View {
        Toggle(isOn: $on) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: symbol).foregroundStyle(Theme.ink).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let detail { HelpText(detail) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .tint(Theme.accent)
    }
}

// MARK: - AnimoSpace

struct SchoolRow: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var library: LibraryStore
    @ObservedObject private var signIns = SignIns.shared
    @State private var open = false
    @State private var feed = ""
    @State private var token = ""
    /// The school's address while you're typing it.
    @State private var address: String?
    @FocusState private var typingAddress: Bool
    @State private var result: String?
    @State private var testing = false

    var body: some View {
        ConnectionRow(symbol: "graduationcap.fill", title: "AnimoSpace", state: state, problem: problem, open: $open, action: { button }) {
            options
        }
        .task(id: signIns.ready) {
            await signIns.open()
            guard signIns.ready else { return }
            // (What you typed while they couldn't be read yet is kept now.)
            if feed.isEmpty { feed = Keychain.get(.canvasFeedURL) ?? "" } else { Keychain.set(feed.trimmed, for: .canvasFeedURL) }
            if token.isEmpty { token = Keychain.get(.canvasToken) ?? "" } else { Keychain.set(token.trimmed, for: .canvasToken) }
        }
        .onChange(of: feed) { _, v in if signIns.ready { Keychain.set(v.trimmed, for: .canvasFeedURL) } }
        .onChange(of: token) { _, v in if signIns.ready { Keychain.set(v.trimmed, for: .canvasToken) } }
    }

    private var state: SourceMood {
        if !store.config.canvasEnabled { return .off("Off") }
        let failed: Bool = engine.status[.canvas]?.isError ?? false
        switch store.config.canvasMode {
        case .icsFeed: return failed ? .trouble("Calendar feed") : .on("Calendar feed")
        case .apiToken: return failed ? .trouble("Access token") : .on("Access token")
        case .signIn: break
        }
        switch session.state {
        case .signedIn(let name): return failed ? .trouble("Couldn't be read") : .on(name)
        case .checking: return .checking()
        case .expired: return .trouble("Signed out")
        case .signedOut: return .off("Not connected")
        }
    }

    /// Your saved sign-in is still being looked at, just after Listy opens. (Only the school sign-in needs that.)
    private var checking: Bool { store.config.wantsSchoolSignIn && session.state == .checking }

    private var problem: String? {
        guard store.config.canvasEnabled, !checking else { return nil }
        return engine.status[.canvas]?.trouble ?? (session.isSignedIn ? library.problem : nil)
    }

    @ViewBuilder private var button: some View {
        if session.isSignedIn {
            Button("Sign out", action: signOut).buttonStyle(PillButtonStyle())
        } else if !checking {
            Button(session.state == .expired ? "Sign in again" : "Sign in") {
                // (Pressing a button doesn't end the typing: without this, the page of the school from before would open.)
                keepAddress()
                session.showingSignIn = true
            }
                .buttonStyle(PillButtonStyle(prominent: store.config.canvasMode == .signIn))
        }
    }

    private func signOut() {
        Task {
            await session.signOut()
            library.clear()
            // (The link it came with is gone too.)
            if store.config.canvasMode != .icsFeed { feed = "" }
            engine.forgetSchool()
        }
    }

    /// The address you typed is used once you're done with it, never halfway: your access token goes there.
    private func keepAddress() {
        guard let typed = address else { return }
        address = nil
        guard let new = CanvasSession.address(typed: typed), new != store.config.canvasBaseURL else { return }
        store.config.canvasBaseURL = new
        session.addressChanged()
        library.clear()
        Task { await engine.refresh() }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            OptionSwitch(title: "Show AnimoSpace work", symbol: "eye", on: $store.config.canvasEnabled)
            // AnimoSpace ended it: this forgets the rest of it too, before someone else signs in.
            if session.state == .expired {
                Button("Sign out and forget it", action: signOut).buttonStyle(PillButtonStyle())
            }
            HStack(spacing: Space.s) {
                Image(systemName: "link").foregroundStyle(Theme.ink).frame(width: 20)
                TextField("Your school's address", text: Binding(get: { address ?? store.config.canvasBaseURL }, set: { address = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .focused($typingAddress)
                    .onSubmit(keepAddress)
                    .onChange(of: typingAddress) { _, typing in if !typing { keepAddress() } }
                    .onDisappear(perform: keepAddress)
                    .help("Your school's address on AnimoSpace (Canvas)")
            }
            Picker("Connect with", selection: $store.config.canvasMode) {
                Text("School sign-in (recommended)").tag(CanvasMode.signIn)
                Text("Calendar feed link").tag(CanvasMode.icsFeed)
                Text("Access token").tag(CanvasMode.apiToken)
            }
            .pickerStyle(.radioGroup)
            if store.config.canvasMode == .icsFeed {
                SecureField("Calendar feed link (…/feeds/calendars/user_….ics)", text: $feed)
                    .textFieldStyle(.roundedBorder)
                HelpText("AnimoSpace → Calendar → Calendar Feed. Due dates only.")
            }
            if store.config.canvasMode == .apiToken {
                SecureField("Access token", text: $token)
                    .textFieldStyle(.roundedBorder)
                HelpText("Account → Settings → New Access Token (if your school allows it).")
            }
            HStack(spacing: Space.s) {
                Button(testing ? "Testing…" : "Test connection", action: test)
                    .buttonStyle(PillButtonStyle())
                    .disabled(testing)
                if let result { HelpText(result) }
            }
        }
    }

    private func test() {
        testing = true
        keepAddress()
        Task {
            await keepTyped()
            result = await engine.testCanvas()
            testing = false
        }
    }

    /// After Deny, macOS asks once more here, so a link or token you've typed isn't lost. (Only what you typed is kept:
    /// what's empty here may only be unread.)
    private func keepTyped() async {
        await signIns.openToKeep()
        guard signIns.ready else { return }
        if !feed.trimmed.isEmpty { Keychain.set(feed.trimmed, for: .canvasFeedURL) }
        if !token.trimmed.isEmpty { Keychain.set(token.trimmed, for: .canvasToken) }
    }
}

// MARK: - Calendars

struct CalendarsRow: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var engine: SyncEngine
    @State private var open = false

    var body: some View {
        ConnectionRow(symbol: "calendar", title: "Calendars", state: state, open: $open, action: { button }) {
            options
        }
    }

    private var denied: Bool { apple.status == .denied || apple.status == .restricted }

    private var state: SourceMood {
        if denied { return .trouble("Not allowed") }
        if !apple.hasAccess { return .off("Not connected") }
        if !store.config.appleEnabled { return .off("Off") }
        let n = store.config.appleCalendarIDs.count
        return .on(n == 0 ? "All calendars" : (n == 1 ? "1 calendar" : "\(n) calendars"))
    }

    @ViewBuilder private var button: some View {
        if apple.hasAccess {
            Toggle("Show calendar events", isOn: $store.config.appleEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Theme.accent)
                .help("Show your calendar events in Listy")
        } else if denied {
            Button("Open System Settings") { AppleCalendarService.openPrivacySettings() }
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("Turn on Listy under Privacy & Security, Calendars")
        } else {
            Button("Allow") {
                Task {
                    await apple.requestAccess()
                    if apple.hasAccess { store.config.appleEnabled = true }
                    await engine.refresh()
                }
            }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
    }

    private var options: some View {
        let cals = apple.calendars()
        return VStack(alignment: .leading, spacing: Space.m) {
            if apple.hasAccess && store.config.appleEnabled {
                chips(cals)
                OptionSwitch(title: "Let Listy add and edit events", symbol: "square.and.pencil", on: $store.config.appleWriteEnabled)
                if store.config.appleWriteEnabled { copies(cals) }
            }
            Button { addAccount() } label: { Label("Add Google or Outlook", systemImage: "plus") }
                .buttonStyle(PillButtonStyle())
                .help("In System Settings → Internet Accounts. Its calendars show up here by themselves.")
        }
    }

    private func addAccount() {
        guard let u = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") else { return }
        NSWorkspace.shared.open(u)
    }

    private func chips(_ cals: [EKCalendar]) -> some View {
        let accounts = Dictionary(grouping: cals) { ($0.source as EKSource?)?.title ?? "Other" }
        let picked = store.config.appleCalendarIDs
        return VStack(alignment: .leading, spacing: Space.s) {
            ForEach(accounts.keys.sorted(), id: \.self) { account in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(account).font(.caption.weight(.semibold)).foregroundStyle(Theme.quiet)
                    FlowChips(items: accounts[account] ?? []) { c in
                        CalendarChip(name: c.title, color: Color(nsColor: c.color ?? .gray),
                                     on: picked.isEmpty || picked.contains(c.calendarIdentifier)) {
                            toggle(c.calendarIdentifier, all: cals)
                        }
                    }
                }
            }
        }
    }

    /// Copies of school deadlines in a calendar of yours, so they're on your phone too.
    private func copies(_ cals: [EKCalendar]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Picker(selection: $store.config.appleMirrorCalendarID) {
                Text("Don't copy").tag(String?.none)
                ForEach(cals.filter { $0.allowsContentModifications }, id: \.calendarIdentifier) { c in
                    Text(c.title).tag(Optional(c.calendarIdentifier))
                }
            } label: { SettingLabel("Copy school deadlines into", "doc.on.doc") }
            .fixedSize()
            HelpText("Listy only ever changes or removes its own copies.")
        }
    }

    /// The first click hides just that calendar; later clicks add or remove. All of them is the same as no choice.
    private func toggle(_ id: String, all: [EKCalendar]) {
        var ids = store.config.appleCalendarIDs
        if ids.isEmpty {
            ids = all.map(\.calendarIdentifier).filter { $0 != id }
        } else if let i = ids.firstIndex(of: id) {
            ids.remove(at: i)
        } else {
            ids.append(id)
        }
        if ids.count == all.count { ids = [] }
        store.config.appleCalendarIDs = ids
    }
}

/// A calendar to show or not: its color, its name, and a check mark when it shows.
private struct CalendarChip: View {
    let name: String
    let color: Color
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(color)
                Text(name).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, Space.s + 2)
            .frame(height: 26)
            .background(on ? Theme.accentSoft : Theme.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Theme.accent.opacity(0.35) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Chips that wrap onto new lines.
struct FlowChips<Item: Hashable, Face: View>: View {
    let items: [Item]
    @ViewBuilder let chip: (Item) -> Face

    var body: some View {
        FlowLayout(spacing: Space.s) {
            ForEach(items, id: \.self) { chip($0) }
        }
    }
}

/// Lays children out left to right, wrapping to a new line when the row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            x += size.width + spacing
            row = max(row, size.height)
        }
        return CGSize(width: width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += row + spacing
                row = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

// MARK: - Gmail, Classroom and Google Calendar

/// Everything Google, in one place. It needs a key of your own (free), so all of it is optional.
struct GoogleRow: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var google: GoogleAuth
    @EnvironmentObject var engine: SyncEngine
    @ObservedObject private var signIns = SignIns.shared
    @State private var open = false
    @State private var steps = false
    @State private var search = false
    @State private var secret = ""
    @State private var icsURL = ""
    @State private var message: String?

    var body: some View {
        ConnectionRow(symbol: "envelope.fill", title: "Gmail & Classroom", state: state, note: message, problem: problem, open: $open,
                      action: { button }) {
            options
        }
        .task(id: signIns.ready) {
            await signIns.open()
            guard signIns.ready else { return }
            // (What you typed while they couldn't be read yet is kept now.)
            if secret.isEmpty { secret = Keychain.get(.googleClientSecret) ?? "" } else { Keychain.set(secret.trimmed, for: .googleClientSecret) }
            if icsURL.isEmpty { icsURL = Keychain.get(.googleICSURL) ?? "" } else { Keychain.set(icsURL.trimmed, for: .googleICSURL) }
            if showsCalendars && engine.googleCalendars.isEmpty { await engine.loadGoogleCalendars() }
        }
        .onChange(of: secret) { _, v in if signIns.ready { Keychain.set(v.trimmed, for: .googleClientSecret) } }
        .onChange(of: icsURL) { _, v in if signIns.ready { Keychain.set(v.trimmed, for: .googleICSURL) } }
    }

    // MARK: How it's doing

    private var wanted: Bool { store.config.gmailEnabled || store.config.classroomEnabled || store.config.googleCalendarEnabled }
    /// Google Calendar through your account, not its secret address.
    private var direct: Bool { store.config.googleCalendarEnabled && !store.config.googleICSFallback }
    private var needsAccount: Bool { store.config.gmailEnabled || store.config.classroomEnabled || direct }
    private var hasKey: Bool { !store.config.googleClientID.trimmed.isEmpty && !secret.trimmed.isEmpty }
    private var showsCalendars: Bool { google.isConnected && direct }

    private var state: SourceMood {
        if !wanted { return .off("Optional") }
        if !needsAccount { return .on("Calendar address") }
        if google.needsReconnect { return .trouble("Reconnect") }
        return google.isConnected ? .on(google.email ?? "Connected") : .off("Not connected")
    }

    private var problem: String? {
        guard wanted, message == nil else { return nil }
        if google.needsReconnect { return "Your choices need different Google permissions. Reconnect to apply them." }
        guard google.isConnected || !needsAccount else { return nil }
        let kinds: [SourceKind] = [.gmail, .classroom, .google]
        return kinds.compactMap { engine.status[$0]?.trouble }.first
    }

    @ViewBuilder private var button: some View {
        if google.isConnected && !google.needsReconnect {
            Button("Disconnect", action: disconnect).buttonStyle(PillButtonStyle())
        } else if google.busy {
            Button("Cancel") { google.cancelConnect() }.buttonStyle(PillButtonStyle())
        } else if needsAccount && hasKey {
            Button(google.isConnected ? "Reconnect" : "Connect", action: connect)
                .buttonStyle(PillButtonStyle(prominent: true))
        } else if !open {
            Button("Set up") { withAnimation(.easeOut(duration: 0.18)) { open = true } }.buttonStyle(PillButtonStyle())
        }
    }

    private func connect() {
        message = "Finish signing in with your browser…"
        Task {
            await signIns.openToKeep()
            if signIns.ready { Keychain.set(secret.trimmed, for: .googleClientSecret) }
            do {
                try await google.connect()
                message = nil
                if direct { await engine.loadGoogleCalendars() }
                await engine.refresh()
            } catch is CancellationError {
                message = nil
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func disconnect() {
        message = nil
        Task {
            await google.disconnect()
            engine.forgetGoogle()
        }
    }

    // MARK: Its options

    private var options: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            sources
            if needsAccount && (!google.isConnected || google.needsReconnect) { key }
            if google.needsReconnect {
                // (The row's own button says Reconnect then.)
                Button("Disconnect", action: disconnect).buttonStyle(PillButtonStyle())
            }
            if store.config.gmailEnabled { gmail }
            if store.config.googleCalendarEnabled { calendar }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            OptionSwitch(title: "Gmail deadlines", symbol: "envelope", detail: "Emails are only read.", on: $store.config.gmailEnabled)
            OptionSwitch(title: "Google Classroom classwork", symbol: "studentdesk", detail: "Only read: your active classes, with what you've turned in.",
                         on: $store.config.classroomEnabled)
            OptionSwitch(title: "Google Calendar", symbol: "calendar",
                         detail: "Not needed if your Google account is in System Settings → Internet Accounts.", on: $store.config.googleCalendarEnabled)
        }
    }

    /// The key Google asks every app for.
    private var key: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            DisclosureGroup("Make your free Google key (about 10 minutes)", isExpanded: $steps) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Instructions(items: [
                        "Open Google Cloud Console and create a project, like “Listy”.",
                        "In APIs & Services → Library, turn on the Gmail, Google Classroom and Google Calendar APIs (whichever you use).",
                        "In Google Auth Platform → Branding, enter an app name and your email.",
                        "In Audience, choose External and add your Google address as a test user.",
                        "In Clients, click Create client and choose Desktop app.",
                        "Copy the Client ID and Client secret into the boxes below."
                    ])
                    Link("Open Google Cloud Console", destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
                }
                .padding(.top, Space.s)
            }
            HStack(spacing: Space.s) {
                TextField("Client ID", text: $store.config.googleClientID).textFieldStyle(.roundedBorder)
                SecureField("Client secret", text: $secret).textFieldStyle(.roundedBorder)
            }
        }
    }

    private var gmail: some View {
        DisclosureGroup("Which emails", isExpanded: $search) {
            VStack(alignment: .leading, spacing: Space.s) {
                TextField("Gmail search", text: $store.config.gmailQuery, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                    .help("Written the way you'd search in Gmail")
                Stepper("Up to \(store.config.gmailMax) emails", value: $store.config.gmailMax, in: 10...100, step: 10)
                    .fixedSize()
            }
            .padding(.top, Space.s)
        }
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if direct {
                if showsCalendars { chips }
                OptionSwitch(title: "Two-way sync", symbol: "arrow.left.arrow.right", detail: "Lets Listy create, edit and delete events.",
                             on: $store.config.googleWriteEnabled)
                if showsCalendars && store.config.googleWriteEnabled && google.canWrite { copies }
            }
            OptionSwitch(title: "My school blocks Listy", symbol: "lock.slash", detail: "Read Google Calendar from its secret iCal address instead.",
                         on: $store.config.googleICSFallback)
            if store.config.googleICSFallback {
                SecureField("Secret address in iCal format", text: $icsURL).textFieldStyle(.roundedBorder)
                HelpText("Google Calendar on the web → Settings → pick your calendar → Integrate calendar → Secret address in iCal format. This is read-only and doesn't expand repeating events. Gmail still needs the key.")
            }
        }
    }

    @ViewBuilder private var chips: some View {
        if engine.googleCalendars.isEmpty {
            Button { Task { await engine.loadGoogleCalendars() } } label: { Label("Load my calendars", systemImage: "arrow.clockwise") }
                .buttonStyle(PillButtonStyle())
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                FlowChips(items: engine.googleCalendars) { c in
                    CalendarChip(name: c.name, color: Theme.accent, on: store.config.googleCalendarIDs.contains(c.id)) { toggle(c.id) }
                }
                HelpText("None ticked shows your main calendar.")
            }
        }
    }

    private var copies: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Picker(selection: $store.config.googleMirrorCalendarID) {
                Text("Don't copy").tag(String?.none)
                ForEach(engine.googleCalendars.filter { $0.isWritable }) { c in Text(c.name).tag(Optional(c.id)) }
            } label: { SettingLabel("Copy school deadlines into", "doc.on.doc") }
            .fixedSize()
            HelpText("Best in a calendar of its own, such as “Listy”. Only events this app created (tagged in the event) are ever updated or removed.")
        }
    }

    private func toggle(_ id: String) {
        if let i = store.config.googleCalendarIDs.firstIndex(of: id) {
            store.config.googleCalendarIDs.remove(at: i)
        } else {
            store.config.googleCalendarIDs.append(id)
        }
    }
}

/// Numbered steps.
struct Instructions: View {
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: "\(i + 1).circle.fill").foregroundStyle(Theme.ink)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }
}

import SwiftUI
import EventKit

/// One page to connect everything: sign in to AnimoSpace, allow calendars, and (optionally) Gmail and Classroom.
struct ConnectionsView: View {
    var compact = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                if !compact {
                    PageHeader("Connections", subtitle: "Read-only. Everything stays on this Mac.")
                }
                SchoolCard()
                CalendarsCard()
                GoogleCard()
                if !compact { PrivacyCard() }
            }
            .padding(compact ? Space.xl : Space.page)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The numbered heading on each connection card.
struct StepHeader: View {
    let number: Int
    let title: String
    let status: String
    let color: Color

    var body: some View {
        HStack(spacing: Space.m) {
            Text("\(number)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 24, height: 24)
                .background(Theme.accentSoft, in: Circle())
            Text(title).font(.system(size: 16, weight: .semibold))
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - AnimoSpace

struct SchoolCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var library: LibraryStore
    @State private var other = false
    @State private var feed = ""
    @State private var token = ""
    @State private var result: String?
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            StepHeader(number: 1, title: "AnimoSpace", status: statusText, color: statusColor)
            Text("Assignments, quizzes, undated work, news, files and recordings.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if session.isSignedIn {
                HStack(spacing: Space.s) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.ink)
                    Text(session.statusText).font(.rounded(14, .semibold))
                    Spacer()
                    Button {
                        Task {
                            await library.refresh(session: session, force: true)
                            await engine.refresh()
                        }
                    } label: { Label(library.loading ? "Reading…" : "Refresh", systemImage: "arrow.clockwise") }
                        .buttonStyle(PillButtonStyle())
                        .disabled(library.loading)
                    Button("Sign out") { Task { await session.signOut(); library.clear() } }
                        .buttonStyle(PillButtonStyle(tint: Theme.red))
                }
                if let p = library.problem {
                    Text(p).font(.caption).foregroundStyle(Theme.gold)
                }
            } else {
                Button { session.showingSignIn = true } label: {
                    Label(session.state == .expired ? "Sign in again" : "Sign in", systemImage: "person.crop.circle.badge.checkmark")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .controlSize(.large)
            }

            Toggle("Show AnimoSpace work", isOn: $store.config.canvasEnabled)
                .toggleStyle(.switch)
                .controlSize(.small)

            DisclosureGroup("Other ways to connect", isExpanded: $other) {
                VStack(alignment: .leading, spacing: Space.m) {
                    TextField("School AnimoSpace address", text: $store.config.canvasBaseURL)
                        .textFieldStyle(.roundedBorder)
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
                    HStack {
                        Button(testing ? "Testing…" : "Test connection") {
                            testing = true
                            Task {
                                result = await engine.testCanvas()
                                testing = false
                            }
                        }
                        .disabled(testing)
                        if let result { Text(result).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                    }
                }
                .padding(.top, Space.s)
            }
            .font(.callout)
        }
        .card(padding: Space.xl)
        .onAppear {
            feed = Keychain.get(.canvasFeedURL) ?? ""
            token = Keychain.get(.canvasToken) ?? ""
        }
        .onChange(of: feed) { _, v in Keychain.set(v.trimmed, for: .canvasFeedURL) }
        .onChange(of: token) { _, v in Keychain.set(v.trimmed, for: .canvasToken) }
    }

    var statusText: String {
        if !store.config.canvasEnabled { return "Off" }
        switch session.state {
        case .signedIn: return "Connected"
        case .checking: return "Checking"
        case .expired: return "Sign in again"
        case .signedOut: return store.config.canvasMode == .signIn ? "Not connected" : "Using \(store.config.canvasMode == .icsFeed ? "feed" : "token")"
        }
    }

    var statusColor: Color {
        if !store.config.canvasEnabled { return .secondary }
        switch session.state {
        case .signedIn: return Theme.green
        case .expired: return Theme.red
        default: return store.config.canvasMode == .signIn ? Theme.gold : Theme.green
        }
    }
}

// MARK: - Calendars

struct CalendarsCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var engine: SyncEngine

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            StepHeader(number: 2, title: "Calendars", status: statusText, color: apple.hasAccess && store.config.appleEnabled ? Theme.green : .secondary)
            Text("iCloud, Google and Outlook, through your Mac's Calendar app.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !apple.hasAccess {
                HStack(spacing: Space.s) {
                    if apple.status == .denied || apple.status == .restricted {
                        Button("Open Privacy & Security") { AppleCalendarService.openPrivacySettings() }
                            .buttonStyle(PillButtonStyle(prominent: true))
                        Text("Turn on Listy under Calendars.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button {
                            Task {
                                await apple.requestAccess()
                                if apple.hasAccess { store.config.appleEnabled = true }
                                await engine.refresh()
                            }
                        } label: { Label("Allow Calendar access", systemImage: "calendar.badge.checkmark") }
                            .buttonStyle(PillButtonStyle(prominent: true))
                    }
                }
            } else {
                Toggle("Show calendar events", isOn: $store.config.appleEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if store.config.appleEnabled {
                    calendarChips
                }
            }

            HStack(spacing: Space.s) {
                Button {
                    if let u = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") {
                        NSWorkspace.shared.open(u)
                    }
                } label: { Label("Add Google or Outlook…", systemImage: "person.badge.plus") }
                    .buttonStyle(PillButtonStyle())
                    .help("Opens System Settings → Internet Accounts. Add the account and turn on Calendars.")
            }

            if apple.hasAccess && store.config.appleEnabled {
                Toggle("Let Listy add and edit events", isOn: $store.config.appleWriteEnabled)
                    .font(.callout)
            }
        }
        .card(padding: Space.xl)
    }

    var statusText: String {
        if !apple.hasAccess { return "Not allowed yet" }
        return store.config.appleEnabled ? "Connected" : "Off"
    }

    var calendarChips: some View {
        let cals = apple.calendars()
        let accounts = Dictionary(grouping: cals) { ($0.source as EKSource?)?.title ?? "Other" }
        return VStack(alignment: .leading, spacing: Space.s) {
            Text(store.config.appleCalendarIDs.isEmpty ? "All calendars · tap to choose" : "Your picks")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(accounts.keys.sorted(), id: \.self) { account in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(account).font(.caption.weight(.semibold))
                    FlowChips(items: accounts[account] ?? []) { c in
                        let on = store.config.appleCalendarIDs.isEmpty || store.config.appleCalendarIDs.contains(c.calendarIdentifier)
                        Button { toggle(c.calendarIdentifier, all: cals) } label: {
                            HStack(spacing: Space.xs) {
                                Circle().fill(Color(nsColor: c.color ?? .gray)).frame(width: 8, height: 8)
                                Text(c.title).lineLimit(1)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, Space.m)
                            .frame(height: 26)
                            .background(on ? Theme.accentSoft : Theme.fill, in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? Theme.accent.opacity(0.35) : Color.clear))
                            .opacity(on ? 1 : 0.55)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// The first tap picks just that calendar; later taps add or remove.
    func toggle(_ id: String, all: [EKCalendar]) {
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

/// Chips that wrap onto new lines.
struct FlowChips<Item: Hashable, Content: View>: View {
    let items: [Item]
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        FlowLayout(spacing: Space.s) {
            ForEach(items, id: \.self) { content($0) }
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

// MARK: - Gmail and Classroom

struct GoogleCard: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var google: GoogleAuth
    @EnvironmentObject var engine: SyncEngine
    @State private var secret = ""
    @State private var message: String?
    @State private var steps = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            StepHeader(number: 3, title: "Gmail & Classroom", status: statusText, color: google.isConnected ? Theme.green : .secondary)
            Text("Optional: deadlines from email, and Classroom work you've turned in.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xl) {
                Toggle("Gmail", isOn: $store.config.gmailEnabled)
                Toggle("Classroom", isOn: $store.config.classroomEnabled)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            if store.config.gmailEnabled || store.config.classroomEnabled || store.config.googleCalendarEnabled {
                DisclosureGroup("Set up a free Google sign-in key (about 10 minutes)", isExpanded: $steps) {
                    Instructions(items: [
                        "Open Google Cloud Console and create a project, like “Listy”.",
                        "In APIs & Services → Library, turn on the Gmail API and the Google Classroom API.",
                        "In Google Auth Platform → Branding, enter an app name and your email.",
                        "In Audience, choose External and add your Google address as a test user.",
                        "In Clients, click Create client and choose Desktop app.",
                        "Copy the Client ID and Client secret into the boxes below."
                    ])
                    .padding(.top, Space.s)
                }
                .font(.callout)
                HStack(spacing: Space.s) {
                    TextField("Client ID", text: $store.config.googleClientID).textFieldStyle(.roundedBorder)
                    SecureField("Client secret", text: $secret).textFieldStyle(.roundedBorder)
                }
                HStack(spacing: Space.s) {
                    Button(google.isConnected ? (google.needsReconnect ? "Reconnect to update access" : "Reconnect") : "Connect Google account") { connect() }
                        .buttonStyle(PillButtonStyle(prominent: !google.isConnected))
                        .disabled(google.busy || store.config.googleClientID.trimmed.isEmpty || secret.trimmed.isEmpty)
                    if google.isConnected {
                        Label(google.email ?? "Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ink).font(.callout)
                        Spacer()
                        Button("Disconnect") {
                            Task {
                                await google.disconnect()
                                await engine.refresh()
                            }
                        }
                        .buttonStyle(PillButtonStyle(tint: Theme.red))
                    }
                    Link("Open Google Cloud Console", destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
                        .font(.caption)
                }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .card(padding: Space.xl)
        .onAppear { secret = Keychain.get(.googleClientSecret) ?? "" }
        .onChange(of: secret) { _, v in Keychain.set(v.trimmed, for: .googleClientSecret) }
    }

    var statusText: String {
        if !(store.config.gmailEnabled || store.config.classroomEnabled) { return "Off" }
        if google.isConnected { return google.needsReconnect ? "Reconnect" : "Connected" }
        return "Not connected"
    }

    func connect() {
        Keychain.set(secret.trimmed, for: .googleClientSecret)
        message = "Finish signing in with your browser…"
        Task {
            do {
                try await google.connect()
                message = "Connected."
                await engine.refresh()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

// MARK: - Privacy

struct PrivacyCard: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading("Your data stays with you", symbol: "lock.shield")
            VStack(alignment: .leading, spacing: Space.s) {
                bullet(store.config.dataLocation == .iCloud ? "Kept on this Mac and your iCloud Drive" : "Kept on this Mac")
                bullet("Sign-ins in your Keychain")
                bullet("Only talks to AnimoSpace, Google and Calendar")
                bullet("Read-only: never posts or submits")
            }
            SettingsLink { Text("Privacy settings…") }
                .font(.callout)
        }
        .card()
    }

    func bullet(_ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink)
            Text(s).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

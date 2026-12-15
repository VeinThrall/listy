import SwiftUI
import AppKit
import EventKit

struct SettingsView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        TabView {
            CanvasSettings().tabItem { Label("Canvas", systemImage: "graduationcap") }
            GoogleSettings().tabItem { Label("Google", systemImage: "envelope") }
            AppleSettings().tabItem { Label("Apple Calendar", systemImage: "calendar") }
            StationSettings().tabItem { Label("Stations", systemImage: "tray.2") }
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 640, height: 640)
        .preferredColorScheme(store.config.appearance.scheme)
        .onDisappear { Task { await engine.refresh() } }
    }
}

/// Small grey help text under a setting. Used across Settings.
struct HelpText: View {
    let text: String
    /// Gold for warnings; grey otherwise.
    var tint: Color?
    init(_ text: String, tint: Color? = nil) {
        self.text = text
        self.tint = tint
    }
    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(tint ?? Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Canvas

struct CanvasSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @State private var token = ""
    @State private var feed = ""
    @State private var result: String?
    @State private var testing = false

    var body: some View {
        Form {
            Section {
                Toggle("Show AnimoSpace Canvas assignments, quizzes and events", isOn: $store.config.canvasEnabled)
            }
            Section("Connect with") {
                Picker("Method", selection: $store.config.canvasMode) {
                    Text("Calendar feed link (recommended)").tag(CanvasMode.icsFeed)
                    Text("Access token").tag(CanvasMode.apiToken)
                }
                .pickerStyle(.radioGroup)
                HelpText("Use the calendar feed link if your school doesn't let students create access tokens, as with DLSU's AnimoSpace. If your school does allow tokens, a token also shows what you've already submitted.")
            }
            if store.config.canvasMode == .icsFeed {
                Section("Calendar feed link") {
                    SecureField("Calendar feed link", text: $feed)
                    HelpText("In Canvas: Calendar → Calendar Feed (bottom right of the calendar) → copy the link. It looks like https://your-school.instructure.com/feeds/calendars/user_….ics. It's stored in your Mac's Keychain.")
                    if let warning = feedWarning {
                        HelpText(warning, tint: Theme.gold)
                    }
                    if let u = URL(string: store.config.canvasBaseURL.trimmed + "/calendar") {
                        Link("Open Canvas calendar", destination: u)
                    }
                    HelpText("The feed has every due date and course event, but not what you've submitted. Tick tasks off yourself as you finish them.")
                    testRow
                }
            } else {
                Section("Access token") {
                    TextField("Canvas address", text: $store.config.canvasBaseURL)
                    SecureField("Access token", text: $token)
                    HelpText("In Canvas: Account → Settings → Approved Integrations → + New Access Token. Name it “Animo Deadlines”, generate it, and paste it here. It can only read what you can see, and it's stored in your Mac's Keychain.")
                    if let u = URL(string: store.config.canvasBaseURL.trimmed + "/profile/settings") {
                        Link("Open Canvas account settings", destination: u)
                    }
                    testRow
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            token = Keychain.get(.canvasToken) ?? ""
            feed = Keychain.get(.canvasFeedURL) ?? ""
        }
        .onChange(of: token) { _, v in Keychain.set(v.trimmed, for: .canvasToken) }
        .onChange(of: feed) { _, v in Keychain.set(v.trimmed, for: .canvasFeedURL) }
    }

    var testRow: some View {
        HStack {
            Button(testing ? "Testing…" : "Test connection") {
                testing = true
                Task {
                    result = await engine.testCanvas()
                    testing = false
                }
            }
            .disabled(testing)
            if let result { Text(result).font(.caption).lineLimit(3) }
        }
    }

    /// A gentle check that the pasted text is a Canvas calendar feed, not the calendar page itself.
    var feedWarning: String? {
        let f = feed.trimmed.lowercased()
        guard !f.isEmpty else { return nil }
        if !(f.hasPrefix("https://") || f.hasPrefix("webcal://")) { return "The link should start with https:// or webcal://." }
        if !f.contains("/feeds/calendars/") && !f.hasSuffix(".ics") {
            return "This doesn't look like a calendar feed link. Use the Calendar Feed link, not the address of the calendar page."
        }
        return nil
    }
}

// MARK: - Google

struct GoogleSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var google: GoogleAuth
    @State private var secret = ""
    @State private var icsURL = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("Your Google OAuth client") {
                TextField("Client ID", text: $store.config.googleClientID)
                SecureField("Client secret", text: $secret)
                Link("Open Google Cloud Console", destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
                HelpText("Create a Google Cloud project, turn on the Gmail, Google Classroom and Google Calendar APIs (whichever you use), set up the consent screen with yourself as a test user, then create an OAuth client of type “Desktop app”. The README walks through each step.")
            }

            Section("What to use") {
                Toggle("Gmail deadlines (read-only)", isOn: $store.config.gmailEnabled)
                if store.config.gmailEnabled {
                    TextField("Gmail search", text: $store.config.gmailQuery, axis: .vertical)
                        .lineLimit(2...4)
                    HelpText("Uses Gmail search syntax. Dates are found in matching emails; emails are only read, never changed.")
                }
                Toggle("Google Classroom classwork (read-only)", isOn: $store.config.classroomEnabled)
                if store.config.classroomEnabled {
                    HelpText("Shows classwork with due dates from your active classes, and marks what you've turned in. Needs the Google Classroom API turned on in your Cloud project.")
                }
                Toggle("Google Calendar", isOn: $store.config.googleCalendarEnabled)
                if store.config.googleCalendarEnabled && !store.config.googleICSFallback {
                    Toggle("Two-way sync: let this app create, edit and delete events", isOn: $store.config.googleWriteEnabled)
                }
            }

            Section("Account") {
                HStack {
                    if google.isConnected {
                        Label(google.email ?? "Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
                    } else {
                        Text("Not connected").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if google.isConnected {
                        Button("Disconnect") {
                            Task {
                                await google.disconnect()
                                await engine.refresh()
                            }
                        }
                    }
                    Button(connectLabel) { connect() }
                        .disabled(google.busy)
                }
                if google.needsReconnect {
                    HelpText("Your choices above need different Google permissions. Reconnect to apply them.", tint: Theme.gold)
                }
                if let message { Text(message).font(.caption) }
            }

            if google.isConnected && store.config.googleCalendarEnabled && !store.config.googleICSFallback {
                Section("Calendars to show") {
                    if engine.googleCalendars.isEmpty {
                        Button("Load my calendars") { Task { await engine.loadGoogleCalendars() } }
                    }
                    ForEach(engine.googleCalendars) { c in
                        Toggle(c.name, isOn: calendarBinding(c.id))
                    }
                    HelpText("If none are ticked, your main calendar is shown.")
                }
                if store.config.googleWriteEnabled && google.canWrite {
                    Section("Copy Canvas deadlines into Google Calendar") {
                        Picker("Copy into", selection: $store.config.googleMirrorCalendarID) {
                            Text("Don't copy").tag(String?.none)
                            ForEach(engine.googleCalendars.filter { $0.isWritable }) { c in
                                Text(c.name).tag(Optional(c.id))
                            }
                        }
                        HelpText("Tip: first make a separate calendar such as “Animo Deadlines” in Google Calendar and pick it here. Only events this app created (tagged in the event) are ever updated or removed.")
                    }
                }
            }

            Section("If your school blocks this app") {
                Toggle("Read Google Calendar from its secret iCal address instead", isOn: $store.config.googleICSFallback)
                if store.config.googleICSFallback {
                    SecureField("Secret address in iCal format", text: $icsURL)
                    HelpText("Google Calendar on the web → Settings → pick your calendar → Integrate calendar → Secret address in iCal format. This is read-only and doesn't expand repeating events. Gmail still needs the OAuth client.")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            secret = Keychain.get(.googleClientSecret) ?? ""
            icsURL = Keychain.get(.googleICSURL) ?? ""
            if google.isConnected && engine.googleCalendars.isEmpty {
                Task { await engine.loadGoogleCalendars() }
            }
        }
        .onChange(of: secret) { _, v in Keychain.set(v.trimmed, for: .googleClientSecret) }
        .onChange(of: icsURL) { _, v in Keychain.set(v.trimmed, for: .googleICSURL) }
    }

    var connectLabel: String {
        if !google.isConnected { return "Connect Google account" }
        return google.needsReconnect ? "Reconnect to update access" : "Reconnect"
    }

    func connect() {
        Keychain.set(secret.trimmed, for: .googleClientSecret)
        message = "Finish signing in with your browser…"
        Task {
            do {
                try await google.connect()
                message = "Connected."
                await engine.loadGoogleCalendars()
                await engine.refresh()
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func calendarBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { store.config.googleCalendarIDs.contains(id) },
            set: { on in
                if on {
                    if !store.config.googleCalendarIDs.contains(id) { store.config.googleCalendarIDs.append(id) }
                } else {
                    store.config.googleCalendarIDs.removeAll { $0 == id }
                }
            }
        )
    }
}

// MARK: - Apple Calendar

struct AppleSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var engine: SyncEngine

    var body: some View {
        Form {
            Section {
                Toggle("Show Apple Calendar events", isOn: $store.config.appleEnabled)
                HelpText("Includes every account in the macOS Calendar app: iCloud, Exchange, subscribed calendars, and Google if you added it there.")
            }
            Section("Access") {
                HStack {
                    Text(statusText)
                    Spacer()
                    if !apple.hasAccess && apple.status != .denied && apple.status != .restricted {
                        Button("Allow Calendar access") {
                            Task {
                                await apple.requestAccess()
                                await engine.refresh()
                            }
                        }
                    }
                    if apple.status == .denied {
                        Button("Open Privacy & Security") { AppleCalendarService.openPrivacySettings() }
                    }
                }
            }
            if apple.hasAccess {
                Section("Calendars to show") {
                    ForEach(apple.calendars(), id: \.calendarIdentifier) { c in
                        Toggle(isOn: binding(c.calendarIdentifier)) {
                            HStack {
                                Circle().fill(Color(nsColor: c.color ?? .gray)).frame(width: 10, height: 10)
                                Text(c.title)
                                Text((c.source as EKSource?)?.title ?? "").foregroundStyle(.secondary)
                            }
                        }
                    }
                    HelpText("If none are ticked, all calendars are shown.")
                }
                Section("Two-way sync") {
                    Toggle("Let this app create, edit and delete events", isOn: $store.config.appleWriteEnabled)
                    if store.config.appleWriteEnabled {
                        Picker("Copy Canvas deadlines into", selection: $store.config.appleMirrorCalendarID) {
                            Text("Don't copy").tag(String?.none)
                            ForEach(apple.calendars().filter { $0.allowsContentModifications }, id: \.calendarIdentifier) { c in
                                Text(c.title).tag(Optional(c.calendarIdentifier))
                            }
                        }
                        HelpText("Pick a calendar you made for this, such as “Animo Deadlines”. Only events this app created are ever updated or removed.")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    var statusText: String {
        switch apple.status {
        case .fullAccess: return "Access allowed"
        case .denied: return "Access denied. Turn it on in System Settings."
        case .restricted: return "Access is restricted on this Mac."
        case .writeOnly: return "Only write access was given. Full access is needed to read events."
        default: return "Not asked yet"
        }
    }

    func binding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { store.config.appleCalendarIDs.contains(id) },
            set: { on in
                if on {
                    if !store.config.appleCalendarIDs.contains(id) { store.config.appleCalendarIDs.append(id) }
                } else {
                    store.config.appleCalendarIDs.removeAll { $0 == id }
                }
            }
        )
    }
}

// MARK: - General

struct GeneralSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var cook: CookTimer

    var body: some View {
        Form {
            Section("Appearance") {
                AppearancePicker()
                HelpText("Black puts true black behind everything for a high-contrast, extra-dark look.")
            }
            Section("Dashboard background") {
                BackgroundPicker()
                HelpText("Calendar cards turn slightly see-through over a background so your deadlines stay easy to read.")
            }
            Section("Task overview") {
                Picker("Show", selection: $store.config.overviewRange) {
                    ForEach(OverviewRange.allCases) { r in Text(r.title).tag(r) }
                }
                if store.config.overviewRange == .term {
                    DatePicker("Term starts", selection: termStart, displayedComponents: .date)
                    DatePicker("Term ends", selection: termEnd, in: termEndRange, displayedComponents: .date)
                }
                HelpText("Counts completed, pending and missing tasks for this range. You chose it in the setup quiz; you can also switch it on the dashboard.")
            }
            Group {
            Section("Reports") {
                Picker("Weekly shift report", selection: $store.config.reportDay) {
                    ForEach(ReportDay.allCases) { d in Text(d.title).tag(d) }
                }
                HelpText(store.config.reportDay.blurb)
                Toggle("Daily report", isOn: $store.config.dailyReport)
                if store.config.dailyReport {
                    DatePicker("Arrives at", selection: minuteBinding(\.dailyReportMinute), displayedComponents: .hourAndMinute)
                }
                HelpText("Both arrive as notifications. Click one to open the Report tab.")
            }
            Section("Exam heads-up") {
                Picker("Remind me to start reviewing", selection: $store.config.examHeadsUpDays) {
                    Text("Off").tag(0)
                    Text("1 day before").tag(1)
                    Text("2 days before").tag(2)
                    Text("3 days before").tag(3)
                    Text("5 days before").tag(5)
                    Text("1 week before").tag(7)
                }
                if store.config.examHeadsUpDays > 0 {
                    DatePicker("At", selection: minuteBinding(\.examHeadsUpMinute), displayedComponents: .hourAndMinute)
                }
                HelpText("For anything in a station named Exam, or with exam, midterm or finals in its title. The ticket also shows when to start reviewing.")
            }
            Section("Focus timer") {
                Stepper("Get cooking starts at \(store.config.cookMinutes) minutes", value: $store.config.cookMinutes, in: 5...240, step: 5)
                HelpText("You can still change the length on the timer page each time.")
            }
            Section("Sound") {
                Toggle("Sound effects", isOn: $store.config.soundEffects)
                HelpText("A bell when you serve a ticket, a click when you fire one, and a pop when you undo. Uses your Mac's alert sounds and volume.")
            }
            }
            Section("Display") {
                Picker("Time zone", selection: $store.config.timeZoneID) {
                    ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
                }
                Stepper("Look ahead \(store.config.daysAhead) days", value: $store.config.daysAhead, in: 7...120, step: 7)
                Stepper("Keep the past \(store.config.daysBack) days", value: $store.config.daysBack, in: 0...60, step: 7)
            }
            Section("Sync") {
                Stepper("Refresh every \(store.config.refreshMinutes) minutes", value: $store.config.refreshMinutes, in: 5...240, step: 5)
                Stepper("Read up to \(store.config.gmailMax) matching emails", value: $store.config.gmailMax, in: 10...100, step: 10)
            }
            BackgroundSettingsSection()
            Section("Setup") {
                Button("Take the setup quiz again") { store.config.onboardingDone = false }
                HelpText("Opens the first-launch questions in the main window. Your current settings are kept until you change them there.")
            }
            Section("Privacy") {
                HelpText("Animo Deadlines talks directly to AnimoSpace, Google (Gmail, Classroom, Calendar) and your Mac's Calendar. Tokens and secrets are kept in your Keychain, and nothing is sent anywhere else. Email text and event notes are only scanned for dates and shown as plain text.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: store.config.refreshMinutes) { _, _ in engine.scheduleTimer() }
        .onChange(of: store.config.cookMinutes) { _, m in if cook.isIdle { cook.setLength(m) } }
        .environment(\.timeZone, store.timeZone)
    }

    var termStart: Binding<Date> {
        Binding(get: { store.config.termStart ?? Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date() },
                set: { store.config.termStart = $0 })
    }

    var termEndRange: PartialRangeFrom<Date> {
        let start: Date = store.config.termStart ?? Date.distantPast
        return start...
    }

    var termEnd: Binding<Date> {
        Binding(get: { store.config.termEnd ?? Calendar.current.date(byAdding: .day, value: 75, to: Date()) ?? Date() },
                set: { store.config.termEnd = $0 })
    }
}

extension GeneralSettings {
    /// Edits a "minutes after midnight" setting with a time picker, in your chosen time zone.
    func minuteBinding(_ key: WritableKeyPath<Config, Int>) -> Binding<Date> {
        Binding(
            get: {
                let cal = store.calendar
                let minute = store.config[keyPath: key]
                return cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let cal = store.calendar
                store.config[keyPath: key] = cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d)
            }
        )
    }
}

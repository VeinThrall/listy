import SwiftUI
import AppKit
import EventKit

struct SettingsView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @AppStorage("settingsTab") private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            NotificationSettings().tabItem { Label("Notifications", systemImage: "bell.badge") }.tag("notifications")
            StationSettings().tabItem { Label("Stations", systemImage: "tray.2") }.tag("stations")
            ConnectionsView(compact: true).tabItem { Label("Accounts", systemImage: "link") }.tag("accounts")
            PrivacySettings().tabItem { Label("Privacy", systemImage: "lock.shield") }.tag("privacy")
            AdvancedSettings().tabItem { Label("Advanced", systemImage: "slider.horizontal.3") }.tag("advanced")
        }
        .frame(width: 720, height: 680)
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
            Section("Background") {
                BackgroundPicker()
                HelpText("Cards turn slightly see-through over a background so your deadlines stay easy to read.")
            }
            Section("Task overview") {
                Picker("Count tasks for", selection: $store.config.overviewRange) {
                    ForEach(OverviewRange.allCases) { r in Text(r.title).tag(r) }
                }
                if store.config.overviewRange == .term {
                    DatePicker("Term starts", selection: termStart, displayedComponents: .date)
                    DatePicker("Term ends", selection: termEnd, in: termEndRange, displayedComponents: .date)
                }
            }
            Section("Focus timer and sound") {
                Stepper("Get cooking starts at \(store.config.cookMinutes) minutes", value: $store.config.cookMinutes, in: 5...240, step: 5)
                Toggle("Sound effects", isOn: $store.config.soundEffects)
                HelpText("A bell when you serve a ticket, a click when you fire one, and a pop when you undo. Uses your Mac's alert sounds and volume.")
            }
            Section("Sticky notes") {
                Toggle("Show sticky notes on the desktop", isOn: $store.config.notesOnDesktop)
                HelpText("Design them on the Sticky Notes page in the main window.")
            }
            BackgroundSettingsSection()
        }
        .formStyle(.grouped)
        .onChange(of: store.config.cookMinutes) { _, m in if cook.isIdle { cook.setLength(m) } }
        .environment(\.timeZone, store.timeZone)
    }

    var termEndRange: PartialRangeFrom<Date> {
        let start: Date = store.config.termStart ?? Date.distantPast
        return start...
    }

    var termStart: Binding<Date> {
        Binding(get: { store.config.termStart ?? Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date() },
                set: { store.config.termStart = $0 })
    }

    var termEnd: Binding<Date> {
        Binding(get: { store.config.termEnd ?? Calendar.current.date(byAdding: .day, value: 75, to: Date()) ?? Date() },
                set: { store.config.termEnd = $0 })
    }
}

// MARK: - Notifications

struct NotificationSettings: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Form {
            Section("Reports") {
                Picker("Weekly shift report", selection: $store.config.reportDay) {
                    ForEach(ReportDay.allCases) { d in Text(d.title).tag(d) }
                }
                HelpText(store.config.reportDay.blurb)
                Toggle("Daily report", isOn: $store.config.dailyReport)
                if store.config.dailyReport {
                    DatePicker("Arrives at", selection: minuteBinding(\.dailyReportMinute), displayedComponents: .hourAndMinute)
                }
                HelpText("Both arrive as notifications. Click one to open the Report page.")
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
                HelpText("For quizzes and exams. The ticket and its Exam Prep page show when to start reviewing.")
            }
            Section("Deadline reminders") {
                Picker("Remind me", selection: $store.config.reminderLead) {
                    ForEach(ReminderLead.allCases) { r in Text(r.label).tag(r) }
                }
            }
        }
        .formStyle(.grouped)
        .environment(\.timeZone, store.timeZone)
    }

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

// MARK: - Privacy and storage

struct PrivacySettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var library: LibraryStore
    @State private var problem: String?
    @State private var confirmDelete = false
    @State private var deleteDownloads = false

    var body: some View {
        Form {
            Section("Where your data is kept") {
                Picker("Keep my tasks, ticks and notes in", selection: locationBinding) {
                    ForEach(DataLocation.allCases) { l in
                        Text(l.title).tag(l)
                    }
                }
                .pickerStyle(.radioGroup)
                HelpText(store.config.dataLocation.blurb)
                if !Storage.iCloudAvailable {
                    HelpText("iCloud Drive isn't turned on for this Mac. Turn it on in System Settings → your name → iCloud.", tint: Theme.gold)
                }
                if let problem { HelpText(problem, tint: Theme.red) }
                LabeledContent("Data folder") {
                    Button("Show in Finder") { Storage.reveal(Storage.folder) }
                }
                LabeledContent("Exam Prep downloads") {
                    Button("Show in Finder") { Storage.reveal(Storage.prepFolder) }
                }
            }
            Section("What leaves this Mac") {
                VStack(alignment: .leading, spacing: Space.s) {
                    bullet("Nothing is uploaded to GitHub, to the app's makers, or to any server of ours. There isn't one.")
                    bullet("The app only talks to AnimoSpace, Google (if you connect it) and your Mac's Calendar, to read your own things.")
                    bullet("Sign-ins and keys live in this Mac's Keychain. AnimoSpace announcements and files are kept in memory, except Exam Prep files you choose to download.")
                    bullet("If you pick iCloud Drive, your task files sync through your own Apple account, like any file in iCloud Drive.")
                }
                .padding(.vertical, Space.xs)
            }
            Section("Start fresh") {
                Toggle("Also delete Exam Prep downloads", isOn: $deleteDownloads)
                Button("Delete all my data from this Mac…", role: .destructive) { confirmDelete = true }
                HelpText("Removes your tasks, ticks, steps, sticky notes and every sign-in and key the app saved. Your AnimoSpace, Google and Calendar accounts aren't touched.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete all your Animo Deadlines data from this Mac?", isPresented: $confirmDelete) {
            Button("Delete everything", role: .destructive) { deleteEverything() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone. Your school, Google and Calendar accounts stay as they are.")
        }
    }

    func bullet(_ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.green)
            Text(s).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    var locationBinding: Binding<DataLocation> {
        Binding(
            get: { store.config.dataLocation },
            set: { new in
                let old = store.config.dataLocation
                guard new != old else { return }
                if new == .iCloud && !Storage.iCloudAvailable {
                    problem = "Turn on iCloud Drive first."
                    return
                }
                do {
                    try Storage.move(from: old, to: new)
                    store.config.dataLocation = new
                    problem = nil
                    completions.reload()
                    notes.reload()
                    engine.reloadManual()
                } catch {
                    problem = "Couldn't move your data: \(error.localizedDescription)"
                }
            }
        )
    }

    func deleteEverything() {
        Storage.deleteAllData(includingPrep: deleteDownloads)
        for key in [SecretKey.canvasToken, .canvasFeedURL, .googleClientSecret, .googleRefreshToken, .googleICSURL, .canvasSession] {
            Keychain.set(nil, for: key)
        }
        Task {
            await session.signOut()
            library.clear()
        }
        completions.reload()
        notes.notes = StickyNote.starters
        engine.reloadManual()
    }
}

// MARK: - Advanced

struct AdvancedSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @State private var showGoogle = false

    var body: some View {
        Form {
            Section("Time and range") {
                Picker("Time zone", selection: $store.config.timeZoneID) {
                    ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
                }
                Stepper("Look ahead \(store.config.daysAhead) days", value: $store.config.daysAhead, in: 7...120, step: 7)
                Stepper("Keep the past \(store.config.daysBack) days", value: $store.config.daysBack, in: 0...60, step: 7)
            }
            Section("Sync") {
                Stepper("Refresh every \(store.config.refreshMinutes) minutes", value: $store.config.refreshMinutes, in: 5...240, step: 5)
                Stepper("Read up to \(store.config.gmailMax) matching emails", value: $store.config.gmailMax, in: 10...100, step: 10)
                TextField("Gmail search", text: $store.config.gmailQuery, axis: .vertical)
                    .lineLimit(2...4)
            }
            Section("Google Calendar, directly") {
                HelpText("Most people don't need this: add your Google account in System Settings → Internet Accounts and it shows up through Calendars. Use this only to read Google Calendar without adding the account to your Mac, or to copy AnimoSpace deadlines into a Google calendar.")
                Button("Google Calendar options…") { showGoogle = true }
            }
            Section("Setup") {
                Button("Take the setup quiz again") { store.config.onboardingDone = false }
                HelpText("Opens the first-launch questions in the main window. Your current settings stay until you change them there.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: store.config.refreshMinutes) { _, _ in engine.scheduleTimer() }
        .sheet(isPresented: $showGoogle) {
            VStack(spacing: 0) {
                GoogleSettings()
                Divider()
                HStack {
                    Spacer()
                    Button("Done") { showGoogle = false }.keyboardShortcut(.defaultAction)
                }
                .padding(Space.l)
            }
            .frame(width: 620, height: 620)
        }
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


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
            StationSettings().tabItem { Label("Stations", systemImage: "tag") }.tag("stations")
            ConnectionsView(compact: true).tabItem { Label("Accounts", systemImage: "person.crop.circle") }.tag("accounts")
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
            Section("School colors") {
                SchoolPicker()
            }
            Section("Appearance") {
                AppearancePicker()
            }
            Section("Background") {
                BackgroundPicker()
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
            Section("Focus timer") {
                Stepper("Starts at \(store.config.cookMinutes) minutes", value: $store.config.cookMinutes, in: 5...240, step: 5)
            }
            Section("Sounds") {
                Toggle("Play sounds", isOn: $store.config.soundEffects)
                if store.config.soundEffects {
                    HStack(spacing: Space.s) {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $store.config.soundVolume, in: 0.1...1, onEditingChanged: { editing in
                            if !editing { Sounds.play(.serve) }
                        })
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                    }
                    Menu("Try a sound") {
                        ForEach(SoundEffect.allCases, id: \.self) { e in
                            Button(e.label) { Sounds.play(e) }
                        }
                    }
                    .fixedSize()
                }
            }
            Section("Sticky notes") {
                Toggle("Show on the desktop", isOn: $store.config.notesOnDesktop)
            }
            Group {
                Section("Courses") {
                    CourseToggles()
                    Text("Unticked courses are hidden everywhere: the rail, Today, widgets and reminders.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Tasks page") {
                    Picker("Show tasks as", selection: $store.config.tasksView) {
                        ForEach(TasksView.allCases) { v in Text(v.title).tag(v) }
                    }
                }
            }
            Section("Your desktop") {
                Picker("On your desktop", selection: $store.config.deskChoice) {
                    ForEach(DeskChoice.allCases) { c in Text(c.title).tag(c) }
                }
                Picker("School tasks as notes", selection: $store.config.deskNoteCount) {
                    Text("Next 4").tag(4)
                    Text("Next 8").tag(8)
                    Text("Next 12").tag(12)
                    Text("All of them").tag(0)
                }
                Toggle("Done on the rail puts the ticket on the spike (instead of burning it)", isOn: $store.config.deskDoneSpike)
                Toggle("Receipt printer on your desktop", isOn: $store.config.deskPrinter)
                Text("Your tasks sit on your Mac's desktop, behind your windows. Click a note or ticket to write on it, drag a note (or the rail's steel bar) to move it, right-click for more. Done crumples a sticky note onto the spike; a ticket on the rail burns. The receipt printer prints what you did today (type it in; tasks you finish print by themselves). Press PRINT for the totals, pull the paper to rip it off, and drop it on the spike.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                HelpText("Both arrive as notifications.")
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
                HelpText("For quizzes and exams.")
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
    @EnvironmentObject var gate: AccessGate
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
            Section("Signed in") {
                AccessCard(gate: gate)
            }
            Section("Where your data is kept") {
                Picker("Keep my tasks, ticks and notes in", selection: locationBinding) {
                    ForEach(DataLocation.allCases) { l in
                        Text(l.title).tag(l)
                    }
                }
                .pickerStyle(.radioGroup)
                HelpText(store.config.dataLocation.blurb)
                if !Storage.iCloudAvailable {
                    HelpText("Turn on iCloud Drive in System Settings first.", tint: Theme.gold)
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
                    bullet("The beta also downloads one small signed update notice from this app's GitHub releases about every six hours. It sends nothing about you or your tasks.")
                    bullet("Sign-ins and keys live in this Mac's Keychain. AnimoSpace announcements and files are kept in memory, except Exam Prep files you choose to download.")
                    bullet("If you pick iCloud Drive, your task files sync through your own Apple account, like any file in iCloud Drive.")
                }
                .padding(.vertical, Space.xs)
            }
            Section("Start fresh") {
                Toggle("Also delete Exam Prep downloads", isOn: $deleteDownloads)
                Button("Delete all my data from this Mac…", role: .destructive) { confirmDelete = true }
                HelpText("Removes everything Listy saved on this Mac. Your accounts aren't touched.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete all your Listy data from this Mac?", isPresented: $confirmDelete) {
            Button("Delete everything", role: .destructive) { deleteEverything() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone. Your school, Google and Calendar accounts stay as they are.")
        }
    }

    func bullet(_ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink)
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
                HelpText("Not needed if your Google account is in System Settings → Internet Accounts.")
                Button("Google Calendar options…") { showGoogle = true }
            }
            Section("Setup") {
                Button("Show the setup again") { store.config.onboardingDone = false }
                HelpText("Your settings stay until you change them.")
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
                    HelpText("Gmail search syntax. Emails are only read.")
                }
                Toggle("Google Classroom classwork (read-only)", isOn: $store.config.classroomEnabled)
                if store.config.classroomEnabled {
                    HelpText("Classwork from your active classes, with what you've turned in.")
                }
                Toggle("Google Calendar", isOn: $store.config.googleCalendarEnabled)
                if store.config.googleCalendarEnabled && !store.config.googleICSFallback {
                    Toggle("Two-way sync: let this app create, edit and delete events", isOn: $store.config.googleWriteEnabled)
                }
            }

            Section("Account") {
                HStack {
                    if google.isConnected {
                        Label(google.email ?? "Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ink)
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
                    HelpText("None ticked shows your main calendar.")
                }
                if store.config.googleWriteEnabled && google.canWrite {
                    Section("Copy Canvas deadlines into Google Calendar") {
                        Picker("Copy into", selection: $store.config.googleMirrorCalendarID) {
                            Text("Don't copy").tag(String?.none)
                            ForEach(engine.googleCalendars.filter { $0.isWritable }) { c in
                                Text(c.name).tag(Optional(c.id))
                            }
                        }
                        HelpText("Tip: first make a separate calendar such as “Listy” in Google Calendar and pick it here. Only events this app created (tagged in the event) are ever updated or removed.")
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


/// Your school's colors: shown as swatches, picked with one click.
struct SchoolPicker: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: Space.m) {
            ForEach(SchoolTheme.allCases) { t in
                let on = store.config.school == t
                Button {
                    store.config.school = t
                    Sounds.play(.tap)
                } label: {
                    HStack(spacing: Space.m) {
                        HStack(spacing: -7) {
                            ForEach(t.swatches, id: \.self) { hex in
                                Circle().fill(Color(hex: hex)).frame(width: 22, height: 22)
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5))
                            }
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.title).font(.system(size: 13, weight: .semibold))
                            Text(t.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16))
                            .foregroundStyle(on ? Color(hex: t.swatches[0]) : Color.secondary.opacity(0.5))
                    }
                    .padding(Space.m)
                    .frame(maxWidth: .infinity)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                        .strokeBorder(on ? Color(hex: t.swatches[0]) : Color.clear, lineWidth: 1.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title + " colors")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

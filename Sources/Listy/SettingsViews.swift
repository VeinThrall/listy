import SwiftUI
import AppKit
import EventKit

struct SettingsView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @AppStorage("settingsTab") private var tab = "general"

    static let tabs = ["general", "desktop", "notifications", "stations", "privacy", "advanced"]

    /// The tab you had open last time, if there still is one.
    private var shown: Binding<String> {
        Binding(get: { Self.tabs.contains(tab) ? tab : Self.tabs[0] }, set: { tab = $0 })
    }

    var body: some View {
        TabView(selection: shown) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            DesktopSettings().tabItem { Label("Desktop", systemImage: "menubar.dock.rectangle") }.tag("desktop")
            NotificationSettings().tabItem { Label("Reminders", systemImage: "bell.badge") }.tag("notifications")
            StationSettings().tabItem { Label("Stations", systemImage: "tag") }.tag("stations")
            PrivacySettings().tabItem { Label("Privacy", systemImage: "lock.shield") }.tag("privacy")
            AdvancedSettings().tabItem { Label("Advanced", systemImage: "slider.horizontal.3") }.tag("advanced")
        }
        .frame(width: 640, height: 600)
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

    var body: some View {
        Form {
            Section("Colors") {
                SchoolPicker()
                AppearancePicker()
            }
            Section("Background") {
                BackgroundPicker()
            }
            Section("Sounds") {
                Toggle("Play sounds", isOn: $store.config.soundEffects)
                if store.config.soundEffects {
                    HStack(spacing: Space.s) {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $store.config.soundVolume, in: 0.1...1, onEditingChanged: { editing in
                            if !editing { Sounds.play(.serve) }
                        })
                        .accessibilityLabel("Volume")
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                    }
                }
            }
            BackgroundSettingsSection()
        }
        .formStyle(.grouped)
    }
}

// MARK: - Desktop

/// What sits on your Mac's desktop, behind your windows.
struct DesktopSettings: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Form {
            Section("Your tasks") {
                HStack(spacing: Space.s) {
                    ForEach(DeskChoice.allCases) { c in choice(c) }
                }
                if store.config.deskChoice == .notes {
                    Picker("School tasks shown", selection: $store.config.deskNoteCount) {
                        Text("Next 4").tag(4)
                        Text("Next 8").tag(8)
                        Text("Next 12").tag(12)
                        Text("All").tag(0)
                    }
                }
                if store.config.deskChoice == .rail || store.config.deskChoice == .both {
                    Picker("A done ticket", selection: $store.config.deskDoneSpike) {
                        Text("Burns").tag(false)
                        Text("Goes on the spike").tag(true)
                    }
                }
            }
            Section("Also there") {
                Toggle(isOn: $store.config.deskPrinter) {
                    Label("Receipt printer", systemImage: "printer")
                }
                Toggle(isOn: $store.config.notesOnDesktop) {
                    Label("My sticky notes", systemImage: "note.text")
                }
            }
        }
        .formStyle(.grouped)
    }

    /// One way your tasks can look there, as a card with its picture.
    func choice(_ c: DeskChoice) -> some View {
        let on = store.config.deskChoice == c
        return Button {
            store.config.deskChoice = c
            Sounds.play(.toggleOn)
        } label: {
            VStack(spacing: Space.s) {
                Image(systemName: c.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .frame(height: 26)
                Text(c.title).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
            }
            .foregroundStyle(on ? Theme.ink : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.m)
            .background(on ? Theme.accentSoft : Theme.fill, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(on ? Theme.accent : Color.clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(c.detail)
        .accessibilityLabel(c.title + ". " + c.detail)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Notifications

struct NotificationSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @State private var notAllowed = false

    var body: some View {
        Form {
            Section("Deadlines") {
                Picker("Remind me", selection: $store.config.reminderLead) {
                    ForEach(ReminderLead.allCases) { r in Text(r.label).tag(r) }
                }
                if notAllowed {
                    HelpText("Notifications are off for Listy. Turn them on in System Settings → Notifications.", tint: Theme.gold)
                }
            }
            Section("Quizzes and exams") {
                Picker("Start reviewing", selection: $store.config.examHeadsUpDays) {
                    Text("Off").tag(0)
                    Text("1 day before").tag(1)
                    Text("2 days before").tag(2)
                    Text("3 days before").tag(3)
                    Text("5 days before").tag(5)
                    Text("1 week before").tag(7)
                }
                if store.config.examHeadsUpDays > 0 {
                    DatePicker("At", selection: minuteBinding(\.examHeadsUpMinute), displayedComponents: .hourAndMinute)
                    Toggle("Download my review files that day", isOn: $store.config.autoPrep)
                }
            }
            Section("Reports") {
                Toggle("Daily", isOn: $store.config.dailyReport)
                if store.config.dailyReport {
                    DatePicker("At", selection: minuteBinding(\.dailyReportMinute), displayedComponents: .hourAndMinute)
                }
                Picker("Weekly", selection: $store.config.reportDay) {
                    ForEach(ReportDay.allCases) { d in Text(d.title).tag(d) }
                }
                .help(store.config.reportDay.blurb)
            }
        }
        .formStyle(.grouped)
        .environment(\.timeZone, store.timeZone)
        .onChange(of: store.config.reminderLead) { _, lead in
            Task {
                if lead != .off {
                    let ok = await Reminders.requestPermission()
                    notAllowed = !ok
                }
                engine.publish()
            }
        }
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
            Section("Your data") {
                Picker("Keep my tasks and notes in", selection: locationBinding) {
                    ForEach(DataLocation.allCases) { l in
                        Text(l.title).tag(l)
                    }
                }
                .help(store.config.dataLocation.blurb)
                if !Storage.iCloudAvailable {
                    HelpText("Turn on iCloud Drive in System Settings first.", tint: Theme.gold)
                }
                if let problem { HelpText(problem, tint: Theme.red) }
                LabeledContent("Files") {
                    HStack(spacing: Space.s) {
                        IconButton(symbol: "folder", name: "Show my data in Finder", size: 28) { Storage.reveal(Storage.folder) }
                        IconButton(symbol: "graduationcap", name: "Show my Exam Prep downloads in Finder", size: 28) { Storage.reveal(Storage.prepFolder) }
                    }
                }
            }
            Section("What leaves this Mac") {
                VStack(alignment: .leading, spacing: Space.s) {
                    bullet("Nothing about you is uploaded. Listy has no server.")
                    bullet("It reads AnimoSpace, your Mac's Calendar, and Google if you connect it.")
                    bullet("It downloads a small update notice from GitHub about every six hours.")
                    bullet("Your sign-ins stay in this Mac's Keychain.")
                }
                .padding(.vertical, Space.xs)
            }
            Section("Start fresh") {
                Toggle("Exam Prep downloads too", isOn: $deleteDownloads)
                Button("Delete all my data from this Mac…", role: .destructive) { confirmDelete = true }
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
            Section("Time") {
                Picker("Time zone", selection: $store.config.timeZoneID) {
                    ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
                }
                Stepper("Look ahead \(store.config.daysAhead) days", value: $store.config.daysAhead, in: 7...120, step: 7)
                Stepper("Keep the past \(store.config.daysBack) days", value: $store.config.daysBack, in: 0...60, step: 7)
                DatePicker("Term starts", selection: termStart, displayedComponents: .date)
                DatePicker("Term ends", selection: termEnd, in: termEndRange, displayedComponents: .date)
            }
            Section("Sync") {
                Stepper("Refresh every \(store.config.refreshMinutes) minutes", value: $store.config.refreshMinutes, in: 5...240, step: 5)
                if store.config.gmailEnabled {
                    Stepper("Read up to \(store.config.gmailMax) matching emails", value: $store.config.gmailMax, in: 10...100, step: 10)
                    TextField("Gmail search", text: $store.config.gmailQuery, axis: .vertical)
                        .lineLimit(2...4)
                }
                LabeledContent("Google Calendar, directly") {
                    Button("Options…") { showGoogle = true }
                        .help("Not needed if your Google account is in System Settings → Internet Accounts")
                }
            }
            Section {
                Button("Show the setup again") { store.config.onboardingDone = false }
            }
        }
        .formStyle(.grouped)
        .environment(\.timeZone, store.timeZone)
        .onChange(of: store.config.refreshMinutes) { _, _ in engine.scheduleTimer() }
        .sheet(isPresented: $showGoogle) {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    IconButton(symbol: "xmark", name: "Close", size: 28) { showGoogle = false }
                        .keyboardShortcut(.cancelAction)
                }
                .padding([.top, .horizontal], Space.m)
                GoogleSettings()
            }
            .frame(width: 620, height: 620)
        }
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
        .task {
            await SignIns.shared.open()
            secret = Keychain.get(.googleClientSecret) ?? ""
            icsURL = Keychain.get(.googleICSURL) ?? ""
            if google.isConnected && engine.googleCalendars.isEmpty { await engine.loadGoogleCalendars() }
        }
        .onChange(of: secret) { _, v in if SignIns.shared.ready { Keychain.set(v.trimmed, for: .googleClientSecret) } }
        .onChange(of: icsURL) { _, v in if SignIns.shared.ready { Keychain.set(v.trimmed, for: .googleICSURL) } }
    }

    var connectLabel: String {
        if !google.isConnected { return "Connect Google account" }
        return google.needsReconnect ? "Reconnect to update access" : "Reconnect"
    }

    func connect() {
        message = "Finish signing in with your browser…"
        Task {
            await SignIns.shared.open()
            Keychain.set(secret.trimmed, for: .googleClientSecret)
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
                    Sounds.play(.toggleOn)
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

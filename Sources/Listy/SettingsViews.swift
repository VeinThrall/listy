import SwiftUI
import AppKit
import Combine
@preconcurrency import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @AppStorage("settingsTab") private var tab = "general"

    static let tabs = ["general", "look", "notifications", "stations", "privacy"]

    /// The tab you had open last time. (Two of them moved: the desktop is part of the look, and the rest is in General.)
    static func tab(for saved: String) -> String {
        let moved = ["desktop": "look", "advanced": "general"]
        let now = moved[saved] ?? saved
        return tabs.contains(now) ? now : tabs[0]
    }

    private var shown: Binding<String> {
        Binding(get: { Self.tab(for: tab) }, set: { tab = $0 })
    }

    var body: some View {
        TabView(selection: shown) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            LookSettings().tabItem { Label("Look", systemImage: "paintbrush") }.tag("look")
            NotificationSettings().tabItem { Label("Reminders", systemImage: "bell.badge") }.tag("notifications")
            StationSettings().tabItem { Label("Stations", systemImage: "tag") }.tag("stations")
            PrivacySettings().tabItem { Label("Privacy", systemImage: "lock.shield") }.tag("privacy")
        }
        .frame(width: 640, height: 620)
        .preferredColorScheme(store.config.scheme)
        .modifier(FieldsWaitForYou(page: shown.wrappedValue))
        .onDisappear { Task { await engine.refresh() } }
    }
}

/// In Settings the keyboard is only in a field once you've clicked it. macOS puts it in the first one when a page opens, and
/// whenever the window gets the keyboard back: after a station's colors, or the next time you open it. Then whatever you typed
/// changed the term's month, a reminder's time or a station's name.
private struct FieldsWaitForYou: ViewModifier {
    let page: String
    /// Whether you were in a field when you went to another app. You go on there.
    @State private var wasIn = false
    @State private var fields = FieldWatch()

    func body(content: Content) -> some View {
        content
            .onAppear { fields.start() }
            .onDisappear { fields.stop() }
            .onChange(of: page) { _, _ in fields.watch() }
            .onReceive(Self.settings(NSWindow.willCloseNotification)) { $0.makeFirstResponder(nil) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
                wasIn = OwnWindows.shared.settings.flatMap { FieldWatch.field(in: $0) } != nil
            }
            .onReceive(Self.settings(NSWindow.didBecomeKeyNotification)) { _ in
                if wasIn { wasIn = false } else { fields.watch() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .listyBubbleClosed)) { _ in fields.watch() }
    }

    private static func settings(_ name: Notification.Name) -> AnyPublisher<NSWindow, Never> {
        NotificationCenter.default.publisher(for: name)
            .compactMap { notice in
                let w = notice.object as? NSWindow
                return w === OwnWindows.shared.settings ? w : nil
            }
            .eraseToAnyPublisher()
    }
}

/// For a second after Settings opens, turns to another page or gets the keyboard back, any field you didn't click yourself lets
/// go of it. (Once isn't enough: a field can get it a moment later.)
@MainActor
private final class FieldWatch {
    private var monitor: Any?
    private var until: TimeInterval = 0
    private var looking = false
    /// Your last click in Settings.
    private var click: (at: NSPoint, when: TimeInterval)?

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.saw(event) }
            return event
        }
        watch()
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        until = 0
    }

    private func saw(_ event: NSEvent) {
        guard event.window != nil, event.window === OwnWindows.shared.settings else { return }
        if event.type == .leftMouseDown { click = (event.locationInWindow, Self.now) }
        // (Tab goes to a field because you want to.)
        if event.type == .keyDown, event.keyCode == 48 { until = 0 }
    }

    func watch() {
        until = Self.now + 1.2
        if let click, click.when < Self.now - 1 { self.click = nil }
        guard !looking else { return }
        looking = true
        look()
    }

    private func look() {
        runAfter(0.1) { [weak self] in
            guard let self else { return }
            guard Self.now < self.until, let window = OwnWindows.shared.settings else {
                self.looking = false
                return
            }
            if let field = Self.field(in: window) {
                if let click = self.click, field.convert(field.bounds, to: nil).contains(click.at) {
                    self.until = 0
                } else {
                    window.makeFirstResponder(nil)
                }
            }
            self.look()
        }
    }

    /// The field the keyboard is in. (While you type in one, that's a view of macOS's inside it.)
    static func field(in window: NSWindow) -> NSView? {
        guard let at = window.firstResponder as? NSView else { return nil }
        if let field = (at as? NSTextView)?.delegate as? NSView { return field }
        return sequence(first: at, next: { $0.superview }).first { $0 is NSTextField || $0 is NSDatePicker }
    }
}

// MARK: - Rows

/// The start of a settings row: its symbol, and what it is in a word or two.
struct SettingLabel: View {
    let text: String
    let symbol: String

    init(_ text: String, _ symbol: String) {
        self.text = text
        self.symbol = symbol
    }

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Symbol(symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: 20)
        }
    }
}

/// A switch that shares its row with something else, like a slider.
private struct RowSwitch: View {
    let name: String
    @Binding var on: Bool

    var body: some View {
        Toggle(name, isOn: $on)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            // (In a form's row that's not all its own, macOS 26 lets VoiceOver press a switch, and nothing happens.)
            .accessibilityRepresentation { Toggle(name, isOn: $on) }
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
            .foregroundStyle(tint ?? Theme.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - General

struct GeneralSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine

    var body: some View {
        Form {
            PeekSection()
            BackgroundSettingsSection()
            Section { sounds }
            TimeSection()
            Section {
                Button {
                    store.config.onboardingDone = false
                    AppModel.shared.open()
                } label: { SettingLabel("Show the setup again", "arrow.counterclockwise") }
            }
        }
        .formStyle(.grouped)
        .environment(\.timeZone, store.timeZone)
        .onChange(of: store.config.refreshMinutes) { _, _ in engine.scheduleTimer() }
        .onChange(of: store.config.daysBack) { _, _ in Task { await engine.refresh() } }
        .onChange(of: store.config.daysAhead) { _, _ in Task { await engine.refresh() } }
    }

    /// On or off, and how loud, in one row.
    private var sounds: some View {
        LabeledContent {
            HStack(spacing: Space.m) {
                if store.config.soundEffects {
                    Slider(value: $store.config.soundVolume, in: 0.1...1, onEditingChanged: { editing in
                        if !editing { Sounds.play(.serve) }
                    })
                    .controlSize(.small)
                    .frame(width: 140)
                    .help("Volume")
                    .accessibilityLabel("Volume")
                }
                RowSwitch(name: "Sounds", on: $store.config.soundEffects)
            }
        } label: { SettingLabel("Sounds", store.config.soundEffects ? "speaker.wave.2" : "speaker.slash") }
    }
}

/// The two ways to bring your tasks in front of everything: a shortcut, and a paper tab at the edge of the screen.
private struct PeekSection: View {
    @EnvironmentObject var store: ConfigStore
    @ObservedObject private var peek = Peek.shared
    /// When macOS already uses the keys you picked.
    @State private var taken: String?

    var body: some View {
        Section("Your tasks, in front of everything") {
            Picker(selection: $store.config.peekKey) {
                ForEach(PeekKey.allCases) { k in Text(k.title).tag(k) }
            } label: { SettingLabel("Shortcut", "keyboard") }
            // (A moment later: the keys you've just picked are still being tried.)
            .task(id: store.config.peekKey.rawValue + " " + peek.shortcut.rawValue) {
                try? await Task.sleep(nanoseconds: 400_000_000)
                taken = store.config.peekKey.instead(peek.shortcut)
            }
            if let taken { HelpText(taken, tint: Theme.gold) }
            Toggle(isOn: $store.config.peekTab) { SettingLabel("Tab at the edge of the screen", "sidebar.right") }
        }
    }
}

extension PeekKey {
    /// What to say when the keys that work aren't the ones you picked. Nothing, when they are.
    func instead(_ working: PeekKey) -> String? {
        guard self != .off, working != self else { return nil }
        let why = "Something else on this Mac uses \(title)."
        return working == .off ? why + " Pick another one." : why + " Use \(working.title) instead."
    }
}

/// Your time zone, how far ahead and back Listy looks, your term, and how often it reads your sources.
private struct TimeSection: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine

    var body: some View {
        Section("Time") {
            Picker(selection: $store.config.timeZoneID) {
                ForEach(near, id: \.self) { Text($0).tag($0) }
                Divider()
                ForEach(far, id: \.self) { Text($0).tag($0) }
            } label: { SettingLabel("Time zone", "globe") }
            .onChange(of: store.config.timeZoneID) { old, new in
                guard let from = TimeZone(identifier: old), let to = TimeZone(identifier: new) else { return }
                engine.keepAllDay(from: from, to: to)
            }
            Stepper(value: $store.config.daysAhead, in: 7...180, step: 7) {
                SettingLabel("Look ahead \(store.config.daysAhead) days", "calendar")
            }
            Stepper(value: $store.config.daysBack, in: 7...98, step: 7) {
                SettingLabel("Look back \(store.config.daysBack) days", "clock.arrow.circlepath")
            }
            term
            Stepper(value: $store.config.refreshMinutes, in: 5...240, step: 5) {
                SettingLabel("Refresh every \(store.config.refreshMinutes) minutes", "arrow.clockwise")
            }
        }
    }

    /// Yours, Manila's and this Mac's come first.
    private var near: [String] {
        var out: [String] = []
        for id in [store.config.timeZoneID, "Asia/Manila", TimeZone.current.identifier] where !out.contains(id) { out.append(id) }
        return out
    }

    private var far: [String] {
        let first = near
        return TimeZone.knownTimeZoneIdentifiers.filter { !first.contains($0) }
    }

    private var term: some View {
        LabeledContent {
            HStack(spacing: Space.s) {
                DatePicker("Term starts", selection: termStart, displayedComponents: .date)
                Image(systemName: "arrow.right").foregroundStyle(.tertiary).accessibilityHidden(true)
                DatePicker("Term ends", selection: termEnd, in: termEndRange, displayedComponents: .date)
            }
            .labelsHidden()
            .fixedSize()
        } label: { SettingLabel("Term", "graduationcap") }
        .help("What “This term” counts on Today")
    }

    private var termEndRange: PartialRangeFrom<Date> {
        let start: Date = store.config.termStart ?? Date.distantPast
        return start...
    }

    private var termStart: Binding<Date> {
        Binding(get: { store.config.termStart ?? Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date() },
                set: { store.config.termStart = $0 })
    }

    private var termEnd: Binding<Date> {
        Binding(get: { store.config.termEnd ?? Calendar.current.date(byAdding: .day, value: 75, to: Date()) ?? Date() },
                set: { store.config.termEnd = $0 })
    }
}

// MARK: - Look

/// How your tasks look and what sits on your Mac's desktop, then Listy's colors.
struct LookSettings: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Form {
            Section {
                LookPicker().padding(.vertical, Space.s).background(SamePlace())
                if store.config.taskNotesOnDesktop && store.config.deskView == .notes && store.config.notesStyle == .each { count }
            }
            Section("Also on the desktop") {
                Toggle(isOn: $store.config.deskPrinter) { SettingLabel("Receipt printer", "printer") }
            }
            Section("Picking up a sticky note") { tape }
            Section("Colors") {
                if let room = store.config.room {
                    // (The school's colors and your background come back with another rail.)
                    SettingLabel(room.look.title + (room.night ? " has its own wall and colors, and it's always evening there" : " has its own wall and colors"), "paintpalette")
                    if !room.night { appearance }
                } else {
                    LabeledContent { SchoolPicker { SamePlace.Marker.keep() } } label: { SettingLabel("School", "building.columns") }
                    appearance
                    LabeledContent { BackgroundPicker() } label: { SettingLabel("Background", "photo") }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var appearance: some View {
        LabeledContent { AppearancePicker() } label: { SettingLabel("Appearance", "circle.lefthalf.filled") }
    }

    private var tape: some View {
        SettingSwitch(text: "Tape comes off", symbol: "hand.draw", choices: TapeWay.allCases, picked: $store.config.tapeWay, title: \.title)
    }

    /// Only for sticky notes: a rail holds every task anyway.
    private var count: some View {
        SettingSwitch(text: "Calendar tasks on the desktop", symbol: "number", choices: [4, 8, 12, 0], picked: $store.config.deskNoteCount) {
            $0 == 0 ? "All" : "\($0)"
        }
    }
}

private extension Binding {
    /// Sets it a moment later. macOS's row of buttons says what you picked while SwiftUI is drawing, and a setting changes half
    /// of Listy: that has to wait until it's done.
    var afterDrawing: Binding<Value> {
        Binding(get: { wrappedValue }, set: { new in DispatchQueue.main.async { wrappedValue = new } })
    }
}

/// A row with a few things to pick from, side by side.
private struct SettingSwitch<Choice: Hashable>: View {
    let text: String
    let symbol: String
    let choices: [Choice]
    @Binding var picked: Choice
    let title: (Choice) -> String
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        if store.config.room == nil {
            Picker(selection: $picked.afterDrawing) {
                ForEach(choices, id: \.self) { c in Text(title(c)).tag(c) }
            } label: { SettingLabel(text, symbol) }
            .pickerStyle(.segmented)
        } else {
            LabeledContent {
                RoomSwitch(name: text, choices: choices, picked: $picked, title: title)
            } label: { SettingLabel(text, symbol) }
        }
    }
}

/// Nothing to see: it knows how far its page is scrolled. Picking a school or a room draws everything again in its colors, and
/// the page comes back to where you were.
struct SamePlace: NSViewRepresentable {
    final class Marker: NSView {
        private static weak var page: NSScrollView?
        private static var place: CGFloat?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, let page = enclosingScrollView else { return }
            Self.page = page
            // (Twice: at first it may not be as tall yet as it's going to be.)
            if Self.place != nil { for wait in [0, 0.05] { runAfter(wait) { Self.back() } } }
        }

        /// Just before the colors change.
        static func keep() {
            place = page?.contentView.bounds.minY
            runAfter(1) { place = nil }
        }

        private static func back() {
            guard let page, let place, let all = page.documentView?.frame.height else { return }
            let clip = page.contentView
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(place, max(0, all - clip.bounds.height))))
            page.reflectScrolledClipView(clip)
        }
    }

    func makeNSView(context: Context) -> NSView { Marker() }
    func updateNSView(_ view: NSView, context: Context) {}
}

// MARK: - Reminders

struct NotificationSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @State private var notAllowed = false

    var body: some View {
        Form {
            if notAllowed {
                Section {
                    LabeledContent {
                        Button("Open System Settings", action: openSystemSettings)
                    } label: { SettingLabel("Notifications are off for Listy", "bell.slash") }
                }
            }
            Section("Deadlines") {
                Picker(selection: $store.config.reminderLead) {
                    ForEach(ReminderLead.allCases) { r in Text(r.label).tag(r) }
                } label: { SettingLabel("Remind me", "bell") }
            }
            Section("Quizzes and exams") {
                review
                if store.config.examHeadsUpDays > 0 {
                    Toggle(isOn: $store.config.autoPrep) { SettingLabel("Save my prep sheet that day", "arrow.down.circle") }
                }
            }
            Section("Reports") {
                daily
                Picker(selection: $store.config.reportDay) {
                    ForEach(ReportDay.allCases) { d in Text(d.title).tag(d) }
                } label: { SettingLabel("Weekly", "calendar") }
                .help(store.config.reportDay.blurb)
            }
        }
        .formStyle(.grouped)
        .environment(\.timeZone, store.timeZone)
        .task { await look() }
        // (You may be back from System Settings, where you turned them on.)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                let before = notAllowed
                await look()
                if before, !notAllowed { engine.publish() }
            }
        }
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

    private func look() async {
        notAllowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// How many days before, and at what time, in one row.
    private var review: some View {
        LabeledContent {
            HStack(spacing: Space.s) {
                Picker("Start reviewing", selection: $store.config.examHeadsUpDays) {
                    Text("Off").tag(0)
                    Text("1 day before").tag(1)
                    Text("2 days before").tag(2)
                    Text("3 days before").tag(3)
                    Text("5 days before").tag(5)
                    Text("1 week before").tag(7)
                }
                if store.config.examHeadsUpDays > 0 {
                    DatePicker("Start reviewing at", selection: minuteBinding(\.examHeadsUpMinute), displayedComponents: .hourAndMinute)
                }
            }
            .labelsHidden()
            .fixedSize()
        } label: { SettingLabel("Start reviewing", "book") }
    }

    private var daily: some View {
        LabeledContent {
            HStack(spacing: Space.m) {
                if store.config.dailyReport {
                    DatePicker("Daily report at", selection: minuteBinding(\.dailyReportMinute), displayedComponents: .hourAndMinute)
                }
                RowSwitch(name: "Daily report", on: $store.config.dailyReport)
            }
            .labelsHidden()
            .fixedSize()
        } label: { SettingLabel("Daily", "moon.stars") }
        .help("What you finished today, and what's due tomorrow")
    }

    private func openSystemSettings() {
        guard let u = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(u)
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
    @State private var problem: String?
    @State private var confirmDelete = false
    @State private var deleteDownloads = false

    var body: some View {
        Form {
            Section("Signed in") {
                AccessCard(gate: gate)
            }
            Section("Your data") {
                Picker(selection: locationBinding) {
                    ForEach(DataLocation.allCases) { l in Text(l.title).tag(l) }
                } label: { SettingLabel("Keep my tasks and notes in", "externaldrive") }
                HelpText(store.config.dataLocation.blurb)
                if !Storage.iCloudAvailable {
                    HelpText("To use iCloud Drive, turn it on in System Settings first.", tint: Theme.gold)
                }
                if let problem { HelpText(problem, tint: Theme.late) }
                LabeledContent {
                    HStack(spacing: Space.s) {
                        IconButton(symbol: "folder", name: "Show my data in Finder", size: 28) { Storage.reveal(Storage.folder) }
                        IconButton(symbol: "graduationcap", name: "Show my Exam Prep folder in Finder", size: 28) { Storage.reveal(Storage.prepFolder) }
                    }
                } label: { SettingLabel("Files", "doc") }
            }
            Section("What leaves this Mac") { promises }
            Section("Start fresh") {
                Toggle(isOn: $deleteDownloads) { SettingLabel("Exam Prep folder too", "graduationcap") }
                // (On the words themselves: macOS 26 gives a button's words your school's color.)
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete all my data from this Mac…", systemImage: "trash").foregroundStyle(Theme.late)
                }
                .tint(Theme.late)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete all your Listy data from this Mac?", isPresented: $confirmDelete) {
            Button("Delete everything", role: .destructive) { deleteEverything() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your tasks, notes and receipts go, in iCloud Drive too. This can't be undone. Your calendars stay as they are.")
        }
    }

    // MARK: What leaves this Mac

    private var promises: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if store.config.dataLocation == .iCloud {
                promise("icloud", "Your tasks and notes are in your own iCloud Drive, because you chose it. Listy has no server.")
            } else {
                promise("icloud.slash", "Nothing about you is uploaded. Listy has no server.")
            }
            promise("eye", "It reads your Mac's Calendar, if you allow it, and nothing else.")
            if store.config.appleWriteEnabled {
                promise("calendar.badge.plus", "It adds events to your own calendars, because you let it.")
            }
            if gate.readsNotice {
                promise("arrow.down.circle", "It downloads a small update notice from GitHub about every six hours.")
            } else {
                promise("envelope", "New versions come from the person who invited you. Listy doesn't look for them.")
                promise("clock", "If this Mac's clock was changed, it asks apple.com what time it is.")
            }
        }
        .padding(.vertical, Space.xs)
    }

    private func promise(_ symbol: String, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Symbol(symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 20)
            Text(s).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Where it's kept

    private var locationBinding: Binding<DataLocation> {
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
                    AppModel.shared.receipts?.reload()
                    engine.reloadManual()
                } catch {
                    problem = "Couldn't move your data: \(error.localizedDescription)"
                }
            }
        )
    }

    // MARK: Deleting it

    /// With your calendars off first, nothing is read again, and your files go at once. What an earlier version kept in the
    /// Keychain goes too.
    private func deleteEverything() {
        store.config = Self.withoutSources(store.config)
        // (A timer or a card that's still open would write its task down again.)
        AppModel.shared.cook?.forget()
        TaskCard.shared.close()
        DeskUndo.shared.close()
        problem = Storage.deleteAllData(includingPrep: deleteDownloads)
        // (With sample data, what's outside its own folder is yours.)
        if !Demo.isOn {
            for key in ["firedTasks", "prepSelection"] { UserDefaults.standard.removeObject(forKey: key) }
            // (Notices about your tasks say what they're called.)
            Reminders.clear()
        }
        DeskPlaces.shared.forget()
        completions.reload()
        AppModel.shared.receipts?.reload()
        engine.reloadManual()
        engine.forgetEverything()
        guard !Demo.isOn else { return }
        if !OldSignIns.forget(in: Keychain.items, codeToo: true) { problem = [problem, OldSignIns.stillThere].compactMap { $0 }.joined(separator: " ") }
        Task { await engine.refresh() }
    }

    /// The same settings with nothing connected, and nothing that's about you: no calendars, stations of your own, term or
    /// picture.
    static func withoutSources(_ old: Config) -> Config {
        var c = old
        c.appleEnabled = false
        c.appleWriteEnabled = false
        c.appleCalendarIDs = []
        c.stations = StationDef.defaults
        c.termStart = nil
        c.termEnd = nil
        c.backgroundImageName = ""
        if c.backgroundID == "image" { c.backgroundID = "none" }
        return c
    }
}

// MARK: - School colors

/// Your school's colors: shown as swatches, picked with one click.
struct SchoolPicker: View {
    /// Just before the colors change.
    var onPick: () -> Void = {}
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: Space.s) {
            ForEach(SchoolTheme.allCases) { t in chip(t) }
        }
    }

    private func chip(_ t: SchoolTheme) -> some View {
        let on = store.config.school == t
        return Button {
            if !on { onPick() }
            store.config.school = t
            Sounds.play(.toggleOn)
        } label: {
            HStack(spacing: Space.s) {
                HStack(spacing: -6) {
                    ForEach(t.swatches, id: \.self) { hex in
                        Circle().fill(Color(hex: hex)).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2))
                    }
                }
                Text(t.title).font(.system(size: 13, weight: on ? .semibold : .regular))
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink) }
            }
            .padding(.horizontal, Space.m)
            .frame(height: 34)
            .background(on ? Theme.accentSoft : Theme.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Theme.accent : Color.clear, lineWidth: 1.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(t.detail)
        .accessibilityLabel(t.title + " colors")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

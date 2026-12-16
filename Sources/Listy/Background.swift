import Foundation
import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications
import WidgetKit

// MARK: - Keep running, open at login, Dock icon

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menuBarOnly = !Demo.isOn && Config.stored().hideDockIcon
        BackgroundMode.applyDockIcon(hidden: menuBarOnly)
        UNUserNotificationCenter.current().delegate = self
        // The main window should be there when the app opens. If macOS didn't open it (for example after the
        // window was closed when the app last quit), open it, unless you chose menu-bar-only.
        guard !menuBarOnly else { return }
        if Demo.isOn && CommandLine.arguments.contains("--demo-notes") {
            // Screenshot of the desktop: tuck the main window away so the notes behind it show.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                for w in NSApp.windows where w.styleMask.contains(.titled) && !(w is NSPanel) { w.orderOut(nil) }
            }
            return
        }
        if Demo.isOn { Demo.afterLaunch() } else { OldAppCleanup.offer() }
        Sounds.preload()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            let shown = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) && !($0 is NSPanel) }
            if !shown {
                let saved = (Demo.isOn ? Demo.defaults : UserDefaults.standard).string(forKey: "page") ?? ""
                AppModel.shared.show(Page(rawValue: saved) ?? .today)
            }
        }
    }

    /// Clicking a report or timer notification opens that page.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let tab = response.notification.request.content.userInfo["tab"] as? String
        Task { @MainActor in
            if tab == "report" { AppModel.shared.show(.report) }
            if tab == "prep" { AppModel.shared.show(.prep) }
            if tab == "cook" {
                AppModel.shared.show(.today)
                AppModel.shared.cook?.showing = true
            }
            NSApp.activate()
        }
        completionHandler()
    }

    /// Show notifications even while the app is in front.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    /// With "Keep running in the menu bar" on, closing the window leaves the app syncing in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !Config.stored().keepInMenuBar
    }
}

enum BackgroundMode {
    static func applyDockIcon(hidden: Bool) {
        NSApp.setActivationPolicy(hidden ? .accessory : .regular)
        if !hidden { NSApp.activate() }
    }

    static var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    static func setOpensAtLogin(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

extension Config {
    /// Settings as last saved, for places outside SwiftUI (the app delegate).
    static func stored() -> Config {
        guard let d = UserDefaults.standard.data(forKey: "config"),
              let c = try? JSONDecoder().decode(Config.self, from: d) else { return Config() }
        return c
    }
}

// MARK: - Deadline reminders

enum ReminderLead: String, Codable, CaseIterable, Identifiable {
    case off, hour, day, both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .hour: return "1 hour before"
        case .day: return "1 day before"
        case .both: return "1 day and 1 hour before"
        }
    }

    var offsets: [TimeInterval] {
        switch self {
        case .off: return []
        case .hour: return [3600]
        case .day: return [86_400]
        case .both: return [86_400, 3600]
        }
    }
}

enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces this app's scheduled notifications: deadline reminders, exam heads-ups, the daily report and the weekly
    /// shift report. The focus timer's own notice is left alone. macOS keeps at most 64, so the nearest come first.
    @MainActor
    static func schedule(groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar, tz: TimeZone) {
        let now = Date()
        let fmt = Fmt(tz: tz)
        var requests: [UNNotificationRequest] = []

        func add(_ id: String, _ title: String, _ body: String, at date: Date, tab: String? = nil) {
            guard date > now else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let tab { content.userInfo = ["tab": tab] }
            var c = cal
            c.timeZone = tz
            let comps = c.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            requests.append(UNNotificationRequest(identifier: id, content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }

        // Daily report
        if config.dailyReport, let at = nextTime(minute: config.dailyReportMinute, weekday: nil, cal: cal, now: now) {
            let body: String
            if cal.isDate(at, inSameDayAs: now) {
                body = Report.daily(groups: groups, completions: completions, cal: cal, now: now).summary
            } else {
                body = "Your daily report is ready: what you finished today and what's due tomorrow."
            }
            add("report-daily", "Daily report", body, at: at, tab: "report")
        }

        // Weekly shift report
        let day = config.reportDay
        if let at = nextTime(minute: day.hour * 60, weekday: day.weekday, cal: cal, now: now) {
            let body: String
            if at.timeIntervalSince(now) < 86_400 {
                body = Report.weekly(day, groups: groups, completions: completions, config: config, cal: cal, now: at.addingTimeInterval(-60)).notificationBody
            } else {
                body = day.looksAhead ? "Here's the week ahead on the rail." : "Here's how your week went on the rail."
            }
            add("report-weekly", day.looksAhead ? "The week ahead" : "Your shift report", body, at: at, tab: "report")
        }

        let stations = Stations.list(config)
        let tasks = groups
            .filter { $0.isTask && !completions.isDone($0) && !completions.isParked($0, now: now) && $0.due(cal: cal) > now }
            .sorted { $0.due(cal: cal) < $1.due(cal: cal) }

        // Exam heads-up: a reminder to start reviewing a set number of days before
        if config.examHeadsUpDays > 0 {
            for g in tasks where Stations.isExam(g, in: stations) && requests.count < 20 {
                guard let d = cal.date(byAdding: .day, value: -config.examHeadsUpDays, to: cal.startOfDay(for: g.start)),
                      let at = cal.date(bySettingHour: config.examHeadsUpMinute / 60, minute: config.examHeadsUpMinute % 60, second: 0, of: d) else { continue }
                let n = config.examHeadsUpDays
                let name: String = metaLine(g.course, g.title)
                let dayWord: String = n == 1 ? "day" : "days"
                let when: String = fmt.string(g.start, g.allDay ? "EEEE, MMM d" : "EEEE, MMM d 'at' h:mm a")
                let body: String = "\(name) is in \(n) \(dayWord), on \(when)."
                add("exam-" + g.taskKey, "Time to start reviewing", body, at: at)
            }
        }

        // Deadline reminders
        var count = 0
        for g in tasks {
            let due = g.due(cal: cal)
            for offset in config.reminderLead.offsets {
                guard count < 40 else { break }
                let fire = due.addingTimeInterval(-offset)
                guard fire > now else { continue }
                let when: String = g.allDay ? "today" : "at " + fmt.time(g.start)
                let title: String = metaLine(g.course, g.title)
                let body: String
                if offset >= 86_400 {
                    body = g.allDay ? "Due tomorrow" : "Due tomorrow " + when
                } else {
                    body = "Due in 1 hour, " + when
                }
                add("animo-\(count)-\(Int(fire.timeIntervalSince1970))", title, body, at: fire)
                count += 1
            }
        }

        let center = UNUserNotificationCenter.current()
        let keep = "cook-end"
        let batch = requests
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0 != keep }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for r in batch { center.add(r) }
        }
    }

    /// The next time it's this clock time (minutes after midnight), on a given weekday if one is set (1 = Sunday).
    static func nextTime(minute: Int, weekday: Int?, cal: Calendar, now: Date) -> Date? {
        let today = cal.startOfDay(for: now)
        for i in 0..<8 {
            guard let d = cal.date(byAdding: .day, value: i, to: today) else { continue }
            if let weekday, cal.component(.weekday, from: d) != weekday { continue }
            if let t = cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: d), t > now { return t }
        }
        return nil
    }
}

// MARK: - What the widgets show

enum SnapshotBuilder {
    static func hex(_ s: SourceKind) -> UInt32 {
        switch s {
        case .canvas: return 0xC7451F
        case .classroom: return 0x007A7F
        case .google: return 0x2166CC
        case .apple: return 0x6B7078
        case .gmail: return 0x99388A
        case .manual: return 0x00703C
        }
    }

    @MainActor
    static func build(groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar) -> WidgetSnapshot {
        let o = Overview.compute(groups: groups, completions: completions, config: config, cal: cal)
        let now = Date()
        func item(_ g: DeadlineGroup) -> WidgetItem {
            WidgetItem(id: g.taskKey, title: g.title, course: g.course, due: g.start, allDay: g.allDay,
                       kind: g.kind, colorHex: hex(g.lead.source))
        }
        // Same tickets as the rail: nothing held or voided, and one date per repeating task.
        let upcoming = Rail.tickets(groups: groups, completions: completions, config: config, cal: cal, now: now)
            .filter { $0.due(cal: cal) > now }
            .prefix(8)
            .map(item)
        return WidgetSnapshot(generatedAt: now, timeZoneID: config.timeZoneID, rangeTitle: config.overviewRange.title,
                              completed: o.completed.count, pending: o.pending.count, missing: o.missing.count,
                              upcoming: Array(upcoming), overdue: o.missing.filter { !completions.isParked($0, now: now) }.prefix(4).map(item))
    }
}

// MARK: - Menu bar panel

struct MenuBarLabel: View {
    @EnvironmentObject var kitchen: Kitchen
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let soon = kitchen.today.count + kitchen.missed.count
        Group {
            if soon > 0 {
                Label("\(soon)", systemImage: "graduationcap")
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "graduationcap")
            }
        }
        .onAppear {
            // The menu bar is always there, so it's the one place that can always reopen the main window.
            let open = openWindow
            AppModel.shared.openMain = { open(id: "main") }
        }
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var kitchen: Kitchen
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let o = kitchen.overview
        let next = Array(kitchen.open.filter { $0.due(cal: cal) > Date() }.prefix(5))

        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                Text("Listy").font(.rounded(15, .bold))
                Spacer()
                Text(engine.subtitle).font(.caption).foregroundStyle(.secondary)
                Button {
                    Task { await engine.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh now")
                .disabled(engine.syncing)
            }
            HStack(spacing: Space.s) {
                StatTile(label: "Done", count: o.completed.count, color: Theme.green) { openMain(.today) }
                StatTile(label: "To do", count: o.pending.count, color: Theme.blue) { openMain(.orders) }
                StatTile(label: "Missed", count: o.missing.count, color: Theme.red) { openMain(.orders) }
            }
            Text("Up next").font(.rounded(13, .semibold)).foregroundStyle(.secondary)
            if next.isEmpty {
                Text("Nothing due. Enjoy the break.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(next) { g in
                HStack(alignment: .top, spacing: Space.s) {
                    CheckButton(done: false, locked: g.done) { completions.toggle(g, cal: cal) }
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(g.title).font(.callout).lineLimit(2)
                        Text(metaLine(g.course, fmt.string(g.start, g.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Chip(text: Countdown.text(to: g.due(cal: cal)), color: Countdown.color(to: g.due(cal: cal)))
                }
            }
            Divider()
            Toggle("Sticky notes on the desktop", isOn: $store.config.notesOnDesktop)
                .toggleStyle(.switch)
                .tint(Theme.green)
                .font(.callout)
            Toggle("Task notes on the desktop", isOn: $store.config.taskNotesOnDesktop)
                .toggleStyle(.switch)
                .tint(Theme.green)
                .font(.callout)
            HStack(spacing: Space.s) {
                Picker("Look", selection: $store.config.taskNoteLook) {
                    ForEach(TaskNoteLook.allCases) { l in Text(l.short).tag(l) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                Spacer()
                Button {
                    // A new task note on the desktop, ready to type in.
                    store.config.taskNotesOnDesktop = true
                    let n = TaskNotes.newTask(engine: engine, cal: store.calendar)
                    TaskNoteWindows.editOnOpen.insert(n.id)
                    engine.saveManual(n)
                } label: {
                    Label("New note", systemImage: "plus")
                }
                .buttonStyle(PillButtonStyle())
                .help("A new task note on your desktop")
            }
            HStack {
                Button("Open Listy") { openMain(.today) }
                    .buttonStyle(PillButtonStyle(prominent: true))
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .help("Settings")
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.borderless)
                .help("Quit Listy")
            }
        }
        .padding(Space.l)
        .frame(width: 360)
    }

    func openMain(_ page: Page) {
        AppModel.shared.show(page)
        openWindow(id: "main")
    }
}

// MARK: - Settings section

struct BackgroundSettingsSection: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @State private var loginOn = BackgroundMode.opensAtLogin
    @State private var loginError: String?
    @State private var notifyNote: String?

    var body: some View {
        Section("Running in the background") {
            Toggle("Keep running in the menu bar when the window is closed", isOn: $store.config.keepInMenuBar)
            Toggle("Open at login", isOn: Binding(get: { loginOn }, set: { on in
                do {
                    try BackgroundMode.setOpensAtLogin(on)
                    loginOn = BackgroundMode.opensAtLogin
                    loginError = nil
                } catch {
                    loginError = "Couldn't change this. Move the app to your Applications folder and try again."
                }
            }))
            Toggle("Hide the Dock icon (menu bar only)", isOn: $store.config.hideDockIcon)
                .disabled(!store.config.keepInMenuBar)
            Picker("Deadline reminders", selection: $store.config.reminderLead) {
                ForEach(ReminderLead.allCases) { r in Text(r.label).tag(r) }
            }
            if let loginError { HelpText(loginError, tint: Theme.gold) }
            if let notifyNote { HelpText(notifyNote, tint: Theme.gold) }
            HelpText("Keeps syncing, updates widgets and sends reminders.")
        }
        .onChange(of: store.config.hideDockIcon) { _, hidden in BackgroundMode.applyDockIcon(hidden: hidden) }
        .onChange(of: store.config.keepInMenuBar) { _, keep in
            if !keep && store.config.hideDockIcon {
                store.config.hideDockIcon = false
            }
        }
        .onChange(of: store.config.reminderLead) { _, lead in
            Task {
                if lead != .off {
                    let ok = await Reminders.requestPermission()
                    notifyNote = ok ? nil : "Notifications are off for Listy. Turn them on in System Settings → Notifications."
                }
                engine.publish()
            }
        }
    }
}

/// The app used to be called Animo Deadlines. If that copy is still in Applications next to Listy, offer once to move
/// it to the Trash, so there's only one app with your deadlines. Your tasks, notes and sign-ins are shared and kept.
@MainActor
enum OldAppCleanup {
    static let skipKey = "skipOldAppCleanup"

    static func oldCopies() -> [URL] {
        let me = Bundle.main.bundleURL.standardizedFileURL
        return ["/Applications/Animo Deadlines.app", NSHomeDirectory() + "/Applications/Animo Deadlines.app"]
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) && $0.standardizedFileURL != me }
    }

    static func offer() {
        guard !UserDefaults.standard.bool(forKey: skipKey), !oldCopies().isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let old = oldCopies()
            guard !old.isEmpty else { return }
            let alert = NSAlert()
            alert.messageText = "Animo Deadlines is now Listy"
            alert.informativeText = "The old Animo Deadlines app is still in your Applications folder. Move it to the Trash? Your tasks, sticky notes and sign-ins are kept: Listy already uses them."
            alert.addButton(withTitle: "Move to Trash")
            alert.addButton(withTitle: "Keep It")
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.recycle(old) { _, _ in }
            } else {
                UserDefaults.standard.set(true, forKey: skipKey)
            }
        }
    }
}

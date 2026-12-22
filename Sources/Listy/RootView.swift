import SwiftUI
import AppKit

/// The pages in the sidebar.
enum Page: String, CaseIterable, Identifiable {
    case today, orders, calendar, prep, notes, report, connections

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .orders: return "Tasks"
        case .calendar: return "Calendar"
        case .prep: return "Exam Prep"
        case .notes: return "Sticky Notes"
        case .report: return "Report"
        case .connections: return "Connections"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .orders: return "checklist"
        case .calendar: return "calendar"
        case .prep: return "graduationcap"
        case .notes: return "note.text"
        case .report: return "chart.bar.xaxis"
        case .connections: return "link"
        }
    }
}

/// Which task the New / Edit task sheet is showing.
struct TaskEdit: Identifiable {
    let id = UUID()
    var task: ManualTask
    var isNew: Bool
}

struct RootView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var google: GoogleAuth
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var cook: CookTimer
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var kitchen: Kitchen
    @Environment(\.openWindow) private var openWindow
    @AppStorage("page") private var page: Page = .today
    @State private var taskList: TaskListKind?
    @State private var selection: DeadlineGroup?
    @State private var draft: EventDraft?
    @State private var taskEdit: TaskEdit?
    @State private var shown: Set<SourceKind> = Set(SourceKind.allCases)
    /// New courses to ask about (your first sync, or a new term).
    @State private var askCourses: CourseAsk?
    /// Asked once after this update: how your desktop should look.
    @State private var askDesk = false

    /// Details for a note or ticket clicked on the desktop, once this window is up.
    func openPendingTask() {
        guard let key = AppModel.shared.pendingTask else { return }
        AppModel.shared.pendingTask = nil
        guard let g = (engine.groups + engine.anytime).first(where: { $0.taskKey == key }) else { return }
        selection = g
    }

    /// Asks once how your desktop should look (sticky notes, a rail, both, or nothing).
    func checkDesk() {
        guard store.config.onboardingDone, !store.config.deskAsked else { return }
        if engine.demo && !CommandLine.arguments.contains("--demo-ask-desk") { return }
        askDesk = true
    }

    /// Asks which courses to show when Listy finds ones it hasn't asked about, once nothing else is open.
    func checkNewCourses() {
        guard store.config.onboardingDone, !askDesk, askCourses == nil, selection == nil, taskEdit == nil, draft == nil, taskList == nil else { return }
        if engine.demo && !CommandLine.arguments.contains("--demo-ask-courses") { return }
        let known = Set(store.config.knownCourses)
        let fresh = engine.courses.filter { !known.contains($0.name) }
        guard !fresh.isEmpty else { return }
        runAfter(1.2) { askCourses = CourseAsk(courses: fresh) }
    }

    var visibleGroups: [DeadlineGroup] {
        engine.groups.filter { g in g.entries.contains { shown.contains($0.source) } }
    }

    var onboardingBinding: Binding<Bool> {
        Binding(
            get: { !store.config.onboardingDone },
            set: { showing in if !showing { store.config.onboardingDone = true } }
        )
    }

    /// One quiet line under the page's name, and only when it says something.
    var underTitle: String {
        if engine.syncing { return "Syncing…" }
        guard page == .orders else { return "" }
        let hanging = kitchen.open.count + kitchen.anytime.count
        let cooking = (kitchen.open + kitchen.anytime).filter { completions.fired[$0.taskKey] != nil }.count
        let orders = hanging == 1 ? "1 order" : "\(hanging) orders"
        return cooking > 0 ? orders + " · \(cooking) cooking" : orders
    }

    /// AnimoSpace's sign-in. (During setup, the setup sheet shows it instead.)
    var signInBinding: Binding<Bool> {
        Binding(
            get: { session.showingSignIn && store.config.onboardingDone },
            set: { session.showingSignIn = $0 }
        )
    }

    var body: some View {
        NavigationSplitView {
            Sidebar(page: $page)
                .navigationSplitViewColumnWidth(min: 210, ideal: 228, max: 280)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DashboardBackground())
        }
        // Your school's colors: redraw the window's content when they change (open sheets stay as they are).
        .id(store.config.school)
        // (What's under the timer isn't there for VoiceOver either.)
        .accessibilityHidden(cook.showing)
        .overlay {
            if cook.showing {
                CookView().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: cook.showing)
        .frame(minWidth: 1040, minHeight: 680)
        .navigationTitle(cook.showing ? "" : page.title)
        .navigationSubtitle(cook.showing ? "" : underTitle)
        .preferredColorScheme(store.config.appearance.scheme)
        .toolbar { toolbar }
        .toolbar(cook.showing ? .hidden : .visible, for: .windowToolbar)
        .background(BareTitleBar(on: cook.showing))
        .sheet(item: $taskList) { k in
            TaskListSheet(kind: k)
                .environmentObject(engine)
                .environmentObject(store)
                .environmentObject(completions)
        }
        .sheet(isPresented: onboardingBinding) {
            OnboardingView()
                .id(store.config.school)
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(engine)
                .environmentObject(google)
                .environmentObject(apple)
                .environmentObject(session)
        }
        .sheet(isPresented: $askDesk, onDismiss: { checkNewCourses() }) {
            DeskChooserSheet { askDesk = false }
                .environmentObject(store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyOpenTask)) { _ in openPendingTask() }
        .sheet(item: $askCourses) { ask in
            CourseAskSheet(courses: ask.courses) { askCourses = nil }
                .environmentObject(engine)
                .environmentObject(store)
        }
        .onChange(of: engine.courses) { _, _ in checkNewCourses() }
        .sheet(isPresented: signInBinding) {
            CanvasSignInSheet().environmentObject(session)
        }
        .sheet(item: $taskEdit) { e in
            NewTaskSheet(task: e.task, isNew: e.isNew)
                .environmentObject(engine)
                .environmentObject(store)
        }
        .sheet(item: $draft) { d in
            EventEditor(draft: d)
                .environmentObject(engine)
                .environmentObject(store)
        }
        .sheet(item: $selection) { g in
            DetailSheet(group: g) { entry in
                selection = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if entry.source == .manual, let t = engine.manualTask(id: ManualTask.seriesID(of: entry.id)) {
                        taskEdit = TaskEdit(task: t, isNew: false)
                    } else {
                        draft = engine.draft(for: entry)
                    }
                }
            }
            .environmentObject(engine)
            .environmentObject(store)
            .environmentObject(completions)
        }
        .onAppear {
            let open = openWindow
            AppModel.shared.openMain = { open(id: "main") }
            if Demo.isOn { demoSheets() }
            // Asked once each: how the desktop should look, then which courses to show.
            checkDesk()
            checkNewCourses()
            // Opened to show a task's details (Details on a desktop note), or for a new task: here it is.
            runAfter(0.3) {
                openPendingTask()
                if AppModel.shared.wantsNewTask { newTask() }
            }
        }
        .onChange(of: store.config.onboardingDone) { _, done in
            // Right after setting up, once the setup sheet has gone.
            if done { runAfter(0.8) { checkDesk(); checkNewCourses() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .animoNewTask)) { _ in newTask() }
    }

    /// Screenshot helpers for the sample-data mode: open a ticket's details or one of the task lists.
    func demoSheets() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if CommandLine.arguments.contains("--demo-details") {
                selection = engine.groups.first { $0.title.hasPrefix("Quiz 4") } ?? engine.groups.first
            }
            if let k = Demo.argument("--demo-list").flatMap(TaskListKind.init(rawValue:)) { taskList = k }
        }
    }

    @ViewBuilder
    var detail: some View {
        switch page {
        case .today:
            TodayView(page: $page, selection: $selection, taskList: $taskList)
        case .orders:
            RailView(selection: $selection, taskList: $taskList) { g in cook.open(for: g) }
        case .calendar:
            CalendarPane(groups: visibleGroups, selection: $selection)
        case .prep:
            PrepView(selection: $selection)
        case .notes:
            StickyNotesView()
        case .report:
            ReportView(selection: $selection)
        case .connections:
            ConnectionsView()
        }
    }

    @ToolbarContentBuilder
    var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if page == .orders {
                TasksViewPicker()
                CoursesMenu()
            }
            if page == .calendar {
                SourceFilter(shown: $shown)
                if engine.newDraft() != nil {
                    Button { draft = engine.newDraft() } label: { Label("New event", systemImage: "calendar.badge.plus") }
                        .help("New calendar event")
                }
            }
            Button(action: newTask) { Label("New task", systemImage: "plus") }
                .help("New task (⌘N)")
            Button {
                let g = engine.groups.first { completions.isFired($0) && !completions.isDone($0) }
                cook.open(for: g)
            } label: {
                if cook.running {
                    Label(CookTimer.clock(cook.left), systemImage: "timer")
                        .labelStyle(.titleAndIcon)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                } else {
                    Label("Focus timer", systemImage: "timer")
                }
            }
            .help("Focus timer (⌘K)")
            SyncStatusButton()
        }
    }

    func newTask() {
        AppModel.shared.wantsNewTask = false
        guard taskEdit == nil else { return }
        taskEdit = TaskEdit(task: ManualTask.blank(cal: store.calendar), isNew: true)
    }
}

extension Notification.Name {
    /// Asks the main window to open the New task form (from the menu bar or a sticky note).
    static let animoNewTask = Notification.Name("animoNewTask")
}

/// While the focus timer fills the window, the title bar above it is clear and has no name. (Without its toolbar it
/// would come back as a pale strip across the dark.) Afterwards it's put back the way it was.
struct BareTitleBar: NSViewRepresentable {
    let on: Bool

    final class Coordinator {
        var before: (clear: Bool, title: NSWindow.TitleVisibility, line: NSTitlebarSeparatorStyle)?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let on = on, keeper = context.coordinator
        // (Once SwiftUI has put the toolbar away, or back.)
        DispatchQueue.main.async { [weak view] in
            guard let w = view?.window else { return }
            if on {
                if keeper.before == nil { keeper.before = (w.titlebarAppearsTransparent, w.titleVisibility, w.titlebarSeparatorStyle) }
                w.titlebarAppearsTransparent = true
                w.titleVisibility = .hidden
                w.titlebarSeparatorStyle = .none
            } else if let b = keeper.before {
                keeper.before = nil
                w.titlebarAppearsTransparent = b.clear
                w.titleVisibility = b.title
                w.titlebarSeparatorStyle = b.line
            }
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Binding var page: Page
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var gate: AccessGate

    var body: some View {
        List {
            row(.today, badge: kitchen.today.count)
            // (The same number as on the page.)
            row(.orders, badge: kitchen.open.count + kitchen.anytime.count)
            row(.calendar)
            row(.prep, badge: kitchen.exams.count)
            row(.notes)
            row(.report)
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top) {
            // Testers see they're on the beta; the admin sees they're the admin. Click it for who's signed in.
            HStack {
                AccessMenu(gate: gate)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.l)
            .padding(.top, Space.xs)
        }
        .safeAreaInset(edge: .bottom) {
            ConnectionsMini(selected: page == .connections) { page = .connections }
                .padding(Space.m)
        }
    }

    func row(_ p: Page, badge: Int = 0) -> some View {
        SidebarRow(page: p, badge: badge, selected: page == p) { page = p }
    }
}

/// A sidebar row: selected rows are filled with your school color.
struct SidebarRow: View {
    let page: Page
    let badge: Int
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: page.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Color.white : Theme.ink)
                Text(page.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : Color.primary)
                Spacer(minLength: Space.xs)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .padding(.horizontal, Space.s + 2)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? Theme.accent : (hovering ? Theme.fill : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The little connection status card at the bottom of the sidebar.
struct ConnectionsMini: View {
    let selected: Bool
    let action: () -> Void
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: Page.connections.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Color.white : Theme.ink)
                // Its name, unless something needs you: then what that is.
                Text(problem || connected == 0 ? summary : Page.connections.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : (problem ? Theme.late : Color.primary))
                    .lineLimit(1)
                Spacer(minLength: Space.xs)
                Circle()
                    .fill(problem ? Theme.late : (connected == 0 ? Theme.soon : Theme.accent))
                    .frame(width: 7, height: 7)
                    .opacity(selected ? 0 : 1)
            }
            .padding(.horizontal, Space.s + 2)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(selected ? Theme.accent : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(summary)
        .accessibilityLabel("Connections, " + summary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var connected: Int {
        var n = 0
        if store.config.canvasEnabled && (session.isSignedIn || store.config.canvasMode != .signIn) { n += 1 }
        if store.config.appleEnabled && apple.hasAccess { n += 1 }
        if store.config.gmailEnabled || store.config.classroomEnabled || store.config.googleCalendarEnabled { n += 1 }
        return n
    }

    var problem: Bool { engine.status.values.contains { $0.isError } || session.state == .expired }

    var summary: String {
        if session.state == .expired { return "Sign in to AnimoSpace again" }
        if problem { return "Something needs a look" }
        if connected == 0 { return "Connect your school" }
        return connected == 1 ? "1 source connected" : "\(connected) sources connected"
    }
}

// MARK: - Small shared pieces

struct SourceFilter: View {
    @Binding var shown: Set<SourceKind>
    var body: some View {
        Menu {
            ForEach(SourceKind.allCases) { s in
                Toggle(s.label, isOn: Binding(
                    get: { shown.contains(s) },
                    set: { on in if on { shown.insert(s) } else { shown.remove(s) } }
                ))
            }
        } label: {
            Label("Sources", systemImage: "line.3.horizontal.decrease.circle")
        }
        .help("Choose which sources the calendar shows")
    }
}

struct SourceStatusSection: View {
    @EnvironmentObject var engine: SyncEngine
    var body: some View {
        Section("Sources") {
            ForEach(SourceKind.services) { s in
                let st = engine.status[s]
                HStack {
                    Image(systemName: s.symbol).foregroundStyle(s.color).frame(width: 18)
                    Text(s.label)
                    Spacer()
                    Text(st?.text ?? "Not set up")
                        .font(.caption)
                        .foregroundStyle(st?.isError == true ? Color.red : Color.secondary)
                        .lineLimit(1)
                }
                .help(st?.text ?? "Not set up")
            }
            if let m = engine.lastMessage {
                Text(m).font(.caption).foregroundStyle(Theme.gold)
            }
        }
    }
}

/// One task as a row: tick, title, course, when.
struct TaskRow: View {
    let group: DeadlineGroup
    var showCountdown = true
    let open: () -> Void
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let cal = store.calendar
        let done = completions.isDone(group)
        HStack(spacing: Space.m) {
            CheckButton(done: done, locked: group.done) { completions.toggle(group, cal: cal) }
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(group.title)
                    .font(.system(size: 13, weight: .medium))
                    .strikethrough(done)
                    .foregroundStyle(done ? Color.secondary : Color.primary)
                    .lineLimit(1)
                Text(metaLine(group.course, group.undated ? sourceName : when(cal)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.s)
            if showCountdown, !group.undated {
                let due = group.due(cal: cal)
                Text(Countdown.text(to: due))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Countdown.color(to: due))
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }

    var sourceName: String {
        switch group.lead.source {
        case .canvas: return "AnimoSpace"
        case .classroom: return "Classroom"
        case .gmail: return "Starred email"
        case .manual: return "Added by you"
        default: return group.lead.source.shortLabel
        }
    }

    func when(_ cal: Calendar) -> String {
        let fmt = Fmt(tz: store.timeZone)
        return fmt.string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
    }
}

/// New courses to ask about.
struct CourseAsk: Identifiable {
    let id = UUID()
    let courses: [CourseInfo]
}

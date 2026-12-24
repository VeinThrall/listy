import SwiftUI
import AppKit

/// The pages of the main window.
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

    /// Its name in one short word, for under its symbol.
    var short: String {
        switch self {
        case .prep: return "Prep"
        case .notes: return "Notes"
        case .connections: return "Connect"
        case .today, .orders, .calendar, .report: return title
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

    /// The ones for every day, from the top of the rail down. (Connections has its place at the foot.)
    static let everyday: [Page] = [.today, .orders, .calendar, .prep, .notes, .report]

    /// Command and this number open it.
    var number: Int { (Page.allCases.firstIndex(of: self) ?? 0) + 1 }
    /// "⌘2", shown after its name.
    var keys: String { "⌘\(number)" }

    /// The page this many further down the rail (up, for less than zero). It stops at the ends.
    func along(_ steps: Int) -> Page {
        let all = Page.allCases
        let i = (all.firstIndex(of: self) ?? 0) + steps
        return all[max(0, min(all.count - 1, i))]
    }
}

/// The small number on a page's symbol. Only what needs you now has one: what's still due today, on Today, and what's
/// late, on Tasks.
struct PageBadge: Equatable {
    let count: Int
    let late: Bool

    /// "3 due today", "2 late": said with the page's name.
    var words: String { late ? "\(count) late" : "\(count) due today" }

    static func on(_ page: Page, dueToday: Int, late: Int) -> PageBadge? {
        switch page {
        case .today: return dueToday > 0 ? PageBadge(count: dueToday, late: false) : nil
        case .orders: return late > 0 ? PageBadge(count: late, late: true) : nil
        case .calendar, .prep, .notes, .report, .connections: return nil
        }
    }

    /// Today's tasks whose time hasn't passed. (The others are late, and counted there.)
    static func dueToday(_ today: [DeadlineGroup], cal: Calendar, now: Date) -> Int {
        today.filter { $0.due(cal: cal) >= now }.count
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
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var kitchen: Kitchen
    @Environment(\.openWindow) private var openWindow
    @AppStorage("page") private var page: Page = .today
    @State private var taskList: TaskListKind?
    @State private var selection: DeadlineGroup?
    @State private var draft: EventDraft?
    @State private var taskEdit: TaskEdit?
    @State private var shown: Set<SourceKind> = Set(SourceKind.allCases)
    /// The day the calendar is open on. (A day of the week on Today opens it there.)
    @State private var day = Date()
    /// New courses to ask about (your first sync, or a new term).
    @State private var askCourses: CourseAsk?
    /// The focus timer fills the window. (Only this, not the timer itself: that changes every second, and the whole window
    /// would be drawn again each time.)
    @State private var timerUp = false
    /// Asked once after this update: how your desktop should look.
    @State private var askDesk = false

    /// Details for a note or ticket clicked on the desktop, once this window is up.
    func openPendingTask() {
        guard let key = AppModel.shared.pendingTask else { return }
        AppModel.shared.pendingTask = nil
        // (Also when it was joined with another task since.)
        guard let g = AppModel.shared.task(key) else { return }
        selection = g
    }

    /// Asks once how your tasks should look, here and on your desktop.
    func checkDesk() {
        guard store.config.onboardingDone, LookQuestion.due(store.config, demo: engine.demo) else { return }
        askDesk = true
    }

    /// Asks which courses to show when Listy finds ones it hasn't asked about, once nothing else is open.
    func checkNewCourses() {
        guard !newCourses.isEmpty else { return }
        runAfter(1.2) {
            // (Something may have opened meanwhile, or the courses changed.)
            let fresh = newCourses
            if !fresh.isEmpty { askCourses = CourseAsk(courses: fresh) }
        }
    }

    /// Something is open in front of the pages.
    private var sheetIsOpen: Bool {
        !store.config.onboardingDone || askDesk || askCourses != nil || selection != nil || taskEdit != nil || draft != nil || taskList != nil
    }

    /// The courses to ask about now. None while something else is open.
    private var newCourses: [CourseInfo] {
        guard !sheetIsOpen else { return [] }
        if engine.demo && !CommandLine.arguments.contains("--demo-ask-courses") { return [] }
        let known = Set(store.config.knownCourses)
        return engine.courses.filter { !known.contains($0.name) }
    }

    /// Changes once a day, at midnight in your time zone.
    private var date: Date { store.calendar.startOfDay(for: Date()) }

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
        if hanging == 0 {
            // (No orders is only good news when they could be read.)
            let why = EmptyReason.now(engine: engine, store: store, session: session)
            if why != .clear { return why.title }
        }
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
        HStack(spacing: 0) {
            SideRail(page: $page)
            // Every page goes in here, so what belongs above all of them has one place.
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { SignInsNote() }
                // The calendar opens on today again once you've left it, and on a new day. (A day you click on Today is set
                // together with the page, so it stays.)
                .onChange(of: page) { was, _ in if was == .calendar { day = Date() } }
                .onChange(of: date) { _, _ in day = Date() }
        }
        .background(DashboardBackground())
        // Your school's colors: redraw the window's content when they change (open sheets stay as they are).
        .id(store.config.school)
        // (What's under the timer isn't there for VoiceOver either.)
        .accessibilityHidden(timerUp)
        .overlay {
            if timerUp {
                CookView().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: timerUp)
        .frame(minWidth: 900, minHeight: 680)
        .navigationTitle(timerUp ? "" : page.title)
        .navigationSubtitle(timerUp ? "" : underTitle)
        .preferredColorScheme(store.config.appearance.scheme)
        .toolbar { toolbar }
        .toolbar(timerUp ? .hidden : .visible, for: .windowToolbar)
        .background(BareTitleBar(on: timerUp))
        .background(TimerWatch(up: $timerUp))
        .sheet(item: $taskList) { k in
            TaskListSheet(kind: k)
                .environmentObject(engine)
                .environmentObject(store)
                .environmentObject(completions)
                .environmentObject(session)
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
            TodayView(page: $page, selection: $selection, taskList: $taskList, day: $day)
        case .orders:
            RailView(selection: $selection, taskList: $taskList) { g in AppModel.shared.cook?.open(for: g) }
        case .calendar:
            CalendarPane(groups: visibleGroups, selection: $selection, day: $day)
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
                        .instantName("New calendar event")
                }
            }
            Button(action: newTask) { Label("New task", systemImage: "plus") }
                .instantName("New task", keys: "⌘N")
            FocusTimerButton()
            SyncStatusButton()
        }
    }

    func newTask() {
        AppModel.shared.wantsNewTask = false
        // (In front of something else it can't open, and would only turn up once that closes.)
        guard !sheetIsOpen else { return }
        taskEdit = TaskEdit(task: ManualTask.blank(cal: store.calendar), isNew: true)
    }
}

/// Tells the window when the focus timer opens and closes, so the window needn't follow the timer itself.
private struct TimerWatch: View {
    @Binding var up: Bool
    @EnvironmentObject var cook: CookTimer

    var body: some View {
        Color.clear
            .onChange(of: cook.showing, initial: true) { _, now in up = now }
            .accessibilityHidden(true)
    }
}

/// The focus timer in the toolbar, with the time that's left while it runs.
private struct FocusTimerButton: View {
    @EnvironmentObject var cook: CookTimer
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore

    var body: some View {
        Button {
            let g = (engine.groups + engine.anytime).first { completions.isFired($0) && !completions.isDone($0) }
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
        .instantName(name, keys: "⌘K")
    }

    private var name: String {
        cook.running ? "Focus timer, \(CookTimer.clock(cook.left)) left" : "Focus timer"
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

// MARK: - The rail of symbols

/// The pages down the side of the window, one symbol each, with the name of the one you're on. Who's signed in,
/// Connections and Settings are at the foot. The arrow keys move along it once you've clicked it.
struct SideRail: View {
    @Binding var page: Page
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var gate: AccessGate
    @FocusState private var focused: Bool
    /// You're moving along it with the keyboard, so the page you're on wears a ring.
    @State private var ring = false
    @Namespace private var marker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 56

    var body: some View {
        let late: Int = kitchen.missed.count
        let due: Int = PageBadge.dueToday(kitchen.today, cal: store.calendar, now: Date())
        let tray = RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
        VStack(spacing: Space.xxs) {
            ForEach(Page.everyday) { p in
                SidePage(page: p, badge: PageBadge.on(p, dueToday: due, late: late), on: page == p, ring: ring, marker: marker) { go(p) }
            }
            Spacer(minLength: Space.s)
            WhoButton(gate: gate)
            ConnectionButton(on: page == .connections, ring: ring, marker: marker) { go(.connections) }
            SettingsLink { SideSymbol(symbol: "gearshape") }
                .buttonStyle(RowStyle())
                .instantName("Settings", keys: "⌘,", side: .right, wait: 0)
        }
        .padding(.vertical, Space.s)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(store.cardFill, in: tray)
        .overlay(tray.strokeBorder(Theme.hairline, lineWidth: 0.75))
        // The mark slides to the page you go to.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: page)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onMoveCommand { way in step(way) }
        .onChange(of: focused) { _, now in ring = now && NSApp.currentEvent?.type == .keyDown }
        .padding(.leading, Space.s)
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pages")
    }

    private func go(_ p: Page) {
        page = p
        ring = false
        focused = true
    }

    private func step(_ way: MoveCommandDirection) {
        switch way {
        case .up: page = page.along(-1)
        case .down: page = page.along(1)
        default: return
        }
        ring = true
    }
}

/// A symbol on the rail: white on your school's color for the page you're on.
private struct SideSymbol: View {
    let symbol: String
    var on = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: on ? .semibold : .medium))
            .foregroundStyle(on ? Color.white : Color.primary.opacity(0.78))
            .frame(width: 40, height: 40)
    }
}

/// What marks the page you're on: it slides from one symbol to the next. With the keyboard, there's a ring around it.
private struct SideMark: ViewModifier {
    let on: Bool
    let ring: Bool
    let marker: Namespace.ID

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
        return content
            .background {
                if on { shape.fill(Theme.accent).matchedGeometryEffect(id: "page", in: marker) }
            }
            .overlay {
                if on && ring {
                    RoundedRectangle(cornerRadius: Radius.m + 3, style: .continuous)
                        .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
                        .padding(-4)
                }
            }
    }
}

/// One page on the rail: its symbol, what needs you there, and its name when you're on it (or pointing at it).
private struct SidePage: View {
    let page: Page
    let badge: PageBadge?
    let on: Bool
    let ring: Bool
    let marker: Namespace.ID
    let action: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            Button(action: action) {
                SideSymbol(symbol: page.symbol, on: on)
                    .modifier(SideMark(on: on, ring: ring, marker: marker))
                    .overlay(alignment: .topTrailing) {
                        CountBadge(count: badge?.count ?? 0, late: badge?.late ?? false).offset(x: 5, y: -3)
                    }
            }
            .buttonStyle(RowStyle())
            // (The rail takes the keyboard as a whole, and the arrow keys move along it.)
            .focusable(false)
            .instantName(name, keys: page.keys, side: .right, wait: 0)
            .accessibilityAddTraits(on ? .isSelected : [])
            SideName(text: page.short, shown: on)
        }
    }

    private var name: String {
        guard let badge else { return page.title }
        return page.title + ", " + badge.words
    }
}

/// The name under the symbol you're on. (The others keep the room for theirs, so nothing jumps.)
private struct SideName: View {
    let text: String
    let shown: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: SideRail.width - 4, height: 14)
            .opacity(shown ? 1 : 0)
            .accessibilityHidden(true)
    }
}

// MARK: - The foot of the rail

/// How your connections are doing.
enum ConnectionState: Equatable {
    /// Something needs you, and what.
    case trouble(String)
    /// Nothing's connected yet.
    case nothing
    case fine(Int)

    static func of(expired: Bool, failing: Bool, connected: Int) -> ConnectionState {
        if expired { return .trouble("sign in to AnimoSpace again") }
        if failing { return .trouble("something needs a look") }
        return connected == 0 ? .nothing : .fine(connected)
    }

    var words: String {
        switch self {
        case .trouble(let what): return what
        case .nothing: return "connect your school"
        case .fine(let n): return "\(n) connected"
        }
    }
}

/// Connections as one symbol: a green dot when all's well, and a mark on it when something needs you.
private struct ConnectionButton: View {
    let on: Bool
    let ring: Bool
    let marker: Namespace.ID
    let action: () -> Void
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let now: ConnectionState = state
        VStack(spacing: 2) {
            Button(action: action) {
                SideSymbol(symbol: Page.connections.symbol, on: on)
                    .modifier(SideMark(on: on, ring: ring, marker: marker))
                    .overlay(alignment: .topTrailing) { mark(now) }
            }
            .buttonStyle(RowStyle())
            .focusable(false)
            .instantName(Page.connections.title + ", " + now.words, keys: Page.connections.keys, side: .right, wait: 0)
            .accessibilityAddTraits(on ? .isSelected : [])
            if on { SideName(text: Page.connections.short, shown: true) }
        }
    }

    @ViewBuilder private func mark(_ now: ConnectionState) -> some View {
        switch now {
        case .trouble: sign("exclamationmark", Theme.lateFill)
        case .nothing: sign("plus", Theme.soonFill)
        case .fine:
            if !on { Circle().fill(Theme.ink).frame(width: 7, height: 7).offset(x: -5, y: 5) }
        }
    }

    private func sign(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 8, weight: .black))
            .foregroundStyle(Color.white)
            .frame(width: 16, height: 16)
            .background(color, in: Circle())
            .offset(x: 3, y: -2)
    }

    private var state: ConnectionState {
        let c = store.config
        var n = 0
        if c.canvasEnabled && (session.isSignedIn || c.canvasMode != .signIn) { n += 1 }
        if c.appleEnabled && apple.hasAccess { n += 1 }
        if c.gmailEnabled || c.classroomEnabled || c.googleCalendarEnabled { n += 1 }
        return ConnectionState.of(expired: session.state == .expired, failing: engine.status.values.contains { $0.isError }, connected: n)
    }
}

/// Who's signed in. Testers see which release they're trying; a normal release has none.
private struct WhoButton: View {
    @ObservedObject var gate: AccessGate
    @State private var showing = false

    var body: some View {
        if let release {
            Button { showing.toggle() } label: {
                VStack(spacing: 1) {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.78))
                        .frame(height: 22)
                    Text(release)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.soon)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: SideRail.width - 8, height: 42)
            }
            .buttonStyle(RowStyle())
            .instantName(release + ", who's signed in", side: .right, wait: 0)
            .popover(isPresented: $showing, arrowEdge: .trailing) {
                AccessCard(gate: gate)
                    .padding(Space.l)
                    .frame(width: 300)
            }
        }
    }

    /// "Beta 1", or nothing at all.
    private var release: String? { ReleaseBadge(release: gate.release).label?.capitalized }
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
        .instantName("Sources on the calendar")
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
                        .foregroundStyle(st?.isError == true ? Theme.late : Theme.quiet)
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

/// One task as a row: a tick, what it is and when, and how long until then. Click it for its details.
struct TaskRow: View {
    let group: DeadlineGroup
    /// What ticking it does. (Left out, it's just marked done.)
    var onDone: (() -> Void)?
    let open: () -> Void
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let cal = store.calendar
        let done: Bool = completions.isDone(group)
        HStack(spacing: Space.xs) {
            CheckButton(done: done, locked: group.done) {
                if let onDone, !done { onDone() } else { completions.toggle(group, cal: cal) }
            }
            Button(action: open) {
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(group.title)
                            .font(.system(size: 13, weight: .medium))
                            .strikethrough(done)
                            .foregroundStyle(done ? Theme.quiet : Color.primary)
                            .lineLimit(1)
                        Text(metaLine(group.course, group.undated ? sourceName : when))
                            .font(.caption)
                            .foregroundStyle(Theme.quiet)
                            .lineLimit(1)
                    }
                    Spacer(minLength: Space.s)
                    if !group.undated { countdown(to: group.due(cal: cal)) }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, Space.s)
            }
            .buttonStyle(RowStyle())
        }
    }

    private func countdown(to due: Date) -> some View {
        Text(Countdown.text(to: due))
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Countdown.color(to: due))
            .fixedSize()
    }

    private var sourceName: String {
        switch group.lead.source {
        case .canvas: return "AnimoSpace"
        case .classroom: return "Classroom"
        case .gmail: return "Starred email"
        case .manual: return "Added by you"
        default: return group.lead.source.shortLabel
        }
    }

    private var when: String {
        Fmt(tz: store.timeZone).string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
    }
}

/// New courses to ask about.
struct CourseAsk: Identifiable {
    let id = UUID()
    let courses: [CourseInfo]
}

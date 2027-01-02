import SwiftUI
import AppKit

/// The pages of the main window.
enum Page: String, CaseIterable, Identifiable {
    case today, orders, calendar, prep, report, connections

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .orders: return "Tasks"
        case .calendar: return "Calendar"
        case .prep: return "Exam Prep"
        case .report: return "Report"
        case .connections: return "Connections"
        }
    }

    /// Its name in one short word, for under its symbol.
    var short: String {
        switch self {
        case .prep: return "Prep"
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
        case .report: return "chart.bar.xaxis"
        case .connections: return "link"
        }
    }

    /// The ones for every day, from the top of the rail down. (Connections has its place at the foot.)
    static let everyday: [Page] = [.today, .orders, .calendar, .prep, .report]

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
        case .calendar, .prep, .report, .connections: return nil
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
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var completions: CompletionStore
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
    /// The focus timer fills the window. (Only this, not the timer itself, or the whole window would be drawn again each time
    /// you press something on it.)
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

    /// Something is open in front of the pages.
    private var sheetIsOpen: Bool {
        !store.config.onboardingDone || askDesk || selection != nil || taskEdit != nil || draft != nil || taskList != nil
    }

    /// Changes once a day, at midnight in your time zone.
    private var date: Date { store.calendar.startOfDay(for: Date()) }

    var visibleGroups: [DeadlineGroup] {
        engine.groups.filter(isShown)
    }

    /// Whether where it came from is switched on for the calendar.
    private func isShown(_ g: DeadlineGroup) -> Bool { g.entries.contains { shown.contains($0.source) } }

    var onboardingBinding: Binding<Bool> {
        Binding(
            get: { !store.config.onboardingDone },
            set: { showing in if !showing { store.config.onboardingDone = true } }
        )
    }

    /// One quiet line under the page's name, and only when it says something.
    var underTitle: String {
        guard page == .orders else { return "" }
        let hanging = kitchen.open.count + kitchen.anytime.count
        if hanging == 0 {
            // (No orders is only good news when they could be read.)
            let why = EmptyReason.now(engine: engine, store: store)
            if why != .clear { return why.title }
        }
        // (In a room the bar on the page says how many there are.)
        if store.config.room != nil { return "" }
        let cooking = (kitchen.open + kitchen.anytime).filter { completions.fired[$0.taskKey] != nil }.count
        let orders = hanging == 1 ? "1 order" : "\(hanging) orders"
        return cooking > 0 ? orders + " · \(cooking) cooking" : orders
    }

    var body: some View {
        // (In a stack, so that what's drawn again when the colors change is the pages, and not what's in front of them.)
        ZStack {
            HStack(spacing: 0) {
                SideRail(page: $page)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .modifier(SaysAdded(page: page))
                    // The calendar opens on today again once you've left it, and on a new day. (A day you click on Today is set
                    // together with the page, so it stays.)
                    .onChange(of: page) { was, _ in if was == .calendar { day = Date() } }
                    .onChange(of: date) { _, _ in day = Date() }
            }
            .modifier(BeforeTheWall())
            // Your school's colors, or the room's: redraw the window's content when they change (open sheets stay as they are).
            .id(store.config.colorsID)
            RoomOpening()
        }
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
        .preferredColorScheme(store.config.scheme)
        .toolbar { toolbar }
        .toolbar(timerUp ? .hidden : .visible, for: .windowToolbar)
        // (A room's wall goes all the way up.)
        .toolbarBackground(store.config.room == nil ? Visibility.automatic : Visibility.hidden, for: .windowToolbar)
        .background(BareTitleBar(on: timerUp))
        .background(TimerWatch(up: $timerUp))
        .sheet(item: $taskList) { k in
            TaskListSheet(kind: k)
                .environmentObject(engine)
                .environmentObject(store)
                .environmentObject(completions)
        }
        .sheet(isPresented: onboardingBinding) {
            OnboardingView()
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(engine)
                .environmentObject(apple)
        }
        .sheet(isPresented: $askDesk) {
            DeskChooserSheet { askDesk = false }
                .environmentObject(store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyOpenTask)) { _ in openPendingTask() }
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
            // Asked once: how the desktop should look.
            checkDesk()
            // Opened to show a task's details (Details on a desktop note), or for a new task: here it is.
            runAfter(0.3) {
                openPendingTask()
                if AppModel.shared.wantsNewTask { newTask() }
            }
        }
        .onChange(of: store.config.onboardingDone) { _, done in
            // Right after setting up, once the setup sheet has gone.
            if done { runAfter(0.8) { checkDesk() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyNewTask)) { _ in newTask() }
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
            CalendarPane(groups: visibleGroups, isShown: isShown, selection: $selection, day: $day)
        case .prep:
            PrepView(selection: $selection)
        case .report:
            ReportView(page: $page, selection: $selection, taskList: $taskList, day: $day)
        case .connections:
            ConnectionsView()
        }
    }

    @ToolbarContentBuilder
    var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if page == .orders {
                TasksViewPicker()
            }
            if page == .calendar {
                SourceFilter(shown: $shown)
                if engine.newDraft() != nil {
                    Button { draft = engine.newDraft(on: day) } label: { Label("New event", systemImage: "calendar.badge.plus") }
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

/// After the New task form, on a page that doesn't show the new one by itself: what was added and when it's due, with an arrow
/// to take it back. (The Tasks page has a slip of its own, by the rail.)
struct SaysAdded: ViewModifier {
    let page: Page
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @State private var offer: UndoOffer?

    func body(content: Content) -> some View {
        content
            .undoSlip($offer)
            .onReceive(NotificationCenter.default.publisher(for: .listyTaskAdded)) { note in
                guard page != .orders, note.userInfo?["form"] != nil, let id = note.userInfo?["id"] as? String,
                      let t = engine.manualTask(id: id) else { return }
                offer = UndoOffer(text: Self.words(t, daysAhead: store.config.daysAhead, cal: store.calendar), symbol: "plus", label: "Added") { [engine] in
                    engine.deleteManual(id: id)
                }
            }
    }

    /// "Algebra exam. Wed Apr 14, 9:00 AM. On your list from Mar 16"
    static func words(_ t: ManualTask, daysAhead: Int, cal: Calendar, now: Date = Date()) -> String {
        UndoSlip.words(t.title, NewTask.when(t, cal: cal, now: now), NewTask.later(t, daysAhead: daysAhead, cal: cal, now: now))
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

    var body: some View { FocusTimerFace(cook: cook, seconds: cook.seconds) }
}

private struct FocusTimerFace: View {
    @ObservedObject var cook: CookTimer
    @ObservedObject var seconds: CookSeconds
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore

    var body: some View {
        Button {
            let g = (engine.groups + engine.anytime).first { completions.isFired($0) && !completions.isDone($0) }
            cook.open(for: g)
        } label: {
            if cook.running {
                Label(CookTimer.clock(seconds.left), systemImage: "timer")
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
        cook.running ? "Focus timer, \(CookTimer.clock(seconds.left)) left" : "Focus timer"
    }
}

extension Notification.Name {
    /// Asks the main window to open the New task form (from the menu bar or a sticky note).
    static let listyNewTask = Notification.Name("listyNewTask")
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
    /// The last thing you clicked in the window was on it. (macOS gives it the keyboard whenever nothing else has it. So after a
    /// click on an exam, or with a field just closed, the arrow keys took you to another page.)
    @State private var yours = false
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
        .modifier(RoomGlass(shape: tray))
        .overlay(tray.strokeBorder(Theme.hairline, lineWidth: 0.75))
        // The mark slides to the page you go to.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: page)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onMoveCommand { way in if yours || ring { step(way) } }
        .onChange(of: focused) { _, now in
            let key = NSApp.currentEvent.flatMap { $0.type == .keyDown ? $0.keyCode : nil }
            // (By Tab, and not because Return or Esc closed what was in front.)
            ring = now && key == 48
            if !now { yours = false }
        }
        .background(ClickedElsewhere {
            yours = false
            ring = false
        })
        .padding(.leading, Space.s)
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pages")
    }

    private func go(_ p: Page) {
        page = p
        ring = false
        focused = true
        yours = true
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

/// Nothing to see: behind a view, it says when you click somewhere else in the window.
private struct ClickedElsewhere: NSViewRepresentable {
    let then: () -> Void

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ v: Listener, context: Context) { v.then = then }
    static func dismantleNSView(_ v: Listener, coordinator: ()) { v.stop() }

    final class Listener: NSView {
        var then: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    if let self, event.window === self.window, !self.convert(self.bounds, to: nil).contains(event.locationInWindow) { self.then() }
                }
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

/// A symbol on the rail: white on your school's color for the page you're on. (In a room, in the room's colors.)
private struct SideSymbol: View {
    let symbol: String
    var on = false

    var body: some View {
        // (Two of them, and one fades over the other. A single one that gets bolder is redrawn on the way by a part of macOS that
        // the whole window has to wait for: a tenth of a second every time you went to another page.)
        ZStack {
            drawn(.medium, Theme.room == nil ? Color.primary.opacity(0.78) : Theme.ink).opacity(on ? 0 : 1)
            drawn(.semibold, Theme.onAccent).opacity(on ? 1 : 0).accessibilityHidden(true)
        }
        .frame(width: 40, height: 40)
    }

    private func drawn(_ weight: Font.Weight, _ color: Color) -> some View {
        Symbol(symbol).font(.system(size: 17, weight: weight)).foregroundStyle(color)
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
    case fine

    static func of(failing: Bool, connected: Bool) -> ConnectionState {
        if failing { return .trouble("something needs a look") }
        return connected ? .fine : .nothing
    }

    var words: String {
        switch self {
        case .trouble(let what): return what
        case .nothing: return "connect your calendars"
        case .fine: return "connected"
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
        Symbol(symbol)
            .font(.system(size: 8, weight: .black))
            .foregroundStyle(Theme.onFill)
            .frame(width: 16, height: 16)
            .background(color, in: Circle())
            .offset(x: 3, y: -2)
    }

    private var state: ConnectionState {
        ConnectionState.of(failing: engine.status.values.contains { $0.isError }, connected: store.config.appleEnabled && apple.hasAccess)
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
                        .foregroundStyle(Theme.room == nil ? Theme.soon : Theme.quiet)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: SideRail.width - 8, height: 42)
            }
            .buttonStyle(RowStyle())
            .instantName(release + ", who's signed in", side: .right, wait: 0)
            .bubble($showing, edge: .trailing) {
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
            // (From macOS 27 on, VoiceOver says what the symbol is called, "Filter", unless the symbol says it itself.)
            Label { Text("Sources") } icon: {
                Image(systemName: "line.3.horizontal.decrease.circle").accessibilityLabel("Sources on the calendar")
            }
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
                    Symbol(s.symbol).foregroundStyle(s.color).frame(width: 18)
                    Text(s.label)
                    Spacer()
                    Text(st?.text ?? "Not set up")
                        .font(.caption)
                        .foregroundStyle(st?.isError == true ? Theme.late : Theme.quiet)
                        .lineLimit(1)
                }
                .help(st?.text ?? "Not set up")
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
    @Environment(\.tickLine) private var line

    var body: some View {
        let cal = store.calendar
        let crossed: Bool = line?.crossed == true
        let done: Bool = completions.isDone(group) || crossed
        HStack(spacing: Space.xs) {
            CheckButton(done: done) {
                if crossed {
                    line?.takeBack()
                    return
                }
                if let onDone, !done { onDone() } else { completions.toggle(group, cal: cal) }
            }
            .onHover { line?.point($0) }
            Button(action: open) {
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(group.title)
                            .font(.system(size: 13, weight: .medium))
                            .strikethrough(done)
                            .foregroundStyle(done ? Theme.quiet : Color.primary)
                            .lineLimit(1)
                        Text(metaLine(group.course, group.undated ? group.lead.source.label : when))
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

    private var when: String {
        Fmt(tz: store.timeZone).string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
    }
}

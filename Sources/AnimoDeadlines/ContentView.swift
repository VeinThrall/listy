import SwiftUI

struct ContentView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var google: GoogleAuth
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var cook: CookTimer
    @AppStorage("mainTab") private var tab: MainTab = .orders
    @State private var taskList: TaskListKind?
    @State private var selection: DeadlineGroup?
    @State private var draft: EventDraft?
    @State private var taskEdit: TaskEdit?
    @State private var shown: Set<SourceKind> = Set(SourceKind.allCases)

    var visibleGroups: [DeadlineGroup] {
        engine.groups.filter { g in g.entries.contains { shown.contains($0.source) } }
    }

    var nothingSetUp: Bool {
        let c = store.config
        return !c.canvasEnabled && !c.classroomEnabled && !c.gmailEnabled && !c.googleCalendarEnabled && !c.appleEnabled && engine.manualTasks.isEmpty
    }

    var cookLabel: String {
        cook.running ? "Cooking " + CookTimer.clock(cook.left) : "Get cooking"
    }

    var onboardingBinding: Binding<Bool> {
        Binding(
            get: { !store.config.onboardingDone },
            set: { showing in if !showing { store.config.onboardingDone = true } }
        )
    }

    var body: some View {
        Group {
            if nothingSetUp {
                WelcomeView()
                    .background(DashboardBackground())
            } else {
                switch tab {
                case .orders:
                    RailView(selection: $selection, taskList: $taskList) { g in cook.open(for: g) }
                case .calendar:
                    CalendarPane(groups: visibleGroups, selection: $selection)
                        .background(DashboardBackground())
                case .report:
                    ReportView(selection: $selection)
                }
            }
        }
        .overlay {
            if cook.showing {
                CookView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: cook.showing)
        .frame(minWidth: 980, minHeight: 620)
        .navigationTitle("Animo Deadlines")
        .navigationSubtitle(engine.subtitle)
        .preferredColorScheme(store.config.appearance.scheme)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $tab) {
                    ForEach(MainTab.allCases) { t in Text(t.rawValue).tag(t) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 280)
                .disabled(nothingSetUp || cook.showing)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if tab == .calendar {
                    SourceFilter(shown: $shown)
                    Menu {
                        Button("New task") { taskEdit = TaskEdit(task: ManualTask.blank(cal: store.calendar), isNew: true) }
                        Button("New calendar event") { draft = engine.newDraft() }
                            .disabled(engine.newDraft() == nil)
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                    .help("New task or calendar event")
                } else {
                    Button {
                        taskEdit = TaskEdit(task: ManualTask.blank(cal: store.calendar), isNew: true)
                    } label: {
                        Label("New task", systemImage: "plus")
                    }
                    .help("New task")
                    .keyboardShortcut("n", modifiers: [.command])
                }
                Button {
                    let g = engine.groups.first { completions.isFired($0) && !completions.isDone($0) }
                    cook.open(for: g)
                } label: {
                    Label(cookLabel, systemImage: "flame")
                        .labelStyle(.titleAndIcon)
                        .monospacedDigit()
                }
                .help("Open the focus timer")
                .keyboardShortcut("k", modifiers: [.command])
                if !nothingSetUp { PlatesButton(taskList: $taskList) }
                SyncStatusButton()
                Button {
                    Task { await engine.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(engine.syncing)
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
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
                .environmentObject(google)
                .environmentObject(apple)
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
    }
}

/// Which task the New / Edit task sheet is showing.
struct TaskEdit: Identifiable {
    let id = UUID()
    var task: ManualTask
    var isNew: Bool
}

struct WelcomeView: View {
    @EnvironmentObject var store: ConfigStore
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set up your sources").font(.largeTitle.bold())
            Text("Animo Deadlines connects straight to AnimoSpace Canvas, Google Classroom, Gmail, Google Calendar and Apple Calendar on this Mac. Your tokens stay in the Keychain.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 560, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Label("Canvas: your AnimoSpace calendar feed link", systemImage: SourceKind.canvas.symbol)
                Label("Google Classroom, Gmail and Google Calendar: your own Google OAuth client", systemImage: SourceKind.google.symbol)
                Label("Apple Calendar: allow access when macOS asks", systemImage: SourceKind.apple.symbol)
            }
            HStack {
                Button("Take the setup quiz") { store.config.onboardingDone = false }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.green)
                SettingsLink {
                    Text("Open Settings")
                }
            }
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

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

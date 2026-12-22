import SwiftUI
import AppKit

/// The first time Listy opens: two screens. Connect your school and calendars, then a few choices that already have
/// an answer, so you can just press Start. Everything here can be changed later in Settings.
struct OnboardingView: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var apple: AppleCalendarService

    enum Step: Int, CaseIterable {
        case connect, choices
    }

    @State private var step: Step = .connect
    @State private var desk: DeskChoice = .notes
    @State private var horizon: OverviewRange = .twoWeeks
    @State private var reportDay: ReportDay = .sunday
    @State private var dailyReport = true
    @State private var termStart = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    @State private var termEnd = Calendar.current.date(byAdding: .day, value: 75, to: Date()) ?? Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                Group {
                    switch step {
                    case .connect: connectStep
                    case .choices: choicesStep
                    }
                }
                .padding(.horizontal, Space.xxl)
                .padding(.top, Space.xxl)
                .padding(.bottom, Space.l)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            footer
                .padding(.horizontal, Space.xxl)
                .padding(.vertical, Space.l)
        }
        .frame(width: 700, height: 600)
        .interactiveDismissDisabled()
        // (Its own sign-in sheet: the main window can't open a second sheet while this one is up.)
        .sheet(isPresented: $session.showingSignIn) {
            CanvasSignInSheet().environmentObject(session)
        }
        .onAppear {
            // Taking the setup again starts from what you have now.
            let c = store.config
            desk = c.deskChoice == .off && !c.deskAsked ? .notes : c.deskChoice
            horizon = c.overviewRange
            reportDay = c.reportDay
            dailyReport = c.dailyReport
            if let d = c.termStart { termStart = d }
            if let d = c.termEnd { termEnd = d }
            if Demo.argument("--demo-onboarding") == "choices" { step = .choices }
        }
    }

    var footer: some View {
        HStack(spacing: Space.m) {
            if step == .choices {
                Button("Back") { withAnimation(.easeOut(duration: 0.18)) { step = .connect } }
                    .buttonStyle(PillButtonStyle())
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule()
                        .fill(s == step ? Theme.accent : Color.primary.opacity(0.15))
                        .frame(width: s == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            Spacer()
            Button(step == .connect ? (connected ? "Continue" : "Skip for now") : "Start using Listy") { next() }
                .buttonStyle(PillButtonStyle(prominent: step == .choices || connected))
                .keyboardShortcut(.defaultAction)
        }
    }

    var connected: Bool { session.isSignedIn || (store.config.canvasEnabled && store.config.canvasMode != .signIn) || apple.hasAccess }

    func next() {
        switch step {
        case .connect:
            withAnimation(.easeOut(duration: 0.18)) { step = .choices }
        case .choices:
            finish()
        }
    }

    func finish() {
        var c = store.config
        c.overviewRange = horizon
        switch horizon {
        case .week: c.daysAhead = 14
        case .twoWeeks: c.daysAhead = 21
        case .term:
            c.termStart = termStart
            c.termEnd = termEnd
            let days = Calendar.current.dateComponents([.day], from: Date(), to: termEnd).day ?? 90
            c.daysAhead = min(180, max(21, days + 1))
        }
        c.reportDay = reportDay
        c.dailyReport = dailyReport
        c.deskChoice = desk
        // Nothing left to ask: the Tasks page starts as the rail, with a switch at its top.
        c.deskAsked = true
        c.tasksViewAsked = true
        c.onboardingDone = true
        store.config = c
        Sounds.play(.serve)
        Task { await engine.refresh() }
    }

    // MARK: Connect

    var connectStep: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Welcome to Listy").font(.system(size: 28, weight: .bold))
                Text("Connect your school and calendars. Listy only reads them, and everything stays on this Mac.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                row("graduationcap.fill", "AnimoSpace", "Assignments, quizzes, announcements and files") {
                    if session.isSignedIn || (store.config.canvasEnabled && store.config.canvasMode != .signIn) {
                        ready
                    } else {
                        Button("Sign in") { session.showingSignIn = true }
                            .buttonStyle(PillButtonStyle(prominent: true))
                    }
                }
                Divider().padding(.leading, 60)
                row("calendar", "Calendars", "iCloud, Google and Outlook events on your Mac") {
                    if apple.hasAccess {
                        ready
                    } else if apple.status == .denied || apple.status == .restricted {
                        Button("Open System Settings") { AppleCalendarService.openPrivacySettings() }
                            .buttonStyle(PillButtonStyle())
                            .help("Turn on Listy under Privacy & Security, Calendars")
                    } else {
                        Button("Allow") {
                            Task {
                                await apple.requestAccess()
                                if apple.hasAccess { store.config.appleEnabled = true }
                            }
                        }
                        .buttonStyle(PillButtonStyle(prominent: session.isSignedIn))
                    }
                }
            }
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
            Text("Gmail and Google Classroom can be added any time from Connections.")
                .font(.callout)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: Space.s) {
                Text("School colors").font(.cardTitle)
                SchoolPicker()
            }
        }
    }

    var ready: some View {
        Label("Connected", systemImage: "checkmark.circle.fill")
            .font(.callout.weight(.medium))
            .foregroundStyle(Theme.ink)
    }

    func row<Action: View>(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: 36)
                .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.m)
            action()
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.m)
    }

    // MARK: Choices

    var choicesStep: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Make it yours").font(.system(size: 28, weight: .bold))
                Text("Change any of this later in Settings.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: Space.s) {
                Text("On your desktop").font(.cardTitle)
                HStack(spacing: Space.m) {
                    ForEach([DeskChoice.notes, .rail, .both, .off]) { c in
                        Button { desk = c } label: { DeskChoiceTile(choice: c, chosen: desk == c) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(c.title)
                            .accessibilityHint(c.detail)
                            .accessibilityAddTraits(desk == c ? .isSelected : [])
                    }
                }
                Text(desk.detail).font(.callout).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                choice("Plan ahead", "Counts what's done, to do and missed") {
                    Picker("Plan ahead", selection: $horizon) {
                        Text("Week").tag(OverviewRange.week)
                        Text("2 weeks").tag(OverviewRange.twoWeeks)
                        Text("Term").tag(OverviewRange.term)
                    }
                }
                if horizon == .term {
                    HStack(spacing: Space.l) {
                        DatePicker("Starts", selection: $termStart, displayedComponents: .date)
                        DatePicker("Ends", selection: $termEnd, in: termStart..., displayedComponents: .date)
                        Spacer(minLength: 0)
                    }
                    .environment(\.timeZone, store.timeZone)
                    .padding(.horizontal, Space.m)
                    .padding(.bottom, Space.m)
                }
                Divider().padding(.leading, Space.m)
                choice("Weekly report", reportDay.looksAhead ? "Monday morning: the week ahead" : reportDay.title + ": how your week went") {
                    Picker("Weekly report", selection: $reportDay) {
                        ForEach(ReportDay.allCases) { d in Text(d.short).tag(d) }
                    }
                }
                Divider().padding(.leading, Space.m)
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Daily report").font(.system(size: 13, weight: .medium))
                        Text("Every evening at 8: what you finished, and what's due tomorrow").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Daily report", isOn: $dailyReport)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(Theme.accent)
                }
                .padding(Space.m)
            }
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
        }
    }

    func choice<Control: View>(_ title: String, _ detail: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            control()
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
        }
        .padding(Space.m)
    }
}

/// One way your desktop can look: a small drawing and its name.
struct DeskChoiceTile: View {
    let choice: DeskChoice
    let chosen: Bool

    var body: some View {
        VStack(spacing: Space.s) {
            Group {
                switch choice {
                case .off: Image(systemName: "eye.slash").font(.system(size: 22)).foregroundStyle(.tertiary)
                case .notes: ChooserSketch(view: .notes)
                case .rail: ChooserSketch(view: .rail)
                case .both: ChooserSketch(view: .both)
                }
            }
            .frame(height: 92)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            Text(choice.title)
                .font(.system(size: 13, weight: chosen ? .semibold : .medium))
                .foregroundStyle(chosen ? Theme.ink : Color.primary)
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(chosen ? 0.05 : 0), in: RoundedRectangle(cornerRadius: Radius.m + Space.s, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m + Space.s, style: .continuous)
            .strokeBorder(chosen ? Theme.accent : Theme.hairline, lineWidth: chosen ? 2 : 1))
        .contentShape(Rectangle())
    }
}

// MARK: - Pieces

struct Instructions: View {
    let items: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1).").font(.body.monospacedDigit().weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

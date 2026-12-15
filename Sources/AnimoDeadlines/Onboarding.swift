import SwiftUI
import AppKit

/// First-launch setup: connect your accounts, pick how far ahead to plan, and when reports arrive.
struct OnboardingView: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var apple: AppleCalendarService

    enum Step: Int, CaseIterable {
        case welcome, connect, plan, reports, done

        var label: String {
            switch self {
            case .welcome: return "Welcome"
            case .connect: return "Step 1 of 3 · Connect"
            case .plan: return "Step 2 of 3 · Plan"
            case .reports: return "Step 3 of 3 · Reports"
            case .done: return "All set"
            }
        }
    }

    @State private var step: Step = .welcome
    @State private var horizon: OverviewRange?
    @State private var reportDay: ReportDay?
    @State private var dailyReport = true
    @State private var termStart = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    @State private var termEnd = Calendar.current.date(byAdding: .day, value: 75, to: Date()) ?? Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(step.label).font(.rounded(13, .semibold)).foregroundStyle(Theme.green)
                ProgressView(value: Double(step.rawValue), total: Double(Step.allCases.count - 1))
                    .tint(Theme.green)
            }
            .padding(.horizontal, Space.xxl)
            .padding(.top, Space.xl)
            .padding(.bottom, Space.l)
            Group {
                switch step {
                case .welcome: ScrollView { welcomeStep.padding(.horizontal, Space.xxl) }
                case .connect: ConnectionsView(compact: true)
                case .plan: ScrollView { planStep.padding(.horizontal, Space.xxl) }
                case .reports: ScrollView { reportsStep.padding(.horizontal, Space.xxl) }
                case .done: ScrollView { doneStep.padding(.horizontal, Space.xxl) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            footer
                .padding(.horizontal, Space.xxl)
                .padding(.vertical, Space.l)
        }
        .frame(width: 760, height: 700)
        .interactiveDismissDisabled()
    }

    var footer: some View {
        HStack {
            if step != .welcome && step != .done {
                Button("Back") { step = Step(rawValue: step.rawValue - 1) ?? .welcome }
            }
            if step == .welcome {
                Button("Skip for now") { finish() }
            }
            Spacer()
            Button(nextLabel) { next() }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(!canContinue)
                .keyboardShortcut(.defaultAction)
        }
    }

    var nextLabel: String {
        switch step {
        case .welcome: return "Let's go"
        case .connect: return "Continue"
        case .reports: return "Save"
        case .done: return "Start using Animo Deadlines"
        default: return "Next"
        }
    }

    var canContinue: Bool {
        switch step {
        case .plan: return horizon != nil
        case .reports: return reportDay != nil
        default: return true
        }
    }

    func next() {
        switch step {
        case .reports:
            applyAnswers()
            step = .done
            Task { await engine.refresh() }
        case .done:
            finish()
        default:
            step = Step(rawValue: step.rawValue + 1) ?? .done
        }
    }

    func finish() {
        store.config.onboardingDone = true
        Task { await engine.refresh() }
    }

    func applyAnswers() {
        var c = store.config
        if let h = horizon {
            c.overviewRange = h
            switch h {
            case .week: c.daysAhead = 14
            case .twoWeeks: c.daysAhead = 21
            case .term:
                c.termStart = termStart
                c.termEnd = termEnd
                let days = Calendar.current.dateComponents([.day], from: Date(), to: termEnd).day ?? 90
                c.daysAhead = min(180, max(21, days + 1))
            }
        }
        if let r = reportDay { c.reportDay = r }
        c.dailyReport = dailyReport
        store.config = c
    }

    // MARK: Steps

    var welcomeStep: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("Hi! Let's set up Animo Deadlines").font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Three quick steps. Everything stays on this Mac, and you can change anything later.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Space.m) {
                feature("person.crop.circle.badge.checkmark", "Sign in to AnimoSpace", "Every assignment, quiz and exam, even ones with no due date.")
                feature("calendar", "Bring in your calendars", "iCloud, Google and Outlook, through your Mac's Calendar app.")
                feature("graduationcap", "Exam Prep, gathered for you", "Announcements, coverage, files and recordings for each quiz and exam.")
                feature("note.text", "Sticky notes on your desktop", "What's next, always in view, styled your way.")
            }
        }
    }

    func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.green)
                .frame(width: 36, height: 36)
                .background(Theme.mint, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(.cardTitle)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    var planStep: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            QuestionTitle(title: "How far ahead do you want to plan?",
                          subtitle: "This sets your overview of what's served, to do and missed. Times are shown in Asia/Manila.")
            ChoiceCard(title: "This week", subtitle: "Focus on the next few days", selected: horizon == .week) { horizon = .week }
            ChoiceCard(title: "Two weeks", subtitle: "This week and next", selected: horizon == .twoWeeks) { horizon = .twoWeeks }
            ChoiceCard(title: "The whole term", subtitle: "From the first day of term to the last", selected: horizon == .term) { horizon = .term }
            if horizon == .term {
                HStack(spacing: Space.l) {
                    DatePicker("Term starts", selection: $termStart, displayedComponents: .date)
                    DatePicker("Term ends", selection: $termEnd, in: termStart..., displayedComponents: .date)
                }
                .environment(\.timeZone, store.timeZone)
                .padding(.top, Space.xs)
            }
        }
    }

    var reportsStep: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            QuestionTitle(title: "When should your weekly report arrive?",
                          subtitle: "A short summary of your week. Each day gives you a different view.")
            ForEach(ReportDay.allCases) { d in
                ChoiceCard(title: d.title, subtitle: d.blurb, selected: reportDay == d) { reportDay = d }
            }
            Toggle(isOn: $dailyReport) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Also send a short daily report").font(.body.weight(.semibold))
                    Text("Every evening at 8:00 PM: what you served today and what's due tomorrow.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .tint(Theme.green)
            .padding(Space.m)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.m))
        }
    }

    var doneStep: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("You're all set").font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Here's what's connected. Anything else can be finished on the Connections page.")
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                statusRow("AnimoSpace", SourceKind.canvas, ready: session.isSignedIn || (store.config.canvasEnabled && store.config.canvasMode != .signIn))
                Divider()
                statusRow("Calendars", SourceKind.apple, ready: apple.hasAccess && store.config.appleEnabled)
            }
            .card(padding: Space.m)
            Text("Tip: your first sticky note is already on the desktop. Design more on the Sticky Notes page.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    func statusRow(_ title: String, _ s: SourceKind, ready: Bool) -> some View {
        HStack {
            Image(systemName: s.symbol).foregroundStyle(s.color).frame(width: 22)
            Text(title)
            Spacer()
            if ready {
                Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
            } else {
                Text("Not yet").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Space.s)
    }
}

// MARK: - Pieces

struct QuestionTitle: View {
    let title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                Text(subtitle).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 6)
    }
}

struct ChoiceCard: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    let selected: Bool
    var multi = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: indicator)
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.green : Color.secondary)
                if let symbol {
                    Image(systemName: symbol).font(.title3).frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.green.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Theme.green : Color.secondary.opacity(0.25), lineWidth: selected ? 2 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var indicator: String {
        if multi { return selected ? "checkmark.square.fill" : "square" }
        return selected ? "largecircle.fill.circle" : "circle"
    }
}

struct Instructions: View {
    let items: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1).").font(.body.monospacedDigit().weight(.semibold)).foregroundStyle(Theme.green)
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

struct NoteBox: View {
    let text: String
    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle").foregroundStyle(Theme.gold)
        }
        .font(.callout)
        .padding(10)
        .background(Theme.gold.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct SkipNote: View {
    var body: some View {
        Text("Not ready? Press Continue and finish this later in Settings.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

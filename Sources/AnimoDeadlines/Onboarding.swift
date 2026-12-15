import SwiftUI
import AppKit

/// First-launch setup quiz: a few questions configure the app, then each chosen account is connected in place.
struct OnboardingView: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var google: GoogleAuth
    @EnvironmentObject var apple: AppleCalendarService

    enum Step: Hashable {
        case welcome, sources, googleAccount, googleClient, changes, horizon, reports
        case connectCanvas, connectGoogle, connectApple, done

        var isQuestion: Bool {
            switch self {
            case .sources, .googleAccount, .googleClient, .changes, .horizon, .reports: return true
            default: return false
            }
        }
        var isConnect: Bool {
            switch self {
            case .connectCanvas, .connectGoogle, .connectApple: return true
            default: return false
            }
        }
    }
    enum AccountAnswer { case school, personal }
    enum ChangesAnswer { case readOnly, twoWay, twoWayCopy }

    @State private var stepIndex = 0
    @State private var picked: Set<SourceKind> = []
    @State private var accountAnswer: AccountAnswer?
    @State private var hasClient: Bool?
    @State private var changes: ChangesAnswer?
    @State private var horizon: OverviewRange?
    @State private var reportDay: ReportDay?
    @State private var dailyReport = true
    @State private var termStart = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    @State private var termEnd = Calendar.current.date(byAdding: .day, value: 75, to: Date()) ?? Date()

    @State private var token = ""
    @State private var feed = ""
    @State private var secret = ""
    @State private var canvasResult: String?
    @State private var googleResult: String?
    @State private var testing = false

    // MARK: Flow

    var usesGoogle: Bool { picked.contains(.gmail) || picked.contains(.google) || picked.contains(.classroom) }
    var usesCalendars: Bool { picked.contains(.google) || picked.contains(.apple) }

    var steps: [Step] {
        var s: [Step] = [.welcome, .sources]
        if usesGoogle { s += [.googleAccount, .googleClient] }
        if usesCalendars { s.append(.changes) }
        s.append(.horizon)
        s.append(.reports)
        if picked.contains(.canvas) { s.append(.connectCanvas) }
        if usesGoogle { s.append(.connectGoogle) }
        if picked.contains(.apple) { s.append(.connectApple) }
        s.append(.done)
        return s
    }

    var step: Step { steps[min(stepIndex, steps.count - 1)] }
    var questionSteps: [Step] { steps.filter { $0.isQuestion } }

    var canContinue: Bool {
        switch step {
        case .sources: return !picked.isEmpty
        case .googleAccount: return accountAnswer != nil
        case .googleClient: return hasClient != nil
        case .changes: return changes != nil
        case .horizon: return horizon != nil
        case .reports: return reportDay != nil
        default: return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 14)
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 20)
            }
            Divider()
            footer
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
        }
        .frame(width: 660, height: 620)
        .interactiveDismissDisabled()
        .onAppear(perform: prepare)
        .onChange(of: token) { _, v in Keychain.set(v.trimmed, for: .canvasToken) }
        .onChange(of: feed) { _, v in Keychain.set(v.trimmed, for: .canvasFeedURL) }
        .onChange(of: secret) { _, v in Keychain.set(v.trimmed, for: .googleClientSecret) }
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(headerLabel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.green)
            ProgressView(value: Double(stepIndex), total: Double(max(steps.count - 1, 1)))
                .tint(Theme.green)
        }
    }

    var headerLabel: String {
        if let i = questionSteps.firstIndex(of: step) { return "Question \(i + 1) of \(questionSteps.count)" }
        switch step {
        case .welcome: return "Welcome"
        case .connectCanvas: return "Connect AnimoSpace"
        case .connectGoogle: return "Connect Google"
        case .connectApple: return "Connect Apple Calendar"
        case .done: return "All set"
        default: return ""
        }
    }

    var footer: some View {
        HStack {
            if stepIndex > 0 && step != .done {
                Button("Back") { stepIndex -= 1 }
            }
            if step == .welcome {
                Button("Skip for now") { finish() }
            }
            Spacer()
            if step == .done {
                Button("Start using Animo Deadlines") { finish() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.green)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(nextLabel) { next() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.green)
                    .disabled(!canContinue)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    var nextLabel: String {
        if step == .welcome { return "Start the quiz" }
        if step.isConnect { return "Continue" }
        if step == .reports { return "Save my answers" }
        return "Next"
    }

    func next() {
        if step == .reports { applyAnswers() }
        if stepIndex < steps.count - 1 { stepIndex += 1 }
        if step == .done { Task { await engine.refresh() } }
    }

    func finish() {
        store.config.onboardingDone = true
        Task { await engine.refresh() }
    }

    func prepare() {
        token = Keychain.get(.canvasToken) ?? ""
        feed = Keychain.get(.canvasFeedURL) ?? ""
        secret = Keychain.get(.googleClientSecret) ?? ""
        let c = store.config
        var p: Set<SourceKind> = []
        if c.canvasEnabled { p.insert(.canvas) }
        if c.classroomEnabled { p.insert(.classroom) }
        if c.gmailEnabled { p.insert(.gmail) }
        if c.googleCalendarEnabled { p.insert(.google) }
        if c.appleEnabled { p.insert(.apple) }
        picked = p
    }

    func applyAnswers() {
        var c = store.config
        c.canvasEnabled = picked.contains(.canvas)
        c.classroomEnabled = picked.contains(.classroom)
        c.gmailEnabled = picked.contains(.gmail)
        c.googleCalendarEnabled = picked.contains(.google)
        c.appleEnabled = picked.contains(.apple)
        let twoWay = changes == .twoWay || changes == .twoWayCopy
        c.googleWriteEnabled = twoWay && picked.contains(.google)
        c.appleWriteEnabled = twoWay && picked.contains(.apple)
        if let h = horizon {
            c.overviewRange = h
            switch h {
            case .week: c.daysAhead = 7
            case .twoWeeks: c.daysAhead = 14
            case .term:
                c.termStart = termStart
                c.termEnd = termEnd
                let days = Calendar.current.dateComponents([.day], from: Date(), to: termEnd).day ?? 90
                c.daysAhead = min(180, max(14, days + 1))
            }
        }
        if let r = reportDay { c.reportDay = r }
        c.dailyReport = dailyReport
        store.config = c
    }

    // MARK: Steps

    @ViewBuilder var content: some View {
        switch step {
        case .welcome: welcomeStep
        case .sources: sourcesStep
        case .googleAccount: googleAccountStep
        case .googleClient: googleClientStep
        case .changes: changesStep
        case .horizon: horizonStep
        case .reports: reportsStep
        case .connectCanvas: connectCanvasStep
        case .connectGoogle: connectGoogleStep
        case .connectApple: connectAppleStep
        case .done: doneStep
        }
    }

    var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Let's set up Animo Deadlines").font(.largeTitle.bold())
            Text("Answer a few quick questions and the app sets itself up for how you study. It takes about three minutes, and you can change anything later in Settings.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                Label("Pick where your deadlines live", systemImage: "checklist")
                Label("Choose whether the app may change your calendars", systemImage: "arrow.left.arrow.right")
                Label("Connect each account right here", systemImage: "link")
            }
            .font(.body)
        }
    }

    var sourcesStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuestionTitle(title: "Where do your deadlines and events live?", subtitle: "Choose all that apply.")
            ForEach(SourceKind.services) { s in
                ChoiceCard(title: s.label, subtitle: blurb(s), symbol: s.symbol, selected: picked.contains(s), multi: true) {
                    if picked.contains(s) { picked.remove(s) } else { picked.insert(s) }
                }
            }
        }
    }

    func blurb(_ s: SourceKind) -> String {
        switch s {
        case .canvas: return "AnimoSpace assignments, quizzes and course events"
        case .classroom: return "Classwork from your Google Classroom classes"
        case .gmail: return "Deadlines mentioned in email, like org forms and registrar notices"
        case .google: return "Your Google Calendar, including class and holiday calendars"
        case .apple: return "Calendars in the Mac Calendar app, like iCloud"
        case .manual: return "Tasks you add yourself"
        }
    }

    var googleAccountStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuestionTitle(title: "Which Google account will you connect?",
                          subtitle: "Gmail, Classroom and Google Calendar all use the same sign-in.")
            ChoiceCard(title: "My DLSU account (@dlsu.edu.ph)",
                       subtitle: "School accounts are managed by DLSU, which can block personal apps. If that happens, there's a fallback for calendars.",
                       selected: accountAnswer == .school) { accountAnswer = .school }
            ChoiceCard(title: "A personal Google account", selected: accountAnswer == .personal) { accountAnswer = .personal }
        }
    }

    var googleClientStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuestionTitle(title: "Have you made a Google Cloud OAuth client before?",
                          subtitle: "Google asks every personal app to bring its own sign-in client. It's free, and you only do it once.")
            ChoiceCard(title: "Yes, I have a client ID and secret", selected: hasClient == true) { hasClient = true }
            ChoiceCard(title: "No, walk me through it", subtitle: "About 10 minutes, with step-by-step instructions on the connect screen.",
                       selected: hasClient == false) { hasClient = false }
        }
    }

    var changesStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuestionTitle(title: "Should Animo Deadlines be able to change your calendars?",
                          subtitle: "This is for Google Calendar and Apple Calendar. Canvas, Classroom and Gmail are always read-only.")
            ChoiceCard(title: "No, just show my events", subtitle: "Recommended to start. You can turn on two-way sync later.",
                       selected: changes == .readOnly) { changes = .readOnly }
            ChoiceCard(title: "Yes, two-way sync", subtitle: "Create, edit and delete events from the app. Deleting always asks first.",
                       selected: changes == .twoWay) { changes = .twoWay }
            if picked.contains(.canvas) {
                ChoiceCard(title: "Yes, and copy my Canvas deadlines into a calendar",
                           subtitle: "So deadlines show on your phone and watch too. Only the app's own copies are ever changed.",
                           selected: changes == .twoWayCopy) { changes = .twoWayCopy }
            }
        }
    }

    var horizonStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuestionTitle(title: "How far ahead do you want to plan?",
                          subtitle: "This sets your deadline list and the overview of completed, pending and missing tasks. Times are shown in Asia/Manila.")
            ChoiceCard(title: "This week", subtitle: "Focus on what's due in the next few days", selected: horizon == .week) { horizon = .week }
            ChoiceCard(title: "Two weeks", subtitle: "This week and next", selected: horizon == .twoWeeks) { horizon = .twoWeeks }
            ChoiceCard(title: "The whole term", subtitle: "Everything from the start of term to its last day", selected: horizon == .term) { horizon = .term }
            if horizon == .term {
                HStack(spacing: 16) {
                    DatePicker("Term starts", selection: $termStart, displayedComponents: .date)
                    DatePicker("Term ends", selection: $termEnd, in: PartialRangeFrom(termStart), displayedComponents: .date)
                }
                .environment(\.timeZone, store.timeZone)
                .padding(.top, 4)
            }
        }
    }

    var reportsStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuestionTitle(title: "When should your weekly shift report arrive?",
                          subtitle: "A short summary of your week on the rail. Each day gives you a different view.")
            ForEach(ReportDay.allCases) { d in
                ChoiceCard(title: d.title, subtitle: d.blurb, selected: reportDay == d) { reportDay = d }
            }
            Toggle(isOn: $dailyReport) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also send a short daily report").font(.body.weight(.semibold))
                    Text("Every evening at 8:00 PM: what you served today and what's due tomorrow.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .tint(Theme.green)
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 4)
        }
    }

    var connectCanvasStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionTitle(title: "Connect Canvas",
                          subtitle: "Whatever you paste is saved in your Mac's Keychain.")
            Picker("Connect with", selection: $store.config.canvasMode) {
                Text("Calendar feed link").tag(CanvasMode.icsFeed)
                Text("Access token").tag(CanvasMode.apiToken)
            }
            .pickerStyle(.segmented)
            Text(store.config.canvasMode == .icsFeed
                 ? "Recommended. Works even when your school doesn't let students create access tokens, as with DLSU's AnimoSpace."
                 : "Only if your school lets students create access tokens. A token also shows what you've already submitted.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if store.config.canvasMode == .icsFeed {
                Instructions(items: [
                    "Open Canvas (AnimoSpace) and go to Calendar.",
                    "At the bottom right of the calendar, click Calendar Feed.",
                    "Copy the link it shows. It ends in .ics.",
                    "Paste it below and click Test connection."
                ])
                if let u = URL(string: store.config.canvasBaseURL.trimmed + "/calendar") {
                    Link("Open Canvas calendar", destination: u)
                }
                SecureField("Paste your calendar feed link", text: $feed).textFieldStyle(.roundedBorder)
            } else {
                Instructions(items: [
                    "Open Canvas and go to Account → Settings.",
                    "Under Approved Integrations, click + New Access Token.",
                    "Name it “Animo Deadlines” and click Generate Token.",
                    "Paste your school's Canvas address and the token below."
                ])
                TextField("Canvas address, like https://your-school.instructure.com", text: $store.config.canvasBaseURL)
                    .textFieldStyle(.roundedBorder)
                SecureField("Paste your access token", text: $token).textFieldStyle(.roundedBorder)
            }
            HStack {
                Button(testing ? "Testing…" : "Test connection") {
                    testing = true
                    Task {
                        canvasResult = await engine.testCanvas()
                        testing = false
                    }
                }
                .disabled(testing || canvasInputEmpty)
                if let canvasResult { Text(canvasResult).font(.callout).lineLimit(3) }
            }
            if store.config.canvasMode == .icsFeed {
                NoteBox(text: "The feed has every due date and course event, but not what you've submitted. Tick tasks off in the app as you finish them.")
            }
            SkipNote()
        }
    }

    var googleAPIs: String {
        var apis: [String] = []
        if picked.contains(.gmail) { apis.append("Gmail API") }
        if picked.contains(.classroom) { apis.append("Google Classroom API") }
        if picked.contains(.google) { apis.append("Google Calendar API") }
        return ListFormatter.localizedString(byJoining: apis)
    }

    var connectGoogleStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionTitle(title: "Connect Google", subtitle: "You approve access in your browser. Gmail and Classroom are read-only.")
            if hasClient == false {
                Instructions(items: [
                    "Open Google Cloud Console and create a project, for example “Animo Deadlines”.",
                    "In APIs & Services → Library, enable the \(googleAPIs).",
                    "In Google Auth Platform → Branding, enter an app name and your email.",
                    "In Audience, choose External and add your Google address as a test user.",
                    "In Clients, click Create client and choose Desktop app.",
                    "Copy the Client ID and Client secret into the boxes below."
                ])
                Link("Open Google Cloud Console", destination: URL(string: "https://console.cloud.google.com/apis/credentials")!)
            }
            TextField("Client ID", text: $store.config.googleClientID).textFieldStyle(.roundedBorder)
            SecureField("Client secret", text: $secret).textFieldStyle(.roundedBorder)
            if accountAnswer == .school {
                NoteBox(text: "If Google says this app is blocked by your school, you can still read Google Calendar from its secret iCal address in Settings → Google. Classroom due dates also appear in each class's calendar in Google Calendar.")
            }
            HStack(spacing: 12) {
                Button(google.isConnected ? "Reconnect" : "Connect Google account") { connectGoogle() }
                    .disabled(google.busy || store.config.googleClientID.trimmed.isEmpty || secret.trimmed.isEmpty)
                if google.isConnected {
                    Label(google.email ?? "Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
                }
            }
            if let googleResult { Text(googleResult).font(.callout) }
            SkipNote()
        }
    }

    func connectGoogle() {
        Keychain.set(secret.trimmed, for: .googleClientSecret)
        googleResult = "Finish signing in with your browser…"
        Task {
            do {
                try await google.connect()
                googleResult = "Connected."
                await engine.loadGoogleCalendars()
            } catch {
                googleResult = error.localizedDescription
            }
        }
    }

    var connectAppleStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuestionTitle(title: "Connect Apple Calendar", subtitle: "macOS will ask whether Animo Deadlines can use your calendars.")
            HStack(spacing: 12) {
                if apple.hasAccess {
                    Label("Access allowed", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
                } else if apple.status == .denied {
                    Text("Access was turned down.")
                    Button("Open Privacy & Security") { AppleCalendarService.openPrivacySettings() }
                } else {
                    Button("Allow Calendar access") { Task { await apple.requestAccess() } }
                }
            }
            Text("You can choose which calendars to show in Settings → Apple Calendar.").font(.callout).foregroundStyle(.secondary)
            SkipNote()
        }
    }

    func isReady(_ s: SourceKind) -> Bool {
        switch s {
        case .canvas:
            return store.config.canvasMode == .apiToken ? Keychain.get(.canvasToken) != nil : Keychain.get(.canvasFeedURL) != nil
        case .classroom, .gmail:
            return google.isConnected
        case .google:
            return google.isConnected || (store.config.googleICSFallback && Keychain.get(.googleICSURL) != nil)
        case .apple:
            return apple.hasAccess
        case .manual:
            return true
        }
    }

    var canvasInputEmpty: Bool {
        store.config.canvasMode == .icsFeed ? feed.trimmed.isEmpty : token.trimmed.isEmpty
    }

    var changesSummary: String {
        if changes == .twoWay || changes == .twoWayCopy { return "Two-way sync is on for your calendars" }
        return "Read-only: nothing in your accounts is changed"
    }

    var overviewSummary: String {
        "Overview: " + store.config.overviewRange.title.lowercased() + ", times in " + store.config.timeZoneID
    }

    var reportSummary: String {
        let base: String = "Shift report: " + store.config.reportDay.title.lowercased()
        return store.config.dailyReport ? base + ", plus a daily report at 8:00 PM" : base
    }

    var doneStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You're all set").font(.largeTitle.bold())
            Text("Here's your setup. Anything not connected yet can be finished in Settings.")
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(picked.sorted(by: { $0.rank < $1.rank })) { s in
                    HStack {
                        Image(systemName: s.symbol).foregroundStyle(s.color).frame(width: 22)
                        Text(s.label)
                        Spacer()
                        if isReady(s) {
                            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
                        } else {
                            Text("Finish in Settings").foregroundStyle(Theme.gold)
                        }
                    }
                    .padding(.vertical, 8)
                    Divider()
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Label(changesSummary, systemImage: "arrow.left.arrow.right")
                Label(overviewSummary, systemImage: "chart.bar")
                Label(reportSummary, systemImage: "doc.text")
                if changes == .twoWayCopy {
                    Label("Pick the calendar for Canvas copies in Settings once it's connected", systemImage: "doc.on.doc")
                }
            }
            .font(.callout)
            Text("You can take this quiz again from Settings → General.").font(.caption).foregroundStyle(.secondary)
        }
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

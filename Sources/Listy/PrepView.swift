import SwiftUI

/// Exam Prep: every quiz and exam coming up, each with what was gathered for it.
struct PrepView: View {
    @Binding var selection: DeadlineGroup?
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var engine: SyncEngine
    @AppStorage("prepSelection") private var prepSelection: String = ""

    var body: some View {
        Group {
            if let g = current {
                HStack(spacing: 0) {
                    list.frame(width: 272)
                    PrepPackView(pack: pack(for: g), selection: $selection)
                        .id(g.taskKey)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                nothing.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if session.isSignedIn { await library.refresh(session: session) }
        }
    }

    /// No quiz or exam to show: there are none, or this is what's in the way.
    private var nothing: some View {
        let tasks = EmptyReason.now(engine: engine, store: store, session: session)
        // (With a token or a calendar address there's nothing to sign in to.)
        let signedOut: Bool = !engine.demo && EmptyReason.mustSignIn(store, session)
        let why = PrepEmpty.why(tasks: tasks, signedOut: signedOut, library: library)
        return WhyEmpty(why: why, symbol: "graduationcap", title: "No quizzes or exams",
                        message: "Each one gets a prep pack here, up to six weeks ahead.") { fix($0) }
    }

    private func fix(_ why: EmptyReason) {
        if why != .signIn, library.problem != nil {
            Task { await library.refresh(session: session, force: true) }
        }
        EmptyFix.run(why)
    }

    private var current: DeadlineGroup? {
        kitchen.exams.first { $0.taskKey == prepSelection } ?? kitchen.exams.first
    }

    private func pack(for g: DeadlineGroup) -> PrepPack {
        let mail = engine.groups.flatMap { $0.entries }.filter { $0.source == .gmail }
        return PrepBuilder.build(group: g, library: library.library(for: g.course), mail: mail,
                                 headsUpDays: store.config.examHeadsUpDays, cal: store.calendar)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xs) {
                gathering
                ForEach(kitchen.exams) { g in
                    let on: Bool = g.taskKey == current?.taskKey
                    Button { prepSelection = g.taskKey } label: { ExamListRow(group: g, selected: on) }
                        .buttonStyle(RowStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(Space.s)
        }
        .scrollIndicators(.never)
        .background(store.cardFill, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
        .padding(Space.s)
    }

    /// How the gathering is going: under way, waiting for you to sign in, or what went wrong. Nothing when all's well.
    @ViewBuilder private var gathering: some View {
        if library.loading {
            WaitingLine(text: "Gathering…").padding(Space.m)
        } else if session.needsSignIn && !engine.demo {
            PrepNote(symbol: "graduationcap", text: "Sign in to AnimoSpace for news, files and recordings.", button: "Sign in") { session.showingSignIn = true }
        } else if let problem = library.problem {
            PrepNote(symbol: "exclamationmark.triangle", text: problem, button: "Try again") {
                Task { await library.refresh(session: session, force: true) }
            }
        }
    }
}

/// Why there's nothing on Exam Prep. "No quizzes or exams" is only for when both your tasks and what AnimoSpace has for them
/// could be read.
enum PrepEmpty {
    /// `tasks`: why there are no tasks to look through. `read`: whether anything was ever gathered (then a problem with some of
    /// it isn't the reason).
    static func why(tasks: EmptyReason, signedOut: Bool, gathering: Bool, read: Bool, problem: String?) -> EmptyReason {
        if tasks != .clear { return tasks }
        if signedOut { return .signIn }
        if gathering { return .reading }
        if let problem, !read { return .trouble(problem) }
        return .clear
    }

    @MainActor static func why(tasks: EmptyReason, signedOut: Bool, library: LibraryStore) -> EmptyReason {
        why(tasks: tasks, signedOut: signedOut, gathering: library.loading, read: library.updated != nil, problem: library.problem)
    }
}

/// What stands between you and your packs, and the one button for it.
private struct PrepNote: View {
    let symbol: String
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(text, systemImage: symbol)
                .font(.callout)
                .lineLimit(5)
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .padding(.bottom, Space.xs)
    }
}

struct ExamListRow: View {
    let group: DeadlineGroup
    let selected: Bool
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(group.title).font(.system(size: 13, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(metaLine(group.course, Fmt(tz: store.timeZone).string(group.start, "EEE MMM d")))
                    .font(.caption)
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.s)
            Chip(text: Countdown.text(to: group.due(cal: store.calendar)), color: Countdown.color(to: group.due(cal: store.calendar))).fixedSize()
        }
        .padding(Space.m)
        .background(selected ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }
}

/// How a fact about a quiz is shown: "Time limit: 45 minutes" becomes a clock and "45 minutes".
enum PrepFact {
    static func look(_ fact: String) -> (symbol: String, text: String) {
        let f = fact.lowercased()
        if f.hasPrefix("time limit: ") { return ("clock", String(fact.dropFirst("time limit: ".count))) }
        if f.contains("question") { return ("list.number", fact) }
        if f.contains("attempt") { return ("arrow.counterclockwise", fact) }
        if f.contains("point") { return ("star", fact) }
        return ("info.circle", fact)
    }
}

/// One quiz or exam's prep pack.
struct PrepPackView: View {
    let pack: PrepPack
    @Binding var selection: DeadlineGroup?
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var downloader: PrepDownloader
    @EnvironmentObject var library: LibraryStore
    @Environment(\.openURL) private var openURL
    @State private var showAllFiles = false

    var body: some View {
        let fmt = Fmt(tz: store.timeZone)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                top(fmt)
                if !pack.details.isEmpty || !pack.coverage.isEmpty { covers }
                news(fmt)
                files
                recordings
                if !pack.hasMaterials { nothingYet }
            }
            .padding(EdgeInsets(top: Space.xl, leading: Space.l, bottom: Space.page, trailing: Space.page))
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: The top

    private func top(_ fmt: Fmt) -> some View {
        let g = pack.group
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Text(metaLine(g.course, g.kind)).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet).lineLimit(1)
                Chip(text: Countdown.text(to: g.due(cal: store.calendar)), color: Countdown.color(to: g.due(cal: store.calendar))).fixedSize()
            }
            Text(g.title).font(.pageTitle).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            HStack(spacing: Space.l) {
                Label(fmt.string(g.start, g.allDay ? "EEE, MMM d" : "EEE, MMM d, h:mm a"), systemImage: "calendar")
                if let from = pack.reviewFrom { Label("Review from " + fmt.string(from, "EEE, MMM d"), systemImage: "book") }
            }
            .font(.callout)
            .foregroundStyle(Theme.quiet)
            .lineLimit(1)
            actions(fmt)
            if let lost = job?.problems, job?.finished == true, !lost.isEmpty { unsaved(lost, fmt) }
        }
        .readable()
    }

    private var job: PrepDownloader.Job? { downloader.jobs[pack.id] }

    /// The pack's folder once it's been saved: in this session, or earlier (by you or automatically).
    private func savedFolder(_ fmt: Fmt) -> URL? {
        if let folder = job?.folder, job?.finished == true { return folder }
        let folder = downloader.folder(for: pack, fmt: fmt)
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("Prep sheet.md").path) ? folder : nil
    }

    private func save(_ fmt: Fmt) {
        Task { await downloader.download(pack, session: session, fmt: fmt) }
    }

    private func actions(_ fmt: Fmt) -> some View {
        HStack(spacing: Space.s) {
            if let j = job, !j.finished {
                ProgressView(value: Double(j.done), total: Double(max(j.total, 1))).frame(width: 140)
                Text("\(j.done) of \(j.total)").font(.caption.monospacedDigit()).foregroundStyle(Theme.quiet)
            } else {
                Button { save(fmt) } label: {
                    Label(saveWords, systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("Saves the files and a one-page prep sheet into a folder on this Mac")
            }
            if let folder = savedFolder(fmt) {
                IconButton(symbol: "folder", name: "Show in Finder") { Storage.reveal(folder) }
            }
            IconButton(symbol: "info.circle", name: "Details") { selection = pack.group }
        }
        .padding(.top, Space.xs)
    }

    private var saveWords: String {
        switch pack.files.count {
        case 0: return "Save the prep sheet"
        case 1: return "Save 1 file"
        default: return "Save \(pack.files.count) files"
        }
    }

    /// Some of it didn't come down: how much, and one more go.
    private func unsaved(_ lost: [String], _ fmt: Fmt) -> some View {
        HStack(spacing: Space.s) {
            Label(lost.count == 1 ? "1 file didn't save" : "\(lost.count) files didn't save", systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(Theme.late)
                .help(lost.joined(separator: "\n"))
            IconButton(symbol: "arrow.clockwise", name: "Try again", size: 26) { save(fmt) }
        }
    }

    // MARK: What was gathered

    private var covers: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading("What it covers", symbol: "list.clipboard")
            if !pack.details.isEmpty {
                FlowLayout(spacing: Space.s) {
                    ForEach(pack.details, id: \.self) { d in fact(d) }
                }
            }
            ForEach(pack.coverage, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Circle().fill(Theme.ink).frame(width: 5, height: 5).offset(y: -2).accessibilityHidden(true)
                    Text(line).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card()
    }

    private func fact(_ d: String) -> some View {
        let look = PrepFact.look(d)
        return Chip(text: look.text, symbol: look.symbol)
    }

    @ViewBuilder private func news(_ fmt: Fmt) -> some View {
        if !pack.news.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                heading("News", "megaphone", pack.news.count)
                ForEach(pack.news) { n in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.s) {
                            Text(n.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(2)
                            Spacer(minLength: Space.s)
                            Text(metaLine(n.from, n.posted.map { fmt.string($0, "MMM d") })).font(.caption).foregroundStyle(Theme.quiet).fixedSize()
                            if let u = safeLink(n.url) {
                                IconButton(symbol: "arrow.up.right", name: "Open it", size: 24) { openURL(u) }
                            }
                        }
                        Text(n.text).font(.callout).foregroundStyle(Theme.quiet).lineLimit(6).textSelection(.enabled)
                    }
                    if n.id != pack.news.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    @ViewBuilder private var files: some View {
        if !pack.files.isEmpty || !pack.otherFiles.isEmpty {
            VStack(alignment: .leading, spacing: Space.xxs) {
                heading("Files", "doc.on.doc", pack.files.count).padding(.bottom, Space.xs)
                ForEach(pack.files) { f in file(f) }
                if !pack.otherFiles.isEmpty {
                    DisclosureGroup(isExpanded: $showAllFiles) {
                        ForEach(pack.otherFiles) { f in file(f) }
                    } label: {
                        Text("\(pack.otherFiles.count) more from this course").font(.callout).foregroundStyle(Theme.quiet)
                    }
                    .padding(.top, Space.xs)
                }
            }
            .card()
        }
    }

    private func file(_ f: StudyFile) -> some View {
        PrepRow(symbol: icon(for: f.name), title: f.name, detail: f.module, link: safeLink(f.pageURL ?? f.directURL), open: "Open in AnimoSpace")
    }

    private func icon(for name: String) -> String {
        let n = name.lowercased()
        if n.hasSuffix(".pdf") { return "doc.richtext" }
        if n.hasSuffix(".ppt") || n.hasSuffix(".pptx") || n.hasSuffix(".key") { return "rectangle.on.rectangle" }
        if n.hasSuffix(".doc") || n.hasSuffix(".docx") { return "doc.text" }
        if n.hasSuffix(".xls") || n.hasSuffix(".xlsx") { return "tablecells" }
        if [".mp4", ".mov", ".m4v"].contains(where: { n.hasSuffix($0) }) { return "film" }
        return "doc"
    }

    @ViewBuilder private var recordings: some View {
        if !pack.recordings.isEmpty {
            VStack(alignment: .leading, spacing: Space.xxs) {
                heading("Recordings", "play.rectangle", pack.recordings.count).padding(.bottom, Space.xs)
                ForEach(pack.recordings) { r in
                    PrepRow(symbol: "play.circle", title: r.title, detail: r.kind, link: safeLink(r.url), open: "Watch")
                }
            }
            .card()
        }
    }

    private var nothingYet: some View {
        Group {
            if session.needsSignIn {
                EmptyState(symbol: "tray", title: "Nothing gathered yet", actionTitle: "Sign in to AnimoSpace") { session.showingSignIn = true }
            } else {
                // (The button for a problem is beside the list.)
                switch PrepEmpty.why(tasks: .clear, signedOut: false, library: library) {
                case .reading: WaitingLine(text: "Gathering…").padding(Space.xl).frame(maxWidth: .infinity)
                case .trouble: EmptyState(symbol: "exclamationmark.triangle", title: "Couldn't gather anything yet")
                case .clear, .signIn: EmptyState(symbol: "tray", title: "Nothing yet", message: "It fills up as your teacher posts things.")
                }
            }
        }
        .card()
    }

    private func heading(_ title: String, _ symbol: String, _ n: Int) -> some View {
        SectionHeading(title: title, symbol: symbol) {
            if n > 0 { Text("\(n)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.quiet) }
        }
    }
}

/// A file or a recording. The whole line opens it, when there's somewhere to go.
private struct PrepRow: View {
    let symbol: String
    let title: String
    let detail: String?
    let link: URL?
    /// What opening it does.
    let open: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let link {
            Button { openURL(link) } label: { line(goes: true) }
                .buttonStyle(RowStyle())
                .help(open)
        } else {
            line(goes: false)
        }
    }

    private func line(goes: Bool) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol).foregroundStyle(Theme.ink).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout).lineLimit(1).truncationMode(.middle)
                if let detail { Text(detail).font(.caption).foregroundStyle(Theme.quiet).lineLimit(1) }
            }
            Spacer(minLength: Space.s)
            if goes { Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.quiet).accessibilityHidden(true) }
        }
        .padding(.vertical, Space.xs + 1)
        .padding(.horizontal, Space.s)
    }
}

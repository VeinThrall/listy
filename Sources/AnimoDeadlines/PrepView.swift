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
        HStack(spacing: 0) {
            list
                .frame(width: 300)
            Divider()
            Group {
                if let g = current {
                    PrepPackView(pack: pack(for: g), selection: $selection)
                        .id(g.taskKey)
                } else {
                    EmptyState(symbol: "graduationcap", title: "No quizzes or exams coming up",
                               message: "When AnimoSpace, Classroom or your own tasks list a quiz or exam in the next six weeks, its prep pack appears here.")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            if session.isSignedIn { await library.refresh(session: session) }
        }
    }

    var current: DeadlineGroup? {
        kitchen.exams.first { $0.taskKey == prepSelection } ?? kitchen.exams.first
    }

    func pack(for g: DeadlineGroup) -> PrepPack {
        let mail = engine.groups.flatMap { $0.entries }.filter { $0.source == .gmail }
        return PrepBuilder.build(group: g, library: library.library(for: g.course), mail: mail,
                                 headsUpDays: store.config.examHeadsUpDays, cal: store.calendar)
    }

    var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Exam Prep").font(.pageTitle)
                Text(statusLine).font(.callout).foregroundStyle(.secondary)
            }
            .padding(Space.xl)
            if !session.isSignedIn && !engine.demo {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Sign in to AnimoSpace and the app gathers announcements, files and recordings for each quiz and exam.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Sign in to AnimoSpace") { session.showingSignIn = true }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
                .card()
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.l)
            }
            Toggle(isOn: $store.config.autoPrep) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Get packs ready on their own").font(.rounded(13, .semibold))
                    Text("Downloads each pack once its review days start.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Theme.green)
            .padding(.horizontal, Space.xl)
            .padding(.bottom, Space.m)
            ScrollView {
                VStack(spacing: Space.xs) {
                    ForEach(kitchen.exams) { g in
                        let on = g.taskKey == current?.taskKey
                        Button { prepSelection = g.taskKey } label: {
                            ExamListRow(group: g, selected: on)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Space.m)
                .padding(.bottom, Space.l)
            }
        }
    }

    var statusLine: String {
        if library.loading { return "Gathering from AnimoSpace…" }
        if let u = library.updated { return "Gathered " + Fmt(tz: store.timeZone).string(u, "MMM d, h:mm a") }
        return kitchen.exams.count == 1 ? "1 coming up" : "\(kitchen.exams.count) coming up"
    }
}

struct ExamListRow: View {
    let group: DeadlineGroup
    let selected: Bool
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(group.title).font(.rounded(14, .semibold)).lineLimit(2)
                Text(metaLine(group.course, Fmt(tz: store.timeZone).string(group.start, "EEE MMM d")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.s)
            Chip(text: Countdown.text(to: group.start), color: Countdown.color(to: group.start))
        }
        .padding(Space.m)
        .background(selected ? Theme.mint : Color.clear, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// One quiz or exam's prep pack.
struct PrepPackView: View {
    let pack: PrepPack
    @Binding var selection: DeadlineGroup?
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var downloader: PrepDownloader
    @State private var showAllFiles = false

    var body: some View {
        let g = pack.group
        let fmt = Fmt(tz: store.timeZone)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.s) {
                        if let c = g.course { Chip(text: c, color: Theme.blue) }
                        Chip(text: g.kind, color: Theme.purple)
                        Chip(text: Countdown.text(to: g.start), color: Countdown.color(to: g.start), symbol: "clock")
                    }
                    Text(g.title).font(.pageTitle).fixedSize(horizontal: false, vertical: true)
                    Text(whenLine(fmt))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    actions
                }

                if !pack.details.isEmpty || !pack.coverage.isEmpty {
                    VStack(alignment: .leading, spacing: Space.m) {
                        SectionHeading("What to expect", symbol: "list.clipboard")
                        if !pack.details.isEmpty {
                            HStack(spacing: Space.s) {
                                ForEach(pack.details, id: \.self) { d in Chip(text: d, color: Theme.green) }
                            }
                        }
                        ForEach(pack.coverage, id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                                Text("•").foregroundStyle(Theme.ink)
                                Text(line).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .card()
                }

                newsSection(fmt)
                filesSection
                recordingsSection

                if !pack.hasMaterials {
                    if session.isSignedIn {
                        EmptyState(symbol: "tray", title: "Nothing gathered yet",
                                   message: "No announcements, files or recordings mention this one yet. Check back closer to the date.")
                            .card()
                    } else {
                        EmptyState(symbol: "tray", title: "Nothing gathered yet",
                                   message: "Sign in to AnimoSpace to gather announcements, files and recordings for this.",
                                   actionTitle: "Sign in to AnimoSpace", action: signIn)
                            .card()
                    }
                }
            }
            .padding(Space.page)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var job: PrepDownloader.Job? { downloader.jobs[pack.id] }

    /// The pack's folder once it's been saved: in this session, or earlier (by you or automatically).
    func savedFolder(_ fmt: Fmt) -> URL? {
        if let folder = job?.folder, job?.finished == true { return folder }
        let folder = downloader.folder(for: pack, fmt: fmt)
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("Prep sheet.md").path) ? folder : nil
    }

    func signIn() { session.showingSignIn = true }

    func whenLine(_ fmt: Fmt) -> String {
        let g = pack.group
        let when: String = fmt.string(g.start, g.allDay ? "EEEE, MMMM d" : "EEEE, MMMM d 'at' h:mm a")
        guard let r = pack.reviewFrom else { return when }
        return when + " · start reviewing " + fmt.string(r, "EEE MMM d")
    }

    var actions: some View {
        let fmt = Fmt(tz: store.timeZone)
        return HStack(spacing: Space.s) {
            if let j = job, !j.finished {
                ProgressView(value: Double(j.done), total: Double(max(j.total, 1)))
                    .frame(width: 140)
                Text("Saving \(j.done) of \(j.total)…").font(.caption).foregroundStyle(.secondary)
            } else {
                Button {
                    Task { await downloader.download(pack, session: session, fmt: fmt) }
                } label: {
                    Label(pack.files.isEmpty ? "Save prep sheet" : "Download all (\(pack.files.count) files)", systemImage: "arrow.down.circle")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("Saves the files and a one-page prep sheet into a folder on this Mac")
            }
            if let folder = savedFolder(fmt) {
                Button { Storage.reveal(folder) } label: { Label("Show in Finder", systemImage: "folder") }
                    .buttonStyle(PillButtonStyle())
            }
            Button("Details") { selection = pack.group }
                .buttonStyle(PillButtonStyle())
        }
        .padding(.top, Space.xs)
    }

    @ViewBuilder
    func newsSection(_ fmt: Fmt) -> some View {
        if !pack.news.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                SectionHeading(title: "News", symbol: "megaphone") {
                    Chip(text: "\(pack.news.count)", color: Theme.blue)
                }
                ForEach(pack.news) { n in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.s) {
                            Text(n.title).font(.rounded(14, .semibold))
                            Spacer(minLength: Space.s)
                            Text(metaLine(n.from, n.posted.map { fmt.string($0, "MMM d") })).font(.caption).foregroundStyle(.secondary)
                            if let u = safeLink(n.url) {
                                Link(destination: u) { Image(systemName: "arrow.up.right.square") }
                            }
                        }
                        Text(n.text)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(6)
                            .textSelection(.enabled)
                    }
                    if n.id != pack.news.last?.id { Divider() }
                }
            }
            .card()
        }
    }

    @ViewBuilder
    var filesSection: some View {
        if !pack.files.isEmpty || !pack.otherFiles.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeading(title: "Files", symbol: "doc.on.doc") {
                    Chip(text: "\(pack.files.count)", color: Theme.green)
                }
                ForEach(pack.files) { f in fileRow(f) }
                if !pack.otherFiles.isEmpty {
                    DisclosureGroup(isExpanded: $showAllFiles) {
                        ForEach(pack.otherFiles) { f in fileRow(f) }
                    } label: {
                        Text("Other course files (\(pack.otherFiles.count))").font(.callout)
                    }
                }
            }
            .card()
        }
    }

    func fileRow(_ f: StudyFile) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: icon(for: f.name)).foregroundStyle(Theme.ink).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(f.name).font(.callout).lineLimit(1)
                if let m = f.module { Text(m).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: Space.s)
            if let u = safeLink(f.pageURL ?? f.directURL) {
                Link(destination: u) { Image(systemName: "arrow.up.right.square") }
                    .help("Open in AnimoSpace")
            }
        }
        .padding(.vertical, Space.xxs)
    }

    func icon(for name: String) -> String {
        let n = name.lowercased()
        if n.hasSuffix(".pdf") { return "doc.richtext" }
        if n.hasSuffix(".ppt") || n.hasSuffix(".pptx") || n.hasSuffix(".key") { return "rectangle.on.rectangle" }
        if n.hasSuffix(".doc") || n.hasSuffix(".docx") { return "doc.text" }
        if n.hasSuffix(".xls") || n.hasSuffix(".xlsx") { return "tablecells" }
        if [".mp4", ".mov", ".m4v"].contains(where: { n.hasSuffix($0) }) { return "film" }
        return "doc"
    }

    @ViewBuilder
    var recordingsSection: some View {
        if !pack.recordings.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeading(title: "Recordings", symbol: "play.rectangle") {
                    Chip(text: "\(pack.recordings.count)", color: Theme.orange)
                }
                ForEach(pack.recordings) { r in
                    HStack(spacing: Space.m) {
                        Image(systemName: "play.circle.fill").foregroundStyle(Theme.orange).frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.title).font(.callout).lineLimit(1)
                            Text(r.kind).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: Space.s)
                        if let u = safeLink(r.url) {
                            Link("Watch", destination: u).font(.callout)
                        }
                    }
                    .padding(.vertical, Space.xxs)
                }
            }
            .card()
        }
    }
}

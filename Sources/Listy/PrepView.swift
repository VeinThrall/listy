import SwiftUI

/// Exam Prep: every quiz and exam coming up, each with what was gathered for it.
struct PrepView: View {
    @Binding var selection: DeadlineGroup?
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var school: SchoolCalendar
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
    }

    /// No quiz or exam to show: there are none, or this is what's in the way.
    private var nothing: some View {
        WhyEmpty(why: EmptyReason.now(engine: engine, store: store, school: school), symbol: "graduationcap", title: "No quizzes or exams",
                 message: "Each one gets a prep pack here, up to six weeks ahead.") { EmptyFix.run($0) }
    }

    private var current: DeadlineGroup? {
        kitchen.exams.first { $0.taskKey == prepSelection } ?? kitchen.exams.first
    }

    private func pack(for g: DeadlineGroup) -> PrepPack {
        PrepBuilder.build(group: g, mail: engine.mail, headsUpDays: store.config.examHeadsUpDays, cal: store.calendar)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xs) {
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

/// One quiz or exam's prep pack.
struct PrepPackView: View {
    let pack: PrepPack
    @Binding var selection: DeadlineGroup?
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var saver: PrepSaver
    @Environment(\.openURL) private var openURL

    var body: some View {
        let fmt = Fmt(tz: store.timeZone)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                top(fmt)
                if !pack.coverage.isEmpty { covers }
                news(fmt)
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
            if let problem = saver.problems[pack.id] { HelpText("It didn't save: " + problem, tint: Theme.late) }
        }
        .readable()
    }

    /// The pack's folder once its sheet has been saved, by you or automatically.
    private func savedFolder(_ fmt: Fmt) -> URL? {
        let folder = saver.folder(for: pack, fmt: fmt)
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent(PrepSaver.sheetName).path) ? folder : nil
    }

    private func actions(_ fmt: Fmt) -> some View {
        HStack(spacing: Space.s) {
            Button { saver.save(pack, fmt: fmt) } label: {
                Label("Save the prep sheet", systemImage: "arrow.down.circle.fill")
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .help("Saves all of this on one page, in a folder on this Mac")
            if let folder = savedFolder(fmt) {
                IconButton(symbol: "folder", name: "Show in Finder") { Storage.reveal(folder) }
            }
            IconButton(symbol: "info.circle", name: "Details") { selection = pack.group }
        }
        .padding(.top, Space.xs)
    }

    // MARK: What was gathered

    private var covers: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading("What it covers", symbol: "list.clipboard")
            ForEach(pack.coverage, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Circle().fill(Theme.ink).frame(width: 5, height: 5).offset(y: -2).accessibilityHidden(true)
                    Text(line).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card()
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
        EmptyState(symbol: "tray", title: "Nothing yet",
                   message: "It looks in the instructions on AnimoSpace, and in your Gmail if it's connected.")
            .card()
    }

    private func heading(_ title: String, _ symbol: String, _ n: Int) -> some View {
        SectionHeading(title: title, symbol: symbol) {
            if n > 0 { Text("\(n)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.quiet) }
        }
    }
}

/// A recording. The whole line opens it, when there's somewhere to go.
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

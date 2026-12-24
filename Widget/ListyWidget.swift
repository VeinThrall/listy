import WidgetKit
import SwiftUI
import AppIntents

// Desktop and Notification Center widgets. They read the snapshot the app writes to the shared App Group container,
// so the app must be running (or have run recently) for them to stay current.

private func wColor(_ hex: UInt32) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
}

private let green = wColor(0x00703C)
private let blue = wColor(0x2166CC)
private let red = wColor(0xB8291E)

/// The ○ button on a widget row. Runs in the widget, without opening the app (macOS 14 interactive widgets).
struct ServeTicketIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark task done"
    static let description = IntentDescription("Marks a ticket as done in Listy.")
    static let isDiscoverable: Bool = false

    @Parameter(title: "Ticket")
    var key: String

    init() {}

    init(key: String) {
        self.key = key
    }

    func perform() async throws -> some IntentResult {
        WidgetInbox.append(key)
        SharedContainer.markServed(key)
        return .result()
    }
}

struct AnimoEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot
    let connected: Bool
}

struct AnimoProvider: TimelineProvider {
    func placeholder(in context: Context) -> AnimoEntry {
        AnimoEntry(date: Date(), snap: .sample, connected: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (AnimoEntry) -> Void) {
        completion(load(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AnimoEntry>) -> Void) {
        // The app also asks for a reload after every sync and every tick.
        completion(Timeline(entries: [load(preview: false)], policy: .after(Date().addingTimeInterval(15 * 60))))
    }

    private func load(preview: Bool) -> AnimoEntry {
        if let s = SharedContainer.read() { return AnimoEntry(date: Date(), snap: s, connected: true) }
        return AnimoEntry(date: Date(), snap: preview ? .sample : .empty, connected: preview)
    }
}

@main
struct ListyWidgetBundle: WidgetBundle {
    var body: some Widget {
        ListyWidget()
    }
}

struct ListyWidget: Widget {
    let kind = "ListyWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AnimoProvider()) { entry in
            ListyWidgetView(entry: entry)
                .widgetURL(URL(string: "listy://open"))
        }
        .configurationDisplayName("Listy")
        .description("What's due next. Click ○ to serve a ticket without opening the app.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct ListyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AnimoEntry

    var body: some View {
        Group {
            if !entry.connected {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "graduationcap").font(.title2).foregroundStyle(green)
                    Text("Open Listy").font(.headline)
                    Text("The widget fills in after the app's first sync.").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                switch family {
                case .systemSmall: small
                case .systemMedium: medium
                default: large
                }
            }
        }
        .containerBackground(for: .widget) { Color(nsColor: .windowBackgroundColor) }
    }

    private var snap: WidgetSnapshot { entry.snap }

    private func fmt(_ d: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_PH")
        f.timeZone = TimeZone(identifier: snap.timeZoneID) ?? .current
        f.dateFormat = format
        return f.string(from: d)
    }

    private func when(_ i: WidgetItem) -> String {
        // ("Fri 3:00 PM" is this week's.)
        let soon = i.due.timeIntervalSinceNow < 6 * 86_400
        return fmt(i.due, i.allDay || !soon ? "EEE MMM d" : "EEE h:mm a")
    }

    private var counts: some View {
        HStack(spacing: 6) {
            count(snap.completed, "Done", green)
            count(snap.pending, "Pending", blue)
            count(snap.missing, "Missed", red)
        }
    }

    private func count(_ n: Int, _ label: String, _ c: Color) -> some View {
        VStack(spacing: 0) {
            Text("\(n)").font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(c)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(c.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }

    private var progress: some View {
        ProgressView(value: Double(snap.completed), total: Double(max(snap.total, 1)))
            .tint(green)
    }

    private func row(_ i: WidgetItem, missing: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Button(intent: ServeTicketIntent(key: i.id)) {
                Image(systemName: "circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Done")
            .accessibilityLabel("Mark done: " + i.title)
            RoundedRectangle(cornerRadius: 1).fill(wColor(i.colorHex)).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(i.title).font(.caption.weight(.semibold)).lineLimit(1)
                Text(detail(i, missing: missing))
                    .font(.caption2)
                    .foregroundStyle(missing ? red : Color.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func detail(_ i: WidgetItem, missing: Bool) -> String {
        let when: String = missing ? "Missed " + fmt(i.due, "MMM d") : self.when(i)
        guard let course = i.course, !course.isEmpty else { return when }
        return course + " · " + when
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(snap.rangeTitle).font(.caption.weight(.semibold)).foregroundStyle(green)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(snap.pending)").font(.system(size: 34, weight: .bold, design: .rounded))
                Text("to do").font(.caption).foregroundStyle(.secondary)
            }
            progress
            if let next = snap.upcoming.first {
                Text(next.title).font(.caption.weight(.semibold)).lineLimit(2)
                Text(when(next)).font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("All caught up").font(.caption).foregroundStyle(.secondary)
            }
            if snap.missing > 0 {
                Text("\(snap.missing) missing").font(.caption2.weight(.semibold)).foregroundStyle(red)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(snap.rangeTitle).font(.caption.weight(.semibold)).foregroundStyle(green)
                counts
                progress
                Text("\(snap.completed) of \(snap.total) served").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 150)
            VStack(alignment: .leading, spacing: 6) {
                Text("Up next").font(.caption.weight(.semibold))
                if snap.upcoming.isEmpty { Text("Nothing due").font(.caption).foregroundStyle(.secondary) }
                ForEach(snap.upcoming.prefix(3)) { row($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(snap.rangeTitle).font(.headline).foregroundStyle(green)
                Spacer()
                Text("Updated " + fmt(snap.generatedAt, "h:mm a")).font(.caption2).foregroundStyle(.secondary)
            }
            counts
            progress
            Text("Up next").font(.caption.weight(.semibold)).padding(.top, 2)
            if snap.upcoming.isEmpty { Text("Nothing due. Enjoy the break.").font(.caption).foregroundStyle(.secondary) }
            ForEach(snap.upcoming.prefix(snap.overdue.isEmpty ? 6 : 4)) { row($0) }
            if !snap.overdue.isEmpty {
                Text("Missed").font(.caption.weight(.semibold)).foregroundStyle(red).padding(.top, 2)
                ForEach(snap.overdue.prefix(2)) { row($0, missing: true) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

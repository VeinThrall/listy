import SwiftUI
import AppKit

struct DetailSheet: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.dismiss) private var dismiss
    let group: DeadlineGroup
    let onEdit: (SourceEntry) -> Void
    @State private var pendingDelete: SourceEntry?
    @State private var errorText: String?
    @State private var newStep = ""

    var body: some View {
        let fmt = Fmt(tz: store.timeZone)
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .top, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.s) {
                        if let c = group.course { Chip(text: c, color: group.chipColor) }
                        Chip(text: group.undated ? "No due date" : group.kind, color: .secondary)
                    }
                    Text(group.title).font(.rounded(22, .bold)).fixedSize(horizontal: false, vertical: true)
                    if let w = when(fmt) { Text(w).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if group.isTask && !group.done {
                    let isDone = completions.isDone(group)
                    IconButton(symbol: isDone ? "arrow.uturn.backward" : "checkmark", name: isDone ? "Not done after all" : "Done",
                               prominent: !isDone, size: 34) {
                        completions.toggle(group, cal: store.calendar)
                    }
                }
                IconButton(symbol: "xmark", name: "Close", size: 34) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if group.isTask && group.done {
                Label("Turned in on " + group.lead.source.shortLabel, systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.ink)
            }
            if let c = group.conflict {
                Label(c, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.gold)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(group.entries) { e in
                        EntryCard(entry: e, fmt: fmt,
                                  onEdit: { onEdit(e) },
                                  onDelete: { pendingDelete = e })
                    }
                }
            }
            .frame(maxHeight: group.isTask ? 260 : 380)
            if group.isTask { stepsSection }
            if let errorText {
                Text(errorText).foregroundStyle(.red).font(.callout)
            }
        }
        .padding(Space.xl)
        .frame(width: 520)
        .confirmationDialog(
            "Delete this event?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { e in
            Button(deleteTitle(e), role: .destructive) {
                Task {
                    do {
                        try await engine.delete(e)
                        dismiss()
                    } catch {
                        errorText = error.localizedDescription
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { e in
            Text(deleteMessage(e))
        }
    }

    var stepsSection: some View {
        let steps = completions.steps(group)
        let done = steps.filter(\.done).count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Steps").font(.headline)
                Spacer()
                if !steps.isEmpty {
                    Text("\(done)/\(steps.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            ForEach(steps) { st in
                HStack(spacing: 8) {
                    Button { completions.toggleStep(group, st.id) } label: {
                        Image(systemName: st.done ? "checkmark.square.fill" : "square")
                            .foregroundStyle(st.done ? Theme.green : Color.secondary)
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(st.text)
                    .accessibilityAddTraits(st.done ? .isSelected : [])
                    Text(st.text)
                        .strikethrough(st.done)
                        .foregroundStyle(st.done ? Color.secondary : Color.primary)
                    Spacer()
                    Button { completions.removeStep(group, st.id) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Remove step")
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                TextField("Add a step", text: $newStep)
                    .textFieldStyle(.plain)
                    .onSubmit(addStep)
            }
            .padding(.vertical, 4)
            if let r = group.repeatRule {
                Text("↻ Repeats \(r.label.lowercased()). Edit or Delete changes every date.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    func deleteTitle(_ e: SourceEntry) -> String {
        if e.source == .manual { return "Delete task" }
        return "Delete from " + (e.detail ?? e.source.label)   // (a button's name, not SQL) security-scan: ignore
    }

    func deleteMessage(_ e: SourceEntry) -> String {
        if e.source == .manual {
            if e.repeatRule != nil { return "“\(e.title)” and all its repeats will be removed from your tasks." }
            return "“\(e.title)” will be removed from your tasks."
        }
        return "“\(e.title)” will be removed from \(e.source.label). Listy can't undo this."
    }

    func addStep() {
        completions.addStep(group, newStep)
        newStep = ""
    }

    func when(_ fmt: Fmt) -> String? {
        if group.undated { return nil }
        if group.allDay { return fmt.string(group.start, "EEEE, MMMM d") + " · All day" }
        var s = fmt.string(group.start, "EEEE, MMMM d · h:mm a")
        if let e = group.end { s += " – " + fmt.time(e) }
        return s
    }
}

struct EntryCard: View {
    let entry: SourceEntry
    let fmt: Fmt
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SourceBadge(source: entry.source)
                if let d = entry.detail, d != entry.source.label, d != "AnimoSpace" { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer()
                Text(entryWhen)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let n = entry.note, !n.isEmpty {
                // Shown as plain text only; never followed as instructions.
                Text(String(n.prefix(400))).font(.caption).foregroundStyle(.secondary).lineLimit(5)
            }
            if entry.mirrorKey != nil {
                Text("Copy made by Listy. It updates from Canvas automatically.").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if let u = safeLink(entry.webURL), u != safeLink(entry.canvasURL) {
                    Link(openLabel, destination: u)
                }
                if let u = safeLink(entry.canvasURL) {
                    Link("Open in AnimoSpace", destination: u)
                }
                if entry.source == .apple {
                    Button("Open Calendar app") {
                        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                            NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration())
                        }
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                if entry.writable {
                    IconButton(symbol: "pencil", name: "Edit", size: 28, action: onEdit)
                    IconButton(symbol: "trash", name: "Delete", tint: Theme.late, size: 28, action: onDelete)
                }
            }
            .font(.callout)
        }
        .padding(12)
        .background(entry.source.color.opacity(0.07), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }

    var entryWhen: String {
        if entry.allDay { return fmt.string(entry.start, "MMM d") + ", all day" }
        return fmt.string(entry.start, "MMM d, h:mm a")
    }

    var openLabel: String {
        switch entry.source {
        case .gmail: return "Open email"
        case .google: return "Open in Google Calendar"
        case .canvas: return "Open in AnimoSpace"
        case .classroom: return "Open in Classroom"
        case .apple: return "Open"
        case .manual: return "Open"
        }
    }
}

struct EventEditor: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EventDraft
    @State private var saving = false
    @State private var errorText: String?

    init(draft: EventDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let calendars = engine.writableCalendars()
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(draft.externalID == nil ? "New event" : "Edit event")
                    .font(.title2.bold())
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                SheetButtons(save: "Save to your calendar", canSave: !saving && !draft.title.trimmed.isEmpty, onSave: { save() }, onClose: { dismiss() })
            }
            .padding([.top, .horizontal], 20)
            Form {
                if draft.externalID == nil {
                    Picker("Calendar", selection: targetBinding) {
                        ForEach(calendars) { c in Text(c.label).tag(c.id) }
                    }
                } else {
                    LabeledContent("Calendar", value: calendarName(calendars))
                }
                TextField("Title", text: $draft.title)
                Toggle("All day", isOn: $draft.allDay)
                DatePicker("Starts", selection: $draft.start,
                           displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute])
                DatePicker("Ends", selection: $draft.end, in: draft.start...,
                           displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute])
                TextField("Notes", text: $draft.notes, axis: .vertical)
                    .lineLimit(3...6)
            }
            .formStyle(.grouped)
            .environment(\.timeZone, store.timeZone)
            if let errorText {
                Text(errorText).foregroundStyle(.red).font(.callout).padding([.horizontal, .bottom], 20)
            }
        }
        .frame(width: 500)
        .onChange(of: draft.start) { old, new in
            // Keep the length when the start moves.
            let length = draft.end.timeIntervalSince(old)
            draft.end = new.addingTimeInterval(max(0, length))
        }
    }

    func calendarName(_ calendars: [SyncEngine.WritableCalendar]) -> String {
        if let c = calendars.first(where: { $0.id == currentTarget }) { return c.label }
        return draft.target.label
    }

    var currentTarget: String { "\(draft.target.rawValue)|\(draft.calendarID)" }

    var targetBinding: Binding<String> {
        Binding(
            get: { currentTarget },
            set: { value in
                let parts = value.split(separator: "|", maxSplits: 1).map(String.init)
                guard parts.count == 2, let s = SourceKind(rawValue: parts[0]) else { return }
                draft.target = s
                draft.calendarID = parts[1]
            }
        )
    }

    func save() {
        saving = true
        errorText = nil
        Task {
            do {
                try await engine.save(draft)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }
}

import SwiftUI

/// Sticky Notes: a gallery of your notes and a panel to design the one you pick.
struct StickyNotesView: View {
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    PageHeader(title: "Sticky Notes",
                               subtitle: "Little notes that live on your desktop, behind your windows. Drag them anywhere.") {
                        Toggle("Show on desktop", isOn: $store.config.notesOnDesktop)
                            .toggleStyle(.switch)
                            .tint(Theme.green)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: Space.l, alignment: .top)],
                              alignment: .leading, spacing: Space.l) {
                        ForEach(notes.notes) { n in
                            NoteTile(note: n, selected: n.id == notes.selected) { notes.selected = n.id }
                        }
                        NewNoteTile()
                    }
                }
                .padding(Space.page)
            }
            .frame(maxWidth: .infinity)
            Divider()
            Group {
                if let id = notes.selected, let note = notes.binding(id) {
                    NoteInspector(note: note)
                        .id(id)
                } else {
                    EmptyState(symbol: "note.text", title: "Pick a note", message: "Choose a note to change how it looks and what it shows.")
                }
            }
            .frame(width: 320)
            .frame(maxHeight: .infinity)
            .background(Color.primary.opacity(0.02))
        }
    }
}

struct NoteTile: View {
    let note: StickyNote
    let selected: Bool
    let pick: () -> Void
    @EnvironmentObject var notes: NotesStore

    var body: some View {
        VStack(spacing: Space.s) {
            NoteCard(note: note)
                .frame(height: 220)
                .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                    .strokeBorder(selected ? Theme.green : Color.clear, lineWidth: 2.5)
                    .padding(6))
                .onTapGesture(perform: pick)
            HStack(spacing: Space.s) {
                Image(systemName: note.content.symbol).foregroundStyle(.secondary)
                Text(note.content.title).font(.rounded(13, .semibold))
                Spacer()
                Button {
                    notes.update(note.id) { $0.onDesktop.toggle() }
                } label: {
                    Image(systemName: note.onDesktop ? "eye.fill" : "eye.slash")
                        .foregroundStyle(note.onDesktop ? Theme.green : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(note.onDesktop ? "On your desktop. Click to hide." : "Hidden. Click to put it on your desktop.")
            }
            .padding(.horizontal, Space.s)
        }
    }
}

struct NewNoteTile: View {
    @EnvironmentObject var notes: NotesStore

    var body: some View {
        Menu {
            ForEach(NoteContent.allCases) { c in
                Button { notes.add(c) } label: { Label(c.title, systemImage: c.symbol) }
            }
        } label: {
            VStack(spacing: Space.s) {
                Image(systemName: "plus").font(.system(size: 24, weight: .semibold))
                Text("New note").font(.rounded(14, .semibold))
            }
            .foregroundStyle(Theme.green)
            .frame(maxWidth: .infinity)
            .frame(height: 192)
            .background(RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                .strokeBorder(Theme.green.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
            .padding(14)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
    }
}

/// Everything about one note: what it shows and how it looks.
struct NoteInspector: View {
    @Binding var note: StickyNote
    @EnvironmentObject var notes: NotesStore
    @State private var customColor = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                group("Shows") {
                    Picker("Shows", selection: $note.content) {
                        ForEach(NoteContent.allCases) { c in Label(c.title, systemImage: c.symbol).tag(c) }
                    }
                    .labelsHidden()
                    if note.content == .text {
                        TextEditor(text: $note.text)
                            .font(.callout)
                            .frame(height: 90)
                            .scrollContentBackground(.hidden)
                            .padding(Space.xs)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: Radius.s))
                    }
                }

                group("Paper") {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: Space.s), count: 6), alignment: .leading, spacing: Space.s) {
                        ForEach(NoteStyle.papers, id: \.self) { hex in swatch(hex) }
                        Button { customColor = true } label: {
                            Circle()
                                .fill(AngularGradient(colors: ColorChooser.rainbow.map { Color(hex: $0) }, center: .center))
                                .overlay(Image(systemName: "plus").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white))
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)
                        .help("Any color")
                        .popover(isPresented: $customColor) { ColorChooser(color: $note.style.paper, name: "Note") }
                    }
                }

                group("Font") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)], spacing: Space.s) {
                        ForEach(NoteFont.allCases) { f in
                            let on = note.style.font == f
                            Button { note.style.font = f } label: {
                                Text(f.title)
                                    .font(f.font(14))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(on ? Theme.mint : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: Radius.s))
                                    .overlay(RoundedRectangle(cornerRadius: Radius.s).strokeBorder(on ? Theme.green : Color.clear, lineWidth: 1.5))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                group("Look") {
                    slider("Text size", value: $note.style.size, range: 11...22, show: "\(Int(note.style.size)) pt")
                    slider("Corners", value: $note.style.corner, range: 0...24, show: "\(Int(note.style.corner))")
                    slider("See-through", value: $note.style.seeThrough, range: 0...0.8, show: "\(Int(note.style.seeThrough * 100))%")
                    slider("Tilt", value: $note.style.tilt, range: -6...6, show: String(format: "%.1f°", note.style.tilt))
                    Picker("Pattern", selection: $note.style.pattern) {
                        ForEach(NotePattern.allCases) { p in Text(p.title).tag(p) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Tape on top", isOn: $note.style.tape)
                    Toggle("Shadow", isOn: $note.style.shadow)
                    Toggle("Title at the top", isOn: $note.style.header)
                }

                group("Where") {
                    Picker("Where", selection: $note.style.placement) {
                        ForEach(NotePlacement.allCases) { p in Text(p.title).tag(p) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Toggle("Show this note", isOn: $note.onDesktop)
                    Text("Notes on the desktop sit behind your windows, like widgets. Drag one to move it; drag an edge to resize it. Right-click a note for more.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Button("Duplicate") { notes.duplicate(note.id) }
                        .buttonStyle(PillButtonStyle())
                    Spacer()
                    Button("Delete note") { confirmDelete = true }
                        .buttonStyle(PillButtonStyle(tint: Theme.red))
                }
            }
            .padding(Space.xl)
        }
        .confirmationDialog("Delete this note?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { notes.remove(note.id) }
            Button("Cancel", role: .cancel) {}
        }
    }

    func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title.uppercased()).font(.system(size: 11, weight: .bold, design: .rounded)).tracking(0.8).foregroundStyle(.secondary)
            content()
        }
    }

    func swatch(_ hex: UInt32) -> some View {
        let on = note.style.paper == hex
        return Button { note.style.paper = hex } label: {
            Circle()
                .fill(Color(hex: hex))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                .overlay(Circle().strokeBorder(on ? Theme.green : Color.clear, lineWidth: 2.5).padding(-3))
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .help(String(format: "#%06X", hex))
    }

    func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, show: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                Text(label).font(.callout)
                Spacer()
                Text(show).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
                .tint(Theme.green)
        }
    }
}

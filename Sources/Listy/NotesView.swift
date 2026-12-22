import SwiftUI

/// Sticky Notes: a gallery of your notes and a panel to design the one you pick.
struct StickyNotesView: View {
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    if !store.config.notesOnDesktop {
                        // They're all put away: one button brings them back.
                        HStack(spacing: Space.m) {
                            Image(systemName: "eye.slash").foregroundStyle(.secondary)
                            Text("Hidden from your desktop").foregroundStyle(.secondary)
                            Spacer()
                            Button("Show") {
                                Sounds.play(.toggleOn)
                                store.config.notesOnDesktop = true
                            }
                            .buttonStyle(PillButtonStyle(prominent: true))
                        }
                        .font(.callout)
                        .card(padding: Space.m)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: Space.l, alignment: .top)],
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
            .frame(width: 340)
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
            IconButton(symbol: note.onDesktop ? "eye.fill" : "eye.slash",
                       name: note.onDesktop ? "On your desktop. Click to hide it." : "Hidden. Click to put it on your desktop.",
                       tint: note.onDesktop ? Theme.ink : Color.secondary, size: 28) {
                Sounds.play(note.onDesktop ? .toggleOff : .toggleOn)
                notes.update(note.id) { $0.onDesktop.toggle() }
            }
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
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 192)
                .background(RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                    .strokeBorder(Theme.green.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
                .padding(14)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("New note")
        .accessibilityLabel("New note")
    }
}

/// One note's look: what it shows, its paper and its lettering. Everything else is under More.
struct NoteInspector: View {
    @Binding var note: StickyNote
    @EnvironmentObject var notes: NotesStore
    @State private var customPaper = false
    @State private var customSecond = false
    @State private var customInk = false
    @State private var confirmDelete = false
    @AppStorage("noteMore") private var more = false

    private static let stickers = ["📌", "⭐️", "📚", "✏️", "☕️", "🌿", "🎯", "💚", "❤️"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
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
                            .scrollIndicators(.never)
                            .padding(Space.xs)
                            .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.s))
                    }
                }

                group("Paper") {
                    swatchGrid(NoteStyle.papers, selected: note.style.paper, custom: $customPaper) { note.style.paper = $0 }
                        .popover(isPresented: $customPaper) { ColorChooser(color: $note.style.paper, name: "Note") }
                }

                group("Lettering") { fonts }

                Button {
                    withAnimation(.easeOut(duration: 0.18)) { more.toggle() }
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(more ? "Less" : "More")
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(more ? 180 : 0))
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if more { moreOptions }

                HStack {
                    IconButton(symbol: "plus.square.on.square", name: "Duplicate") { notes.duplicate(note.id) }
                    Spacer()
                    IconButton(symbol: "trash", name: "Delete", tint: Theme.late) { confirmDelete = true }
                }
            }
            .padding(Space.xl)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .confirmationDialog("Delete this note?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { notes.remove(note.id) }
            Button("Cancel", role: .cancel) {}
        }
    }

    var fonts: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s),
                            GridItem(.flexible(), spacing: Space.s)], spacing: Space.s) {
            ForEach(NoteFont.allCases) { f in
                let on = note.style.font == f
                Button { note.style.font = f } label: {
                    Text(f.title)
                        .font(f.font(12))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(on ? Theme.accentSoft : Theme.fill, in: RoundedRectangle(cornerRadius: Radius.s))
                        .overlay(RoundedRectangle(cornerRadius: Radius.s).strokeBorder(on ? Theme.accent : Color.clear, lineWidth: 1.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// The finer choices, for when the first three aren't enough.
    var moreOptions: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if [.upNext, .today, .anytime].contains(note.content) {
                group("List") {
                    Stepper("Up to \(note.style.maxItems) items", value: $note.style.maxItems, in: 1...8)
                    Toggle("Course and time", isOn: $note.style.details)
                }
            }

            group("Paper") {
                Picker("Finish", selection: $note.style.finish) {
                    ForEach(NoteFinish.allCases) { f in Text(f.title).tag(f) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if note.style.finish == .gradient {
                    HStack {
                        Text("Second color").font(.callout)
                        Spacer()
                        Button("Auto") { note.style.paper2 = nil }
                            .buttonStyle(PillButtonStyle(prominent: note.style.paper2 == nil))
                        Button { customSecond = true } label: {
                            Circle().fill(Color(hex: note.style.gradientEnd)).frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(Theme.hairline))
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $customSecond) { ColorChooser(color: secondBinding, name: "Second color") }
                    }
                }
                Picker("Pattern", selection: $note.style.pattern) {
                    ForEach(NotePattern.allCases) { p in Text(p.title).tag(p) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                slider("See-through", value: $note.style.seeThrough, range: 0...0.8, show: "\(Int(note.style.seeThrough * 100))%")
            }

            group("Text") {
                slider("Size", value: $note.style.size, range: 11...22, show: "\(Int(note.style.size)) pt")
                HStack(spacing: Space.s) {
                    Text("Color").font(.callout).fixedSize()
                    Spacer(minLength: 0)
                    // The first dot is automatic: dark ink on light paper, white on dark.
                    Button { note.style.inkColor = nil } label: {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 17))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(note.style.inkColor == nil ? Theme.accent : Color.clear, lineWidth: 2).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .help("Automatic")
                    .accessibilityLabel("Automatic color")
                    ForEach(NoteStyle.inks, id: \.self) { hex in
                        Button { note.style.inkColor = hex } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(Theme.hairline))
                                .overlay(Circle().strokeBorder(note.style.inkColor == hex ? Theme.accent : Color.clear, lineWidth: 2).padding(-3))
                        }
                        .buttonStyle(.plain)
                    }
                    Button { customInk = true } label: { rainbowDot(18) }
                        .buttonStyle(.plain)
                        .help("Any color")
                        .popover(isPresented: $customInk) { ColorChooser(color: inkBinding, name: "Text") }
                }
                HStack(spacing: Space.m) {
                    Picker("Align", selection: $note.style.align) {
                        ForEach(NoteAlign.allCases) { a in Image(systemName: a.symbol).tag(a).help(a.title) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 84)
                    Picker("Spacing", selection: $note.style.spacing) {
                        ForEach(NoteSpacing.allCases) { sp in Text(sp.title).tag(sp) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                if [.upNext, .today, .anytime].contains(note.content) && note.style.align == .leading {
                    Picker("Bullets", selection: $note.style.bullet) {
                        ForEach(NoteBullet.allCases) { b in Text(b.title).tag(b) }
                    }
                    .pickerStyle(.segmented)
                }
            }

            group("Finishing touches") {
                slider("Corners", value: $note.style.corner, range: 0...24, show: "\(Int(note.style.corner))")
                slider("Tilt", value: $note.style.tilt, range: -6...6, show: String(format: "%.1f°", note.style.tilt))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: Space.s) {
                    Toggle("Tape", isOn: $note.style.tape)
                    Toggle("Shadow", isOn: $note.style.shadow)
                    Toggle("Title", isOn: $note.style.header)
                    Toggle("Border", isOn: $note.style.border)
                }
                HStack(spacing: Space.xs) {
                    Text("Sticker").font(.callout)
                    Spacer(minLength: Space.s)
                    ForEach(Self.stickers, id: \.self) { e in
                        Button { note.style.sticker = note.style.sticker == e ? "" : e } label: {
                            Text(e).font(.system(size: 15))
                                .frame(width: 24, height: 24)
                                .background(note.style.sticker == e ? Theme.accentSoft : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            group("Place") {
                Picker("Where", selection: $note.style.placement) {
                    ForEach(NotePlacement.allCases) { p in Text(p.title).tag(p) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                HStack {
                    Text("Size").font(.callout)
                    Spacer()
                    ForEach(NotesStore.sizes, id: \.self) { preset in
                        Button(preset.name) { notes.setSize(note.id, preset.size) }
                            .buttonStyle(PillButtonStyle())
                    }
                }
            }
        }
    }

    var secondBinding: Binding<UInt32> {
        Binding(get: { note.style.gradientEnd }, set: { note.style.paper2 = $0 })
    }

    var inkBinding: Binding<UInt32> {
        Binding(get: { note.style.inkColor ?? (StationColor.isDark(note.style.paper) ? 0xFFFFFF : 0x2A2722) },
                set: { note.style.inkColor = $0 })
    }

    func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title).font(.system(size: 13, weight: .semibold))
            content()
        }
    }

    func rainbowDot(_ d: CGFloat) -> some View {
        Circle()
            .fill(AngularGradient(colors: ColorChooser.rainbow.map { Color(hex: $0) }, center: .center))
            .overlay(Image(systemName: "plus").font(.system(size: d * 0.38, weight: .heavy)).foregroundStyle(.white))
            .frame(width: d, height: d)
    }

    func swatchGrid(_ colors: [UInt32], selected: UInt32, custom: Binding<Bool>, pick: @escaping (UInt32) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: Space.s), count: 7), alignment: .leading, spacing: Space.s) {
            ForEach(colors, id: \.self) { hex in
                Button { pick(hex) } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .overlay(Circle().strokeBorder(Theme.hairline))
                        .overlay(Circle().strokeBorder(selected == hex ? Theme.accent : Color.clear, lineWidth: 2).padding(-3))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(String(format: "#%06X", hex))
            }
            Button { custom.wrappedValue = true } label: { rainbowDot(24) }
                .buttonStyle(.plain)
                .help("Any color")
        }
    }

    func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, show: String) -> some View {
        HStack(spacing: Space.m) {
            Text(label).font(.callout).frame(width: 84, alignment: .leading)
            Slider(value: value, in: range)
            Text(show).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
        }
    }
}

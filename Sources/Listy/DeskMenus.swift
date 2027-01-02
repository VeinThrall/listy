import SwiftUI

// What's on your desktop, as menu items: the same choices as the picture picker (LookPicker.swift), for a right-click.

/// How your tasks look (or off), which notes and which rail, and the receipt printer.
struct DeskMenuItems: View {
    @EnvironmentObject var store: ConfigStore

    /// In the same order as the pictures.
    private static let choices: [DeskChoice] = [.rail, .notes, .both, .off]

    var body: some View {
        Group {
            Picker("Your tasks", selection: $store.config.deskPaper) {
                ForEach(Self.choices) { c in Label(name(c), systemImage: c.symbol).tag(c) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if store.config.hasNotes {
                Menu {
                    Picker("Notes", selection: $store.config.notesStyle) {
                        ForEach(NotesStyle.allCases) { s in Label(s.title, systemImage: s.symbol).tag(s) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: { Label("Notes", systemImage: "note.text") }
            }
            if store.config.hasRail {
                Menu {
                    Picker("Rail look", selection: $store.config.railLook) {
                        ForEach(RailLook.bars) { l in Text(l.title).tag(l) }
                        Divider()
                        ForEach(RailLook.rooms) { l in Text(l.title).tag(l) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: { Label("Rail look", systemImage: "paintbrush") }
            }
            Divider()
            Toggle(isOn: $store.config.deskPrinter) { Label("Receipt printer", systemImage: "printer") }
        }
        // (Before macOS 26, a menu only shows the symbols when it's asked to.)
        .labelStyle(.titleAndIcon)
    }

    /// The names under the pictures.
    private func name(_ c: DeskChoice) -> String {
        switch c {
        case .rail: return TasksView.rail.short
        case .notes: return TasksView.notes.short
        case .both: return TasksView.both.short
        case .off: return "Off"
        }
    }
}

/// The same, as one line in a right-click menu on the desktop.
struct DeskSettingsMenu: View {
    var body: some View {
        Menu { DeskMenuItems() } label: { Label("On your desktop", systemImage: "menubar.dock.rectangle") }
    }
}

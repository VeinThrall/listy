import SwiftUI

// What's on your desktop, as menu items and as the question asked once.

// MARK: - Menus

/// What's on your desktop: how your tasks look there, the receipt printer, and the notes you designed.
struct DeskMenuItems: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Picker("Tasks", selection: $store.config.deskChoice) {
            ForEach(DeskChoice.allCases) { c in Text(c.title).tag(c) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        Divider()
        Toggle("Receipt printer", isOn: $store.config.deskPrinter)
        Toggle("My sticky notes", isOn: $store.config.notesOnDesktop)
    }
}

/// The same, as one line in a right-click menu on the desktop.
struct DeskSettingsMenu: View {
    var body: some View {
        Menu { DeskMenuItems() } label: { Label("On your desktop", systemImage: "menubar.dock.rectangle") }
    }
}

// MARK: - Asked once

/// The first time after this update: how should your desktop look?
struct DeskChooserSheet: View {
    let done: () -> Void
    @EnvironmentObject var store: ConfigStore
    @State private var pointed: DeskChoice?

    var body: some View {
        VStack(spacing: Space.l) {
            Text("Put your tasks on your desktop?").font(.title2.weight(.semibold))
            HStack(spacing: Space.m) {
                ForEach(DeskChoice.allCases) { c in
                    Button {
                        Sounds.play(.serve)
                        store.config.deskChoice = c
                        store.config.deskAsked = true
                        done()
                    } label: { card(c) }
                        .buttonStyle(.plain)
                        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { pointed = h ? c : nil } }
                }
            }
        }
        .padding(Space.xl)
        .frame(width: 860)
    }

    func card(_ c: DeskChoice) -> some View {
        let chosen = pointed == c
        return VStack(alignment: .leading, spacing: Space.s) {
            Group {
                switch c {
                case .off:
                    Image(systemName: "eye.slash").font(.system(size: 26)).foregroundStyle(.tertiary)
                case .notes:
                    ChooserSketch(view: .notes)
                case .rail:
                    ChooserSketch(view: .rail)
                case .both:
                    ChooserSketch(view: .both)
                }
            }
            .frame(height: 96)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            Label(c.title, systemImage: c.symbol).font(.headline)
            Text(c.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.m)
        .frame(width: 182, alignment: .topLeading)
        .frame(minHeight: 206, alignment: .topLeading)
        .background(Color.primary.opacity(chosen ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
            .strokeBorder(chosen ? Theme.accent : Theme.hairline, lineWidth: chosen ? 2 : 1))
        .contentShape(Rectangle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

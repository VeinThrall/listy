import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case light, dark, black

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .black: return "Black"
        }
    }

    var scheme: ColorScheme { self == .light ? .light : .dark }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

struct BackgroundPreset: Identifiable {
    let id: String
    let name: String
    let colors: [Color]

    var style: AnyShapeStyle {
        if colors.count > 1 {
            return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        if let c = colors.first { return AnyShapeStyle(c) }
        return AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
    }
}

enum Backgrounds {
    static let none = BackgroundPreset(id: "none", name: "None", colors: [])

    static let solids: [BackgroundPreset] = [
        BackgroundPreset(id: "green", name: "La Salle", colors: [Color(hex: 0x00703C)]),
        BackgroundPreset(id: "midnight", name: "Midnight", colors: [Color(hex: 0x14213D)]),
        BackgroundPreset(id: "slate", name: "Slate", colors: [Color(hex: 0x3A4750)]),
        BackgroundPreset(id: "sand", name: "Sand", colors: [Color(hex: 0xE9DFC9)]),
        BackgroundPreset(id: "blush", name: "Blush", colors: [Color(hex: 0xF2D7D9)]),
        BackgroundPreset(id: "sky", name: "Sky", colors: [Color(hex: 0xCFE3F3)])
    ]

    static let gradients: [BackgroundPreset] = [
        BackgroundPreset(id: "animo", name: "Animo", colors: [Color(hex: 0x00703C), Color(hex: 0x7BC8A4)]),
        BackgroundPreset(id: "sunset", name: "Sunset", colors: [Color(hex: 0xFF7E5F), Color(hex: 0xFEB47B)]),
        BackgroundPreset(id: "ocean", name: "Ocean", colors: [Color(hex: 0x2166CC), Color(hex: 0x55D6BE)]),
        BackgroundPreset(id: "dusk", name: "Dusk", colors: [Color(hex: 0x3A1C71), Color(hex: 0xD76D77), Color(hex: 0xFFAF7B)]),
        BackgroundPreset(id: "mist", name: "Mist", colors: [Color(hex: 0xE0EAFC), Color(hex: 0xCFDEF3)]),
        BackgroundPreset(id: "night", name: "Night", colors: [Color(hex: 0x0F2027), Color(hex: 0x2C5364)])
    ]

    static func preset(_ id: String) -> BackgroundPreset? {
        (solids + gradients).first { $0.id == id }
    }

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return base.appendingPathComponent("AnimoDeadlines", isDirectory: true)
    }

    static func imageURL(_ name: String) -> URL { folder.appendingPathComponent(name) }

    /// Lets the user pick a picture and keeps a private copy, so moving or deleting the original doesn't break it.
    @MainActor
    static func importImage(replacing old: String) -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Use as background"
        guard panel.runModal() == .OK, let src = panel.url else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let ext = src.pathExtension.isEmpty ? "img" : src.pathExtension.lowercased()
            let name = "background-\(Int(Date().timeIntervalSince1970)).\(ext)"
            try FileManager.default.copyItem(at: src, to: imageURL(name))
            if !old.isEmpty { try? FileManager.default.removeItem(at: imageURL(old)) }
            return name
        } catch {
            return nil
        }
    }

    static func removeImage(_ name: String) {
        guard !name.isEmpty else { return }
        try? FileManager.default.removeItem(at: imageURL(name))
    }
}

/// Fills the area behind the calendar with the chosen color, gradient or picture.
struct DashboardBackground: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let c = store.config
        ZStack {
            if c.appearance == .black {
                Color.black
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
            if c.backgroundID == "image", let img = NSImage(contentsOf: Backgrounds.imageURL(c.backgroundImageName)) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                Color.black.opacity(c.backgroundDim)
            } else if let p = Backgrounds.preset(c.backgroundID) {
                Rectangle().fill(p.style)
            }
        }
        .clipped()
        .ignoresSafeArea()
    }
}

/// Card surface for calendar cells and headers: plain, see-through over a background, or near-black in Black mode.
struct Surface: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    @ViewBuilder
    func body(content: Content) -> some View {
        let c = store.config
        if c.backgroundID != "none" {
            content.background(.regularMaterial)
        } else if c.appearance == .black {
            content.background(Color(white: 0.06))
        } else {
            content.background(Color(nsColor: .controlBackgroundColor))
        }
    }
}

extension View {
    func surface() -> some View { modifier(Surface()) }
}

// MARK: - Settings controls

struct AppearancePicker: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(spacing: 14) {
            ForEach(AppearanceMode.allCases) { mode in
                let selected = store.config.appearance == mode
                Button {
                    store.config.appearance = mode
                } label: {
                    VStack(spacing: 6) {
                        ModeThumbnail(mode: mode)
                            .frame(width: 120, height: 70)
                            .overlay(RoundedRectangle(cornerRadius: 8)
                                .stroke(selected ? Theme.green : Color.secondary.opacity(0.35), lineWidth: selected ? 3 : 1))
                        Text(mode.label).font(.callout.weight(selected ? .semibold : .regular))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

private struct ModeThumbnail: View {
    let mode: AppearanceMode
    var body: some View {
        let win: Color = mode == .light ? .white : (mode == .dark ? Color(hex: 0x1E2220) : .black)
        let side: Color = mode == .light ? Color(hex: 0xF3F6F4) : (mode == .dark ? Color(hex: 0x262B28) : Color(hex: 0x0B0B0B))
        let ink: Color = mode == .light ? Color(hex: 0x10231A) : Color(hex: 0xE8EEEA)
        let line: Color = mode == .light ? Color(hex: 0xD5DDD9) : (mode == .dark ? Color(hex: 0x46504B) : Color(hex: 0x333333))
        HStack(spacing: 0) {
            side.frame(width: 36)
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(ink).frame(width: 46, height: 6)
                Capsule().fill(line).frame(width: 66, height: 6)
                Capsule().fill(Theme.green).frame(width: 34, height: 6)
            }
            .padding(10)
            Spacer(minLength: 0)
        }
        .background(win)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct BackgroundPicker: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Solid colors").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            swatches([Backgrounds.none] + Backgrounds.solids)
            Text("Gradients").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            swatches(Backgrounds.gradients)
            HStack(spacing: 12) {
                Button("Choose your own image…") {
                    if let name = Backgrounds.importImage(replacing: store.config.backgroundImageName) {
                        store.config.backgroundImageName = name
                        store.config.backgroundID = "image"
                    }
                }
                if store.config.backgroundID == "image" {
                    Slider(value: $store.config.backgroundDim, in: 0...0.7) { Text("Dim") }
                        .frame(width: 180)
                    Button("Remove image", role: .destructive) {
                        Backgrounds.removeImage(store.config.backgroundImageName)
                        store.config.backgroundImageName = ""
                        store.config.backgroundID = "none"
                    }
                }
            }
        }
    }

    /// Thick when picked; dashed for "None" so it reads as empty.
    func outline(_ p: BackgroundPreset, selected: Bool) -> StrokeStyle {
        let dash: [CGFloat] = (p.colors.isEmpty && !selected) ? [4, 3] : []
        return StrokeStyle(lineWidth: selected ? 3 : 1, dash: dash)
    }

    func swatches(_ items: [BackgroundPreset]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 10), count: 7), alignment: .leading, spacing: 10) {
            ForEach(items) { p in
                let selected = store.config.backgroundID == p.id
                Button {
                    store.config.backgroundID = p.id
                } label: {
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(p.style)
                            .frame(width: 56, height: 36)
                            .overlay(RoundedRectangle(cornerRadius: 7)
                                .stroke(selected ? Theme.green : Color.secondary.opacity(0.3), style: outline(p, selected: selected)))
                        Text(p.name).font(.caption2).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help(p.name)
                .accessibilityLabel(p.name + " background")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

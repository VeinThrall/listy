import SwiftUI
import AppKit
import ImageIO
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

extension ColorScheme {
    /// What macOS puts up for Listy (a date's little calendar, menus, questions) is light or dark with Listy, not with the Mac.
    @MainActor
    func wear() {
        let name: NSAppearance.Name = self == .light ? .aqua : .darkAqua
        // (While Listy is starting there's no app to ask yet, and in the tests there never is.)
        guard let app = NSApp, app.appearance?.name != name else { return }
        app.appearance = NSAppearance(named: name)
    }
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
    /// The look it goes with: dark ones with Dark and Black, pale ones with Light. None for the ones in between.
    var goesWith: ColorScheme?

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
        BackgroundPreset(id: "green", name: "La Salle", colors: [Color(hex: 0x00703C)], goesWith: .dark),
        BackgroundPreset(id: "midnight", name: "Midnight", colors: [Color(hex: 0x14213D)], goesWith: .dark),
        BackgroundPreset(id: "slate", name: "Slate", colors: [Color(hex: 0x3A4750)], goesWith: .dark),
        BackgroundPreset(id: "sand", name: "Sand", colors: [Color(hex: 0xE9DFC9)], goesWith: .light),
        BackgroundPreset(id: "blush", name: "Blush", colors: [Color(hex: 0xF2D7D9)], goesWith: .light),
        BackgroundPreset(id: "sky", name: "Sky", colors: [Color(hex: 0xCFE3F3)], goesWith: .light)
    ]

    static let gradients: [BackgroundPreset] = [
        BackgroundPreset(id: "animo", name: "Animo", colors: [Color(hex: 0x00703C), Color(hex: 0x7BC8A4)]),
        BackgroundPreset(id: "sunset", name: "Sunset", colors: [Color(hex: 0xFF7E5F), Color(hex: 0xFEB47B)]),
        BackgroundPreset(id: "ocean", name: "Ocean", colors: [Color(hex: 0x2166CC), Color(hex: 0x55D6BE)]),
        BackgroundPreset(id: "dusk", name: "Dusk", colors: [Color(hex: 0x3A1C71), Color(hex: 0xD76D77), Color(hex: 0xFFAF7B)]),
        BackgroundPreset(id: "mist", name: "Mist", colors: [Color(hex: 0xE0EAFC), Color(hex: 0xCFDEF3)], goesWith: .light),
        BackgroundPreset(id: "night", name: "Night", colors: [Color(hex: 0x0F2027), Color(hex: 0x2C5364)], goesWith: .dark)
    ]

    static func preset(_ id: String) -> BackgroundPreset? {
        (solids + gradients).first { $0.id == id }
    }

    static var folder: URL { Storage.applicationSupport }

    static func imageURL(_ name: String) -> URL { folder.appendingPathComponent(name) }

    /// The picture that's in use, and how bright it is. (Kept: reading a photo again each time something on the page changes
    /// is slow.)
    @MainActor private static var inUse: (name: String, picture: NSImage, bright: Double)?

    @MainActor static func picture(_ name: String) -> NSImage? {
        guard !name.isEmpty else { return nil }
        if let inUse, inUse.name == name { return inUse.picture }
        guard let picture = read(imageURL(name)) else { return nil }
        inUse = (name, picture, brightness(picture))
        return picture
    }

    /// The look that goes with what's behind the pages. None for something in between.
    @MainActor static func goesWith(_ c: Config) -> ColorScheme? {
        guard c.backgroundID == "image" else { return preset(c.backgroundID)?.goesWith }
        guard picture(c.backgroundImageName) != nil, let inUse else { return nil }
        return look(for: inUse.bright * (1 - c.backgroundDim))
    }

    /// Dark colors go with Dark and Black, pale ones with Light. (0 is black, 1 is white.)
    static func look(for bright: Double) -> ColorScheme? { bright < 0.4 ? .dark : (bright > 0.8 ? .light : nil) }

    /// How bright a picture is on the whole, from a tiny copy of it.
    static func brightness(_ picture: NSImage) -> Double {
        let side = 16
        guard let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0.5 }
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return 0.5 }
        var sum = 0.0
        for i in 0..<(side * side) { sum += 0.2126 * Double(px[i * 4]) + 0.7152 * Double(px[i * 4 + 1]) + 0.0722 * Double(px[i * 4 + 2]) }
        return sum / Double(side * side) / 255
    }

    /// A picture, ready to draw and no larger than a big screen shows it: a camera's photo would fill hundreds of megabytes.
    static func read(_ url: URL, longest: Int = 4096) -> NSImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true] as [CFString: Any]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return NSImage(contentsOf: url) }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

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

    @MainActor static func removeImage(_ name: String) {
        guard !name.isEmpty else { return }
        inUse = nil
        try? FileManager.default.removeItem(at: imageURL(name))
    }
}

/// Fills the area behind the calendar with the chosen color, gradient or picture.
struct DashboardBackground: View {
    /// Another look than the one that's on, while it opens.
    var look: RailLook?
    /// Told how much bigger than painted a room's wall is shown.
    var onScale: (CGFloat) -> Void = { _ in }
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let c = store.config
        let room = look.map { $0.room } ?? c.room
        ZStack {
            if let room {
                RoomWall(room: room, black: c.appearance == .black, onScale: onScale)
            } else {
                plain(c)
            }
        }
        .clipped()
        .ignoresSafeArea()
    }

    @ViewBuilder private func plain(_ c: Config) -> some View {
        if c.appearance == .black {
            Color.black
        } else {
            Theme.page(in: nil)
        }
        if c.backgroundID == "image", let img = Backgrounds.picture(c.backgroundImageName) {
            Image(nsImage: img)
                .resizable()
                .scaledToFill()
            Color.black.opacity(c.backgroundDim)
        } else if let p = Backgrounds.preset(c.backgroundID) {
            Rectangle().fill(p.style)
        }
    }
}

// MARK: - Settings controls

/// Light, dark or black, each as a small window.
struct AppearancePicker: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ForEach(AppearanceMode.allCases) { mode in
                let on = store.config.appearance == mode
                let shape = RoundedRectangle(cornerRadius: Radius.s + 1, style: .continuous)
                Button {
                    store.config.appearance = mode
                    Sounds.play(.toggleOn)
                } label: {
                    VStack(spacing: 5) {
                        ModeThumbnail(mode: mode)
                            .frame(width: 84, height: 52)
                            .clipShape(shape)
                            .overlay(shape.strokeBorder(on ? Theme.accent : Color.secondary.opacity(0.35), lineWidth: on ? 2.5 : 0.8))
                        Text(mode.label).font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(on ? Theme.ink : Color.primary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

private struct ModeThumbnail: View {
    let mode: AppearanceMode

    var body: some View {
        let window: Color = mode == .light ? .white : (mode == .dark ? Color(hex: 0x1E2220) : .black)
        let side: Color = mode == .light ? Color(hex: 0xEDF1EF) : (mode == .dark ? Color(hex: 0x2A302D) : Color(hex: 0x141414))
        let ink: Color = mode == .light ? Color(hex: 0x10231A) : Color(hex: 0xE8EEEA)
        let line: Color = mode == .light ? Color(hex: 0xD5DDD9) : (mode == .dark ? Color(hex: 0x46504B) : Color(hex: 0x3A3A3A))
        HStack(spacing: 0) {
            side.frame(width: 22)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(ink).frame(width: 28, height: 4.5)
                Capsule().fill(line).frame(width: 44, height: 4.5)
                Capsule().fill(Theme.accent).frame(width: 22, height: 4.5)
            }
            .padding(8)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .background(window)
    }
}

/// What's behind every page: nothing, a color, two colors, or a picture of yours. Their names show when you point at them.
struct BackgroundPicker: View {
    @EnvironmentObject var store: ConfigStore

    private static let columns: [GridItem] = Array(repeating: GridItem(.fixed(42), spacing: Space.s), count: 7)

    var body: some View {
        VStack(alignment: .trailing, spacing: Space.m) {
            // (Seven to a row: nothing and the plain colors, then your picture and the blended ones.)
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Space.s) {
                swatch(Backgrounds.none)
                ForEach(Backgrounds.solids) { p in swatch(p) }
                picture
                ForEach(Backgrounds.gradients) { p in swatch(p) }
            }
            .fixedSize()
            if store.config.backgroundID == "image" { pictureOptions }
        }
    }

    private func swatch(_ p: BackgroundPreset) -> some View {
        let on = store.config.backgroundID == p.id
        return Button {
            store.config.backgroundID = p.id
        } label: {
            tile(on: on) {
                if p.colors.isEmpty {
                    Image(systemName: "circle.slash").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                } else {
                    Rectangle().fill(p.style)
                }
            }
        }
        .buttonStyle(.plain)
        .instantName(p.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Your own picture: picked again if you have one, chosen from your files if you don't.
    private var picture: some View {
        let on = store.config.backgroundID == "image"
        return Button {
            if on || store.config.backgroundImageName.isEmpty { choose() } else { store.config.backgroundID = "image" }
        } label: {
            tile(on: on) { Image(systemName: "photo.on.rectangle.angled").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink) }
        }
        .buttonStyle(.plain)
        .instantName("Your own picture")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tile<Inside: View>(on: Bool, @ViewBuilder _ inside: () -> Inside) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return ZStack {
            shape.fill(Theme.fill)
            inside()
        }
        .frame(width: 42, height: 30)
        .clipShape(shape)
        .overlay(shape.strokeBorder(on ? Theme.accent : Color.secondary.opacity(0.3), lineWidth: on ? 2.5 : 0.8))
        .overlay(alignment: .bottomTrailing) {
            if on {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Theme.onAccent, Theme.accent)
                    .font(.system(size: 13, weight: .semibold))
                    .offset(x: 4, y: 4)
            }
        }
        .contentShape(shape)
        .contentShape(.focusEffect, shape)
    }

    /// How dark it is, and taking it away.
    private var pictureOptions: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "sun.max").foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: $store.config.backgroundDim, in: 0...0.7)
                .controlSize(.small)
                .frame(width: 150)
                .help("How dark the picture is")
                .accessibilityLabel("How dark the picture is")
            Image(systemName: "moon").foregroundStyle(.secondary).accessibilityHidden(true)
            IconButton(symbol: "trash", name: "Remove the picture", size: 28) {
                Backgrounds.removeImage(store.config.backgroundImageName)
                store.config.backgroundImageName = ""
                store.config.backgroundID = "none"
            }
        }
    }

    private func choose() {
        guard let name = Backgrounds.importImage(replacing: store.config.backgroundImageName) else { return }
        store.config.backgroundImageName = name
        store.config.backgroundID = "image"
    }
}

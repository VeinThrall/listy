import Foundation
import AppKit

/// Where your own data is kept. It never leaves your Mac except through your own iCloud Drive, if you choose it.
/// Nothing is ever sent to GitHub, Anthropic, or any server other than the school and Google services you connect.
enum DataLocation: String, Codable, CaseIterable, Identifiable {
    case thisMac, iCloud

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thisMac: return "This Mac only"
        case .iCloud: return "iCloud Drive"
        }
    }

    var blurb: String {
        switch self {
        case .thisMac: return "Kept in your user folder on this Mac. Nothing is synced or uploaded."
        case .iCloud: return "Kept in your own iCloud Drive, so your other Macs signed in to the same Apple ID see the same tasks and notes."
        }
    }
}

enum Storage {
    /// The data files this app writes. Settings stay in macOS preferences; secrets stay in the Keychain on this Mac.
    static let dataFiles = ["completed.json", "tickets.json", "manual-tasks.json", "notes.json", "sources-cache.json", "receipt.json"]

    /// Set from settings when the app starts, so file access doesn't re-read settings each time.
    static var current: DataLocation = .thisMac
    /// Demo mode keeps everything in a throwaway folder.
    static var demoFolder: URL?

    static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Listy", isDirectory: true)
    }

    /// Your iCloud Drive folder, when iCloud Drive is turned on for this Mac.
    static var iCloudDrive: URL? {
        let u = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    static var iCloudAvailable: Bool { iCloudDrive != nil }

    static func folder(for location: DataLocation) -> URL {
        if let demoFolder { return demoFolder }
        if location == .iCloud, let drive = iCloudDrive {
            return drive.appendingPathComponent("Listy", isDirectory: true)
        }
        return applicationSupport
    }

    /// Where tasks, ticks, steps and sticky notes are saved.
    static var folder: URL { folder(for: current) }

    /// Where Exam Prep downloads go: Documents (this Mac) or iCloud Drive.
    static var prepFolder: URL {
        if let demoFolder { return demoFolder.appendingPathComponent("Prep packs", isDirectory: true) }
        if current == .iCloud, let drive = iCloudDrive {
            return drive.appendingPathComponent("Listy/Prep packs", isDirectory: true)
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return docs.appendingPathComponent("Listy Prep", isDirectory: true)
    }

    static func url(_ file: String) -> URL { folder.appendingPathComponent(file) }

    /// What's added to the name of a file that couldn't be read.
    static let damaged = ".damaged"

    /// Reads a JSON file from the data folder.
    static func load<T: Decodable>(_ type: T.Type, from file: String) -> T? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let d = try? Data(contentsOf: url(file)) else { return nil }
        if let value = try? dec.decode(T.self, from: d) { return value }
        // It's there but can't be read. The next save would replace it, so a copy stays beside it. (The last update's tasks
        // are only read again.)
        if !d.isEmpty, file != SourceCache.file {
            let copy = url(file + damaged)
            try? d.write(to: copy, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
        }
        return nil
    }

    /// Writes a JSON file to the data folder, atomically, readable only by you.
    @discardableResult
    static func save<T: Encodable>(_ value: T, to file: String) -> Bool {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            // Private to you even if something else made the folder first.
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try enc.encode(value).write(to: url(file), options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(file).path)
            return true
        } catch {
            return false
        }
    }

    /// Moves your data files to the other location. Files already there are kept unless this Mac has newer ones.
    static func move(from old: DataLocation, to new: DataLocation) throws {
        let src = folder(for: old), dst = folder(for: new)
        guard src != dst else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: dst, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for name in dataFiles {
            let a = src.appendingPathComponent(name), b = dst.appendingPathComponent(name)
            guard fm.fileExists(atPath: a.path) else { continue }
            if fm.fileExists(atPath: b.path) {
                let da = (try? fm.attributesOfItem(atPath: a.path)[.modificationDate] as? Date) ?? .distantPast
                let db = (try? fm.attributesOfItem(atPath: b.path)[.modificationDate] as? Date) ?? .distantPast
                if db >= da {
                    try fm.removeItem(at: a)
                    continue
                }
                try fm.removeItem(at: b)
            }
            try fm.moveItem(at: a, to: b)
        }
    }

    /// Deletes everything this app saved on this Mac (and in iCloud Drive): tasks, ticks, notes, downloads stay unless asked.
    static func deleteAllData(includingPrep: Bool) {
        let fm = FileManager.default
        for loc in DataLocation.allCases {
            for name in dataFiles {
                for file in [name, name + damaged] { try? fm.removeItem(at: folder(for: loc).appendingPathComponent(file)) }
            }
        }
        if includingPrep { try? fm.removeItem(at: prepFolder) }
    }

    static func reveal(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Safe file and folder names: no slashes or colons, nothing hidden, not too long.
    static func safeName(_ s: String, fallback: String = "Untitled") -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        var t = s.components(separatedBy: bad).joined(separator: " ")
        t = t.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasPrefix(".") { t.removeFirst() }
        if t.count > 80 { t = String(t.prefix(80)).trimmingCharacters(in: .whitespaces) }
        return t.isEmpty ? fallback : t
    }
}

import Foundation
import AppKit
import Combine

/// Where your own data is kept. It never leaves your Mac except through your own iCloud Drive, if you choose it.
/// Nothing is ever sent to GitHub, Anthropic, or any other server.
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
        case .thisMac: return "Kept in your user folder on this Mac. Nothing is synced or uploaded. (If it was in iCloud Drive before, that copy stays there for your other Macs.)"
        case .iCloud: return "Kept in your own iCloud Drive, so your other Macs signed in to the same Apple ID see the same tasks and notes."
        }
    }
}

/// What's wrong with your files, for showing: nil when all is well.
@MainActor
final class StorageTrouble: ObservableObject {
    static let shared = StorageTrouble()
    @Published fileprivate(set) var words: String?
    /// Only when the tasks you added couldn't be read: then a list without them isn't all there.
    @Published fileprivate(set) var tasks: String?
}

enum Storage {
    /// The data files this app writes. Settings stay in macOS preferences; secrets stay in the Keychain on this Mac.
    static let dataFiles = ["completed.json", "tickets.json", "manual-tasks.json", "notes.json", "sources-cache.json", "receipt.json", WhileOff.name]
    /// These stay on this Mac, also when your data is in iCloud Drive.
    private static let onlyHere = [SourceCache.file, WhileOff.name]

    /// Set from settings when the app starts, so file access doesn't re-read settings each time.
    static var current: DataLocation = .thisMac
    /// Demo mode keeps everything in a throwaway folder.
    static var demoFolder: URL?

    /// Whether this is the Listy app itself. Only that opens your own folders and Keychain: anything else that runs this code,
    /// like the unit tests, gets a folder that's thrown away, whatever it forgets to set.
    static let isTheApp = Bundle.main.bundlePath.hasSuffix(".app") && (Bundle.main.bundleIdentifier ?? "").hasPrefix("local.listy.app")
    /// Stands in for your home folder everywhere else.
    static let pretendHome = FileManager.default.temporaryDirectory
        .appendingPathComponent("listy-home-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    private static var home: URL { isTheApp ? URL(fileURLWithPath: NSHomeDirectory()) : pretendHome }

    static var applicationSupport: URL {
        guard isTheApp else { return home.appendingPathComponent("Library/Application Support/Listy", isDirectory: true) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Listy", isDirectory: true)
    }

    /// Where macOS keeps iCloud Drive. (The tests use another folder.)
    static var drivePlace = home
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)

    /// Your iCloud Drive folder, when iCloud Drive is turned on for this Mac.
    static var iCloudDrive: URL? {
        FileManager.default.fileExists(atPath: drivePlace.path) ? drivePlace : nil
    }

    /// Your data is in iCloud Drive, and that has been turned off on this Mac: your lists look empty, but aren't.
    static var driveIsOff: Bool { demoFolder == nil && current == .iCloud && !iCloudAvailable }
    /// Whether that has been said.
    private static var saidDriveIsOff = false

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

    /// Where Exam Prep sheets go: Documents (this Mac) or iCloud Drive.
    static var prepFolder: URL { prepFolder(for: current) }

    private static func prepFolder(for location: DataLocation) -> URL {
        if let demoFolder { return demoFolder.appendingPathComponent("Prep packs", isDirectory: true) }
        if location == .iCloud, let drive = iCloudDrive {
            return drive.appendingPathComponent("Listy/Prep packs", isDirectory: true)
        }
        guard isTheApp else { return home.appendingPathComponent("Documents/Listy Prep", isDirectory: true) }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return docs.appendingPathComponent("Listy Prep", isDirectory: true)
    }

    static func url(_ file: String) -> URL { place(of: file, in: current).appendingPathComponent(file) }

    /// The folder a file is in. What was read from your calendars stays on this Mac, also when your own tasks and notes
    /// are in iCloud Drive: each Mac reads it for itself.
    private static func place(of file: String, in location: DataLocation) -> URL {
        folder(for: onlyHere.contains(file) ? .thisMac : location)
    }

    /// Earlier builds put what they read in iCloud Drive too. That copy goes.
    private static func forgetSharedCache() {
        let old = folder(for: .iCloud).appendingPathComponent(SourceCache.file)
        guard old.path != url(SourceCache.file).path else { return }
        try? FileManager.default.removeItem(at: old)
    }

    /// What's added to the name of a file that Listy would have to replace, but can't be sure you don't need.
    static let kept = ".kept"

    /// A free name beside a file, for keeping it.
    static func keptURL(for file: URL) -> URL {
        let folder = file.deletingLastPathComponent(), name = file.lastPathComponent + kept
        var n = 1
        while true {
            let u = folder.appendingPathComponent(n == 1 ? name : name + "-\(n)")
            if !FileManager.default.fileExists(atPath: u.path) { return u }
            n += 1
        }
    }

    /// The date each file had when it was last read or written here.
    private static var seen: [String: Date] = [:]
    /// Files that are there but couldn't be read: damaged, or not here from iCloud yet.
    private static var unread: Set<String> = []
    static func isUnread(_ file: String) -> Bool { unread.contains(file) }

    /// What couldn't be saved yet, as it is by now, to be tried again.
    private static var waiting: [String: () -> Bool] = [:]

    /// Saves what couldn't be saved before. (You may have made room since, and nothing else would write it until you change
    /// something again.) One that another Mac wrote meanwhile is left: that's read first.
    static func tryAgain() {
        for (file, save) in waiting where !changedElsewhere(file) { _ = save() }
    }

    // MARK: Saying what went wrong

    private enum Trouble: Equatable { case unread, setAside, unsaved }
    private static var troubles: [String: Trouble] = [:]

    /// What's in a file, in your words.
    private static func contents(of file: String) -> String {
        switch file {
        case "completed.json": return "what you finished"
        case "tickets.json": return "the steps and words on your tasks"
        case "manual-tasks.json": return "the tasks you added"
        case "receipt.json": return "your receipts"
        default: return "some of your data"
        }
    }

    /// The first thing that's wrong with your files, or nil. A file that can't be read must never look like an empty list.
    static var trouble: String? { trouble(in: dataFiles) }

    /// The same, for some of the files.
    private static func trouble(in files: [String]) -> String? {
        if driveIsOff {
            return "Your tasks and notes are in iCloud Drive, which is turned off on this Mac. Turn it on in System Settings, or choose This Mac only in Listy's Settings."
        }
        for file in files {
            guard let t = troubles[file] else { continue }
            let what = contents(of: file)
            switch t {
            case .unread: return "Listy couldn't read \(what)." + (current == .iCloud ? " It may still be coming from iCloud Drive." : "")
            case .setAside: return "Listy couldn't read \(what). The old file is kept beside the new one, with .kept in its name."
            case .unsaved: return "Listy couldn't save \(what). Check that this Mac has room."
            }
        }
        return nil
    }

    private static func note(_ t: Trouble?, _ file: String) {
        // (What was read from your calendars is only read again.)
        guard file != SourceCache.file, troubles[file] != t else { return }
        troubles[file] = t
        tellTrouble()
    }

    private static func tellTrouble() {
        let words = trouble, added = "manual-tasks.json"
        let tasks = troubles[added] == .unsaved ? nil : trouble(in: [added])
        DispatchQueue.main.async {
            StorageTrouble.shared.words = words
            StorageTrouble.shared.tasks = tasks
        }
    }

    private static func modified(_ file: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url(file).path))?[.modificationDate] as? Date
    }

    /// True when a file changed since Listy last read or wrote it (on another Mac, through iCloud Drive).
    static func changedElsewhere(_ file: String) -> Bool {
        guard let now = modified(file) else { return false }
        guard let last = seen[file] else { return true }
        return abs(now.timeIntervalSince(last)) > 1
    }

    /// Reads a JSON file from the data folder.
    static func load<T: Decodable>(_ type: T.Type, from file: String) -> T? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if driveIsOff != saidDriveIsOff {
            saidDriveIsOff = driveIsOff
            tellTrouble()
        }
        let date = modified(file)
        guard let d = try? Data(contentsOf: url(file)) else {
            // (Not marked as seen, so it's read as soon as it can be.)
            seen[file] = nil
            if date == nil { unread.remove(file) } else { unread.insert(file) }
            if date != nil { note(.unread, file) }
            return nil
        }
        seen[file] = date
        guard let value = try? dec.decode(T.self, from: d) else {
            if d.isEmpty { unread.remove(file) } else { unread.insert(file) }
            if !d.isEmpty { note(.unread, file) }
            return nil
        }
        unread.remove(file)
        waiting[file] = nil
        note(nil, file)
        return value
    }

    /// Writes a JSON file to the data folder, atomically, readable only by you.
    @discardableResult
    static func save<T: Encodable>(_ value: T, to file: String) -> Bool {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let folder = place(of: file, in: current)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            // Private to you even if something else made the folder first.
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            let data = try enc.encode(value)
            // One that couldn't be read is kept, not replaced. (The last update's tasks are only read again.)
            if unread.contains(file), file != SourceCache.file, FileManager.default.fileExists(atPath: url(file).path) {
                try FileManager.default.moveItem(at: url(file), to: keptURL(for: url(file)))
                note(.setAside, file)
            }
            unread.remove(file)
            try data.write(to: url(file), options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(file).path)
            seen[file] = modified(file)
            waiting[file] = nil
            if file == SourceCache.file { forgetSharedCache() }
            // (That an old one had to be set aside is still worth knowing.)
            if troubles[file] != .setAside { note(nil, file) }
            return true
        } catch {
            // (What was read from your calendars is only read again.)
            if file != SourceCache.file { waiting[file] = { save(value, to: file) } }
            note(.unsaved, file)
            return false
        }
    }

    /// Takes your data files to the other location (what was read from your calendars stays on this Mac). When there's
    /// one there already, the newer one is used and the other is kept beside it. A copy stays in iCloud Drive: your other
    /// Macs may be using it.
    static func move(from old: DataLocation, to new: DataLocation) throws {
        // (What you deleted while iCloud Drive was off is over when your data has been somewhere else since.)
        if new == .iCloud { try? FileManager.default.removeItem(at: url(WhileOff.name)) }
        let src = folder(for: old), dst = folder(for: new)
        guard src != dst else { return }
        tryAgain()
        try bring(dataFiles.filter { !onlyHere.contains($0) }, from: src, to: dst, leaving: old == .iCloud)
        if new == .iCloud { WhileOff.remember() }
        forgetSharedCache()
    }

    /// Copies files to another folder, and takes the old ones away once all of them are there (unless they're `leaving` a
    /// copy). If one can't be copied, everything is put back as it was.
    static func bring(_ files: [String], from src: URL, to dst: URL, leaving: Bool) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dst, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        func date(_ u: URL) -> Date { (try? fm.attributesOfItem(atPath: u.path)[.modificationDate] as? Date) ?? .distantPast }
        let there = files.filter { fm.fileExists(atPath: src.appendingPathComponent($0).path) }
        var undo: [() -> Void] = []
        do {
            for name in there {
                let a = src.appendingPathComponent(name), b = dst.appendingPathComponent(name)
                var target = b
                if fm.fileExists(atPath: b.path) {
                    let kept = keptURL(for: b)
                    if date(b) >= date(a) {
                        target = kept
                    } else {
                        try fm.moveItem(at: b, to: kept)
                        undo.append { try? fm.moveItem(at: kept, to: b) }
                    }
                }
                let made = target
                undo.append { try? fm.removeItem(at: made) }
                try fm.copyItem(at: a, to: made)
            }
        } catch {
            for step in undo.reversed() { step() }
            throw error
        }
        guard !leaving else { return }
        for name in there { try? fm.removeItem(at: src.appendingPathComponent(name)) }
    }

    /// Deletes everything this app saved on this Mac (and in iCloud Drive): tasks, ticks, notes, downloads stay unless asked.
    /// Says what couldn't be deleted, in your words, or nil when it's all gone.
    @discardableResult
    static func deleteAllData(includingPrep: Bool) -> String? {
        let fm = FileManager.default
        // (Asked first: what's known about iCloud Drive is from when it was last on.)
        let away = demoFolder == nil && !iCloudAvailable && (current == .iCloud || WhileOff.hasFilesInDrive)
        var left: [String] = []
        func look(_ url: URL, in folder: URL) {
            guard fm.fileExists(atPath: url.path) else { return }
            let drive = iCloudDrive.map { folder.path.hasPrefix($0.path + "/") } ?? false
            let place = drive ? "the Listy folder in iCloud Drive" : (folder.path as NSString).abbreviatingWithTildeInPath
            if !left.contains(place) { left.append(place) }
        }
        func delete(_ url: URL) {
            try? fm.removeItem(at: url)
            look(url, in: url.deletingLastPathComponent())
        }
        for loc in DataLocation.allCases {
            let place = folder(for: loc)
            let there = (try? fm.contentsOfDirectory(atPath: place.path)) ?? []
            for name in dataFiles {
                delete(place.appendingPathComponent(name))
                for old in there where old.hasPrefix(name + kept) { delete(place.appendingPathComponent(old)) }
            }
        }
        seen = [:]
        unread = []
        waiting = [:]
        troubles = [:]
        tellTrouble()
        // (Sheets stay where they were saved when you change where your data is kept.)
        if includingPrep {
            for loc in DataLocation.allCases {
                let sheets = prepFolder(for: loc)
                discard(sheets)
                look(sheets, in: sheets)
            }
        }
        // Your background picture. (With sample data, what's outside its own folder is yours.)
        if demoFolder == nil {
            for name in (try? fm.contentsOfDirectory(atPath: applicationSupport.path)) ?? [] where name.hasPrefix("background-") {
                delete(applicationSupport.appendingPathComponent(name))
            }
        }
        if !left.isEmpty { return "macOS didn't let Listy delete everything. What's left is in " + left.joined(separator: " and in ") + "." }
        if away { return "What's on this Mac is deleted. iCloud Drive is turned off here, so what's in it is still there. Turn it on and delete again, or delete the Listy folder in iCloud Drive yourself." }
        return nil
    }

    /// Puts something in the Trash. (The tests use another place.)
    static var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// A folder that may have files of your own in it goes to the Trash, and is only deleted when macOS can't do that.
    private static func discard(_ folder: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return }
        // (Sample data is thrown away as it is.)
        if demoFolder == nil, (try? trash(folder)) != nil { return }
        try? fm.removeItem(at: folder)
    }

    static func reveal(_ url: URL) {
        // (On the side: macOS may ask first whether Listy may use your Documents folder.)
        DispatchQueue.global(qos: .userInitiated).async {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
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

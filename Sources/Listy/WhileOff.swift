import Foundation

/// Your tasks are in iCloud Drive, and that was off on this Mac for a while. What you added and ticked meanwhile was saved on
/// this Mac. Once iCloud Drive is back it goes there too, or it would be gone from your list. What you deleted or took back is
/// written down, or it would come back.
enum WhileOff {
    private static let tasks = ManualTaskFile.name, ticks = "completed.json", more = "tickets.json"
    /// Always on this Mac, never in iCloud Drive.
    static let name = "while-off.json"

    /// What you deleted or took back while iCloud Drive was off, and when.
    struct Undone: Codable, Equatable {
        struct Task: Codable, Equatable { var task: ManualTask, at: Date }
        var tasks: [Task] = []
        /// Ticks you took away, by the task's key.
        var ticks: [String: Date] = [:]
        /// Tickets you put back on the rail.
        var parked: [String: Date] = [:]
    }

    /// Writes down what you delete or take back, when iCloud Drive is off (or back, and what you did isn't there yet).
    @MainActor
    static func note(_ change: (inout Undone) -> Void) {
        guard Storage.demoFolder == nil, Storage.current == .iCloud, !Storage.iCloudAvailable || isWaiting else { return }
        let before = Storage.load(Undone.self, from: name) ?? Undone()
        var now = before
        change(&now)
        if now != before { Storage.save(now, to: name) }
    }

    /// Whether there's anything on this Mac that has to go to iCloud Drive.
    private static var isWaiting: Bool {
        [tasks, ticks, more, name].contains { FileManager.default.fileExists(atPath: Storage.applicationSupport.appendingPathComponent($0).path) }
    }

    /// Which of these files were in iCloud Drive when it was last on. (Written down in macOS's settings.)
    private static let known = "filesInICloudDrive"

    /// Whether there was anything of yours in it then.
    static var hasFilesInDrive: Bool { UserDefaults.standard.stringArray(forKey: known)?.isEmpty == false }

    /// Writes them down. Also as you choose iCloud Drive: it may go off before Listy looks there again.
    static func remember() {
        let place = Storage.folder(for: .iCloud), defaults = UserDefaults.standard
        let inDrive = [tasks, ticks, more].filter { FileManager.default.fileExists(atPath: place.appendingPathComponent($0).path) }
        if defaults.stringArray(forKey: known) != inDrive { defaults.set(inDrive, forKey: known) }
    }

    /// Says whether there was anything.
    @MainActor @discardableResult
    static func bring(into engine: SyncEngine) -> Bool {
        let fm = FileManager.default, here = Storage.applicationSupport
        func file(_ name: String) -> URL { here.appendingPathComponent(name) }
        // (With your data in iCloud Drive, these are only on this Mac when they couldn't be there.)
        guard !engine.demo, Storage.demoFolder == nil, Storage.current == .iCloud, Storage.iCloudAvailable, let completions = engine.completions
        else { return false }
        guard isWaiting else {
            remember()
            return false
        }
        let inDrive = [tasks, ticks, more].filter { fm.fileExists(atPath: Storage.url($0).path) }
        // (What's in iCloud Drive can arrive late, and nothing may be written in its place before it's here. What never was in
        // it isn't waited for: with only your calendars' tasks there, one you added meanwhile stayed away for good.)
        guard Set(UserDefaults.standard.stringArray(forKey: known) ?? [tasks]).isSubset(of: inDrive), ![tasks, ticks, more].contains(where: Storage.isUnread)
        else { return false }
        // (Then what's on your list is only what's on this Mac, and it has to be saved there.)
        if !inDrive.contains(tasks) { engine.reloadManual() }
        func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
            let d = JSONDecoder()
            d.dateDecodingStrategy = .iso8601
            return (try? Data(contentsOf: file(name))).flatMap { try? d.decode(type, from: $0) }
        }
        let added = read([ManualTask].self, tasks), done = read([CompletedTask].self, ticks), rest = read(TicketExtras.self, more)
        let undone = read(Undone.self, name)
        // (A task you changed meanwhile is as you left it here, unless your other Mac wrote its list after that.)
        func written(_ url: URL) -> Date { (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? .distantPast }
        let there = written(Storage.url(tasks)), newer = written(file(tasks)) > there
        // (One you deleted stays when you've changed it on your other Mac since.)
        func same(_ a: ManualTask, _ b: ManualTask) -> Bool {
            var a = a
            (a.board, a.desk) = (b.board, b.desk)
            return a == b
        }
        let gone = (undone?.tasks ?? []).filter { d in
            guard there > d.at, let t = engine.manualTasks.first(where: { $0.id == d.task.id }) else { return true }
            return same(t, d.task)
        }
        guard engine.bring(added ?? [], onBoard: false, newer: newer, without: Set(gone.map(\.task.id))),
              completions.bring(done ?? [], rest ?? TicketExtras(), without: undone ?? Undone()) else { return false }
        // (One that can't be read stays.)
        let files = [(tasks, added != nil), (ticks, done != nil), (more, rest != nil), (name, undone != nil)]
        for (name, was) in files where was { try? fm.removeItem(at: file(name)) }
        return files.contains { $0.1 }
    }
}

import Foundation

/// Your tasks are in iCloud Drive, and that was off on this Mac for a while. What you added and ticked meanwhile was saved on
/// this Mac. Once iCloud Drive is back it goes there too, or it would be gone from your list.
enum WhileOff {
    private static let tasks = ManualTaskFile.name, ticks = "completed.json", more = "tickets.json"

    /// Says whether there was anything.
    @MainActor @discardableResult
    static func bring(into engine: SyncEngine) -> Bool {
        let fm = FileManager.default, here = Storage.applicationSupport
        func file(_ name: String) -> URL { here.appendingPathComponent(name) }
        // (With your data in iCloud Drive, these are only on this Mac when they couldn't be there.)
        guard !engine.demo, Storage.demoFolder == nil, Storage.current == .iCloud, Storage.iCloudAvailable, let completions = engine.completions,
              [tasks, ticks, more].contains(where: { fm.fileExists(atPath: file($0).path) }) else { return false }
        // (What's in iCloud Drive can arrive late, and nothing may be written in its place before it's here.)
        guard fm.fileExists(atPath: Storage.url(tasks).path), ![tasks, ticks, more].contains(where: Storage.isUnread) else { return false }
        func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
            let d = JSONDecoder()
            d.dateDecodingStrategy = .iso8601
            return (try? Data(contentsOf: file(name))).flatMap { try? d.decode(type, from: $0) }
        }
        let added = read([ManualTask].self, tasks), done = read([CompletedTask].self, ticks), rest = read(TicketExtras.self, more)
        // (A task you changed meanwhile is as you left it here, unless your other Mac wrote its list after that.)
        func written(_ url: URL) -> Date { (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? .distantPast }
        let newer = written(file(tasks)) > written(Storage.url(tasks))
        guard engine.bring(added ?? [], onBoard: false, newer: newer), completions.bring(done ?? [], rest ?? TicketExtras()) else { return false }
        // (One that can't be read stays.)
        for (name, was) in [(tasks, added != nil), (ticks, done != nil), (more, rest != nil)] where was { try? fm.removeItem(at: file(name)) }
        return added != nil || done != nil || rest != nil
    }
}

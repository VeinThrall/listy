import Foundation

// MARK: - The last update, kept on this Mac

/// What the sources sent last time, so Listy shows your tasks the moment it opens instead of
/// an empty rail. Always on this Mac, also when your own tasks and notes are in iCloud Drive.
struct SourceCache: Codable {
    var dated: [SourceEntry]
    var saved: Date

    static let file = "sources-cache.json"

    enum CodingKeys: String, CodingKey { case dated, saved }

    static func load() -> SourceCache? { Storage.load(SourceCache.self, from: file) }

    static func save(_ c: SourceCache) { Storage.save(c.bare, to: file) }

    /// Without the notes on your calendar's events: macOS guards those, and this is a plain file. It's only there to show
    /// what's due until your calendars are read again.
    var bare: SourceCache {
        SourceCache(dated: dated.map { e in
            var e = e
            if e.source == .apple { e.note = nil }
            return e
        }, saved: saved)
    }
}

extension SourceCache {
    /// One that can't be read (from a place Listy doesn't know) is left out, and the rest still shows.
    private struct OneEntry: Decodable {
        let entry: SourceEntry?
        init(from decoder: Decoder) throws { entry = try? decoder.singleValueContainer().decode(SourceEntry.self) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(dated: try c.decode([OneEntry].self, forKey: .dated).compactMap(\.entry), saved: try c.decode(Date.self, forKey: .saved))
    }
}

// MARK: - Why there's nothing

/// Why a list of tasks is empty. "All clear" is only for when everything could be read: a connection that failed must never
/// look like it.
enum EmptyReason: Equatable {
    /// There's really nothing.
    case clear
    /// It hasn't all been read yet.
    case reading
    /// Something couldn't be read, and what it said.
    case trouble(String)

    var title: String {
        switch self {
        case .clear: return "All clear"
        case .reading: return "Reading your tasks…"
        case .trouble: return "Couldn't read all your tasks"
        }
    }

    var detail: String {
        switch self {
        case .clear, .reading: return ""
        case .trouble(let why): return why
        }
    }

    /// `anySource`: whether there's anything to read. (With only tasks of your own, nothing can go wrong.)
    static func of(anySource: Bool, everRead: Bool, problem: String?) -> EmptyReason {
        guard anySource else { return .clear }
        if let problem { return .trouble(problem) }
        return everRead ? .clear : .reading
    }

    @MainActor static func now(engine: SyncEngine, store: ConfigStore) -> EmptyReason {
        // (Sample data is always all there.)
        guard !engine.demo else { return .clear }
        // (Your own tasks count too, also with nothing connected.)
        if let why = StorageTrouble.shared.tasks { return .trouble(why) }
        return of(anySource: store.config.readsAnything, everRead: engine.lastSync != nil, problem: engine.problem)
    }
}

extension Config {
    /// Whether any source is on.
    var readsAnything: Bool { appleEnabled }
}

// MARK: - How the Tasks page looks

/// The Tasks page as a rail of order tickets, a wall of sticky notes, or both.
enum TasksView: String, Codable, CaseIterable, Identifiable {
    case rail
    case notes
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rail: return "Rail"
        case .notes: return "Sticky notes"
        case .both: return "Rail + notes"
        }
    }

    var detail: String {
        switch self {
        case .rail: return "Every task is an order ticket on the kitchen rail."
        case .notes: return "Every task is a sticky note on a board."
        case .both: return "Your calendars on the rail, your own tasks as sticky notes."
        }
    }

    var symbol: String {
        switch self {
        case .rail: return "ticket"
        case .notes: return "note.text"
        case .both: return "rectangle.split.1x2"
        }
    }
}

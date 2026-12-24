import Foundation
import Network

// MARK: - Courses

/// A course found in your sources, for the "Which courses?" picker.
struct CourseInfo: Identifiable, Hashable {
    let name: String
    let sources: [SourceKind]
    let count: Int

    var id: String { name }

    /// "AnimoSpace", "AnimoSpace · Gmail"…
    var from: String { sources.map(\.label).joined(separator: " · ") }

    /// Every course named in these entries (your own tasks aren't counted), A to Z.
    static func found(in entries: [SourceEntry]) -> [CourseInfo] {
        var kinds: [String: Set<SourceKind>] = [:]
        var counts: [String: Int] = [:]
        for e in entries where e.source != .manual {
            guard let c = e.course?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty else { continue }
            kinds[c, default: []].insert(e.source)
            counts[c, default: 0] += 1
        }
        return kinds.keys.sorted().map { name in
            let set = kinds[name] ?? []
            return CourseInfo(name: name, sources: SourceKind.allCases.filter { set.contains($0) }, count: counts[name] ?? 0)
        }
    }

    /// Leaves out tasks from hidden courses. Your own tasks always stay.
    static func visible(_ entries: [SourceEntry], hiding hidden: Set<String>) -> [SourceEntry] {
        guard !hidden.isEmpty else { return entries }
        return entries.filter { e in
            guard e.source != .manual, let c = e.course?.trimmingCharacters(in: .whitespacesAndNewlines) else { return true }
            return !hidden.contains(c)
        }
    }
}

// MARK: - The last update, kept on this Mac

/// What the sources sent last time, so Listy shows your tasks the moment it opens (and while offline) instead of
/// an empty rail. Always on this Mac, also when your own tasks and notes are in iCloud Drive.
struct SourceCache: Codable {
    var dated: [SourceEntry]
    var undated: [SourceEntry]
    var saved: Date

    static let file = "sources-cache.json"

    static func load() -> SourceCache? { Storage.load(SourceCache.self, from: file) }

    static func save(_ c: SourceCache) { Storage.save(c, to: file) }
}

// MARK: - Why there's nothing

/// Why a list of tasks is empty. "All clear" is only for when everything could be read: a connection that failed must never
/// look like it.
enum EmptyReason: Equatable {
    /// There's really nothing.
    case clear
    /// It hasn't all been read yet.
    case reading
    /// AnimoSpace needs you to sign in (again).
    case signIn
    /// Something couldn't be read, and what it said.
    case trouble(String)

    var title: String {
        switch self {
        case .clear: return "All clear"
        case .reading: return "Reading your tasks…"
        case .signIn: return "You're signed out of AnimoSpace"
        case .trouble: return "Couldn't read all your tasks"
        }
    }

    var detail: String {
        switch self {
        case .clear, .reading: return ""
        case .signIn: return "Sign in to see your school tasks."
        case .trouble(let why): return why
        }
    }

    /// `anySource`: whether there's anything to read. (With only tasks of your own, nothing can go wrong.)
    static func of(anySource: Bool, signedOut: Bool, everRead: Bool, problem: String?) -> EmptyReason {
        guard anySource else { return .clear }
        if signedOut { return .signIn }
        if let problem { return .trouble(problem) }
        return everRead ? .clear : .reading
    }

    @MainActor static func now(engine: SyncEngine, store: ConfigStore, session: CanvasSession) -> EmptyReason {
        // (Sample data is always all there.)
        guard !engine.demo else { return .clear }
        // (Your own tasks count too, also with nothing connected.)
        if let why = StorageTrouble.shared.tasks { return .trouble(why) }
        let c = store.config
        if c.wantsSchoolSignIn, session.needsSignIn, SignIns.shared.state == .refused {
            return .trouble("Listy can't read your sign-ins. Try again, then press Always Allow.")
        }
        return of(anySource: c.readsAnything, signedOut: mustSignIn(store, session),
                  everRead: engine.lastSync != nil, problem: engine.problem)
    }

    /// AnimoSpace needs you to sign in. (After Deny, when macOS asked about your sign-ins, you may well be signed in still.)
    @MainActor static func mustSignIn(_ store: ConfigStore, _ session: CanvasSession) -> Bool {
        store.config.wantsSchoolSignIn && session.needsSignIn && SignIns.shared.state != .refused
    }
}

extension Config {
    /// Whether any source is on.
    var readsAnything: Bool { canvasEnabled || classroomEnabled || gmailEnabled || googleCalendarEnabled || appleEnabled }
    /// AnimoSpace is read with your school sign-in. (With a token or a calendar link there's nothing to sign in to.)
    var wantsSchoolSignIn: Bool { canvasEnabled && canvasMode == .signIn }
}

// MARK: - Internet coming back

/// Tells Listy when the internet comes back after being off, so it can sync right away.
@MainActor
final class Connectivity {
    static let shared = Connectivity()

    var onReturn: (() -> Void)?
    private let monitor = NWPathMonitor()
    private var offline = false
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.update(online: online) }
        }
        monitor.start(queue: DispatchQueue(label: "local.listy.network"))
    }

    private func update(online: Bool) {
        if online && offline { onReturn?() }
        offline = !online
    }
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
        case .both: return "School tasks on the rail, your own tasks as sticky notes."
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

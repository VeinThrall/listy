import Foundation

// MARK: - HTTP

enum HTTP {
    /// Every request goes through this one. It writes nothing to disk: no copies of replies,
    /// and no cookies of its own.
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        // (Else a server that sends a letter now and then could keep Listy waiting for a week, and nothing would be read anew.)
        c.timeoutIntervalForResource = 300
        return URLSession(configuration: c)
    }()

    /// Builds before 1.2.0 could leave copies of replies in Listy's cache folder. They go.
    static func forgetOldReplies() {
        DispatchQueue.global(qos: .utility).async { URLCache.shared.removeAllCachedResponses() }
    }
}

/// Sent on to another address, a request leaves anything private behind, and it only ever goes on over https.
final class SafeRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = SafeRedirects()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.next(request, from: response.url))
    }

    /// The request to follow it with, or nil to stop there.
    static func next(_ request: URLRequest, from: URL?) -> URLRequest? {
        guard let to = request.url, to.scheme?.lowercased() == "https", let host = to.host?.lowercased() else { return nil }
        guard host != from?.host?.lowercased() else { return request }
        // (What a request carries in its body, like a token, never goes to another address.)
        guard ["GET", "HEAD"].contains(request.httpMethod ?? "GET") else { return nil }
        var clean = request
        for header in ["Authorization", "Cookie"] { clean.setValue(nil, forHTTPHeaderField: header) }
        return clean
    }
}

// MARK: - Dates

struct Fmt {
    let tz: TimeZone

    /// Making a date formatter is slow, and lists format hundreds of dates, so each format is made once and reused.
    private static var cache: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    private func formatter(_ format: String) -> DateFormatter {
        let key = tz.identifier + "|" + format
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let f = Self.cache[key] { return f }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_PH")
        f.timeZone = tz
        f.dateFormat = format
        Self.cache[key] = f
        return f
    }

    func string(_ d: Date, _ format: String) -> String {
        let f = formatter(format)
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return f.string(from: d)
    }
    func time(_ d: Date) -> String { string(d, "h:mm a") }
    func day(_ d: Date) -> String { string(d, "EEEE, MMM d") }
}

// MARK: - Strings and data

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// For what's one line, like a title: pasted into a field, several lines stay several.
    var oneLine: String { components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " ") }
}

extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL s: String) {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        self.init(base64Encoded: t)
    }
}

/// Joins the parts that are present with " · ", e.g. "FDNACCT · Due Dec 18".
/// Taking each part as its own argument keeps these lines quick for the compiler to check.
func metaLine(_ parts: String?...) -> String {
    parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
}

/// Only open links that use https.
func safeLink(_ u: URL?) -> URL? {
    guard let u, u.scheme?.lowercased() == "https" else { return nil }
    return u
}

// MARK: - Settings

struct Config: Codable, Equatable {
    var timeZoneID: String = "Asia/Manila"
    var refreshMinutes: Int = 15
    var daysAhead: Int = 30
    var daysBack: Int = 14
    var onboardingDone: Bool = false
    var appearance: AppearanceMode = .light
    var backgroundID: String = "none"
    var backgroundImageName: String = ""
    var backgroundDim: Double = 0.25
    var overviewRange: OverviewRange = .twoWeeks
    var termStart: Date?
    var termEnd: Date?
    var keepInMenuBar: Bool = true
    var hideDockIcon: Bool = false
    var reminderLead: ReminderLead = .off
    var soundEffects: Bool = true
    /// How loud the app's sounds are, from 0 to 1.
    var soundVolume: Double = 0.7
    /// Your school's colors for the whole app.
    var school: SchoolTheme = .dlsu
    var stations: [StationDef] = StationDef.defaults
    var reportDay: ReportDay = .sunday
    var dailyReport: Bool = true
    /// Minutes after midnight, in your time zone.
    var dailyReportMinute: Int = 20 * 60
    /// 0 turns the exam heads-up off.
    var examHeadsUpDays: Int = 3
    var examHeadsUpMinute: Int = 9 * 60
    /// Where the Get cooking timer starts.
    var cookMinutes: Int = 50
    /// Where tasks, ticks and sticky notes are kept.
    var dataLocation: DataLocation = .thisMac
    /// Task notes also show on your Mac's desktop.
    var taskNotesOnDesktop: Bool = true
    /// Your desktop: your tasks as sticky notes, a rail, or both (on or off is `taskNotesOnDesktop`). Asked once.
    var deskView: TasksView = .notes
    var deskAsked: Bool = false
    /// How many school tasks get a sticky note on the desktop (0 = all of them). Your own tasks always do.
    var deskNoteCount: Int = 8
    /// How the rail looks, wherever there is one: kitchen steel, a chef's board, or chef's whites.
    var railLook: RailLook = .kitchen
    /// Picking up a sticky note: its tape lifts off with the paper, or is peeled from the right or the left.
    var tapeWay: TapeWay = .together
    /// The shortcut that brings your notes and rail in front of everything (and puts them back).
    var peekKey: PeekKey = .space
    /// The little paper tab at the edge of the screen that does the same.
    var peekTab: Bool = true
    /// Whether Listy has been set to open when you log in (done once; after that it's yours to change).
    var loginItemSet: Bool = false
    /// A receipt printer on the desktop: log what you did, print your day, rip it off, spike it.
    var deskPrinter: Bool = true
    /// Your sticky notes: one for each task, or one lined list, and the list's color.
    var notesStyle: NotesStyle = .each
    var listPaper: UInt32 = PostIt.canary
    /// The Tasks page as a rail, sticky notes, or both. Asked the first time you open it.
    var tasksView: TasksView = .rail
    var tasksViewAsked: Bool = false
    /// Download each quiz's and exam's prep pack on its own once its review window starts.
    var autoPrep: Bool = true
    var appleEnabled: Bool = false
    var appleCalendarIDs: [String] = []
    var appleWriteEnabled: Bool = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case timeZoneID, refreshMinutes, daysAhead, daysBack, onboardingDone, appearance, backgroundID, backgroundImageName, backgroundDim, overviewRange, termStart, termEnd, keepInMenuBar, hideDockIcon, reminderLead, soundEffects, soundVolume, school, stations, reportDay, dailyReport, dailyReportMinute, examHeadsUpDays, examHeadsUpMinute, cookMinutes, dataLocation, taskNotesOnDesktop, notesStyle, listPaper, tasksView, tasksViewAsked, deskView, deskAsked, deskNoteCount, railLook, tapeWay, peekKey, peekTab, loginItemSet, deskPrinter, autoPrep, appleEnabled, appleCalendarIDs, appleWriteEnabled
    }

    // Missing keys fall back to defaults, so adding settings in an update never resets the user's setup.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        // A number that no one could have set (the file was damaged, or changed by hand) would stop Listy each time it opens.
        func within<T: Comparable>(_ r: ClosedRange<T>, _ n: T) -> T { min(r.upperBound, max(r.lowerBound, n)) }
        timeZoneID = (try? c.decodeIfPresent(String.self, forKey: .timeZoneID)) ?? d.timeZoneID
        refreshMinutes = within(5...1440, (try? c.decodeIfPresent(Int.self, forKey: .refreshMinutes)) ?? d.refreshMinutes)
        daysAhead = within(1...366, (try? c.decodeIfPresent(Int.self, forKey: .daysAhead)) ?? d.daysAhead)
        daysBack = within(1...366, (try? c.decodeIfPresent(Int.self, forKey: .daysBack)) ?? d.daysBack)
        onboardingDone = (try? c.decodeIfPresent(Bool.self, forKey: .onboardingDone)) ?? d.onboardingDone
        appearance = (try? c.decodeIfPresent(AppearanceMode.self, forKey: .appearance)) ?? d.appearance
        backgroundID = (try? c.decodeIfPresent(String.self, forKey: .backgroundID)) ?? d.backgroundID
        backgroundImageName = (try? c.decodeIfPresent(String.self, forKey: .backgroundImageName)) ?? d.backgroundImageName
        backgroundDim = within(0...1, (try? c.decodeIfPresent(Double.self, forKey: .backgroundDim)) ?? d.backgroundDim)
        overviewRange = (try? c.decodeIfPresent(OverviewRange.self, forKey: .overviewRange)) ?? d.overviewRange
        termStart = try? c.decodeIfPresent(Date.self, forKey: .termStart)
        termEnd = try? c.decodeIfPresent(Date.self, forKey: .termEnd)
        keepInMenuBar = (try? c.decodeIfPresent(Bool.self, forKey: .keepInMenuBar)) ?? d.keepInMenuBar
        hideDockIcon = (try? c.decodeIfPresent(Bool.self, forKey: .hideDockIcon)) ?? d.hideDockIcon
        reminderLead = (try? c.decodeIfPresent(ReminderLead.self, forKey: .reminderLead)) ?? d.reminderLead
        soundEffects = (try? c.decodeIfPresent(Bool.self, forKey: .soundEffects)) ?? d.soundEffects
        soundVolume = within(0...1, (try? c.decodeIfPresent(Double.self, forKey: .soundVolume)) ?? d.soundVolume)
        school = (try? c.decodeIfPresent(SchoolTheme.self, forKey: .school)) ?? d.school
        stations = (try? c.decodeIfPresent([StationDef].self, forKey: .stations)) ?? d.stations
        reportDay = (try? c.decodeIfPresent(ReportDay.self, forKey: .reportDay)) ?? d.reportDay
        dailyReport = (try? c.decodeIfPresent(Bool.self, forKey: .dailyReport)) ?? d.dailyReport
        dailyReportMinute = within(0...1439, (try? c.decodeIfPresent(Int.self, forKey: .dailyReportMinute)) ?? d.dailyReportMinute)
        examHeadsUpDays = within(0...60, (try? c.decodeIfPresent(Int.self, forKey: .examHeadsUpDays)) ?? d.examHeadsUpDays)
        examHeadsUpMinute = within(0...1439, (try? c.decodeIfPresent(Int.self, forKey: .examHeadsUpMinute)) ?? d.examHeadsUpMinute)
        cookMinutes = within(1...600, (try? c.decodeIfPresent(Int.self, forKey: .cookMinutes)) ?? d.cookMinutes)
        dataLocation = (try? c.decodeIfPresent(DataLocation.self, forKey: .dataLocation)) ?? d.dataLocation
        taskNotesOnDesktop = (try? c.decodeIfPresent(Bool.self, forKey: .taskNotesOnDesktop)) ?? d.taskNotesOnDesktop
        notesStyle = (try? c.decodeIfPresent(NotesStyle.self, forKey: .notesStyle)) ?? d.notesStyle
        listPaper = (try? c.decodeIfPresent(UInt32.self, forKey: .listPaper)) ?? d.listPaper
        tasksView = (try? c.decodeIfPresent(TasksView.self, forKey: .tasksView)) ?? d.tasksView
        tasksViewAsked = (try? c.decodeIfPresent(Bool.self, forKey: .tasksViewAsked)) ?? d.tasksViewAsked
        deskView = (try? c.decodeIfPresent(TasksView.self, forKey: .deskView)) ?? d.deskView
        deskAsked = (try? c.decodeIfPresent(Bool.self, forKey: .deskAsked)) ?? d.deskAsked
        deskNoteCount = within(0...500, (try? c.decodeIfPresent(Int.self, forKey: .deskNoteCount)) ?? d.deskNoteCount)
        railLook = (try? c.decodeIfPresent(RailLook.self, forKey: .railLook)) ?? d.railLook
        tapeWay = (try? c.decodeIfPresent(TapeWay.self, forKey: .tapeWay)) ?? d.tapeWay
        peekKey = (try? c.decodeIfPresent(PeekKey.self, forKey: .peekKey)) ?? d.peekKey
        peekTab = (try? c.decodeIfPresent(Bool.self, forKey: .peekTab)) ?? d.peekTab
        loginItemSet = (try? c.decodeIfPresent(Bool.self, forKey: .loginItemSet)) ?? d.loginItemSet
        deskPrinter = (try? c.decodeIfPresent(Bool.self, forKey: .deskPrinter)) ?? d.deskPrinter
        autoPrep = (try? c.decodeIfPresent(Bool.self, forKey: .autoPrep)) ?? d.autoPrep
        appleEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .appleEnabled)) ?? d.appleEnabled
        appleCalendarIDs = (try? c.decodeIfPresent([String].self, forKey: .appleCalendarIDs)) ?? d.appleCalendarIDs
        appleWriteEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .appleWriteEnabled)) ?? d.appleWriteEnabled
    }
}

extension Config {
    /// The settings of a Listy that's new on this Mac: it goes by the Mac's own time. (Later on it stays with the time zone in
    /// Settings, wherever you take your Mac.)
    static func fresh(_ zone: TimeZone = .current) -> Config {
        var c = Config()
        c.timeZoneID = zone.identifier
        return c
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config: Config {
        didSet {
            apply()
            save()
        }
    }
    /// Demo mode keeps its settings apart from yours and never saves them.
    let demo: Bool

    init(demo: Bool = false, initial: Config? = nil) {
        self.demo = demo
        if let initial {
            config = initial
        } else if !demo, let d = UserDefaults.standard.data(forKey: "config"),
                  let c = try? JSONDecoder().decode(Config.self, from: d) {
            config = c
        } else {
            config = demo ? Config() : .fresh()
        }
        apply()
    }

    /// Settings that the rest of the app reads directly: where data lives, school colors, sounds and the time zone.
    private func apply() {
        Storage.current = config.dataLocation
        Theme.school = config.school
        if Theme.room?.look != config.room?.look { RoomArt.keepOnly(config.room?.look) }
        Theme.room = config.room
        config.scheme.wear()
        Sounds.enabled = config.soundEffects
        Sounds.volume = Float(config.soundVolume)
        Countdown.calendar = calendar
        ReceiptFormat.zone = timeZone
    }

    private func save() {
        guard !demo else { return }
        if let d = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(d, forKey: "config")
        }
    }

    var timeZone: TimeZone { TimeZone(identifier: config.timeZoneID) ?? .current }

    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }
}

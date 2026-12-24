import Foundation
import Security
import CryptoKit

// MARK: - HTTP

struct HTTPError: LocalizedError {
    let status: Int
    let body: String
    var errorDescription: String? {
        switch status {
        case 401: return "Not authorized (401). Check the token or reconnect."
        case 403: return "Access denied (403). Your school or account may block this."
        // (A whole web page says nothing in 160 letters.)
        default: return body.trimmed.hasPrefix("<") ? "Server returned \(status)." : "Server returned \(status). \(body.prefix(160))"
        }
    }
}

enum HTTP {
    /// Every request goes through this one. It writes nothing to disk: no copies of replies (your courses, your mail, a
    /// sign-in's token), and no cookies of its own.
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// Builds before 1.2.0 could leave copies of replies in Listy's cache folder. They go.
    static func forgetOldReplies() {
        DispatchQueue.global(qos: .utility).async { URLCache.shared.removeAllCachedResponses() }
    }

    static func data(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (d, r) = try await session.data(for: req, delegate: SafeRedirects.shared)
        guard let h = r as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(h.statusCode) else {
            throw HTTPError(status: h.statusCode, body: String(decoding: d, as: UTF8.self))
        }
        return (d, h)
    }

    static func json<T: Decodable>(_ req: URLRequest) async throws -> T {
        let (d, _) = try await data(req)
        return try JSONDecoder().decode(T.self, from: d)
    }

    static func text(_ req: URLRequest) async throws -> String {
        let (d, _) = try await data(req)
        return String(decoding: d, as: UTF8.self)
    }
}

/// Sent on to another address, a request leaves your sign-in behind, and it only ever goes on over https.
/// (AnimoSpace keeps its files on another server, so this happens with every download.)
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

enum FormEncoding {
    static func encode(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields.map { k, v in
            (k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k) + "=" +
            (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.joined(separator: "&")
    }
}

// MARK: - Dates

enum ISO {
    static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return plain.date(from: s) ?? fractional.date(from: s)
    }

    static func string(_ d: Date) -> String { plain.string(from: d) }
}

enum DayDate {
    static func formatter(_ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
    static func parse(_ s: String, _ tz: TimeZone) -> Date? { formatter(tz).date(from: s) }
    static func string(_ d: Date, _ tz: TimeZone) -> String { formatter(tz).string(from: d) }
}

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

    /// Capture groups of the first match; index 0 is the whole match.
    func firstGroups(_ pattern: String, options: NSRegularExpression.Options = []) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let ns = self as NSString
        guard let m = re.firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }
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

enum PKCE {
    static func verifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL
    }
    static func challenge(_ verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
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

enum CanvasMode: String, Codable, CaseIterable, Hashable {
    /// Sign in with your school account inside the app (recommended): everything, including undated work and files.
    case signIn
    case apiToken, icsFeed
}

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
    /// Sticky notes on the desktop.
    var notesOnDesktop: Bool = true
    /// Task notes (the sticky board on Today) look like sticky notes or order tickets.
    var taskNoteLook: TaskNoteLook = .sticky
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
    /// The Tasks page as a rail, sticky notes, or both. Asked the first time you open it.
    var tasksView: TasksView = .rail
    var tasksViewAsked: Bool = false
    /// Courses whose tasks you don't want to see (by course name, as your sources write it).
    var hiddenCourses: [String] = []
    /// Courses you've already been asked about, so new ones (a new term) are asked about once.
    var knownCourses: [String] = []
    /// Download each quiz's and exam's prep pack on its own once its review window starts.
    var autoPrep: Bool = true
    var canvasEnabled: Bool = false
    var canvasMode: CanvasMode = .signIn
    var canvasBaseURL: String = "https://dlsu.instructure.com"
    var classroomEnabled: Bool = false
    var googleClientID: String = ""
    var googleGrantedScopes: [String] = []
    var googleEmail: String?
    var gmailEnabled: Bool = false
    var gmailQuery: String = "newer_than:45d (deadline OR due OR exam OR quiz OR submission OR is:starred) -category:promotions -category:social"
    var gmailMax: Int = 40
    var googleCalendarEnabled: Bool = false
    var googleCalendarIDs: [String] = []
    var googleWriteEnabled: Bool = false
    var googleMirrorCalendarID: String?
    var googleICSFallback: Bool = false
    var appleEnabled: Bool = false
    var appleCalendarIDs: [String] = []
    var appleWriteEnabled: Bool = false
    var appleMirrorCalendarID: String?

    init() {}

    enum CodingKeys: String, CodingKey {
        case timeZoneID, refreshMinutes, daysAhead, daysBack, onboardingDone, appearance, backgroundID, backgroundImageName, backgroundDim, overviewRange, termStart, termEnd, keepInMenuBar, hideDockIcon, reminderLead, soundEffects, soundVolume, school, stations, reportDay, dailyReport, dailyReportMinute, examHeadsUpDays, examHeadsUpMinute, cookMinutes, dataLocation, notesOnDesktop, taskNoteLook, taskNotesOnDesktop, tasksView, tasksViewAsked, hiddenCourses, knownCourses, deskView, deskAsked, deskNoteCount, railLook, tapeWay, peekKey, peekTab, loginItemSet, deskPrinter, autoPrep, canvasEnabled, canvasMode, canvasBaseURL, classroomEnabled, googleClientID, googleGrantedScopes, googleEmail, gmailEnabled, gmailQuery, gmailMax, googleCalendarEnabled, googleCalendarIDs, googleWriteEnabled, googleMirrorCalendarID, googleICSFallback, appleEnabled, appleCalendarIDs, appleWriteEnabled, appleMirrorCalendarID
    }

    // Missing keys fall back to defaults, so adding settings in an update never resets the user's setup.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        timeZoneID = (try? c.decodeIfPresent(String.self, forKey: .timeZoneID)) ?? d.timeZoneID
        refreshMinutes = (try? c.decodeIfPresent(Int.self, forKey: .refreshMinutes)) ?? d.refreshMinutes
        daysAhead = (try? c.decodeIfPresent(Int.self, forKey: .daysAhead)) ?? d.daysAhead
        daysBack = (try? c.decodeIfPresent(Int.self, forKey: .daysBack)) ?? d.daysBack
        onboardingDone = (try? c.decodeIfPresent(Bool.self, forKey: .onboardingDone)) ?? d.onboardingDone
        appearance = (try? c.decodeIfPresent(AppearanceMode.self, forKey: .appearance)) ?? d.appearance
        backgroundID = (try? c.decodeIfPresent(String.self, forKey: .backgroundID)) ?? d.backgroundID
        backgroundImageName = (try? c.decodeIfPresent(String.self, forKey: .backgroundImageName)) ?? d.backgroundImageName
        backgroundDim = (try? c.decodeIfPresent(Double.self, forKey: .backgroundDim)) ?? d.backgroundDim
        overviewRange = (try? c.decodeIfPresent(OverviewRange.self, forKey: .overviewRange)) ?? d.overviewRange
        termStart = try? c.decodeIfPresent(Date.self, forKey: .termStart)
        termEnd = try? c.decodeIfPresent(Date.self, forKey: .termEnd)
        keepInMenuBar = (try? c.decodeIfPresent(Bool.self, forKey: .keepInMenuBar)) ?? d.keepInMenuBar
        hideDockIcon = (try? c.decodeIfPresent(Bool.self, forKey: .hideDockIcon)) ?? d.hideDockIcon
        reminderLead = (try? c.decodeIfPresent(ReminderLead.self, forKey: .reminderLead)) ?? d.reminderLead
        soundEffects = (try? c.decodeIfPresent(Bool.self, forKey: .soundEffects)) ?? d.soundEffects
        soundVolume = min(1, max(0, (try? c.decodeIfPresent(Double.self, forKey: .soundVolume)) ?? d.soundVolume))
        school = (try? c.decodeIfPresent(SchoolTheme.self, forKey: .school)) ?? d.school
        stations = (try? c.decodeIfPresent([StationDef].self, forKey: .stations)) ?? d.stations
        reportDay = (try? c.decodeIfPresent(ReportDay.self, forKey: .reportDay)) ?? d.reportDay
        dailyReport = (try? c.decodeIfPresent(Bool.self, forKey: .dailyReport)) ?? d.dailyReport
        dailyReportMinute = (try? c.decodeIfPresent(Int.self, forKey: .dailyReportMinute)) ?? d.dailyReportMinute
        examHeadsUpDays = (try? c.decodeIfPresent(Int.self, forKey: .examHeadsUpDays)) ?? d.examHeadsUpDays
        examHeadsUpMinute = (try? c.decodeIfPresent(Int.self, forKey: .examHeadsUpMinute)) ?? d.examHeadsUpMinute
        cookMinutes = (try? c.decodeIfPresent(Int.self, forKey: .cookMinutes)) ?? d.cookMinutes
        dataLocation = (try? c.decodeIfPresent(DataLocation.self, forKey: .dataLocation)) ?? d.dataLocation
        notesOnDesktop = (try? c.decodeIfPresent(Bool.self, forKey: .notesOnDesktop)) ?? d.notesOnDesktop
        taskNoteLook = (try? c.decodeIfPresent(TaskNoteLook.self, forKey: .taskNoteLook)) ?? d.taskNoteLook
        taskNotesOnDesktop = (try? c.decodeIfPresent(Bool.self, forKey: .taskNotesOnDesktop)) ?? d.taskNotesOnDesktop
        tasksView = (try? c.decodeIfPresent(TasksView.self, forKey: .tasksView)) ?? d.tasksView
        tasksViewAsked = (try? c.decodeIfPresent(Bool.self, forKey: .tasksViewAsked)) ?? d.tasksViewAsked
        hiddenCourses = (try? c.decodeIfPresent([String].self, forKey: .hiddenCourses)) ?? d.hiddenCourses
        knownCourses = (try? c.decodeIfPresent([String].self, forKey: .knownCourses)) ?? d.knownCourses
        deskView = (try? c.decodeIfPresent(TasksView.self, forKey: .deskView)) ?? d.deskView
        deskAsked = (try? c.decodeIfPresent(Bool.self, forKey: .deskAsked)) ?? d.deskAsked
        deskNoteCount = (try? c.decodeIfPresent(Int.self, forKey: .deskNoteCount)) ?? d.deskNoteCount
        railLook = (try? c.decodeIfPresent(RailLook.self, forKey: .railLook)) ?? d.railLook
        tapeWay = (try? c.decodeIfPresent(TapeWay.self, forKey: .tapeWay)) ?? d.tapeWay
        peekKey = (try? c.decodeIfPresent(PeekKey.self, forKey: .peekKey)) ?? d.peekKey
        peekTab = (try? c.decodeIfPresent(Bool.self, forKey: .peekTab)) ?? d.peekTab
        loginItemSet = (try? c.decodeIfPresent(Bool.self, forKey: .loginItemSet)) ?? d.loginItemSet
        deskPrinter = (try? c.decodeIfPresent(Bool.self, forKey: .deskPrinter)) ?? d.deskPrinter
        autoPrep = (try? c.decodeIfPresent(Bool.self, forKey: .autoPrep)) ?? d.autoPrep
        canvasEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .canvasEnabled)) ?? d.canvasEnabled
        canvasMode = (try? c.decodeIfPresent(CanvasMode.self, forKey: .canvasMode)) ?? d.canvasMode
        canvasBaseURL = (try? c.decodeIfPresent(String.self, forKey: .canvasBaseURL)) ?? d.canvasBaseURL
        classroomEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .classroomEnabled)) ?? d.classroomEnabled
        googleClientID = (try? c.decodeIfPresent(String.self, forKey: .googleClientID)) ?? d.googleClientID
        googleGrantedScopes = (try? c.decodeIfPresent([String].self, forKey: .googleGrantedScopes)) ?? d.googleGrantedScopes
        googleEmail = try c.decodeIfPresent(String.self, forKey: .googleEmail)
        gmailEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .gmailEnabled)) ?? d.gmailEnabled
        gmailQuery = (try? c.decodeIfPresent(String.self, forKey: .gmailQuery)) ?? d.gmailQuery
        gmailMax = (try? c.decodeIfPresent(Int.self, forKey: .gmailMax)) ?? d.gmailMax
        googleCalendarEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .googleCalendarEnabled)) ?? d.googleCalendarEnabled
        googleCalendarIDs = (try? c.decodeIfPresent([String].self, forKey: .googleCalendarIDs)) ?? d.googleCalendarIDs
        googleWriteEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .googleWriteEnabled)) ?? d.googleWriteEnabled
        googleMirrorCalendarID = try c.decodeIfPresent(String.self, forKey: .googleMirrorCalendarID)
        googleICSFallback = (try? c.decodeIfPresent(Bool.self, forKey: .googleICSFallback)) ?? d.googleICSFallback
        appleEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .appleEnabled)) ?? d.appleEnabled
        appleCalendarIDs = (try? c.decodeIfPresent([String].self, forKey: .appleCalendarIDs)) ?? d.appleCalendarIDs
        appleWriteEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .appleWriteEnabled)) ?? d.appleWriteEnabled
        appleMirrorCalendarID = try c.decodeIfPresent(String.self, forKey: .appleMirrorCalendarID)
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
            config = Config()
        }
        apply()
    }

    /// Settings that the rest of the app reads directly: where data lives, school colors, sounds and the time zone.
    private func apply() {
        Storage.current = config.dataLocation
        Theme.school = config.school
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

import CryptoKit
import Foundation
import Testing
@testable import Listy
@testable import ListyAccess

extension ListyUnitTests {
    /// Things nobody would think of typing, and files nobody would write. The same ones each time, unless LISTY_SEED says
    /// otherwise (GitHub gives each run its own) or LISTY_ROUNDS asks for more of them. What fails says what was tried.
    @MainActor
    struct RandomTests {
        struct Dice: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9E37_79B9_7F4A_7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                return z ^ (z >> 31)
            }
        }
        static let seed = ProcessInfo.processInfo.environment["LISTY_SEED"].flatMap(UInt64.init) ?? 1
        static let rounds = ProcessInfo.processInfo.environment["LISTY_ROUNDS"].flatMap(Int.init) ?? 1

        static let bits = [
            "quiz", "exam", "midterm", "final", "essay", "lab", "3A", "Read", "chapter", "4", "FDNACCT", "NSTP101", "MIDTERM", "fri", "Friday", "mon", "tue", "sunday", "next", "week",
            "every", "other", "2", "two", "weeks", "day", "night", "month", "monthly", "daily", "in", "3", "days", "tomorrow", "tonight", "today", "Tom", "tmr", "at", "by", "due", "on", "this",
            "jan", "feb", "29", "30", "31", "32", "31st", "dec", "18", "2027", "2028", "2100", "12/18", "2/29", "13/1", "1/5/2027", "2027-01-05", "0000-00-00", "99/99/9999", "9am", "3pm", "12am",
            "12pm", "13pm", "3:30", "3:30pm", "15:00", "24:00", "-5:30", "+5:30", "5:-3", ":", "::", "a.m.", "p.m.", "9", "am", "pm", "noon", "midnight", "eod", "no due date", "anytime",
            "no deadline", "@", "-", "—", ",", ".", "!", "/", "//", "1/", "/2", "--", "ñ", "Ünïcödé", "漢字", "العربية", "🍳", "👩‍🍳", "e\u{301}", "\u{200B}", "\u{202E}", "²", "٣", "Ⅷ", "½",
            "99999999999999999999", "-1", "0", "%@", "%d", "\\n", "<b>", "<br/>", "&amp;", "[Week 9] (https://a.b/c)", "no.", "No. 4", "chapters 5-7", "1 to 99999999999", "quizzes",
        ]
        static let gaps = [" ", " ", " ", " ", "  ", "\t", "\n", "", ", ", "\u{00A0}"]

        static func line(_ dice: inout Dice) -> String {
            var s = ""
            for _ in 0..<Int.random(in: 0...9, using: &dice) {
                if Int.random(in: 0..<12, using: &dice) == 0 {
                    // (Any letter there is.)
                    for _ in 0..<Int.random(in: 1...6, using: &dice) {
                        if let u = Unicode.Scalar(UInt32.random(in: 1...0x2FFFF, using: &dice)) { s.unicodeScalars.append(u) }
                    }
                } else {
                    s += bits.randomElement(using: &dice) ?? ""
                }
                s += gaps.randomElement(using: &dice) ?? " "
            }
            return s
        }

        static let zones = ["Asia/Manila", "America/New_York", "Europe/London", "America/Sao_Paulo", "Asia/Beirut", "Australia/Lord_Howe", "Pacific/Apia", "Asia/Kathmandu", "UTC"]
        static func calendar(_ dice: inout Dice) -> Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: zones.randomElement(using: &dice) ?? "UTC") ?? .gmt
            return c
        }
        /// Some moment from 2026 to 2030.
        static func moment(_ dice: inout Dice) -> Date { Date(timeIntervalSince1970: 1_767_225_600 + Double(Int.random(in: 0..<(4 * 365 * 86_400), using: &dice))) }

        @Test func testAnythingCanBeTyped() {
            var dice = Dice(state: Self.seed)
            let courses = ["FDNACCT", "NSTP101"]
            for _ in 0..<(3000 * Self.rounds) {
                let text = Self.line(&dice), cal = Self.calendar(&dice), now = Self.moment(&dice)
                let said = "“\(text.debugDescription)” at \(now) in \(cal.timeZone.identifier), seed \(Self.seed)"
                let began = Date()
                let p = QuickAdd.parse(text, now: now, cal: cal, stations: StationDef.defaults, courses: courses)
                #expect(Date().timeIntervalSince(began) < 1, "slow: \(said)")
                // (A date with its year can be long ago. Nothing else can.)
                if !text.contains(where: { $0 == "/" || $0 == "-" }), !text.contains("20"), !text.contains("21") {
                    #expect(p.due >= cal.startOfDay(for: now), "due \(p.due): \(said)")
                    #expect(p.due < now.addingTimeInterval(8 * 366 * 86_400), "due \(p.due): \(said)")
                }
                let t = NewTask.task(text, now: now, cal: cal, stations: StationDef.defaults, courses: courses)
                #expect((t == nil) == text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(said)")
                #expect(t?.title.isEmpty != true, "no title: \(said)")
                if let t {
                    #expect(!NewTask.when(t, cal: cal, now: now).isEmpty)
                    _ = NewTask.later(t, daysAhead: 30, cal: cal, now: now)
                    _ = TaskNotes.written(text, on: t, now: now, cal: cal, stations: StationDef.defaults, courses: courses)
                }
                // And all else that reads a title or a note.
                _ = (Grouper.words(text), Grouper.numbers(text), Rail.plain(text), Stations.saysExam(text), BoardText.words(text))
                let name = Storage.safeName(text)
                #expect(!name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && name.count <= 80, "file name “\(name)”: \(said)")
            }
        }

        /// A repeating task: its next date is after now, it's the first that is, and it keeps its time of day.
        @Test func testRepeatingDates() {
            var dice = Dice(state: Self.seed &+ 1)
            for _ in 0..<(400 * Self.rounds) {
                let cal = Self.calendar(&dice), start = Self.moment(&dice), now = start.addingTimeInterval(Double(Int.random(in: -40...900, using: &dice)) * 86_400 + 1234)
                guard let rule = RepeatRule.allCases.randomElement(using: &dice) else { continue }
                let said = "\(rule) from \(start), now \(now), in \(cal.timeZone.identifier), seed \(Self.seed)"
                guard let next = rule.next(after: now, from: start, cal: cal) else {
                    Issue.record("no next date: \(said)")
                    continue
                }
                #expect(next > now, "\(next): \(said)")
                var n = 0
                while let d = rule.occurrence(n, from: start, cal: cal), d <= now { n += 1 }
                #expect(rule.occurrence(n, from: start, cal: cal) == next, "\(next) isn't the first: \(said)")
            }
        }

        /// Every task that comes in is on some ticket, once, whatever order the calendars hand them over in.
        @Test func testNoTaskIsLostInAnother() {
            var dice = Dice(state: Self.seed &+ 2)
            let titles = ["Quiz 3", "Quiz No. 3", "Quiz 4", "Quiz", "FDNACCT Quiz 3", "Midterm exam", "Exam", "Reading log", "Reading log reflection", "Module 3 Quiz", "Module 3 Reflection",
                          "Christmas", "Buy Christmas gifts", "Essay", "Essay draft", "漢字", "", "🍳", "chapters 5-7", "Chapters 5, 6"]
            for _ in 0..<(400 * Self.rounds) {
                let cal = Self.calendar(&dice), day = cal.startOfDay(for: Self.moment(&dice))
                var all: [SourceEntry] = []
                for i in 0..<Int.random(in: 1...14, using: &dice) {
                    let mine = Bool.random(using: &dice)
                    var e = SourceEntry(id: "\(i)", source: mine ? .manual : .apple, title: titles.randomElement(using: &dice) ?? "",
                                        start: day.addingTimeInterval(Double(Int.random(in: 0..<192, using: &dice)) * 900))
                    e.kind = ["Event", "Quiz", "Exam", "Assignment", "To-do"].randomElement(using: &dice) ?? "Event"
                    e.course = [nil, nil, "FDNACCT", "NSTP101"].randomElement(using: &dice) ?? nil
                    e.allDay = Int.random(in: 0..<5, using: &dice) == 0
                    if !mine { e.calendarID = ["a", "b", "c"].randomElement(using: &dice) }
                    all.append(e)
                }
                let groups = Grouper.group(all, cal: cal)
                let said = "\(all.map { "\($0.id) \($0.source) “\($0.title)” \($0.kind) \($0.course ?? "-") \($0.calendarID ?? "") \($0.start)\($0.allDay ? " all day" : "")" }), seed \(Self.seed)"
                #expect(groups.flatMap { $0.entries.map(\.id) }.sorted() == all.map(\.id).sorted(), "\(said)")
                for g in groups {
                    #expect(Set(g.entries.compactMap(\.course)).count <= 1, "two classes on one ticket: \(said)")
                    #expect(g.entries.filter { $0.source == .manual }.count <= 1, "two of your own tasks on one ticket: \(said)")
                }
                #expect(Grouper.group(all, cal: cal) == groups, "another answer the second time: \(said)")
            }
        }

        /// A saved file with anything in it: Listy reads what it can, and what it read can be used.
        @Test func testAnySavedFileCanBeRead() throws {
            var dice = Dice(state: Self.seed &+ 3)
            let wild: [Any] = [NSNull(), true, false, 0, -1, 1, Int.max, Int.min, 1e308, -1e308, 0.5, "", "x", "漢字", [Any](), [1, "a", NSNull()], [String: Any](), ["id": 1], 4_294_967_296]
            /// The same with one thing in it somewhere swapped for something wild, or gone.
            func spoil(_ v: Any) -> Any {
                if let d = v as? [String: Any], let k = d.keys.sorted().randomElement(using: &dice), Int.random(in: 0..<6, using: &dice) > 0 {
                    var d = d
                    if Int.random(in: 0..<8, using: &dice) == 0 { d[k] = nil } else { d[k] = spoil(d[k] ?? 0) }
                    return d
                }
                if let a = v as? [Any], !a.isEmpty, Int.random(in: 0..<6, using: &dice) > 0 {
                    var a = a
                    let i = Int.random(in: a.indices, using: &dice)
                    a[i] = spoil(a[i])
                    return a
                }
                return wild.randomElement(using: &dice) ?? 0
            }
            func json(_ v: some Encodable) throws -> Any { try JSONSerialization.jsonObject(with: JSONEncoder().encode(v)) }
            var extras = TicketExtras()
            extras.steps = ["a": [TicketStep(text: "one"), TicketStep(text: "two", done: true)]]
            extras.held = ["a": Date()]
            extras.cooked = [CookEntry(key: "a", day: Date(), minutes: 25), CookEntry(key: nil, day: Date(), minutes: 50)]
            extras.notes = ["a": "note"]
            let config = try json(Config()), extra = try json(extras)
            let cal = Self.calendar(&dice), now = Self.moment(&dice), done = CompletionStore(demo: true)
            for _ in 0..<(1500 * Self.rounds) {
                var c: Any = config, x: Any = extra
                for _ in 0..<Int.random(in: 1...4, using: &dice) { (c, x) = (spoil(c), spoil(x)) }
                guard JSONSerialization.isValidJSONObject(c), JSONSerialization.isValidJSONObject(x) else { continue }
                let data = try JSONSerialization.data(withJSONObject: c), more = try JSONSerialization.data(withJSONObject: x)
                if let c = try? JSONDecoder().decode(Config.self, from: data) {
                    let said = "\(String(decoding: data, as: UTF8.self)), seed \(Self.seed)"
                    #expect(Stations.list(c).filter(\.catchAll).count == 1, "\(said)")
                    #expect((1...366).contains(c.daysAhead) && (1...366).contains(c.daysBack) && (5...1440).contains(c.refreshMinutes), "\(said)")
                    #expect((0..<1440).contains(c.dailyReportMinute) && (0..<1440).contains(c.examHeadsUpMinute) && (1...600).contains(c.cookMinutes), "\(said)")
                    _ = Rail.tickets(groups: [], completions: done, config: c, cal: cal, now: now)
                }
                if let x = try? JSONDecoder().decode(TicketExtras.self, from: more) {
                    #expect(x.cooked.map(\.minutes).reduce(0, +) >= 0)
                    #expect(x.burned + 7 > 0)
                }
            }
        }

        /// An invite with something changed in it never opens Listy, and never stops it.
        @Test func testNoChangedInviteOpens() throws {
            var dice = Dice(state: Self.seed &+ 4)
            let key = AccessTests.testKey.publicKey
            let code = AccessCodes.Code(name: "Juan Dela Cruz", release: "1.2.0-alpha.1", expires: nil)
            let text = try Signed.invite(code, key: AccessTests.testKey), real = try AccessCodes.read(text, publicKey: key)
            let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.=+/ \n\u{0}ñ🍳")
            for _ in 0..<(1500 * Self.rounds) {
                var chars = Array(text)
                for _ in 0..<Int.random(in: 1...5, using: &dice) where !chars.isEmpty {
                    let i = Int.random(in: chars.indices, using: &dice)
                    switch Int.random(in: 0..<4, using: &dice) {
                    case 0: chars.remove(at: i)
                    case 1: chars.insert(letters.randomElement(using: &dice) ?? "A", at: i)
                    case 2: chars.removeSubrange(i..<min(chars.count, i + Int.random(in: 1...40, using: &dice)))
                    default: chars[i] = letters.randomElement(using: &dice) ?? "A"
                    }
                }
                // (A space put in is no change, and neither is swapping a letter for itself.)
                if let back = try? AccessCodes.read(String(chars), publicKey: key) {
                    #expect(back == real, "\(String(chars).debugDescription), seed \(Self.seed)")
                }
                _ = AccessCodes.macID(in: String(chars))
                _ = AccessCodes.compare(String(chars.prefix(12)), "1.2.0-alpha.1")
                _ = try? AccessCodes.readStatus(Data(String(chars).utf8), publicKey: key)
            }
        }
    }
}

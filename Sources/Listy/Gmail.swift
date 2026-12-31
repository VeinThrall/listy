import Foundation

/// Reads Gmail with the gmail.readonly scope. It never sends, labels or deletes.
/// Message text is treated purely as data to find dates in.
struct GmailClient {
    let token: String

    private func req(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return r
    }

    struct MessageRef: Decodable { let id: String }
    struct MessageList: Decodable { let messages: [MessageRef]? }
    struct Profile: Decodable { let emailAddress: String }

    func search(query: String, max: Int) async throws -> [String] {
        var c = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages")!
        c.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "maxResults", value: String(max))]
        let list: MessageList = try await HTTP.json(req(c.url!))
        return (list.messages ?? []).map { $0.id }
    }

    func message(_ id: String) async throws -> GmailMessage {
        try await HTTP.json(req(URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/\(id)?format=full")!))
    }

    func profileEmail() async throws -> String {
        let p: Profile = try await HTTP.json(req(URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!))
        return p.emailAddress
    }
}

struct GmailHeader: Decodable { let name: String; let value: String }
struct GmailBody: Decodable { let data: String? }

struct GmailPart: Decodable {
    let mimeType: String?
    let headers: [GmailHeader]?
    let body: GmailBody?
    let parts: [GmailPart]?

    func find(_ type: String) -> String? {
        if mimeType == type, let d = body?.data, let data = Data(base64URL: d), let s = String(data: data, encoding: .utf8) {
            return s
        }
        for p in parts ?? [] {
            if let s = p.find(type) { return s }
        }
        return nil
    }
}

struct GmailMessage: Decodable {
    let id: String
    let threadId: String
    let snippet: String?
    let internalDate: String?
    let labelIds: [String]?
    let payload: GmailPart?

    /// When it came.
    var sent: Date { Double(internalDate ?? "").map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date() }

    func header(_ name: String) -> String? {
        payload?.headers?.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.value
    }

    func plainText() -> String {
        if let p = payload {
            if let t = p.find("text/plain") { return t }
            if let h = p.find("text/html") {
                return GmailParser.withoutCode(h).replacingOccurrences(of: "<[^<>]+>", with: " ", options: .regularExpression)
                    .replacingOccurrences(of: "&nbsp;", with: " ")
                    .replacingOccurrences(of: "&amp;", with: "&")
            }
        }
        return snippet ?? ""
    }
}

enum GmailParsed {
    case dated(SourceEntry)
    case undated(SourceEntry)
    case skip
}

enum GmailParser {
    /// (Not "graded" alone: a graded recitation is something to do.)
    static let ignorePattern = "(assignment graded|^graded:|(been|was|were|is|are) (now )?graded|submission posted|answer key|review materials|unsubscribe|newsletter)"

    /// An email's page without its styles, scripts and comments. They can be longer than all its words, and none of them are.
    /// (Read once from front to back, so an email made to be slow isn't.)
    static func withoutCode(_ html: String) -> String {
        let all = Array(html.utf8)
        let code = [("<!--", "-->"), ("<style", "</style"), ("<script", "</script")].map { (open: Array($0.0.utf8), close: Array($0.1.utf8)) }
        func says(_ word: [UInt8], at i: Int) -> Bool {
            guard i + word.count <= all.count else { return false }
            for n in word.indices {
                let c = all[i + n]
                if (c >= 65 && c <= 90 ? c + 32 : c) != word[n] { return false }
            }
            return true
        }
        var out: [UInt8] = []
        out.reserveCapacity(all.count)
        var i = 0
        while i < all.count {
            guard all[i] == UInt8(ascii: "<"), let found = code.first(where: { says($0.open, at: i) }) else {
                out.append(all[i])
                i += 1
                continue
            }
            // (One that's never closed goes on to the end.)
            while i < all.count, !says(found.close, at: i) { i += 1 }
            i = min(all.count, i + found.close.count)
            // (What's left of "</style>".)
            if i < all.count, all[i] == UInt8(ascii: ">") { i += 1 }
            out.append(UInt8(ascii: " "))
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// `school`: your school's AnimoSpace address, for links in its emails.
    static func parse(_ m: GmailMessage, account: String?, school: String? = nil, from: Date, to: Date, tz: TimeZone) -> GmailParsed {
        // (In one line and not endless: what's looked for in it takes far longer the longer it is.)
        let whole = (m.header("Subject") ?? "(no subject)").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let subject = String(whole.prefix(300))
        let fromHeader = m.header("From") ?? ""
        let sent = m.sent
        if subject.range(of: ignorePattern, options: [.regularExpression, .caseInsensitive]) != nil { return .skip }

        let body = String(m.plainText().prefix(6000))
        let isCanvas = isInstructure(senderHost(fromHeader))

        var e = SourceEntry(id: "gmail:\(m.id)", source: .gmail, title: cleanTitle(subject), start: sent)
        e.sent = sent
        e.webURL = webURL(thread: m.threadId, account: account)
        e.detail = isCanvas ? "Canvas notification" : displayName(fromHeader)
        e.kind = kind(for: subject, fallback: isCanvas ? "Assignment" : "Deadline")

        var found: FoundDate?
        if isCanvas {
            e.course = CourseCode.fromCanvas(fromHeader) ?? CourseCode.fromCanvas(subject)
            e.canvasURL = canvasLink(in: body, school: school)
            found = canvasDue(in: body + "\n" + subject, sent: sent, tz: tz)
        }
        if found == nil { found = detectDate(subject: subject, body: body, sent: sent, tz: tz) }

        guard let f = found else {
            return (m.labelIds ?? []).contains("STARRED") ? .undated(e) : .skip
        }
        e.start = f.date
        e.allDay = f.allDay
        guard e.start >= from, e.start <= to else { return .skip }
        return .dated(e)
    }

    /// Of several emails about one AnimoSpace task, only the last: it knows when the task is due now ("due date changed").
    static func latest(_ found: [(sent: Date, entry: SourceEntry)]) -> [SourceEntry] {
        var last: [URL: Date] = [:]
        for f in found {
            if let task = f.entry.canvasURL { last[task] = max(last[task] ?? f.sent, f.sent) }
        }
        return found.filter { f in f.entry.canvasURL.map { last[$0] == f.sent } ?? true }.map(\.entry)
    }

    static func webURL(thread: String, account: String?) -> URL? {
        if let account, let enc = account.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            return URL(string: "https://mail.google.com/mail/?authuser=\(enc)#all/\(thread)")
        }
        return URL(string: "https://mail.google.com/mail/u/0/#all/\(thread)")
    }

    static func cleanTitle(_ s: String) -> String {
        var t = s
        for p in ["^Assignment Created - ", "^Assignment Due Date Changed: ", "^Quiz Reminder: ", "^Re: ", "^Fwd?: "] {
            t = t.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive])
        }
        t = t.replacingOccurrences(of: #"\s*[,:]?\s*\[\d+_[A-Za-z0-9_]+\].*$"#, with: "", options: .regularExpression)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ,:-"))
        return t.isEmpty ? s : t
    }

    static func displayName(_ from: String) -> String {
        if let r = from.range(of: "<") {
            let n = from[..<r.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            if !n.isEmpty { return n }
        }
        return from
    }

    static func kind(for subject: String, fallback: String) -> String {
        let s = subject.lowercased()
        if Stations.saysExam(s) { return "Exam" }
        if s.contains("quiz") { return "Quiz" }
        return fallback
    }

    /// Where an email came from: what's after the @ of its real address. (The name in front of it can say anything.)
    static func senderHost(_ from: String) -> String? {
        var address = from
        if let open = from.range(of: "<", options: .backwards) {
            address = String(from[open.upperBound...].prefix { $0 != ">" })
        }
        guard let at = address.range(of: "@", options: .backwards) else { return nil }
        return String(address[at.upperBound...]).trimmed.lowercased()
    }

    /// AnimoSpace is run by Instructure.
    static func isInstructure(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "instructure.com" || host.hasSuffix(".instructure.com")
    }

    /// The task's page in AnimoSpace. Only ever on AnimoSpace itself: "Open in AnimoSpace" must not lead anywhere else.
    static func canvasLink(in body: String, school: String? = nil) -> URL? {
        let pattern = #"https://[^\s<>"\)\]]+/courses/\d+/(?:assignments|quizzes|discussion_topics|announcements)/\d+"#
        guard let g = body.firstGroups(pattern), let s = g[0], let url = URL(string: s), let host = url.host?.lowercased() else { return nil }
        let mine = school.flatMap { URL(string: $0.trimmed)?.host?.lowercased() }
        return isInstructure(host) || host == mine ? url : nil
    }

    /// Canvas notification phrasing: "due: Dec 10 at 11:59pm", "has changed to: Dec 9 at 1pm".
    static func canvasDue(in text: String, sent: Date, tz: TimeZone) -> FoundDate? {
        let pattern = #"(?:due:|changed to:)\s*(?:on\s+)?([A-Za-z]{3,9})\.?\s+(\d{1,2})(?:,?\s+(\d{4}))?(?:\s+(?:at|by)\s+(\d{1,2})(?::(\d{2}))?\s*([ap]m))?"#
        guard let g = text.firstGroups(pattern, options: [.caseInsensitive]),
              let mon = g[1], let dayString = g[2], let day = Int(dayString) else { return nil }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let mi = months.firstIndex(of: String(mon.lowercased().prefix(3))) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        var comps = DateComponents()
        comps.month = mi + 1
        comps.day = day
        comps.year = g[3].flatMap { Int($0) } ?? cal.component(.year, from: sent)
        var allDay = true
        if let hs = g[4], var h = Int(hs) {
            let ap = (g[6] ?? "").lowercased()
            if ap == "pm" && h < 12 { h += 12 }
            if ap == "am" && h == 12 { h = 0 }
            comps.hour = h
            comps.minute = g[5].flatMap { Int($0) } ?? 0
            allDay = false
        }
        guard var date = cal.date(from: comps) else { return nil }
        if g[3] == nil, date < sent.addingTimeInterval(-60 * 86_400) {
            date = cal.date(byAdding: .year, value: 1, to: date) ?? date
        }
        return FoundDate(date: date, allDay: allDay)
    }

    /// A day of its own: "Dec 18", "18th of December", "12/18", "2026-12-18". Not "Friday 5 PM" or only a time: macOS counts
    /// those from today, so they'd be another day every time the email is read.
    static let ownDay: String = {
        let month = "(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*"
        return #"\b"# + month + #"\b\.?[\s-]*\d|\d(?:st|nd|rd|th)?[\s-]+(?:of\s+)?"# + month
            + #"\b|\d{1,4}[/.-]\d{1,2}[/.-]\d{1,4}|\d{1,2}/\d{1,2}"#
    }()

    /// "Tomorrow at 5:00 PM": macOS counts it from today too, but it's clear how far it is from the day the email was sent.
    static let nearDay = #"\b(?:today|tonight|tomorrow)\b.*\d|\d.*\b(?:today|tonight|tomorrow)\b"#

    /// "Due January 8 at 5:00 PM" and "until January 8": macOS takes those for the time from now until then, and gives now. So
    /// the day is read without the words before it.
    static let upTo = #"^(?:(?:due|until|till|before|by|on|no later than|not later than)\b[\s:]*)+"#

    /// The date macOS found in `text`, and the zone it says.
    static func moment(_ m: NSTextCheckingResult, in text: String, with detector: NSDataDetector) -> (date: Date, zone: TimeZone?)? {
        guard let first = m.date else { return nil }
        if let words = text.range(of: upTo, options: [.regularExpression, .caseInsensitive]) {
            let rest = String(text[words.upperBound...])
            if let found = detector.firstMatch(in: rest, options: [], range: NSRange(location: 0, length: (rest as NSString).length)),
               let day = found.date {
                return (found.duration > 0 && isUpTo(rest) ? day.addingTimeInterval(found.duration) : day, found.timeZone ?? m.timeZone)
            }
        }
        return (m.duration > 0 && isUpTo(text) ? first.addingTimeInterval(m.duration) : first, m.timeZone)
    }

    private static let upToWords = #"\b(?:due|until|till|before|by|no later than|not later than)\b"#

    /// "January 8 by 5:00 PM" is one moment too. "January 8 from 2:00 to 3:00 PM" is when it starts.
    static func isUpTo(_ text: String) -> Bool {
        text.range(of: upToWords, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Every date macOS finds in `text`. There's no time from now until a day that's past, so once a deadline is over, macOS
    /// doesn't see "due December 18" any more, and a late task would be gone. So what it missed is looked for again, with
    /// spaces in the place of those words.
    static func days(in text: String, with detector: NSDataDetector) -> [NSTextCheckingResult] {
        let all = NSRange(location: 0, length: (text as NSString).length)
        let found = detector.matches(in: text, options: [], range: all)
        guard let words = try? NSRegularExpression(pattern: upToWords, options: [.caseInsensitive]) else { return found }
        let plain = NSMutableString(string: text)
        for w in words.matches(in: text, options: [], range: all) {
            plain.replaceCharacters(in: w.range, with: String(repeating: " ", count: w.range.length))
        }
        guard !plain.isEqual(to: text) else { return found }
        let ns = text as NSString
        let known = found.map(\.range).filter { r in
            [ownDay, nearDay].contains { ns.substring(with: r).range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
        }
        return found + detector.matches(in: plain as String, options: [], range: all).filter { m in
            !known.contains { NSIntersectionRange($0, m.range).length > 0 }
        }
    }

    /// Whether what's at `range` only says when another email was sent: "On Wed, Dec 23, 2026 at 9:12 AM Maria wrote:", or
    /// the lines at the top of a forwarded one.
    static func isQuoted(_ range: NSRange, in text: NSString) -> Bool {
        let line = text.lineRange(for: range)
        let said = text.substring(with: line).trimmingCharacters(in: CharacterSet(charactersIn: "> \t*")).lowercased()
        let end = NSMaxRange(range)
        if said.hasPrefix("on ") {
            // (The name and address after it may run on to the next line.)
            let after = text.substring(with: NSRange(location: end, length: min(200, text.length - end)))
            return after.components(separatedBy: "\n").prefix(2).joined(separator: " ").range(of: #"\bwrote:"#, options: .regularExpression) != nil
        }
        guard said.hasPrefix("date:") || said.hasPrefix("sent:") else { return false }
        let from = max(0, line.location - 300)
        let around = text.substring(with: NSRange(location: from, length: min(text.length, end + 300) - from)).lowercased()
        return around.contains("from:") && around.contains("subject:")
    }

    /// A day that was said without a year is the next one after the email was sent.
    static func nextYear(_ date: Date, sent: Date, cal: Calendar) -> Date {
        var parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let year = cal.component(.year, from: sent)
        parts.year = year
        guard let near = cal.date(from: parts), near < sent.addingTimeInterval(-86_400) else { return cal.date(from: parts) ?? date }
        parts.year = year + 1
        return cal.date(from: parts) ?? date
    }

    /// Any other email: the best explicit date in the subject or body.
    static func detectDate(subject: String, body: String, sent: Date, tz: TimeZone) -> FoundDate? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let cues = ["deadline", "due", "until", "close", "before", "submit", "exam", "quiz", "scheduled", "on "]
        var best: (score: Int, pos: Int, found: FoundDate)?
        for (index, text) in [subject, body].enumerated() {
            let ns = text as NSString
            for m in days(in: text, with: detector) {
                let matched = ns.substring(with: m.range)
                guard let (day, zone) = moment(m, in: matched, with: detector) else { continue }
                guard !isQuoted(m.range, in: ns) else { continue }
                // Without a time zone it means yours, not the Mac's.
                var date = zone != nil ? day : AppleCalendarService.sameClock(day, from: .current, in: tz)
                if matched.range(of: ownDay, options: [.regularExpression, .caseInsensitive]) != nil {
                    if matched.range(of: #"\d{4}"#, options: .regularExpression) == nil { date = nextYear(date, sent: sent, cal: cal) }
                } else if matched.range(of: nearDay, options: [.regularExpression, .caseInsensitive]) != nil {
                    // (Today is the Mac's, which can be another day than where you are.)
                    let today = AppleCalendarService.sameClock(Date(), from: .current, in: tz)
                    let since = cal.dateComponents([.day], from: cal.startOfDay(for: today), to: cal.startOfDay(for: sent)).day ?? 0
                    date = cal.date(byAdding: .day, value: since, to: date) ?? date
                } else {
                    continue
                }
                guard date >= sent.addingTimeInterval(-86_400), date <= sent.addingTimeInterval(200 * 86_400) else { continue }
                let beforeStart = max(0, m.range.location - 50)
                let before = ns.substring(with: NSRange(location: beforeStart, length: m.range.location - beforeStart)).lowercased()
                var score = index == 0 ? 3 : 0
                if cues.contains(where: { before.contains($0) }) || isUpTo(matched) { score += 2 }
                if before.contains("mon to fri") || before.contains("office hours") { score -= 3 }
                let hasTime = matched.range(of: #"\d{1,2}(:\d{2})?\s*[ap]\.?m|\d{1,2}:\d{2}"#,
                                            options: [.regularExpression, .caseInsensitive]) != nil
                let found = FoundDate(date: hasTime ? date : cal.startOfDay(for: date), allDay: !hasTime)
                let pos = index * 1_000_000 + m.range.location
                if let b = best {
                    if score > b.score || (score == b.score && pos < b.pos) { best = (score, pos, found) }
                } else {
                    best = (score, pos, found)
                }
            }
        }
        return best?.found
    }
}

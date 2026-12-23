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

    func header(_ name: String) -> String? {
        payload?.headers?.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.value
    }

    func plainText() -> String {
        if let p = payload {
            if let t = p.find("text/plain") { return t }
            if let h = p.find("text/html") {
                return h.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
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
    static let ignorePattern = "(graded|submission posted|answer key|review materials|unsubscribe|newsletter)"

    /// `school`: your school's AnimoSpace address, for links in its emails.
    static func parse(_ m: GmailMessage, account: String?, school: String? = nil, from: Date, to: Date, tz: TimeZone) -> GmailParsed {
        let subject = m.header("Subject") ?? "(no subject)"
        let fromHeader = m.header("From") ?? ""
        let millis = Double(m.internalDate ?? "") ?? Date().timeIntervalSince1970 * 1000
        let sent = Date(timeIntervalSince1970: millis / 1000)
        if subject.range(of: ignorePattern, options: [.regularExpression, .caseInsensitive]) != nil { return .skip }

        let body = String(m.plainText().prefix(6000))
        let isCanvas = isInstructure(senderHost(fromHeader))

        var e = SourceEntry(id: "gmail:\(m.id)", source: .gmail, title: cleanTitle(subject), start: sent)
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
        if s.contains("exam") { return "Exam" }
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

    /// Any other email: the best explicit date in the subject or body.
    static func detectDate(subject: String, body: String, sent: Date, tz: TimeZone) -> FoundDate? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let cues = ["deadline", "due", "until", "close", "before", "submit", "exam", "quiz", "scheduled", "on "]
        var best: (score: Int, pos: Int, found: FoundDate)?
        for (index, text) in [subject, body].enumerated() {
            let ns = text as NSString
            for m in detector.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
                guard let date = m.date else { continue }
                let matched = ns.substring(with: m.range)
                // Skip relative words ("tomorrow"): they resolve against today, not the email's date.
                guard matched.rangeOfCharacter(from: .decimalDigits) != nil else { continue }
                guard date >= sent.addingTimeInterval(-86_400), date <= sent.addingTimeInterval(200 * 86_400) else { continue }
                let beforeStart = max(0, m.range.location - 50)
                let before = ns.substring(with: NSRange(location: beforeStart, length: m.range.location - beforeStart)).lowercased()
                var score = index == 0 ? 3 : 0
                if cues.contains(where: { before.contains($0) }) { score += 2 }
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

import Foundation

struct GCalendar: Decodable, Identifiable, Hashable {
    let id: String
    let summary: String?
    let summaryOverride: String?
    let primary: Bool?
    let accessRole: String?

    var name: String { summaryOverride ?? summary ?? id }
    var isWritable: Bool { accessRole == "owner" || accessRole == "writer" }
}

struct GTime: Codable {
    var date: String?
    var dateTime: String?
    var timeZone: String?

    enum CodingKeys: String, CodingKey { case date, dateTime, timeZone }

    // Send an explicit null for the unused field so a PATCH can switch between all-day and timed.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let date {
            try c.encode(date, forKey: .date)
            try c.encodeNil(forKey: .dateTime)
        } else {
            try c.encodeNil(forKey: .date)
            try c.encode(dateTime, forKey: .dateTime)
        }
        if let timeZone { try c.encode(timeZone, forKey: .timeZone) }
    }
}

struct GExtended: Codable {
    var priv: [String: String]?
    enum CodingKeys: String, CodingKey { case priv = "private" }
}

struct GSourceLink: Codable {
    var title: String
    var url: String
}

struct GEvent: Decodable {
    let id: String
    let status: String?
    let summary: String?
    let description: String?
    let htmlLink: String?
    let start: GTime?
    let end: GTime?
    let extendedProperties: GExtended?
}

struct GEventWrite: Encodable {
    var summary: String
    var description: String?
    var start: GTime
    var end: GTime
    var extendedProperties: GExtended?
    var source: GSourceLink?
}

/// What Listy does in a Google calendar that it keeps copies in. (Tests have one that isn't real.)
protocol GoogleCopies: Sendable {
    func events(calendarID: String, from: Date, to: Date, extra: [URLQueryItem]) async throws -> [GEvent]
    func insert(_ calendarID: String, _ ev: GEventWrite) async throws -> GEvent
    func patch(_ calendarID: String, _ eventID: String, _ ev: GEventWrite) async throws -> GEvent
    func delete(_ calendarID: String, _ eventID: String) async throws
}

/// Google Calendar REST client. Reads always; writes only when the user turned on two-way sync.
struct GoogleCalendarClient: GoogleCopies {
    let token: String
    static let base = "https://www.googleapis.com/calendar/v3"

    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~@")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private func req(_ url: URL, method: String = "GET", body: Data? = nil) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    struct CalendarList: Decodable { let items: [GCalendar]? }
    struct EventList: Decodable { let items: [GEvent]?; let nextPageToken: String? }

    func calendars() async throws -> [GCalendar] {
        let l: CalendarList = try await HTTP.json(req(URL(string: "\(Self.base)/users/me/calendarList?maxResults=250")!))
        return l.items ?? []
    }

    func events(calendarID: String, from: Date, to: Date, extra: [URLQueryItem] = []) async throws -> [GEvent] {
        var out: [GEvent] = []
        var pageToken: String?
        repeat {
            var c = URLComponents(string: "\(Self.base)/calendars/\(Self.enc(calendarID))/events")!
            var q = [
                URLQueryItem(name: "timeMin", value: ISO.string(from)),
                URLQueryItem(name: "timeMax", value: ISO.string(to)),
                URLQueryItem(name: "singleEvents", value: "true"),
                URLQueryItem(name: "orderBy", value: "startTime"),
                URLQueryItem(name: "maxResults", value: "250")
            ] + extra
            if let p = pageToken { q.append(URLQueryItem(name: "pageToken", value: p)) }
            c.queryItems = q
            let l: EventList = try await HTTP.json(req(c.url!))
            out += l.items ?? []
            pageToken = l.nextPageToken
        } while pageToken != nil && out.count < 2500
        return out
    }

    func insert(_ calendarID: String, _ ev: GEventWrite) async throws -> GEvent {
        let url = URL(string: "\(Self.base)/calendars/\(Self.enc(calendarID))/events")!
        return try await HTTP.json(req(url, method: "POST", body: try JSONEncoder().encode(ev)))
    }

    func patch(_ calendarID: String, _ eventID: String, _ ev: GEventWrite) async throws -> GEvent {
        let url = URL(string: "\(Self.base)/calendars/\(Self.enc(calendarID))/events/\(Self.enc(eventID))")!
        return try await HTTP.json(req(url, method: "PATCH", body: try JSONEncoder().encode(ev)))
    }

    func delete(_ calendarID: String, _ eventID: String) async throws {
        let url = URL(string: "\(Self.base)/calendars/\(Self.enc(calendarID))/events/\(Self.enc(eventID))")!
        do {
            _ = try await HTTP.data(req(url, method: "DELETE"))
        } catch let e as HTTPError where e.status == 410 || e.status == 404 {
            return // already gone
        }
    }

    // MARK: Conversions

    static func entry(_ ev: GEvent, cal: GCalendar, tz: TimeZone, writable: Bool) -> SourceEntry? {
        guard ev.status != "cancelled", let st = ev.start else { return nil }
        let allDay = st.date != nil
        let startDate: Date?
        if let d = st.date { startDate = DayDate.parse(d, tz) } else { startDate = ISO.parse(st.dateTime) }
        guard let start = startDate else { return nil }

        var e = SourceEntry(id: "google:\(cal.id):\(ev.id)", source: .google, title: ev.summary ?? "(No title)", start: start)
        e.allDay = allDay
        if let en = ev.end {
            if let d = en.date { e.end = DayDate.parse(d, tz) } else { e.end = ISO.parse(en.dateTime) }
        }
        e.webURL = ev.htmlLink.flatMap { URL(string: $0) }
        e.detail = cal.name
        e.note = ev.description
        e.calendarID = cal.id
        e.externalID = ev.id
        if let p = ev.extendedProperties?.priv {
            e.mirrorKey = p["animoKey"]
            e.canvasURL = p["animoCanvasURL"].flatMap { URL(string: $0) }
        }
        e.writable = writable && e.mirrorKey == nil
        if cal.id.contains("#holiday") {
            e.kind = "Holiday"
        } else if Stations.saysExam(e.title) {
            e.kind = "Exam"
        }
        return e
    }

    static func write(from d: EventDraft, tz: TimeZone, cal: Calendar) -> GEventWrite {
        let start: GTime
        let end: GTime
        if d.allDay {
            let endDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(d.end, d.start))) ?? d.end
            start = GTime(date: DayDate.string(d.start, tz))
            end = GTime(date: DayDate.string(endDay, tz))
        } else {
            start = GTime(dateTime: ISO.string(d.start), timeZone: tz.identifier)
            end = GTime(dateTime: ISO.string(max(d.end, d.start.addingTimeInterval(300))), timeZone: tz.identifier)
        }
        return GEventWrite(summary: d.title.isEmpty ? "(No title)" : d.title,
                           // (Empty too: left out, Google would keep the old notes.)
                           description: d.notes,
                           start: start, end: end)
    }

    static func mirrorWrite(for item: SourceEntry, key: String, tz: TimeZone, cal: Calendar) -> GEventWrite {
        let start: GTime
        let end: GTime
        if item.allDay {
            let day = cal.startOfDay(for: item.start)
            start = GTime(date: DayDate.string(day, tz))
            end = GTime(date: DayDate.string(cal.date(byAdding: .day, value: 1, to: day) ?? day, tz))
        } else {
            start = GTime(dateTime: ISO.string(item.start), timeZone: tz.identifier)
            end = GTime(dateTime: ISO.string(item.start.addingTimeInterval(15 * 60)), timeZone: tz.identifier)
        }
        var props = ["animoSource": "canvas", "animoKey": key]
        if let u = item.canvasURL { props["animoCanvasURL"] = u.absoluteString }
        props["animoHash"] = "\(CanvasCopy.title(item))|\(start.date ?? start.dateTime ?? "")"
        var desc = "Copied from AnimoSpace by Listy. Changes here are overwritten on the next sync."
        if let u = item.canvasURL { desc += "\n\(u.absoluteString)" }
        let source = safeLink(item.canvasURL).map { GSourceLink(title: "AnimoSpace", url: $0.absoluteString) }
        return GEventWrite(summary: CanvasCopy.title(item), description: desc, start: start, end: end,
                           extendedProperties: GExtended(priv: props), source: source)
    }
}

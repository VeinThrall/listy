import Foundation

/// Minimal iCalendar reader for read-only feeds (Canvas calendar feed, Google secret address).
/// Recurring rules (RRULE) are not expanded: only each event's first occurrence appears.
struct ICSEvent {
    var uid = ""
    var summary = ""
    var description: String?
    var url: URL?
    var start: Date?
    var end: Date?
    var allDay = false
    /// How it repeats, the dates it isn't on, and the time zone it was made in.
    var rule: ICSRule?
    var skips: Set<Date> = []
    var zone: TimeZone?
}

enum ICS {
    static func parse(_ text: String, defaultTZ: TimeZone) -> [ICSEvent] {
        var lines: [String] = []
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.components(separatedBy: "\n") {
            if (raw.hasPrefix(" ") || raw.hasPrefix("\t")), !lines.isEmpty {
                lines[lines.count - 1] += String(raw.dropFirst())
            } else {
                lines.append(raw)
            }
        }

        var out: [ICSEvent] = []
        var cur: ICSEvent?
        // (A reminder inside an event has a description of its own.)
        var alarm = false
        var cancelled = false
        // One date of an event that repeats can have a time of its own: that's an event by itself, which says which date it's
        // for. The rest isn't on that date then.
        var insteadOf: Date?
        var changed: [String: Set<Date>] = [:]
        for line in lines {
            if line == "BEGIN:VEVENT" { cur = ICSEvent(); alarm = false; cancelled = false; insteadOf = nil; continue }
            if line == "BEGIN:VALARM" { alarm = true; continue }
            if line == "END:VALARM" { alarm = false; continue }
            if alarm && line != "END:VEVENT" { continue }
            if line == "END:VEVENT" {
                alarm = false
                if let c = cur, let date = insteadOf { changed[c.uid, default: []].insert(date) }
                if let c = cur, c.start != nil, !cancelled { out.append(c) }
                cur = nil
                continue
            }
            guard var event = cur, let colon = ICS.colon(in: line) else { continue }
            let head = String(line[..<colon])
            let value = String(line[line.index(after: colon)...])
            let parts = head.split(separator: ";").map(String.init)
            guard let nameRaw = parts.first else { continue }
            let name = nameRaw.uppercased()
            var params: [String: String] = [:]
            for p in parts.dropFirst() {
                let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { params[kv[0].uppercased()] = kv[1].replacingOccurrences(of: "\"", with: "") }
            }
            switch name {
            case "UID": event.uid = value
            case "SUMMARY": event.summary = unescape(value)
            case "DESCRIPTION": event.description = unescape(value)
            case "URL": event.url = URL(string: value)
            case "STATUS": cancelled = value.trimmed.uppercased() == "CANCELLED"
            case "DTSTART":
                let r = date(value, params, defaultTZ)
                event.start = r.date
                event.allDay = r.allDay
                event.zone = value.hasSuffix("Z") ? TimeZone(identifier: "UTC") : params["TZID"].flatMap { TimeZone(identifier: $0) }
            case "DTEND":
                event.end = date(value, params, defaultTZ).date
            case "RRULE": event.rule = ICSRule(value, tz: defaultTZ)
            case "EXDATE": event.skips.formUnion(value.split(separator: ",").compactMap { date(String($0), params, defaultTZ).date })
            case "RECURRENCE-ID": insteadOf = date(value, params, defaultTZ).date
            default: break
            }
            cur = event
        }
        for i in out.indices where out[i].rule != nil {
            if let dates = changed[out[i].uid] { out[i].skips.formUnion(dates) }
        }
        return out
    }

    static func date(_ v: String, _ p: [String: String], _ tz: TimeZone) -> (date: Date?, allDay: Bool) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        if p["VALUE"] == "DATE" || v.count == 8 {
            f.dateFormat = "yyyyMMdd"
            f.timeZone = tz
            return (f.date(from: v), true)
        }
        if v.hasSuffix("Z") {
            f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            f.timeZone = TimeZone(identifier: "UTC")
            return (f.date(from: v), false)
        }
        f.dateFormat = "yyyyMMdd'T'HHmmss"
        f.timeZone = p["TZID"].flatMap { TimeZone(identifier: $0) } ?? tz
        return (f.date(from: v), false)
    }

    /// Where a line's value begins: after the first colon that isn't in quotes (ALTREP="https://…":Room 5).
    static func colon(in line: String) -> String.Index? {
        var quoted = false
        for i in line.indices {
            if line[i] == "\"" { quoted.toggle() } else if line[i] == ":", !quoted { return i }
        }
        return line.firstIndex(of: ":")
    }

    /// (From the front and once through: what's written as "C:\\new" is a folder, and not a new line.)
    static func unescape(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = ""
        var escaped = false
        for c in s {
            if escaped {
                switch c {
                case "n", "N": out.append("\n")
                case ",", ";", "\\": out.append(c)
                default: out.append("\\"); out.append(c)
                }
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else {
                out.append(c)
            }
        }
        if escaped { out.append("\\") }
        return out
    }

    /// A web page (a sign-in page, say) is never an empty calendar, and neither is one that stopped halfway.
    static func calendar(_ text: String) throws -> String {
        guard text.prefix(2000).uppercased().contains("BEGIN:VCALENDAR") else {
            throw AppError.setup("That link opens a web page, not a calendar. Copy the calendar's own link again.")
        }
        guard text.suffix(2000).uppercased().contains("END:VCALENDAR") else {
            throw AppError.other("Only a part of that calendar came in. Listy will try again.")
        }
        return text
    }

    static func fetch(_ link: String) async throws -> String {
        let fixed = link.trimmed.replacingOccurrences(of: "webcal://", with: "https://")
        guard let url = URL(string: fixed), url.scheme == "https" else {
            throw AppError.setup("The feed link must start with https:// or webcal://.")
        }
        return try calendar(await HTTP.text(URLRequest(url: url)))
    }
}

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
        for line in lines {
            if line == "BEGIN:VEVENT" { cur = ICSEvent(); alarm = false; continue }
            if line == "BEGIN:VALARM" { alarm = true; continue }
            if line == "END:VALARM" { alarm = false; continue }
            if alarm && line != "END:VEVENT" { continue }
            if line == "END:VEVENT" {
                alarm = false
                if let c = cur, c.start != nil { out.append(c) }
                cur = nil
                continue
            }
            guard var event = cur, let colon = line.firstIndex(of: ":") else { continue }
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
            case "DTSTART":
                let r = date(value, params, defaultTZ)
                event.start = r.date
                event.allDay = r.allDay
            case "DTEND":
                event.end = date(value, params, defaultTZ).date
            default: break
            }
            cur = event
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

    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    /// A web page (a sign-in page, say) is never an empty calendar.
    static func calendar(_ text: String) throws -> String {
        guard text.prefix(2000).uppercased().contains("BEGIN:VCALENDAR") else {
            throw AppError.setup("That link opens a web page, not a calendar. Copy the calendar's own link again.")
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

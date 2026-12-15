import Foundation

// Shared by the app and the widget extension. Keep this file Foundation-only.

struct WidgetItem: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var course: String?
    var due: Date
    var allDay: Bool
    var kind: String
    var colorHex: UInt32
}

struct WidgetSnapshot: Codable {
    var generatedAt: Date
    var timeZoneID: String
    var rangeTitle: String
    var completed: Int
    var pending: Int
    var missing: Int
    var upcoming: [WidgetItem]
    var overdue: [WidgetItem]

    var total: Int { completed + pending + missing }

    static let empty = WidgetSnapshot(generatedAt: Date(), timeZoneID: "Asia/Manila", rangeTitle: "These 2 weeks",
                                      completed: 0, pending: 0, missing: 0, upcoming: [], overdue: [])

    static var sample: WidgetSnapshot {
        let now = Date()
        func item(_ id: String, _ title: String, _ course: String?, _ hours: Double, _ color: UInt32, _ kind: String = "Assignment") -> WidgetItem {
            WidgetItem(id: id, title: title, course: course, due: now.addingTimeInterval(hours * 3600), allDay: false, kind: kind, colorHex: color)
        }
        return WidgetSnapshot(
            generatedAt: now, timeZoneID: "Asia/Manila", rangeTitle: "These 2 weeks",
            completed: 3, pending: 4, missing: 1,
            upcoming: [
                item("1", "Group case presentation", "FDNMANP", 20, 0xC7451F),
                item("2", "Community immersion reflection", "NSTP101", 35, 0x007A7F),
                item("3", "Quiz 4: Ratio analysis", "FDNACCT", 74, 0x007A7F, "Quiz"),
                item("4", "Reflection Journal", "FDNECON", 83, 0xC7451F),
                item("5", "Term 2 enlistment", nil, 220, 0x99388A, "Deadline")
            ],
            overdue: [item("6", "Peer evaluation form", "FDNECON", -4, 0xC7451F)]
        )
    }
}

/// The App Group container both targets can read. Only present in the Xcode build, which signs both with your team.
enum SharedContainer {
    static var groupID: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "AnimoAppGroup") as? String,
              !g.isEmpty, !g.contains("$(") else { return nil }
        return g
    }

    static var snapshotURL: URL? {
        guard let g = groupID,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) else { return nil }
        return dir.appendingPathComponent("widget.json")
    }

    static func write(_ s: WidgetSnapshot) {
        guard let url = snapshotURL else { return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let d = try? enc.encode(s) { try? d.write(to: url, options: .atomic) }
    }

    static func read() -> WidgetSnapshot? {
        guard let url = snapshotURL, let d = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(WidgetSnapshot.self, from: d)
    }
}

/// Serves made with the widget's buttons. The widget writes the ticket here and the app applies it.
/// Only works in the Xcode build, where both share the App Group.
enum WidgetInbox {
    static let notification = Notification.Name("local.animodeadlines.widgetServe")

    static var url: URL? {
        guard let g = SharedContainer.groupID,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) else { return nil }
        return dir.appendingPathComponent("widget-inbox.json")
    }

    static func append(_ key: String) {
        guard let url else { return }
        var keys = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: url))) ?? []
        if !keys.contains(key) { keys.append(key) }
        if let d = try? JSONEncoder().encode(keys) { try? d.write(to: url, options: .atomic) }
        DistributedNotificationCenter.default().postNotificationName(notification, object: nil, userInfo: nil, deliverImmediately: true)
    }

    /// Returns the waiting serves and empties the inbox.
    static func drain() -> [String] {
        guard let url, let d = try? Data(contentsOf: url),
              let keys = try? JSONDecoder().decode([String].self, from: d) else { return [] }
        try? FileManager.default.removeItem(at: url)
        return keys
    }
}

extension SharedContainer {
    /// Updates the widget's copy right away so a tapped ticket disappears before the app catches up.
    static func markServed(_ key: String) {
        guard var s = read() else { return }
        if s.upcoming.contains(where: { $0.id == key }) {
            s.upcoming.removeAll { $0.id == key }
            s.pending = max(0, s.pending - 1)
            s.completed += 1
        } else if s.overdue.contains(where: { $0.id == key }) {
            s.overdue.removeAll { $0.id == key }
            s.missing = max(0, s.missing - 1)
            s.completed += 1
        }
        write(s)
    }
}

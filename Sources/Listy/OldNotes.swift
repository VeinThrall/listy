import Foundation

/// Earlier versions had a page of notes you designed, saved in a file of their own. That page is gone. What you wrote on
/// one becomes a task of yours, which is a sticky note (or a line on your list) like any other, and then the file goes.
enum OldNotes {
    static let file = "notes.json"

    /// What still counts of a saved note: the words on it. (Its other kinds only showed what other pages show.)
    private struct Note: Decodable {
        var id: String?
        var text: String?
    }

    /// What a note said before anyone wrote on it.
    private static let unwritten = ["Write anything here.", "Drink water ☺︎\nOne ticket at a time."]

    /// The words in the file as tasks, or nil if it can't be read.
    @MainActor
    static func tasks(in data: Data, cal: Calendar) -> [ManualTask]? {
        guard let notes = try? JSONDecoder().decode([Note].self, from: data) else { return nil }
        return notes.enumerated().compactMap { i, n in
            let text = (n.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !unwritten.contains(text) else { return nil }
            let words = BoardText.words(text)
            var t = ManualTask.blank(cal: cal)
            // (The same on your other Mac, so it's there once.)
            t.id = "manual:note-" + (n.id ?? "\(i)")
            t.title = words.title
            t.note = words.note
            t.noDueDate = true
            t.kind = "To-do"
            return t
        }
    }

    /// Looks for the file each time your calendars are read: from iCloud Drive it can arrive late. It only goes once its
    /// words are safely in your tasks.
    @MainActor
    static func bring(into engine: SyncEngine, cal: Calendar) {
        let url = Storage.url(file)
        guard StorageTrouble.shared.tasks == nil, let data = try? Data(contentsOf: url), let found = tasks(in: data, cal: cal),
              engine.bring(found) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

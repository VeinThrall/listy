import AppKit

/// Listy's own interface sounds (in Support/Sounds, made by scripts/make-sounds.py): short, soft, and all tuned to
/// one key, so they sound like a set. Turn them off or change the volume in Settings → General → Sounds.
enum SoundEffect: String, CaseIterable {
    /// Ticking a step.
    case tap
    /// A switch turned on or off.
    case toggleOn, toggleOff
    /// A new task.
    case add
    /// Starting a task ("Fire").
    case fire
    /// Marking a task done.
    case serve
    /// Undoing something.
    case undo
    /// Setting a task aside until later.
    case hold
    /// Taking a task off the rail.
    case void
    /// A new sticky note.
    case note
    /// The focus timer starting, and finishing.
    case timerStart, timerDone
    /// The last task due today is done.
    case allDone
    /// Something didn't work.
    case error
    /// A done ticket pushed down onto the spike.
    case spike
    /// A sticky note lifted off the board, and pressed back on.
    case peel, stick
    /// A finished sticky note scrunched up.
    case crumple
    /// The lighter flicking on, and the spike's tickets burning.
    case lighter, burn
    /// The receipt printer printing a line, and printing the totals.
    case printLine, printTotals
    /// A receipt ripped off the printer.
    case tear

    /// The name shown in Settings when you try the sounds.
    var label: String {
        switch self {
        case .tap: return "Tap"
        case .toggleOn: return "Switch on"
        case .toggleOff: return "Switch off"
        case .add: return "New task"
        case .fire: return "Start a task"
        case .serve: return "Done"
        case .undo: return "Undo"
        case .hold: return "Hold"
        case .void: return "Remove"
        case .note: return "New note"
        case .timerStart: return "Timer start"
        case .timerDone: return "Timer done"
        case .allDone: return "All done for today"
        case .error: return "Couldn't do that"
        case .spike: return "On the spike"
        case .peel: return "Note lifted"
        case .stick: return "Note stuck down"
        case .crumple: return "Note finished"
        case .lighter: return "Lighter"
        case .burn: return "Tickets burning"
        case .printLine: return "Receipt line"
        case .printTotals: return "Receipt printing"
        case .tear: return "Receipt torn off"
        }
    }
}

@MainActor
enum Sounds {
    /// Kept in step with Settings by ConfigStore, so playing a sound never reads settings from disk.
    static var enabled = true
    static var volume: Float = 0.7

    private static var cache: [SoundEffect: NSSound] = [:]
    private static var lastPlayed: [SoundEffect: Date] = [:]

    static func url(_ effect: SoundEffect) -> URL? {
        Bundle.main.url(forResource: effect.rawValue, withExtension: "caf", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: effect.rawValue, withExtension: "caf")
    }

    private static func sound(_ effect: SoundEffect) -> NSSound? {
        if let s = cache[effect] { return s }
        guard let u = url(effect), let s = NSSound(contentsOf: u, byReference: false) else { return nil }
        cache[effect] = s
        return s
    }

    /// Loads every sound ahead of time, so the first one plays without a delay.
    static func preload() {
        for e in SoundEffect.allCases { _ = sound(e) }
    }

    static func play(_ effect: SoundEffect, force: Bool = false) {
        guard force || (enabled && volume > 0) else { return }
        // One click can change two things at once: the same sound twice within 60 ms plays once.
        let now = Date()
        if let last = lastPlayed[effect], now.timeIntervalSince(last) < 0.06 { return }
        lastPlayed[effect] = now
        guard let s = sound(effect) else { return }
        if s.isPlaying { s.stop() }
        s.volume = max(0.05, volume)
        s.play()
    }
}

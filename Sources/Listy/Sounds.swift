import AppKit
import AVFoundation

/// Listy's sounds: short pieces of real recordings (a pencil, a ticket printer, a counter bell, paper, cards), put
/// together by scripts/make-sounds.py. Who recorded them is in Support/Sounds/CREDITS.md and in the About window.
/// Turn them off or change the volume in Settings → General → Sounds.
enum SoundEffect: String, CaseIterable {
    /// Ticking a step.
    case tap
    /// A switch turned on or off, or a choice made.
    case toggleOn, toggleOff
    /// The rail catching, one ticket longer or shorter.
    case notch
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
}

@MainActor
enum Sounds {
    /// Kept in step with Settings by ConfigStore, so playing a sound never reads settings from disk.
    static var enabled = true
    static var volume: Float = 0.7

    private static let player = SoundPlayer()
    private static var files: [SoundEffect: [URL]] = [:]
    private static var lastPlayed: [SoundEffect: (at: Date, take: Int)] = [:]
    /// When each was last asked for, also with the sounds off.
    static var asked: [SoundEffect: Date] = [:]

    static func url(_ effect: SoundEffect, take: Int = 1) -> URL? {
        let name = take == 1 ? effect.rawValue : "\(effect.rawValue)-\(take)"
        return Bundle.main.url(forResource: name, withExtension: "caf", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: name, withExtension: "caf")
    }

    /// Every recording of a sound. The ones you hear often have two or three: `tap`, `tap-2`, `tap-3`.
    static func takes(_ effect: SoundEffect) -> [URL] {
        if let f = files[effect] { return f }
        var found: [URL] = []
        while let u = url(effect, take: found.count + 1) { found.append(u) }
        files[effect] = found
        return found
    }

    /// Opens every sound ahead of time, so the first one plays without a delay. (Once Listy is on the screen: there are a few
    /// dozen, and they'd hold up its window.)
    static func preload() {
        runAfter(4) { player.open(SoundEffect.allCases.flatMap(takes)) }
    }

    /// Whether you've just done something that puts a task on your list: a new one, or one you took back. A ticket that comes up
    /// by itself (a calendar that's read again, a new day, your Mac waking up) is none of those, and comes without a sound.
    static func broughtByYou(now: Date = Date()) -> Bool {
        [.add, .undo].contains { (e: SoundEffect) in asked[e].map { abs(now.timeIntervalSince($0)) < 2 } ?? false }
    }

    static func play(_ effect: SoundEffect) {
        asked[effect] = Date()
        guard enabled && volume > 0 else { return }
        // One click can change two things at once: the same sound twice within 60 ms plays once.
        let now = Date(), last = lastPlayed[effect]
        if let last, now.timeIntervalSince(last.at) < 0.06 { return }
        let all = takes(effect)
        guard !all.isEmpty else { return }
        let take = another(than: last?.take, of: all.count)
        lastPlayed[effect] = (now, take)
        // A little louder or softer each time, like the real thing.
        player.play(all[take], volume: max(0.05, volume * Float.random(in: 0.86...1)))
    }

    /// Any take but the one you heard last.
    nonisolated static func another(than last: Int?, of count: Int) -> Int {
        guard count > 1 else { return 0 }
        guard let last, (0..<count).contains(last) else { return Int.random(in: 0..<count) }
        return (last + Int.random(in: 1..<count)) % count
    }
}

/// Plays on a queue of its own: waking the speakers can take a tenth of a second, and a note you've just picked up
/// shouldn't wait for them.
private final class SoundPlayer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.listy.sounds", qos: .utility)
    /// Touched only on the queue.
    private var players: [URL: AVAudioPlayer] = [:]

    /// One after the other, so a sound that's asked for meanwhile waits for one of them at most.
    func open(_ urls: [URL]) {
        guard let next = urls.first else { return }
        queue.async {
            _ = self.player(next)
            self.open(Array(urls.dropFirst()))
        }
    }

    func play(_ url: URL, volume: Float) {
        queue.async(qos: .userInitiated, flags: .enforceQoS) {
            guard let p = self.player(url) else { return }
            if p.isPlaying { p.stop() }
            p.currentTime = 0
            p.volume = volume
            p.play()
        }
    }

    private func player(_ url: URL) -> AVAudioPlayer? {
        if let p = players[url] { return p }
        let p = try? AVAudioPlayer(contentsOf: url)
        players[url] = p
        return p
    }
}

import AppKit

/// Short kitchen sounds for the ticket rail. They use sounds built into macOS, so nothing is bundled.
/// Turn them off in Settings → General → Sound effects.
enum SoundEffect {
    case serve, fire, undo, timer

    /// Built-in sounds in /System/Library/Sounds.
    var soundName: String {
        switch self {
        case .serve: return "Glass"   // order-up bell
        case .fire: return "Tink"     // burner click
        case .undo: return "Pop"
        case .timer: return "Hero"    // time's up
        }
    }

    var volume: Float {
        switch self {
        case .serve: return 0.7
        case .fire: return 0.5
        case .undo: return 0.5
        case .timer: return 0.9
        }
    }
}

@MainActor
enum Sounds {
    private static var cache: [String: NSSound] = [:]

    static func play(_ effect: SoundEffect) {
        guard Config.stored().soundEffects else { return }
        let sound: NSSound
        if let s = cache[effect.soundName] {
            sound = s
        } else if let named = NSSound(named: NSSound.Name(effect.soundName))?.copy() as? NSSound {
            cache[effect.soundName] = named
            sound = named
        } else {
            return
        }
        sound.stop()
        sound.volume = effect.volume
        sound.play()
    }
}

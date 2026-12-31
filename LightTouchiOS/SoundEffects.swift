import AudioToolbox
import AVFoundation
import SwiftUI

/// Classic iPhone OS sound effects for UI interactions, lock/unlock, and screenshots.
enum ClassicSoundEffect: CaseIterable, Sendable {
    /// Classic iPhone OS keyboard / UI tap click (`SystemSoundID` 1104).
    case click
    /// Classic iPhone OS screen lock sound (`SystemSoundID` 1100).
    case lock
    /// Classic iPhone OS screen unlock sound (`SystemSoundID` 1101).
    case unlock
    /// Classic iPhone OS camera shutter sound (`SystemSoundID` 1108).
    case shutter

    var systemSoundID: SystemSoundID {
        switch self {
        case .click:
            return 1104
        case .lock:
            return 1100
        case .unlock:
            return 1101
        case .shutter:
            return 1108
        }
    }
}

/// Manages classic iPhone OS sound effects with a persisted mute toggle.
@MainActor
final class SoundEffects: ObservableObject {
    static let shared = SoundEffects()

    /// Persisted mute state; when `true`, no sound effects are played.
    @AppStorage("soundEffectsMuted") var isMuted: Bool = false

    private var audioSessionConfigured = false

    private init() {}

    /// Configures `AVAudioSession` with `.ambient` so sound effects respect
    /// the hardware silent switch and mix with other audio.
    func configureAudioSessionIfNeeded() {
        guard !audioSessionConfigured else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            audioSessionConfigured = true
        } catch {
            // Non-fatal: AudioServicesPlaySystemSound still works with default session.
        }
    }

    /// Plays a classic iPhone OS sound effect unless muted.
    func play(_ effect: ClassicSoundEffect) {
        guard !isMuted else { return }
        configureAudioSessionIfNeeded()
        AudioServicesPlaySystemSound(effect.systemSoundID)
    }

    /// Convenience static helper to play a sound effect on the shared instance.
    static func play(_ effect: ClassicSoundEffect) {
        shared.play(effect)
    }
}

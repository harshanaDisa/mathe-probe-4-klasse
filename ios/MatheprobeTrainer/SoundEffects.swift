import AVFoundation
import UIKit

/// Gentle sound effects and haptics for kids.
/// Tones are synthesized (no audio assets needed); everything respects
/// the active profile's `soundEnabled` / `hapticsEnabled` toggles.
final class SoundEffects {

    static let shared = SoundEffects()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let toneFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100.0, channels: 1)
    private var engineConfigured = false

    private init() {}

    private func configureEngineIfNeeded() {
        guard !engineConfigured, let format = toneFormat else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engineConfigured = true
    }

    /// Play a short synthesized chime made of the given frequencies (Hz).
    /// Envelope: 10ms attack, exponential decay.
    func playTone(frequencies: [Double], duration: Double, amplitude: Float = 0.22) {
        guard !frequencies.isEmpty, let format = toneFormat else { return }
        let sampleRate = format.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
        buffer.frameLength = frameCount
        guard let data = buffer.floatChannelData?[0] else { return }

        let n = Int(frameCount)
        for i in 0..<n {
            let t = Double(i) / sampleRate
            var sample = 0.0
            for f in frequencies { sample += sin(2 * .pi * f * t) }
            sample /= Double(frequencies.count)
            let env = min(1.0, t / 0.01) * exp(-3.0 * t / duration)
            data[i] = Float(sample * env) * amplitude
        }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        configureEngineIfNeeded()
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return
            }
        }
        guard engine.isRunning,
              player.outputFormat(forBus: 0).channelCount == format.channelCount else { return }

        if player.isPlaying {
            player.stop()
        }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
    }

    // MARK: - Kid-facing cues

    /// Light tap while pressing keypad keys.
    func keypadTap(hapticsEnabled: Bool) {
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Cheerful rising chime + success haptic.
    func correct(soundEnabled: Bool, hapticsEnabled: Bool) {
        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        guard soundEnabled else { return }
        playTone(frequencies: [523.25, 659.25], duration: 0.35) // C5 → E5
    }

    /// Soft encouraging tone + warning haptic — never harsh.
    func incorrect(soundEnabled: Bool, hapticsEnabled: Bool) {
        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        guard soundEnabled else { return }
        playTone(frequencies: [392.0, 329.63], duration: 0.4) // G4 → E4, gentle
    }

    /// Celebration fanfare for the summary screen.
    func celebration(soundEnabled: Bool, hapticsEnabled: Bool) {
        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        guard soundEnabled else { return }
        playTone(frequencies: [523.25, 659.25, 783.99], duration: 0.6, amplitude: 0.2) // C-E-G chord
    }
}
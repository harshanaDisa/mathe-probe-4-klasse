import AVFoundation
import SwiftUI
import UIKit

@MainActor
enum FeedbackScreenCapture {
    static func jpeg() -> Data? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) else { return nil }

        let bounds = window.bounds
        let longestEdge = max(bounds.width, bounds.height)
        guard longestEdge > 0 else { return nil }
        let scale = min(1, 2000 / longestEdge)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { context in
            context.cgContext.scaleBy(x: scale, y: scale)
            window.drawHierarchy(
                in: CGRect(origin: .zero, size: bounds.size),
                afterScreenUpdates: false
            )
        }
        return image.jpegData(compressionQuality: 0.8)
    }
}

@MainActor
final class VoiceNoteRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsedSeconds = 0
    @Published private(set) var recordedURL: URL?
    @Published var errorMessage: String?

    private let maximumDuration = 60
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?

    var durationText: String {
        String(format: "%d:%02d", elapsedSeconds / 60, elapsedSeconds % 60)
    }

    func startRecording() {
        errorMessage = nil
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            beginRecording()
        case .denied:
            errorMessage = "Mikrofonzugriff ist deaktiviert. Erlaube ihn in den iPad-Einstellungen."
        case .undetermined:
            session.requestRecordPermission { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.beginRecording()
                    } else {
                        self.errorMessage = "Mikrofonzugriff wurde nicht erlaubt."
                    }
                }
            }
        @unknown default:
            errorMessage = "Mikrofonberechtigung konnte nicht geprüft werden."
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recordedURL = recorder?.url
        recorder = nil
        isRecording = false
        restoreAudioSession()
    }

    func togglePlayback() {
        guard let recordedURL else { return }
        errorMessage = nil
        if isPlaying {
            player?.stop()
            isPlaying = false
            return
        }
        do {
            let audioPlayer = try AVAudioPlayer(contentsOf: recordedURL)
            audioPlayer.delegate = self
            audioPlayer.prepareToPlay()
            guard audioPlayer.play() else {
                throw VoiceRecorderError.playbackFailed
            }
            player = audioPlayer
            isPlaying = true
        } catch {
            errorMessage = "Sprachnotiz konnte nicht abgespielt werden: \(error.localizedDescription)"
        }
    }

    func deleteRecording() {
        stopPlayback()
        if isRecording { stopRecording() }
        if let recordedURL {
            do {
                try FileManager.default.removeItem(at: recordedURL)
            } catch {
                errorMessage = "Sprachnotiz konnte nicht gelöscht werden: \(error.localizedDescription)"
                return
            }
        }
        recordedURL = nil
        elapsedSeconds = 0
    }

    func audioData() throws -> Data? {
        guard let recordedURL else { return nil }
        return try Data(contentsOf: recordedURL)
    }

    func cleanup() {
        stopPlayback()
        if isRecording { stopRecording() }
        guard let recordedURL else { return }
        do {
            try FileManager.default.removeItem(at: recordedURL)
            self.recordedURL = nil
        } catch {
            errorMessage = "Sprachnotiz konnte nicht aus dem Gerät entfernt werden: \(error.localizedDescription)"
        }
    }

    private func beginRecording() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
            try session.setActive(true)
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("MatheprobeFeedback", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 24_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 32_000,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let audioRecorder = try AVAudioRecorder(url: url, settings: settings)
            audioRecorder.delegate = self
            audioRecorder.isMeteringEnabled = true
            guard audioRecorder.prepareToRecord(), audioRecorder.record() else {
                throw VoiceRecorderError.recordingFailed
            }
            recorder = audioRecorder
            recordedURL = nil
            elapsedSeconds = 0
            isRecording = true
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Swift.Task { @MainActor in
                    guard let self, self.isRecording else { return }
                    self.elapsedSeconds += 1
                    if self.elapsedSeconds >= self.maximumDuration {
                        self.stopRecording()
                    }
                }
            }
        } catch {
            restoreAudioSession()
            errorMessage = "Aufnahme konnte nicht gestartet werden: \(error.localizedDescription)"
        }
    }

    private func stopPlayback() {
        player?.stop()
        player = nil
        isPlaying = false
    }

    private func restoreAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            errorMessage = "Audioausgabe konnte nicht zurückgesetzt werden: \(error.localizedDescription)"
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        if !flag {
            errorMessage = "Sprachnotiz konnte nicht vollständig abgespielt werden."
        }
    }
}

private enum VoiceRecorderError: LocalizedError {
    case recordingFailed
    case playbackFailed

    var errorDescription: String? {
        switch self {
        case .recordingFailed:
            return "Aufnahmegerät konnte nicht gestartet werden."
        case .playbackFailed:
            return "Wiedergabe konnte nicht gestartet werden."
        }
    }
}

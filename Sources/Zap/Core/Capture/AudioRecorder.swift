import AVFoundation
import Foundation

/// Records microphone to a temporary Linear PCM WAV file at 16 kHz mono (Whisper-friendly).
final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?

    private(set) var isRecording = false

    func start() throws {
        guard !isRecording else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zap-voice-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let r = try AVAudioRecorder(url: url, settings: settings)
        r.isMeteringEnabled = false
        r.delegate = self
        guard r.record() else {
            throw NSError(domain: "Zap", code: 10, userInfo: [NSLocalizedDescriptionKey: "Could not start recording"])
        }
        recorder = r
        fileURL = url
        isRecording = true
    }

    func stop() -> URL? {
        guard isRecording else { return nil }
        recorder?.stop()
        recorder = nil
        isRecording = false
        let url = fileURL
        fileURL = nil
        return url
    }
}

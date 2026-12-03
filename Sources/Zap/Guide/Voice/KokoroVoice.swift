import AVFoundation
import FluidAudio

/// Kokoro-82M running on this Mac through FluidAudio's Core ML port.
/// The model (about 95 MB) downloads once, to ~/.cache/fluidaudio, when the learner picks Kokoro in Settings → Overlay.
@MainActor
final class KokoroVoice: ObservableObject {
    static let shared = KokoroVoice()

    enum Status: Equatable {
        case idle, downloading(Double), loading, ready, failed(String)
    }

    @Published private(set) var status = Status.idle
    /// Why the last line fell back to the Apple voice, if it did.
    @Published private(set) var problem: String?

    /// American and British English voices; the rest of Kokoro's voices are for other languages.
    static let voices = KokoroAneConstants.englishVoices.filter { $0.hasPrefix("a") || $0.hasPrefix("b") }

    private let manager = KokoroAneManager()
    private var loading: Task<Void, Never>?
    /// Set once the files are on disk, so a late progress report can't flip the status back.
    private var modelsOnDisk = false
    private var speaking: Task<Void, Never>?
    private var player: AVAudioPlayer?

    private init() {}

    /// Downloads the model the first time, then loads it. Does nothing while loading or once ready.
    /// Shows "Loading" unless files really arrive, so a cached model never looks like a reinstall.
    func prepare() {
        guard loading == nil, status != .ready else { return }
        status = .loading
        loading = Task {
            do {
                try await KokoroAneResourceDownloader.ensureModels { progress in
                    Task { @MainActor in KokoroVoice.shared.downloaded(progress.fractionCompleted) }
                }
                modelsOnDisk = true
                status = .loading
                try await manager.initialize(preloadVoices: [OverlayPreferences.kokoroVoice()])
                status = .ready
            } catch {
                status = .failed(error.localizedDescription)
            }
            loading = nil
        }
    }

    private func downloaded(_ fraction: Double) {
        guard !modelsOnDisk else { return }
        switch status {
        case .loading, .downloading: status = fraction < 1 ? .downloading(fraction) : .loading
        default: break
        }
    }

    /// A line as WAV audio in the chosen voice, without playing it.
    func render(_ text: String) async throws -> Data {
        try await manager.synthesize(text: text, voice: OverlayPreferences.kokoroVoice())
    }

    /// Synthesizes off the main thread, then plays. Runs `fallback` instead when Kokoro fails, so speech never goes silent.
    func speak(_ text: String, fallback: @escaping () -> Void) {
        stop()
        speaking = Task {
            do {
                let wav = try await render(text)
                try Task.checkCancellation()
                let player = try AVAudioPlayer(data: wav)
                guard player.play() else { throw KokoroAneError.audioConversionFailed("The audio could not play.") }
                self.player = player
                problem = nil
            } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
                fallback()
            }
        }
    }

    func stop() {
        speaking?.cancel()
        speaking = nil
        player?.stop()
        player = nil
    }

    /// One plain line for Settings.
    var summary: String {
        switch status {
        case .idle: "Kokoro loads the next time Zap speaks."
        case .downloading(let done): "Downloading Kokoro (about 95 MB)… \(Int(done * 100))%"
        case .loading: "Loading Kokoro…"
        case .ready: problem.map { "Kokoro is ready. The last line used the Apple voice: \($0)" } ?? "Kokoro is ready."
        case .failed(let why): "Kokoro is not available, so Zap uses the Apple voice. \(why)"
        }
    }

    /// "af_heart" reads as "Heart · American female".
    nonisolated static func label(_ voice: String) -> String {
        let parts = voice.split(separator: "_", maxSplits: 1)
        guard parts.count == 2, parts[0].count == 2 else { return voice }
        let accent = parts[0].hasPrefix("b") ? "British" : "American"
        let sex = parts[0].hasSuffix("m") ? "male" : "female"
        return "\(parts[1].prefix(1).uppercased() + parts[1].dropFirst()) · \(accent) \(sex)"
    }
}

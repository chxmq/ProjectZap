import AppKit
import Vision

final class OCRService {
    struct Line: Sendable {
        let text: String
        /// Vision's normalized box, origin bottom-left.
        let box: CGRect
    }

    /// Text lines with their positions, for on-screen highlighting.
    func recognizeLines(in image: CGImage) async throws -> [Line] {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            // shortcut: .accurate hung on the demo Mac; Gemini still reads the screenshot itself. Retry .accurate once it returns.
            request.recognitionLevel = .fast
            // Correction rewrites code and maths, which we need verbatim.
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            return (request.results ?? []).compactMap { observation in
                observation.topCandidates(1).first.map { Line(text: $0.string, box: observation.boundingBox) }
            }
        }.value
    }
}

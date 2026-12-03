import AppKit
import Vision

final class OCRService {
    func recognizeText(in image: NSImage) async throws -> String {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return ""
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                // Vision calls `VNRecognizeTextRequest`'s completion handler
                // SYNCHRONOUSLY from inside `perform([...])`. If `perform`
                // also throws after the handler ran (rare but possible —
                // e.g. cancellation racing with a final result), we'd
                // double-resume the continuation and trap the process.
                // Guard with a single-resume gate.
                let gate = ResumeGate(continuation: continuation)

                let request = VNRecognizeTextRequest { request, error in
                    if let error {
                        gate.resume(.failure(error))
                        return
                    }
                    let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                    let text = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                    gate.resume(.success(text))
                }
                if #available(macOS 13.0, *) {
                    request.revision = VNRecognizeTextRequestRevision3
                }
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    // If perform finished without invoking the handler
                    // (rare path), settle with empty so we never leak the
                    // continuation.
                    gate.resume(.success(""))
                } catch {
                    gate.resume(.failure(error))
                }
            }
        }
    }

    /// Single-shot wrapper around a continuation that drops every resume
    /// after the first. Vision's API surface is ambiguous about whether
    /// the completion handler always fires before/after `perform` throws,
    /// so the gate makes the wrapper robust to both shapes.
    private final class ResumeGate: @unchecked Sendable {
        private let lock = NSLock()
        private var resumed = false
        private let continuation: CheckedContinuation<String, Error>

        init(continuation: CheckedContinuation<String, Error>) {
            self.continuation = continuation
        }

        func resume(_ result: Result<String, Error>) {
            lock.lock()
            let firstTime = !resumed
            resumed = true
            lock.unlock()
            guard firstTime else { return }
            switch result {
            case let .success(text): continuation.resume(returning: text)
            case let .failure(err): continuation.resume(throwing: err)
            }
        }
    }
}

extension OCRService {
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

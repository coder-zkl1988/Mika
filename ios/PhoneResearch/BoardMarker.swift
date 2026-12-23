#if MIKA_PHONE_CORE && os(iOS) && !targetEnvironment(simulator)
import Foundation
import Vision

/// The QA board is the only supported target. Output is one number or a failure.
enum BoardMarker {
    enum Failure: Error { case wrongScreen }
    static func read(_ image: CGImage) throws -> Int {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.regionOfInterest = CGRect(x: 0, y: 0.56, width: 1, height: 0.44)
        try VNImageRequestHandler(cgImage: image).perform([request])
        let matches = (request.results ?? []).compactMap { row -> Int? in
            guard let candidate = row.topCandidates(1).first else { return nil }
            let text = candidate.string.filter { !$0.isWhitespace }
            guard text.count == 10, text.hasPrefix("MIKA"), let number = Int(text.suffix(6)),
                  (100000...999999).contains(number) else { return nil }
            return number
        }
        guard matches.count == 1 else { throw Failure.wrongScreen }
        return matches[0]
    }
}
#endif

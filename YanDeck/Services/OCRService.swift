import Foundation
import Vision
import UIKit

enum OCRServiceError: LocalizedError {
    case invalidImage

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return String(localized: "無法讀取圖片進行文字辨識", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        }
    }
}

enum OCRService {
    static func recognizeLines(from image: UIImage) async throws -> [String] {
        let upright = image.imageOrientation == .up ? image :
            UIGraphicsImageRenderer(size: image.size).image { _ in
                image.draw(in: CGRect(origin: .zero, size: image.size))
            }
        guard let cgImage = upright.cgImage else {
            throw OCRServiceError.invalidImage
        }

        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["en-US", "zh-Hant"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])

            let observations = request.results ?? []
            return observations.compactMap { observation in
                observation.topCandidates(1).first?.string
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
        }.value
    }
}

import UIKit
import Vision

/// True when on-device text looks like a nutrition label rather than a meal photo.
/// "Nutrition Facts" is enough. Otherwise it needs a serving line, calories, and a macro.
func looksLikeNutritionLabel(_ text: String) -> Bool {
    let folded = text.lowercased()
    if folded.contains("nutrition facts") || folded.contains("nutrition information") {
        return true
    }
    let serving = folded.contains("serving size") || folded.contains("per serving")
    let calories = folded.contains("calorie") || folded.contains("kcal")
    let macros = ["protein", "total fat", "total carbohydrate", "dietary fiber", "saturated fat"]
    let macroHit = macros.contains { folded.contains($0) }
    return serving && calories && macroHit
}

func recognizedText(in image: UIImage) async -> String {
    guard let cgImage = image.cgImage else { return "" }
    let orientation = CGImagePropertyOrientation(image.imageOrientation)
    return await Task.detached(priority: .userInitiated) {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        try? handler.perform([request])
        let observations = request.results as? [VNRecognizedTextObservation] ?? []
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }.value
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

import UIKit

/// `loop://carb-entry?value=<whole grams>`. Nil when the rounded amount is under 1 g.
func carbEntryURL(grams: Double) -> URL? {
    let whole = Int(grams.rounded())
    guard whole >= 1 else { return nil }
    var components = URLComponents()
    components.scheme = "loop"
    components.host = "carb-entry"
    components.queryItems = [URLQueryItem(name: "value", value: String(whole))]
    return components.url
}

protocol LoopOpening: AnyObject {
    func open(_ url: URL) async -> Bool
}

final class LiveLoopOpener: LoopOpening {
    func open(_ url: URL) async -> Bool {
        await UIApplication.shared.open(url)
    }
}

final class PreviewLoopOpener: LoopOpening {
    func open(_ url: URL) async -> Bool { true }
}

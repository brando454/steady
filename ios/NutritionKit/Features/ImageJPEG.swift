import UIKit

extension UIImage {
    /// Upright JPEG, longest side 1920 at quality 0.8 so package text stays readable.
    /// That is about 2.5× the previous 1280 / 0.7 upload. The bytes are for the API only and are never logged.
    func normalizedJPEG(maxSide: CGFloat = 1920, quality: CGFloat = 0.8) -> Data? {
        let longest = max(size.width, size.height)
        let scale = longest > 0 ? min(1, maxSide / longest) : 1
        let newSize = CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        let rendered = renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}

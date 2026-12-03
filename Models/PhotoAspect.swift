import CoreGraphics

/// The shape of the saved photo.
enum PhotoAspect: String {
    case wide = "16:9"
    case standard = "4:3"

    var next: PhotoAspect { self == .wide ? .standard : .wide }

    /// The centered part of an image to keep. It keeps the long side and trims the short side, so it works for portrait,
    /// landscape, and images that carry a rotation flag.
    nonisolated func cropRect(width: CGFloat, height: CGFloat) -> CGRect {
        let long = max(width, height)
        let short = min(width, height)
        let target = self == .wide ? long * 9 / 16 : long * 3 / 4
        let trimmed = min(short, target.rounded(.down))
        let inset = ((short - trimmed) / 2).rounded(.down)
        return width >= height
            ? CGRect(x: 0, y: inset, width: width, height: trimmed)
            : CGRect(x: inset, y: 0, width: trimmed, height: height)
    }
}

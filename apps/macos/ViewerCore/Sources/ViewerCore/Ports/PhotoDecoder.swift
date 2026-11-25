import Foundation

/// Why a photo could not be opened. US-12 (phase-02) turns these into user-facing messages.
public enum PhotoDecodeError: Error, Equatable, Hashable, Sendable {
    case unreadable
    case unsupportedFormat
    /// Larger than a single texture allows; tiling is US-08 (phase-02).
    case tooLarge(width: Int, height: Int)
}

/// A decoded photo: its metadata, plus pixels in whatever form the platform renderer uploads.
public struct DecodedPhoto<Image: Sendable>: Sendable {
    public let photo: Photo
    public let image: Image

    public init(photo: Photo, image: Image) {
        self.photo = photo
        self.image = image
    }
}

/// Port: decodes a photo file. Implementations run off the main thread (ARCHITECTURE.md §4).
public protocol PhotoDecoder: Sendable {
    associatedtype Image: Sendable
    func decode(_ url: URL) async throws(PhotoDecodeError) -> DecodedPhoto<Image>
}

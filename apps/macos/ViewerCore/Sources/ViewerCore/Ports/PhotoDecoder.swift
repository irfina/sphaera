import Foundation

/// Why a photo could not be opened (US-12). Each case is one reason the message gives.
public enum PhotoDecodeError: Error, Equatable, Hashable, Sendable {
    /// Not a format the app opens (JPEG, PNG, HEIC), whatever its extension says.
    case unsupportedFormat
    /// A supported format, but the data is truncated or corrupt.
    case damaged
    /// Larger than projection.md §8 allows; sizes as displayed.
    case tooLarge(width: Int, height: Int)
    /// The file no longer exists, for example a folder neighbour removed since (US-09).
    case missing
    /// The file exists but can't be read with the user's permissions.
    case noPermission
    /// Decoded, but the graphics memory for its pixels couldn't be allocated (projection.md §8).
    case notEnoughMemory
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
    /// The full decode, upright, at the photo's displayed size.
    func decode(_ url: URL) async throws(PhotoDecodeError) -> DecodedPhoto<Image>
    /// A quick downscaled decode with the same `Photo` (projection.md §8), or nil when the
    /// photo is small enough that the full decode is just as quick.
    func decodePreview(_ url: URL) async throws(PhotoDecodeError) -> DecodedPhoto<Image>?
}

import Foundation

/// The GPano XMP fields the core uses. Phase-02 adds the crop fields for US-07.
public struct GPano: Equatable, Hashable, Sendable {
    public let poseHeadingDegrees: Double?
    public let initialViewHeadingDegrees: Double?

    public init(poseHeadingDegrees: Double? = nil, initialViewHeadingDegrees: Double? = nil) {
        self.poseHeadingDegrees = poseHeadingDegrees.flatMap { $0.isFinite ? $0 : nil }
        self.initialViewHeadingDegrees = initialViewHeadingDegrees.flatMap { $0.isFinite ? $0 : nil }
    }
}

/// What the app knows about a photo file. Only the fields phase-01 needs; US-11 adds more.
public struct PhotoInfo: Equatable, Hashable, Sendable {
    public let fileName: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let gpano: GPano?

    public enum Invalid: Error, Equatable, Sendable {
        case emptyPixelSize
    }

    public init(fileName: String, pixelWidth: Int, pixelHeight: Int, gpano: GPano? = nil) throws(Invalid) {
        guard pixelWidth > 0, pixelHeight > 0 else { throw .emptyPixelSize }
        self.fileName = fileName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.gpano = gpano
    }
}

/// A file reference plus its decoded size and metadata. Immutable.
public struct Photo: Equatable, Hashable, Sendable {
    public let url: URL
    public let info: PhotoInfo

    public init(url: URL, info: PhotoInfo) {
        self.url = url
        self.info = info
    }
}

/// How a panorama's pixels map onto the sphere. `partial` arrives with US-07 (phase-02).
public enum Projection: Equatable, Hashable, Sendable {
    case full
}

/// A Photo shown as a panorama.
///
/// ARCHITECTURE.md §3 has PanoramaDetector (US-06, phase-02) create these. Until then
/// every opened photo is a full panorama (PLAN.md scope notes), so the initialiser is public.
public struct Panorama: Equatable, Hashable, Sendable {
    public let photo: Photo
    public let projection: Projection

    public init(photo: Photo, projection: Projection) {
        self.photo = photo
        self.projection = projection
    }
}

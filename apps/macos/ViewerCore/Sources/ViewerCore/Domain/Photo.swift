import Foundation

/// The GPano XMP fields the core uses (detection.md §3, camera.md §3). Each is nil when absent.
///
/// Crop fields are kept as the file states them, even when not whole numbers or out of range:
/// detection decides whether they form a valid crop, so a damaged crop never stops a photo opening.
public struct GPano: Equatable, Hashable, Sendable {
    public let projectionType: String?
    public let poseHeadingDegrees: Double?
    public let initialViewHeadingDegrees: Double?
    public let fullPanoWidthPixels: Double?
    public let fullPanoHeightPixels: Double?
    public let croppedAreaImageWidthPixels: Double?
    public let croppedAreaImageHeightPixels: Double?
    public let croppedAreaLeftPixels: Double?
    public let croppedAreaTopPixels: Double?

    public init(
        projectionType: String? = nil,
        poseHeadingDegrees: Double? = nil,
        initialViewHeadingDegrees: Double? = nil,
        fullPanoWidthPixels: Double? = nil,
        fullPanoHeightPixels: Double? = nil,
        croppedAreaImageWidthPixels: Double? = nil,
        croppedAreaImageHeightPixels: Double? = nil,
        croppedAreaLeftPixels: Double? = nil,
        croppedAreaTopPixels: Double? = nil
    ) {
        func finite(_ value: Double?) -> Double? { value.flatMap { $0.isFinite ? $0 : nil } }
        self.projectionType = projectionType
        self.poseHeadingDegrees = finite(poseHeadingDegrees)
        self.initialViewHeadingDegrees = finite(initialViewHeadingDegrees)
        self.fullPanoWidthPixels = finite(fullPanoWidthPixels)
        self.fullPanoHeightPixels = finite(fullPanoHeightPixels)
        self.croppedAreaImageWidthPixels = finite(croppedAreaImageWidthPixels)
        self.croppedAreaImageHeightPixels = finite(croppedAreaImageHeightPixels)
        self.croppedAreaLeftPixels = finite(croppedAreaLeftPixels)
        self.croppedAreaTopPixels = finite(croppedAreaTopPixels)
    }
}

/// What the app knows about a photo file (US-11). Pixel sizes are as displayed, after the
/// EXIF orientation is applied (detection.md §5).
public struct PhotoInfo: Equatable, Hashable, Sendable {
    public let fileName: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let gpano: GPano?
    /// The file's size in bytes, when the decoder could read it.
    public let byteSize: Int64?
    /// EXIF DateTimeOriginal as recorded: local wall-clock time, with a time zone only if the
    /// file gives one. Kept as components so no time zone is invented.
    public let captureDate: DateComponents?
    /// EXIF/TIFF Model, trimmed; nil when absent or blank.
    public let cameraModel: String?

    public enum Invalid: Error, Equatable, Sendable {
        case emptyPixelSize
    }

    public init(
        fileName: String,
        pixelWidth: Int,
        pixelHeight: Int,
        gpano: GPano? = nil,
        byteSize: Int64? = nil,
        captureDate: DateComponents? = nil,
        cameraModel: String? = nil
    ) throws(Invalid) {
        guard pixelWidth > 0, pixelHeight > 0 else { throw .emptyPixelSize }
        self.fileName = fileName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.gpano = gpano
        self.byteSize = byteSize.flatMap { $0 >= 0 ? $0 : nil }
        self.captureDate = captureDate
        let model = cameraModel?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cameraModel = model?.isEmpty == false ? model : nil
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

/// The part of the sphere a partial panorama covers, in degrees (detection.md §3).
/// 0° longitude is the centre of the full panorama; latitude is + up.
public struct CropArea: Equatable, Hashable, Sendable {
    public let lonMin: Double
    public let lonSpan: Double
    public let latMax: Double
    public let latSpan: Double

    public var lonMax: Double { lonMin + lonSpan }
    public var latMin: Double { latMax - latSpan }

    public enum Invalid: Error, Equatable, Sendable {
        case notFinite
        case lonSpanOutOfRange(Double)
        case latitudeOutOfRange
    }

    /// Validates: lonSpan ∈ (0, 360], latSpan > 0, and the latitudes within [−90, +90].
    public init(lonMin: Double, lonSpan: Double, latMax: Double, latSpan: Double) throws(Invalid) {
        guard lonMin.isFinite, lonSpan.isFinite, latMax.isFinite, latSpan.isFinite else { throw .notFinite }
        guard lonSpan > 0, lonSpan <= 360 else { throw .lonSpanOutOfRange(lonSpan) }
        guard latSpan > 0, latMax <= 90, latMax - latSpan >= -90 else { throw .latitudeOutOfRange }
        self.lonMin = lonMin
        self.lonSpan = lonSpan
        self.latMax = latMax
        self.latSpan = latSpan
    }

    /// The crop of detection.md §3, or nil when the fields are missing, not whole numbers, or
    /// break the validity rule.
    public init?(gpano: GPano) {
        func whole(_ value: Double?) -> Double? {
            guard let value, value.rounded() == value else { return nil }
            return value
        }
        guard let fw = whole(gpano.fullPanoWidthPixels), let fh = whole(gpano.fullPanoHeightPixels),
              let cw = whole(gpano.croppedAreaImageWidthPixels), let ch = whole(gpano.croppedAreaImageHeightPixels),
              let l = whole(gpano.croppedAreaLeftPixels), let t = whole(gpano.croppedAreaTopPixels),
              fw > 0, fh > 0, cw > 0, ch > 0, l >= 0, t >= 0, l + cw <= fw, t + ch <= fh
        else { return nil }
        try? self.init(
            lonMin: -180 + 360 * l / fw, lonSpan: 360 * cw / fw,
            latMax: 90 - 180 * t / fh, latSpan: 180 * ch / fh
        )
    }

    /// True when the crop is the whole sphere, which is a full projection.
    var isWholeSphere: Bool { lonSpan == 360 && latSpan == 180 }
}

/// How a panorama's pixels map onto the sphere (projection.md §1, §6).
public enum Projection: Equatable, Hashable, Sendable {
    case full
    case partial(CropArea)

    public var crop: CropArea? {
        if case let .partial(crop) = self { return crop }
        return nil
    }
}

/// A Photo shown as a panorama. Created by `PanoramaDetector`, or by the user's
/// View › Show as Panorama override (detection.md §4).
public struct Panorama: Equatable, Hashable, Sendable {
    public let photo: Photo
    public let projection: Projection

    public init(photo: Photo, projection: Projection) {
        self.photo = photo
        self.projection = projection
    }
}

/// A Photo shown flat, fitted to the view (projection.md §9). Static: input doesn't change it (D2).
public struct FlatPhoto: Equatable, Hashable, Sendable {
    public let photo: Photo

    public init(photo: Photo) {
        self.photo = photo
    }
}

/// What the info panel says the photo is shown as (detection.md §6).
public enum ShownAs: Equatable, Hashable, Sendable {
    case panorama
    case partialPanorama
    case flat
    /// A flat photo shown as a panorama by View › Show as Panorama.
    case panoramaByChoice
}

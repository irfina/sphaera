import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ViewerCore

/// The ImageIO adapter for the `PhotoDecoder` port (ARCHITECTURE.md §1): decodes JPEG, PNG and
/// HEIC into a `PixelBuffer` and reads the GPano headings the default view needs (camera.md §3).
struct ImageIODecoder: PhotoDecoder {
    /// The largest side uploaded as a single texture. Tiling larger images is US-08 (phase-02).
    static let maxDimension = 16384

    /// The formats phase-01 opens. File › Open (T7) filters on the same list.
    static let supportedTypes: [UTType] = [.jpeg, .png, .heic, .heif]

    static let gpanoNamespace = "http://ns.google.com/photos/1.0/panorama/"

    // @concurrent keeps decoding off the caller's actor even if the caller is the main actor
    // (ARCHITECTURE.md §4: the UI thread never blocks on I/O).
    @concurrent
    func decode(_ url: URL) async throws(PhotoDecodeError) -> DecodedPhoto<PixelBuffer> {
        try Self.decodeSynchronously(url)
    }

    static func decodeSynchronously(_ url: URL) throws(PhotoDecodeError) -> DecodedPhoto<PixelBuffer> {
        try checkAccess(url)
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
              let typeIdentifier = CGImageSourceGetType(source) as String?,
              CGImageSourceGetCount(source) > 0
        else { throw .damaged }

        guard let type = UTType(typeIdentifier),
              supportedTypes.contains(where: { type.conforms(to: $0) })
        else { throw .unsupportedFormat }

        // Check the size from the header, so an oversized file is rejected before any decoding.
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw .damaged }
        try checkSize(width: width, height: height)

        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw .damaged }
        try checkSize(width: image.width, height: image.height)
        let pixels = try render(image)

        let gpano = CGImageSourceCopyMetadataAtIndex(source, 0, nil).flatMap(readGPano)
        let info: PhotoInfo
        do {
            info = try PhotoInfo(
                fileName: url.lastPathComponent, pixelWidth: pixels.width, pixelHeight: pixels.height, gpano: gpano)
        } catch {
            throw .damaged
        }
        return DecodedPhoto(photo: Photo(url: url, info: info), image: pixels)
    }

    /// US-12's "missing" and "no permission", told apart before ImageIO sees the file.
    private static func checkAccess(_ url: URL) throws(PhotoDecodeError) {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { throw .missing }
        guard files.isReadableFile(atPath: url.path) else { throw .noPermission }
    }

    private static func checkSize(width: Int, height: Int) throws(PhotoDecodeError) {
        guard width > 0, height > 0 else { throw .damaged }
        guard width <= maxDimension, height <= maxDimension else {
            throw .tooLarge(width: width, height: height)
        }
    }

    /// Draws the image into sRGB RGBA8. Drawing also converts other colour spaces (for example
    /// Display P3 HEIC) and greyscale or indexed images to the one layout the renderer expects.
    private static func render(_ image: CGImage) throws(PhotoDecodeError) -> PixelBuffer {
        let width = image.width, height = image.height
        let bytesPerRow = width * PixelBuffer.bytesPerPixel
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw .damaged }
        var bytes = Data(count: bytesPerRow * height)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: bytesPerRow, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw .damaged }
        return PixelBuffer(width: width, height: height, bytesPerRow: bytesPerRow, bytes: bytes)
    }

    /// Reads the GPano headings by namespace, so it doesn't depend on the file's XMP prefix.
    /// Returns nil when the file has neither heading.
    static func readGPano(_ metadata: CGImageMetadata) -> GPano? {
        var pose: Double?
        var initial: Double?
        let options = [kCGImageMetadataEnumerateRecursively: true] as CFDictionary
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, options) { _, tag in
            guard CGImageMetadataTagCopyNamespace(tag) as String? == gpanoNamespace,
                  let name = CGImageMetadataTagCopyName(tag) as String?
            else { return true }
            switch name {
            case "PoseHeadingDegrees": pose = number(CGImageMetadataTagCopyValue(tag))
            case "InitialViewHeadingDegrees": initial = number(CGImageMetadataTagCopyValue(tag))
            default: break
            }
            return true
        }
        guard pose != nil || initial != nil else { return nil }
        return GPano(poseHeadingDegrees: pose, initialViewHeadingDegrees: initial)
    }

    private static func number(_ value: CFTypeRef?) -> Double? {
        switch value {
        case let string as String: Double(string.trimmingCharacters(in: .whitespaces))
        case let number as NSNumber: number.doubleValue
        default: nil
        }
    }
}

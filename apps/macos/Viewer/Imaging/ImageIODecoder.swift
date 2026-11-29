import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ViewerCore

/// The ImageIO adapter for the `PhotoDecoder` port (ARCHITECTURE.md §1): decodes JPEG, PNG and
/// HEIC into a `PixelBuffer`, upright (detection.md §5), and reads the metadata the core needs:
/// GPano (detection.md §3, camera.md §3) and the US-11 info.
struct ImageIODecoder: PhotoDecoder {
    /// projection.md §8 `MAX_SIDE` and `MAX_PIXELS` (decision D3), on the displayed size.
    static let maxSide = 32768
    static let maxPixels = 536_870_912
    /// projection.md §8 `PREVIEW_MAX_WIDTH`.
    static let previewMaxWidth = 4096

    /// The formats Sphaera opens. File › Open filters on the same list.
    static let supportedTypes: [UTType] = [.jpeg, .png, .heic, .heif]

    static let gpanoNamespace = "http://ns.google.com/photos/1.0/panorama/"

    // @concurrent keeps decoding off the caller's actor even if the caller is the main actor
    // (ARCHITECTURE.md §4: the UI thread never blocks on I/O).
    @concurrent
    func decode(_ url: URL) async throws(PhotoDecodeError) -> DecodedPhoto<PixelBuffer> {
        try Self.decodeSynchronously(url)
    }

    @concurrent
    func decodePreview(_ url: URL) async throws(PhotoDecodeError) -> DecodedPhoto<PixelBuffer>? {
        try Self.decodePreviewSynchronously(url)
    }

    static func decodeSynchronously(_ url: URL) throws(PhotoDecodeError) -> DecodedPhoto<PixelBuffer> {
        let header = try Header(url)
        let pixels = try render(try header.image(maxPixelSize: max(header.width, header.height)))
        // The decoded size must be the one the header promised: anything else is a damaged file.
        guard pixels.width == header.width, pixels.height == header.height else { throw .damaged }
        return DecodedPhoto(photo: header.photo, image: pixels)
    }

    /// The quick first decode of projection.md §8: nil when the photo is no wider than
    /// `previewMaxWidth`, since the full decode is then just as quick.
    static func decodePreviewSynchronously(_ url: URL) throws(PhotoDecodeError) -> DecodedPhoto<PixelBuffer>? {
        let header = try Header(url)
        guard header.width > previewMaxWidth else { return nil }
        // The thumbnail limit applies to the longer side; scale it so the width is the one limited.
        let longest = Double(max(header.width, header.height)) * Double(previewMaxWidth) / Double(header.width)
        let pixels = try render(try header.image(maxPixelSize: Int(longest.rounded(.down))))
        return DecodedPhoto(photo: header.photo, image: pixels)
    }

    /// What the file says before its pixels are decoded: checked, so an oversized or damaged
    /// file is rejected early (projection.md §8).
    private struct Header {
        let source: CGImageSource
        let width: Int
        let height: Int
        let photo: Photo

        init(_ url: URL) throws(PhotoDecodeError) {
            try ImageIODecoder.checkAccess(url)
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { throw .damaged }
            guard let typeIdentifier = CGImageSourceGetType(source) as String? else {
                // ImageIO couldn't name a format: a supported file with bad bytes, or another format.
                throw ImageIODecoder.byteSize(url) == 0 ? .damaged : .unsupportedFormat
            }
            guard let type = UTType(typeIdentifier),
                  ImageIODecoder.supportedTypes.contains(where: { type.conforms(to: $0) })
            else { throw .unsupportedFormat }
            guard CGImageSourceGetCount(source) > 0,
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let storedWidth = properties[kCGImagePropertyPixelWidth] as? Int,
                  let storedHeight = properties[kCGImagePropertyPixelHeight] as? Int,
                  storedWidth > 0, storedHeight > 0
            else {
                // ImageIO says nothing about a photo past its own pixel limit; say why if we can.
                if let declared = DeclaredSize.read(url, type: type),
                   !ImageIODecoder.fitsLimits(width: declared.width, height: declared.height) {
                    throw .tooLarge(width: declared.width, height: declared.height)
                }
                throw .damaged
            }

            // Orientations 5–8 turn the photo a quarter, so the displayed sides swap.
            let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
            let turned = (5...8).contains(orientation)
            let width = turned ? storedHeight : storedWidth
            let height = turned ? storedWidth : storedHeight
            guard ImageIODecoder.fitsLimits(width: width, height: height)
            else { throw .tooLarge(width: width, height: height) }
            // A file that ends early (truncated download or copy) is damaged, whatever ImageIO could salvage.
            guard CGImageSourceGetStatus(source) == .statusComplete,
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
                  FileIntegrity.isIntact(url, type: type)
            else { throw .damaged }

            let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil)
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            let info: PhotoInfo
            do {
                info = try PhotoInfo(
                    fileName: url.lastPathComponent, pixelWidth: width, pixelHeight: height,
                    gpano: metadata.flatMap(ImageIODecoder.readGPano),
                    byteSize: ImageIODecoder.byteSize(url),
                    captureDate: ImageIODecoder.captureDate(
                        exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
                        offset: exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String),
                    cameraModel: tiff?[kCGImagePropertyTIFFModel] as? String)
            } catch {
                throw .damaged
            }
            self.source = source
            self.width = width
            self.height = height
            self.photo = Photo(url: url, info: info)
        }

        /// Decodes upright, with the longer side at most `maxPixelSize` (never scaled up).
        func image(maxPixelSize: Int) throws(PhotoDecodeError) -> CGImage {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw .damaged }
            return image
        }
    }

    /// projection.md §8. The limits are symmetric, so orientation doesn't change the answer.
    static func fitsLimits(width: Int, height: Int) -> Bool {
        width <= maxSide && height <= maxSide && width * height <= maxPixels
    }

    /// US-12's "missing" and "no permission", told apart before ImageIO sees the file.
    private static func checkAccess(_ url: URL) throws(PhotoDecodeError) {
        let files = FileManager.default
        var isDirectory: ObjCBool = false
        // fileExists follows links, so a broken link is missing too.
        guard files.fileExists(atPath: url.path, isDirectory: &isDirectory) else { throw .missing }
        guard !isDirectory.boolValue else { throw .unsupportedFormat }
        guard files.isReadableFile(atPath: url.path) else { throw .noPermission }
    }

    static func byteSize(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    }

    /// EXIF "YYYY:MM:DD HH:MM:SS", with the time zone only when OffsetTimeOriginal ("+01:00") gives one.
    static func captureDate(_ text: String?, offset: String?) -> DateComponents? {
        guard let text else { return nil }
        let parts = text.trimmingCharacters(in: .whitespaces)
            .split(whereSeparator: { $0 == ":" || $0 == " " }).map { Int($0) }
        guard parts.count == 6, let year = parts[0], let month = parts[1], let day = parts[2],
              let hour = parts[3], let minute = parts[4], let second = parts[5],
              (1...12).contains(month), (1...31).contains(day), (0...23).contains(hour),
              (0...59).contains(minute), (0...60).contains(second)
        else { return nil }
        var components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        if let offset = offset.flatMap(Self.secondsFromGMT) {
            components.timeZone = TimeZone(secondsFromGMT: offset)
        }
        return components
    }

    private static func secondsFromGMT(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count == 6, let sign = t.first, sign == "+" || sign == "-" else { return nil }
        let hm = t.dropFirst().split(separator: ":").map { Int($0) }
        guard hm.count == 2, let h = hm[0], let m = hm[1], h <= 14, m < 60 else { return nil }
        return (sign == "-" ? -1 : 1) * (h * 3600 + m * 60)
    }

    /// Draws the image into sRGB RGBA8. Drawing also converts other colour spaces (for example
    /// Display P3 HEIC) and greyscale or indexed images to the one layout the renderer expects.
    private static func render(_ image: CGImage) throws(PhotoDecodeError) -> PixelBuffer {
        let width = image.width, height = image.height
        let bytesPerRow = width * PixelBuffer.bytesPerPixel
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw .damaged }
        var bytes = Data(count: bytesPerRow * height)
        let opaque = isOpaque(image)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool? in
            guard let base = raw.baseAddress else { return nil }
            // A bitmap context of 2 GB or more draws nothing, without an error, and a
            // 32768 × 16384 photo is exactly 2 GB. Drawing in strips of at most 1 GB keeps every
            // context under that limit; each strip draws the whole image shifted so only its rows land.
            let stripRows = max(1, (1 << 30) / bytesPerRow)
            var top = 0
            while top < height {
                let rows = min(stripRows, height - top)
                guard let context = CGContext(
                    data: base + top * bytesPerRow, width: width, height: rows, bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                ) else { return nil }
                context.interpolationQuality = .none
                // Core Graphics puts y = 0 at the bottom: rows top..<top+rows of the image sit
                // at y = height − top − rows.
                context.draw(image, in: CGRect(x: 0, y: -(height - top - rows), width: width, height: height))
                top += rows
            }
            // ImageIO decodes lazily, at draw time, and when memory runs short it leaves the
            // buffer untouched without any error. An opaque photo then has alpha 0, which it
            // can't have once drawn, so a few samples tell. (A photo with alpha can't be checked.)
            guard opaque else { return true }
            let pixels = base.assumingMemoryBound(to: UInt8.self)
            for y in [0, height / 2, height - 1] {
                for x in [0, width / 2, width - 1]
                where pixels[y * bytesPerRow + x * PixelBuffer.bytesPerPixel + 3] == 0 {
                    return false
                }
            }
            return true
        }
        guard let drawn else { throw .damaged }
        guard drawn else { throw .notEnoughMemory }
        return PixelBuffer(width: width, height: height, bytesPerRow: bytesPerRow, bytes: bytes)
    }

    private static func isOpaque(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: true
        default: false
        }
    }

    /// Reads the GPano fields by namespace, so it doesn't depend on the file's XMP prefix.
    /// Returns nil when the file has none of them.
    static func readGPano(_ metadata: CGImageMetadata) -> GPano? {
        var numbers: [String: Double] = [:]
        var projectionType: String?
        let options = [kCGImageMetadataEnumerateRecursively: true] as CFDictionary
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, options) { _, tag in
            guard CGImageMetadataTagCopyNamespace(tag) as String? == gpanoNamespace,
                  let name = CGImageMetadataTagCopyName(tag) as String?
            else { return true }
            let value = CGImageMetadataTagCopyValue(tag)
            if name == "ProjectionType" {
                projectionType = value as? String
            } else if let number = number(value) {
                numbers[name] = number
            }
            return true
        }
        guard projectionType != nil || !numbers.isEmpty else { return nil }
        let gpano = GPano(
            projectionType: projectionType,
            poseHeadingDegrees: numbers["PoseHeadingDegrees"],
            initialViewHeadingDegrees: numbers["InitialViewHeadingDegrees"],
            fullPanoWidthPixels: numbers["FullPanoWidthPixels"],
            fullPanoHeightPixels: numbers["FullPanoHeightPixels"],
            croppedAreaImageWidthPixels: numbers["CroppedAreaImageWidthPixels"],
            croppedAreaImageHeightPixels: numbers["CroppedAreaImageHeightPixels"],
            croppedAreaLeftPixels: numbers["CroppedAreaLeftPixels"],
            croppedAreaTopPixels: numbers["CroppedAreaTopPixels"])
        return gpano == GPano() ? nil : gpano
    }

    private static func number(_ value: CFTypeRef?) -> Double? {
        switch value {
        case let string as String: Double(string.trimmingCharacters(in: .whitespaces))
        case let number as NSNumber: number.doubleValue
        default: nil
        }
    }
}

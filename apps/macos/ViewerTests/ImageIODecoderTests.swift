import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import ViewerCore
@testable import Sphaera

/// Decodes the shared panoramas listed in shared/fixtures/panoramas/manifest.json (phase-01 T5).
@Suite struct ImageIODecoderTests {
    static let panoramas = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // ViewerTests
        .deletingLastPathComponent()  // macos
        .deletingLastPathComponent()  // apps
        .deletingLastPathComponent()  // repo root
        .appending(path: "shared/fixtures/panoramas")

    struct Manifest: Decodable {
        struct Entry: Decodable, Sendable, CustomStringConvertible {
            struct GPanoFields: Decodable, Sendable {
                let projectionType: String?
                let poseHeadingDegrees, initialViewHeadingDegrees: Double?
                let fullPanoWidthPixels, fullPanoHeightPixels: Double?
                let croppedAreaImageWidthPixels, croppedAreaImageHeightPixels: Double?
                let croppedAreaLeftPixels, croppedAreaTopPixels: Double?

                var gpano: GPano {
                    GPano(
                        projectionType: projectionType, poseHeadingDegrees: poseHeadingDegrees,
                        initialViewHeadingDegrees: initialViewHeadingDegrees,
                        fullPanoWidthPixels: fullPanoWidthPixels, fullPanoHeightPixels: fullPanoHeightPixels,
                        croppedAreaImageWidthPixels: croppedAreaImageWidthPixels,
                        croppedAreaImageHeightPixels: croppedAreaImageHeightPixels,
                        croppedAreaLeftPixels: croppedAreaLeftPixels, croppedAreaTopPixels: croppedAreaTopPixels)
                }
            }
            struct ViewValue: Decodable, Sendable {
                let yaw, pitch, fov: Double
            }
            struct Crop: Decodable, Sendable {
                let lonMin, lonSpan, latMax, latSpan: Double
            }
            struct Exif: Decodable, Sendable {
                let captureDate: String?
                let cameraModel: String?
            }
            let file: String
            let width: Int
            let height: Int
            let gpano: GPanoFields?
            let defaultView: ViewValue?
            let shownAs: String
            let markers: Bool
            let orientation: Int
            let crop: Crop?
            let exif: Exif?
            var description: String { file }
        }
        let files: [Entry]
    }

    static let manifest = try? JSONDecoder().decode(
        Manifest.self, from: Data(contentsOf: panoramas.appending(path: "manifest.json")))

    @Test func manifestLoads() throws {
        let manifest = try #require(Self.manifest)
        #expect(manifest.files.count >= 10)
    }

    /// Every manifest fixture: size as displayed, metadata, detection and default view.
    @Test(arguments: manifest?.files ?? [])
    func decodesFixture(_ entry: Manifest.Entry) async throws {
        let url = Self.panoramas.appending(path: entry.file)
        let decoded = try await ImageIODecoder().decode(url)
        let info = decoded.photo.info

        #expect(info.fileName == entry.file)
        #expect(info.pixelWidth == entry.width)
        #expect(info.pixelHeight == entry.height)
        #expect(info.gpano == entry.gpano?.gpano)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect(info.byteSize == (attributes[.size] as? NSNumber)?.int64Value)
        #expect(info.cameraModel == entry.exif?.cameraModel)
        #expect(info.captureDate == entry.exif?.captureDate.flatMap(Self.components))

        let viewSize = ViewSize(width: 1600, height: 900)
        switch PanoramaDetector.detect(decoded.photo) {
        case .flat:
            #expect(entry.shownAs == "flat")
            #expect(entry.defaultView == nil)
        case .panorama(let panorama):
            #expect(entry.shownAs == (panorama.projection.crop == nil ? "panorama" : "partialPanorama"))
            if let crop = panorama.projection.crop {
                let e = try #require(entry.crop)
                #expect(abs(crop.lonMin - e.lonMin) <= 1e-9 && abs(crop.lonSpan - e.lonSpan) <= 1e-9)
                #expect(abs(crop.latMax - e.latMax) <= 1e-9 && abs(crop.latSpan - e.latSpan) <= 1e-9)
            }
            let view = Camera.defaultView(for: panorama, viewSize: viewSize)
            let expected = try #require(entry.defaultView)
            #expect(abs(view.yaw - expected.yaw) <= 1e-4)
            #expect(abs(view.pitch - expected.pitch) <= 1e-4)
            #expect(abs(view.fov - expected.fov) <= 1e-4)
        }

        let pixels = decoded.image
        #expect(pixels.width == entry.width)
        #expect(pixels.height == entry.height)
        #expect(pixels.bytesPerRow == entry.width * PixelBuffer.bytesPerPixel)
        #expect(pixels.bytes.count == pixels.bytesPerRow * pixels.height)
        if entry.markers { expectMarkers(pixels) }
    }

    /// "2026-11-29T10:30:00" as the decoder reports it: wall-clock components, no time zone.
    static func components(_ iso: String) -> DateComponents? {
        let n = iso.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
        guard n.count == 6 else { return nil }
        return DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4], second: n[5])
    }

    /// detection.md §5: the sideways-stored photo is decoded upright, pixel for pixel like the upright one.
    @Test func appliesEXIFOrientation() async throws {
        let upright = try await ImageIODecoder().decode(Self.panoramas.appending(path: "flat-1600x1200.png")).image
        let turned = try await ImageIODecoder().decode(Self.panoramas.appending(path: "flat-orientation6-1600x1200.jpg")).image
        #expect(turned.width == 1600 && turned.height == 1200)
        for (x, y) in [(20, 20), (1580, 20), (20, 1180), (1580, 1180), (800, 600)] {
            let a = upright.rgba(x: x, y: y), b = turned.rgba(x: x, y: y)
            #expect(abs(Int(a.r) - Int(b.r)) <= 20 && abs(Int(a.g) - Int(b.g)) <= 20 && abs(Int(a.b) - Int(b.b)) <= 20,
                    "(\(x), \(y)): \(a) vs \(b)")
        }
    }

    /// The heading fixture's default view faces the green marker (shared/fixtures/README.md).
    @Test func headingFixtureOpensFacingYaw90() async throws {
        let decoded = try await ImageIODecoder().decode(Self.panoramas.appending(path: "gpano-heading-2048x1024.jpg"))
        #expect(decoded.photo.info.gpano?.poseHeadingDegrees == 30)
        #expect(decoded.photo.info.gpano?.initialViewHeadingDegrees == 120)
        #expect(Camera.defaultView(for: Panorama(photo: decoded.photo, projection: .full), viewSize: nil) == (try Viewpoint(yaw: 90, pitch: 0, fov: 75)))
    }

    @Test func decodesHEIC() async throws {
        let url = try TempImages.write(width: 256, height: 128, type: .heic)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try await ImageIODecoder().decode(url)
        #expect(decoded.photo.info.pixelWidth == 256)
        #expect(decoded.photo.info.gpano == nil)
        // TempImages fills with red; HEIC is lossy, so allow some drift.
        #expect(isClose(decoded.image.rgba(x: 128, y: 64), to: (0.9, 0.1, 0.1)))
    }

    // MARK: Previews and size limits (projection.md §8)

    @Test func noPreviewUpToThePreviewWidth() async throws {
        let decoded = try await ImageIODecoder().decodePreview(Self.panoramas.appending(path: "grid-2048x1024.png"))
        #expect(decoded == nil)
    }

    @Test func previewIsAtMost4096WideWithTheFullPhotosInfo() async throws {
        let url = Self.panoramas.appending(path: "grid-8192x4096.png")
        let preview = try #require(try await ImageIODecoder().decodePreview(url))
        let full = try await ImageIODecoder().decode(url)
        #expect(preview.image.width == 4096)
        #expect(preview.image.height == 2048)
        #expect(preview.photo == full.photo)
        #expect(preview.photo.info.pixelWidth == 8192)
        expectMarkers(preview.image)
    }

    /// PRODUCT.md C-5: 16384 × 8192 opens, with a preview first. Generated at test time (D3).
    @Test func opensA16384x8192Photo() async throws {
        let url = try TempImages.write(width: 16384, height: 8192, type: .png, grey: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let preview = try #require(try await ImageIODecoder().decodePreview(url))
        #expect(preview.image.width == 4096 && preview.image.height == 2048)
        let full = try await ImageIODecoder().decode(url)
        #expect(full.image.width == 16384 && full.image.height == 8192)
        #expect(full.photo.info.pixelWidth == 16384)
    }

    /// D3's largest photo: accepted from its header, and previewed. Its full decode is 2 GB of RGBA
    /// and needs T6's tiles to show, so it is checked there.
    @Test func previewsA32768x16384Photo() async throws {
        try await LargeImages.oneAtATime {
            let url = try TempImages.write(width: 32768, height: 16384, type: .png, grey: true)
            defer { try? FileManager.default.removeItem(at: url) }
            let preview = try #require(try await ImageIODecoder().decodePreview(url))
            #expect(preview.image.width == 4096 && preview.image.height == 2048)
            #expect(preview.photo.info.pixelWidth == 32768 && preview.photo.info.pixelHeight == 16384)
        }
    }

    @Test(arguments: [
        (32769, 1, UTType.png), (1, 32769, .png), (32769, 1, .jpeg),
        (23171, 23171, .jpeg), (32768, 16385, .jpeg), (40000, 20000, .png), (65535, 65535, .jpeg),
    ])
    func rejectsTooLargeFromTheHeader(_ width: Int, _ height: Int, _ type: UTType) async throws {
        // Only the header declares the size: the check must not need the pixels.
        let url = type == .png
            ? try TempImages.pngHeaderOnly(width: width, height: height)
            : try TempImages.jpegDeclaring(width: width, height: height)
        let size = (width, height)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoDecodeError.tooLarge(width: size.0, height: size.1)) {
            try await ImageIODecoder().decode(url)
        }
        await #expect(throws: PhotoDecodeError.tooLarge(width: size.0, height: size.1)) {
            try await ImageIODecoder().decodePreview(url)
        }
    }

    @Test func acceptsTheMaximumSide() async throws {
        let url = try TempImages.write(width: ImageIODecoder.maxSide, height: 1, type: .png)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try await ImageIODecoder().decode(url)
        #expect(decoded.photo.info.pixelWidth == ImageIODecoder.maxSide)
    }

    // MARK: Failures (US-12)

    @Test func rejectsUnsupportedFormats() async throws {
        let url = try TempImages.write(width: 8, height: 4, type: .tiff)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoDecodeError.unsupportedFormat) {
            try await ImageIODecoder().decode(url)
        }
    }

    @Test func rejectsAMissingFile() async {
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-missing-\(UUID()).jpg")
        await #expect(throws: PhotoDecodeError.missing) {
            try await ImageIODecoder().decode(url)
        }
    }

    @Test func rejectsAFileThatIsNotAnImage() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-garbage-\(UUID()).jpg")
        try Data("not an image".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoDecodeError.unsupportedFormat) {
            try await ImageIODecoder().decode(url)
        }
    }

    @Test func rejectsAnEmptyFileAsDamaged() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-empty-\(UUID()).jpg")
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoDecodeError.damaged) {
            try await ImageIODecoder().decode(url)
        }
    }

    @Test(arguments: ["grid-2048x1024.png", "gpano-heading-2048x1024.jpg"])
    func rejectsATruncatedFileAsDamaged(_ name: String) async throws {
        let data = try Data(contentsOf: Self.panoramas.appending(path: name))
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-truncated-\(UUID())-\(name)")
        try data.prefix(data.count / 2).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoDecodeError.damaged) {
            try await ImageIODecoder().decode(url)
        }
    }

    /// DJI drones append a second JPEG and more data after the photo's EOI; the photo still opens.
    @Test func opensAJPEGWithDataAfterItsEnd() async throws {
        let jpeg = try Data(contentsOf: Self.panoramas.appending(path: "gpano-heading-2048x1024.jpg"))
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-trailer-\(UUID()).jpg")
        try (jpeg + jpeg + Data([0x00, 0x9C, 0x40, 0x9B, 0x80, 0x9C])).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try await ImageIODecoder().decode(url)
        #expect(decoded.photo.info.pixelWidth == 2048)
    }

    /// A cut-short photo stays damaged even when a whole JPEG follows it.
    @Test func rejectsATruncatedJPEGFollowedByAnotherAsDamaged() async throws {
        let jpeg = try Data(contentsOf: Self.panoramas.appending(path: "gpano-heading-2048x1024.jpg"))
        #expect(!FileIntegrity.isIntactJPEG(jpeg.prefix(jpeg.count / 2) + jpeg))
        #expect(FileIntegrity.isIntactJPEG(jpeg + Data(repeating: 0, count: 64)))
    }

    @Test func rejectsCorruptPNGDataAsDamaged() async throws {
        var data = try Data(contentsOf: Self.panoramas.appending(path: "grid-2048x1024.png"))
        // Overwrite the middle of the compressed pixels; the header stays valid.
        let middle = data.count / 2
        data.replaceSubrange(middle..<(middle + 4096), with: Data(repeating: 0xA5, count: 4096))
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-corrupt-\(UUID()).png")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoDecodeError.damaged) {
            try await ImageIODecoder().decode(url)
        }
    }

    /// The format comes from the bytes, not the name: a PNG called .jpg still opens.
    @Test func opensAPhotoWithTheWrongExtension() async throws {
        let png = try Data(contentsOf: Self.panoramas.appending(path: "grid-2048x1024.png"))
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-renamed-\(UUID()).jpg")
        try png.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try await ImageIODecoder().decode(url)
        #expect(decoded.photo.info.pixelWidth == 2048)
        expectMarkers(decoded.image)
    }

    @Test func rejectsAnUnreadableFile() async throws {
        let url = try TempImages.write(width: 8, height: 4, type: .png)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            try? FileManager.default.removeItem(at: url)
        }
        await #expect(throws: PhotoDecodeError.noPermission) {
            try await ImageIODecoder().decode(url)
        }
    }

    @Test func rejectsAFolder() async {
        await #expect(throws: PhotoDecodeError.unsupportedFormat) {
            try await ImageIODecoder().decode(FileManager.default.temporaryDirectory)
        }
    }

    // MARK: Metadata

    @Test func readsGPanoUnderAnyPrefix() throws {
        let metadata = CGImageMetadataCreateMutable()
        #expect(CGImageMetadataRegisterNamespaceForPrefix(
            metadata, ImageIODecoder.gpanoNamespace as CFString, "pano" as CFString, nil))
        #expect(CGImageMetadataSetValueWithPath(metadata, nil, "pano:InitialViewHeadingDegrees" as CFString, "45.5" as CFString))
        #expect(CGImageMetadataSetValueWithPath(metadata, nil, "pano:ProjectionType" as CFString, "equirectangular" as CFString))
        #expect(CGImageMetadataSetValueWithPath(metadata, nil, "pano:CroppedAreaLeftPixels" as CFString, "400.5" as CFString))
        #expect(ImageIODecoder.readGPano(metadata) == GPano(
            projectionType: "equirectangular", initialViewHeadingDegrees: 45.5, croppedAreaLeftPixels: 400.5))
    }

    @Test func noGPanoFieldsIsNil() {
        #expect(ImageIODecoder.readGPano(CGImageMetadataCreateMutable()) == nil)
    }

    @Test func parsesCaptureDates() {
        #expect(ImageIODecoder.captureDate("2026:11:29 10:30:00", offset: nil)
                == DateComponents(year: 2026, month: 11, day: 29, hour: 10, minute: 30, second: 0))
        let zoned = ImageIODecoder.captureDate("2026:11:29 10:30:00", offset: "-05:30")
        #expect(zoned?.timeZone == TimeZone(secondsFromGMT: -(5 * 3600 + 30 * 60)))
        #expect(ImageIODecoder.captureDate("0000:00:00 00:00:00", offset: nil) == nil)
        #expect(ImageIODecoder.captureDate("    :  :     :  :  ", offset: nil) == nil)
        #expect(ImageIODecoder.captureDate("2026:11:29", offset: nil) == nil)
        #expect(ImageIODecoder.captureDate("2026:11:29 10:30:00", offset: "Z")?.timeZone == nil)
    }

    /// Samples each marker away from grid lines and labels: equator markers at φ +5°, pole caps at
    /// λ +5°, φ ±85°. Checks orientation (top is the zenith, centre is yaw 0) and the RGBA byte order.
    private func expectMarkers(_ pixels: PixelBuffer, sourceLocation: SourceLocation = #_sourceLocation) {
        let samples: [(name: String, longitude: Double, latitude: Double, rgb: (Double, Double, Double))] = [
            ("red, yaw 0", 5, 5, (0.90, 0.10, 0.10)),
            ("green, yaw 90", 95, 5, (0.10, 0.75, 0.20)),
            ("yellow, yaw 270", -85, 5, (0.95, 0.80, 0.10)),
            ("blue, seam left edge", -175, 5, (0.15, 0.35, 0.95)),
            ("blue, seam right edge", 175, 5, (0.15, 0.35, 0.95)),
            ("magenta zenith", 5, 85, (0.85, 0.15, 0.85)),
            ("cyan nadir", 5, -85, (0.10, 0.80, 0.85)),
        ]
        for s in samples {
            let x = Int((0.5 + s.longitude / 360) * Double(pixels.width))
            let y = Int((0.5 - s.latitude / 180) * Double(pixels.height))
            let actual = pixels.rgba(x: x, y: y)
            #expect(isClose(actual, to: s.rgb), "\(s.name) at (\(x), \(y)) is \(actual)", sourceLocation: sourceLocation)
        }
    }
}

extension PixelBuffer {
    func rgba(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let i = y * bytesPerRow + x * Self.bytesPerPixel
        return (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3])
    }
}

/// Within ±20/255 per channel (JPEG and HEIC are lossy) and opaque.
private func isClose(_ p: (r: UInt8, g: UInt8, b: UInt8, a: UInt8), to rgb: (Double, Double, Double)) -> Bool {
    let tolerance = 20.0
    return abs(Double(p.r) - rgb.0 * 255) <= tolerance
        && abs(Double(p.g) - rgb.1 * 255) <= tolerance
        && abs(Double(p.b) - rgb.2 * 255) <= tolerance
        && p.a == 255
}

/// Writes small synthetic images to the temp folder (CLAUDE.md: fixtures are generated, never photos).
enum TempImages {
    /// A solid fill. `grey` uses one byte per pixel, so the 32768 × 16384 image needs 512 MB, not 2 GB.
    static func write(width: Int, height: Int, type: UTType, grey: Bool = false) throws -> URL {
        let context = try #require(grey
            ? CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.linearGray)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)
            : CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
        if grey { context.setFillColor(gray: 0.5, alpha: 1) }
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let ext = type.preferredFilenameExtension ?? "img"
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-\(UUID()).\(ext)")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return url
    }

    /// A PNG with a declared size but no pixel data to speak of.
    static func pngHeaderOnly(width: Int, height: Int) throws -> URL {
        var data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        func be32(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8((v >> $0) & 0xFF) } }
        func chunk(_ type: String, _ body: [UInt8]) {
            let typed = Array(type.utf8) + body
            data.append(contentsOf: be32(body.count) + typed + be32(Int(crc32(typed))))
        }
        // 8-bit RGB, deflate, no filter, no interlace.
        chunk("IHDR", be32(width) + be32(height) + [8, 2, 0, 0, 0])
        // An empty zlib stream: ImageIO reports the size only once it sees image data.
        chunk("IDAT", [0x78, 0x9C, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01])
        chunk("IEND", [])
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-header-\(UUID()).png")
        try data.write(to: url)
        return url
    }

    /// A small real JPEG whose SOF claims `width` × `height` (each ≤ 65535).
    static func jpegDeclaring(width: Int, height: Int) throws -> URL {
        let small = try write(width: 64, height: 32, type: .jpeg)
        defer { try? FileManager.default.removeItem(at: small) }
        var d = [UInt8](try Data(contentsOf: small))
        var i = 2
        while i + 8 < d.count {
            if d[i] == 0xFF, d[i + 1] == 0xC0 || d[i + 1] == 0xC2 {
                d[i + 5] = UInt8(height >> 8); d[i + 6] = UInt8(height & 0xFF)
                d[i + 7] = UInt8(width >> 8); d[i + 8] = UInt8(width & 0xFF)
                break
            }
            i += 2 + (Int(d[i + 2]) << 8 | Int(d[i + 3]))
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-declared-\(UUID()).jpg")
        try Data(d).write(to: url)
        return url
    }

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
        return ~crc
    }
}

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
                let poseHeadingDegrees: Double?
                let initialViewHeadingDegrees: Double?
            }
            struct ViewValue: Decodable, Sendable {
                let yaw, pitch, fov: Double
            }
            let file: String
            let width: Int
            let height: Int
            let gpano: GPanoFields?
            let defaultView: ViewValue?
            let shownAs: String
            let markers: Bool
            var description: String { file }
        }
        let files: [Entry]
    }

    static let manifest = try? JSONDecoder().decode(
        Manifest.self, from: Data(contentsOf: panoramas.appending(path: "manifest.json")))

    @Test func manifestLoads() throws {
        let manifest = try #require(Self.manifest)
        #expect(manifest.files.count >= 3)
    }

    /// Full grid panoramas. Partial, stretched and flat fixtures (manifest schema 2) are covered by
    /// phase-02 T5, once the decoder reports crop, orientation and EXIF.
    static let gridPanoramas = manifest?.files.filter { $0.shownAs == "panorama" && $0.markers } ?? []

    @Test(arguments: gridPanoramas)
    func decodesFixture(_ entry: Manifest.Entry) async throws {
        let decoded = try await ImageIODecoder().decode(Self.panoramas.appending(path: entry.file))
        let info = decoded.photo.info

        #expect(info.fileName == entry.file)
        #expect(info.pixelWidth == entry.width)
        #expect(info.pixelHeight == entry.height)
        #expect(info.gpano?.poseHeadingDegrees == entry.gpano?.poseHeadingDegrees)
        #expect(info.gpano?.initialViewHeadingDegrees == entry.gpano?.initialViewHeadingDegrees)

        let view = Camera.defaultView(for: Panorama(photo: decoded.photo, projection: .full), viewSize: nil)
        let expected = try #require(entry.defaultView)
        #expect(abs(view.yaw - expected.yaw) <= 1e-4)
        #expect(abs(view.pitch - expected.pitch) <= 1e-4)
        #expect(abs(view.fov - expected.fov) <= 1e-4)

        let pixels = decoded.image
        #expect(pixels.width == entry.width)
        #expect(pixels.height == entry.height)
        #expect(pixels.bytesPerRow == entry.width * PixelBuffer.bytesPerPixel)
        #expect(pixels.bytes.count == pixels.bytesPerRow * pixels.height)
        expectMarkers(pixels)
    }

    /// The heading fixture's default view faces the green marker (shared/fixtures/README.md).
    @Test func headingFixtureOpensFacingYaw90() async throws {
        let decoded = try await ImageIODecoder().decode(Self.panoramas.appending(path: "gpano-heading-2048x1024.jpg"))
        #expect(decoded.photo.info.gpano == GPano(poseHeadingDegrees: 30, initialViewHeadingDegrees: 120))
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

    @Test func rejectsImagesWiderThanASingleTexture() async throws {
        // 16385 × 1 keeps the file tiny; only the width matters.
        let url = try TempImages.write(width: ImageIODecoder.maxDimension + 1, height: 1, type: .png)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoDecodeError.tooLarge(width: 16385, height: 1)) {
            try await ImageIODecoder().decode(url)
        }
    }

    @Test func acceptsTheMaximumWidth() async throws {
        let url = try TempImages.write(width: ImageIODecoder.maxDimension, height: 1, type: .png)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try await ImageIODecoder().decode(url)
        #expect(decoded.photo.info.pixelWidth == ImageIODecoder.maxDimension)
    }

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
        await #expect(throws: PhotoDecodeError.damaged) {
            try await ImageIODecoder().decode(url)
        }
    }

    @Test func readsGPanoUnderAnyPrefix() throws {
        let metadata = CGImageMetadataCreateMutable()
        #expect(CGImageMetadataRegisterNamespaceForPrefix(
            metadata, ImageIODecoder.gpanoNamespace as CFString, "pano" as CFString, nil))
        #expect(CGImageMetadataSetValueWithPath(metadata, nil, "pano:InitialViewHeadingDegrees" as CFString, "45.5" as CFString))
        #expect(ImageIODecoder.readGPano(metadata) == GPano(initialViewHeadingDegrees: 45.5))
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
    static func write(width: Int, height: Int, type: UTType) throws -> URL {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let ext = type.preferredFilenameExtension ?? "img"
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-\(UUID()).\(ext)")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return url
    }
}

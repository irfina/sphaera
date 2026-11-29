import CoreGraphics
import Foundation
import ImageIO
import MetalKit
import Testing
import UniformTypeIdentifiers
import ViewerCore
@testable import Sphaera

/// The Metal renderer against shared/spec/projection.md and shared/fixtures (phase-01 T6).
///
/// To record the golden renders after an intended change, run the app tests with
/// `TEST_RUNNER_SPHAERA_RECORD_GOLDEN=1`, review the PNGs by eye, then commit them.
@MainActor
@Suite struct MetalPanoramaRendererTests {
    nonisolated static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // ViewerTests
        .deletingLastPathComponent()  // macos
        .deletingLastPathComponent()  // apps
        .deletingLastPathComponent()  // repo root
        .appending(path: "shared/fixtures")

    // MARK: Projection math on the GPU (projection.json)

    struct ProjectionFile: Decodable {
        struct Tolerance: Decodable { let degrees: Double; let uv: Double }
        struct Case: Decodable, Sendable, CustomStringConvertible {
            struct ViewValue: Decodable, Sendable { let yaw, pitch, fov: Double }
            struct Size: Decodable, Sendable { let width, height: Double }
            struct Point: Decodable, Sendable { let x, y: Double }
            let name: String
            let view: ViewValue
            let viewSize: Size
            let ndc: Point
            let longitude: Double?
            let latitude, u, v: Double
            var description: String { name }
        }
        let tolerance: Tolerance
        let cases: [Case]
    }

    nonisolated static let projection = try? JSONDecoder().decode(
        ProjectionFile.self, from: Data(contentsOf: fixtures.appending(path: "core-cases/projection.json")))

    @Test func projectionFixtureLoads() throws {
        #expect(try #require(Self.projection).cases.count >= 9)
    }

    @Test(arguments: projection?.cases ?? [])
    func shaderProjectionMatchesSpec(_ c: ProjectionFile.Case) throws {
        let tolerance = try #require(Self.projection).tolerance
        let renderer = try MetalPanoramaRenderer()
        let view = try Viewpoint(yaw: c.view.yaw, pitch: c.view.pitch, fov: c.view.fov)
        let result = try renderer.project(
            [SIMD2(Float(c.ndc.x), Float(c.ndc.y))], viewpoint: view,
            width: c.viewSize.width, height: c.viewSize.height)[0].projected
        let (longitude, latitude, u, v) = (Double(result.x), Double(result.y), Double(result.z), Double(result.w))

        if let expected = c.longitude {
            // λ = +180° and −180° are the same meridian.
            let diff = abs(remainder(longitude - expected, 360))
            #expect(diff <= tolerance.degrees, "λ \(longitude), expected \(expected)")
        }
        #expect(abs(latitude - c.latitude) <= tolerance.degrees, "φ \(latitude), expected \(c.latitude)")
        // u is compared modulo 1 (projection.md §7 notes). The undefined-λ case still has u 0.5
        // in the fixture, but only φ and v are normative there.
        if c.longitude != nil {
            #expect(abs(remainder(u - c.u, 1)) <= tolerance.uv, "u \(u), expected \(c.u)")
        }
        #expect(abs(v - c.v) <= tolerance.uv, "v \(v), expected \(c.v)")
    }

    // MARK: Seam (US-02 "Yaw wraps around")

    /// A synthetic panorama, green for |λ| > 90° and black elsewhere, viewed across the seam:
    /// every pixel must be green. Without the explicit-gradient fix the seam column samples the
    /// 1×1 mip level and comes out dark. Checked magnified and minified.
    ///
    /// GPUs take derivatives within 2×2 pixel quads. At exactly yaw 180 on an even-width view the
    /// seam falls between two quads and no derivative crosses it, so the yaw is also shifted by
    /// fractions of a pixel to put the seam inside a quad.
    @Test(arguments: [(fov: 30.0, width: 640, height: 360), (fov: 110.0, width: 160, height: 90)],
          [0.0, 0.5, 1.0, 1.5])
    func seamLeavesNoLine(_ setup: (fov: Double, width: Int, height: Int), pixelShift: Double) throws {
        let renderer = try MetalPanoramaRenderer()
        try renderer.show(.panorama(try Self.syntheticPanorama()), image: Self.seamImage(width: 2048, height: 1024))
        let yaw = 180 + pixelShift * setup.fov / Double(setup.width)
        let image = try renderer.renderImage(
            try Viewpoint(yaw: yaw, pitch: 0, fov: setup.fov), width: setup.width, height: setup.height)

        var bad: [(Int, Int)] = []
        for y in 0..<image.height {
            for x in 0..<image.width {
                let p = image.rgba(x: x, y: y)
                if !(p.r <= 2 && p.g >= 250 && p.b <= 2 && p.a == 255) { bad.append((x, y)) }
            }
        }
        #expect(bad.isEmpty, "\(bad.count) non-green pixels, first at \(bad.first.map { "\($0)" } ?? "-")")
    }

    static func seamImage(width: Int, height: Int) -> PixelBuffer {
        let bytesPerRow = width * PixelBuffer.bytesPerPixel
        var bytes = Data(count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self)
            for y in 0..<height {
                for x in 0..<width where x < width / 4 || x >= width * 3 / 4 {
                    let i = y * bytesPerRow + x * 4
                    p[i + 1] = 255
                }
                for x in 0..<width { p[y * bytesPerRow + x * 4 + 3] = 255 }
            }
        }
        return PixelBuffer(width: width, height: height, bytesPerRow: bytesPerRow, bytes: bytes)
    }

    static func syntheticPanorama() throws -> Panorama {
        let info = try PhotoInfo(fileName: "synthetic", pixelWidth: 2048, pixelHeight: 1024)
        return Panorama(photo: Photo(url: URL(filePath: "/synthetic"), info: info), projection: .full)
    }

    // MARK: Orientation (the fixture's colour markers, shared/fixtures/README.md)

    @Test(arguments: [
        (yaw: 0.0, pitch: 0.0, colour: "red"),
        (yaw: 90.0, pitch: 0.0, colour: "green"),
        (yaw: 180.0, pitch: 0.0, colour: "blue"),
        (yaw: 270.0, pitch: 0.0, colour: "yellow"),
        (yaw: 0.0, pitch: 90.0, colour: "magenta"),
        (yaw: 0.0, pitch: -90.0, colour: "cyan"),
    ])
    func centreShowsTheMarkerAtTheView(_ c: (yaw: Double, pitch: Double, colour: String)) throws {
        let renderer = try MetalPanoramaRenderer()
        let decoded = try Self.decodedFixture("grid-2048x1024.png")
        try renderer.show(.panorama(Panorama(photo: decoded.photo, projection: .full)), image: decoded.image)
        let image = try renderer.renderImage(try Viewpoint(yaw: c.yaw, pitch: c.pitch, fov: 75), width: 400, height: 300)

        // Off the exact centre, which sits on the equator line (or the pole), by about 3°.
        let p = image.rgba(x: 208, y: 160)
        let expected: [String: (Double, Double, Double)] = [
            "red": (0.90, 0.10, 0.10), "green": (0.10, 0.75, 0.20), "blue": (0.15, 0.35, 0.95),
            "yellow": (0.95, 0.80, 0.10), "magenta": (0.85, 0.15, 0.85), "cyan": (0.10, 0.80, 0.85),
        ]
        let rgb = try #require(expected[c.colour])
        // At a pole every meridian line converges, and mip filtering blends them into the cap
        // colour (projection.md §5: pole pinching is inherent), so the poles get more slack.
        let tolerance = c.pitch == 0 ? 12.0 : 40.0
        let close = abs(Double(p.r) - rgb.0 * 255) <= tolerance && abs(Double(p.g) - rgb.1 * 255) <= tolerance
            && abs(Double(p.b) - rgb.2 * 255) <= tolerance
        #expect(close, "expected \(c.colour), got \(p)")
    }

    /// Turning right moves the scene left: at yaw 0, the green (yaw 90) side is to the right.
    @Test func rightOfScreenIsRightOfImage() throws {
        let renderer = try MetalPanoramaRenderer()
        let decoded = try Self.decodedFixture("grid-2048x1024.png")
        try renderer.show(.panorama(Panorama(photo: decoded.photo, projection: .full)), image: decoded.image)
        // fov 110 shows λ −55…55, so look at λ ≈ ±50 near the edges, just below the equator.
        let image = try renderer.renderImage(try Viewpoint(yaw: 40, pitch: 0, fov: 110), width: 400, height: 200)
        let right = image.rgba(x: 395, y: 104)  // λ ≈ 94°: green marker
        #expect(right.g > 150 && right.r < 80, "right edge is \(right)")
    }

    // MARK: Golden renders (shared/fixtures/golden)

    struct GoldenFile: Decodable {
        struct Size: Decodable { let width, height: Int }
        struct Tolerance: Decodable { let channel: Int; let maxFailingFraction: Double }
        struct Case: Decodable, Sendable, CustomStringConvertible {
            struct ViewValue: Decodable, Sendable { let yaw, pitch, fov: Double }
            let name, file, panorama: String
            let maxTextureSize: Int?
            let view: ViewValue
            var description: String { name }
        }
        let size: Size
        let tolerance: Tolerance
        let cases: [Case]
    }

    nonisolated static let golden = try? JSONDecoder().decode(
        GoldenFile.self, from: Data(contentsOf: fixtures.appending(path: "golden/manifest.json")))

    static var recording: Bool { ProcessInfo.processInfo.environment["SPHAERA_RECORD_GOLDEN"] == "1" }

    @Test func goldenManifestLoads() throws {
        #expect(try #require(Self.golden).cases.count >= 12)
    }

    @Test(arguments: golden?.cases ?? [])
    func matchesGoldenRender(_ c: GoldenFile.Case) throws {
        let manifest = try #require(Self.golden)
        let renderer = try MetalPanoramaRenderer(maxTextureSize: c.maxTextureSize)
        let decoded = try Self.decodedFixture(c.panorama)
        try renderer.show(Self.detected(decoded.photo), image: decoded.image)
        if c.maxTextureSize != nil { #expect(renderer.textureCount > 1) }
        let view = try Viewpoint(yaw: c.view.yaw, pitch: c.view.pitch, fov: c.view.fov)
        let actual = try renderer.renderImage(view, width: manifest.size.width, height: manifest.size.height)
        let url = Self.fixtures.appending(path: "golden/\(c.file)")

        if Self.recording {
            try Self.writePNG(actual, to: url)
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            Issue.record("Missing \(c.file). Record with TEST_RUNNER_SPHAERA_RECORD_GOLDEN=1, review, commit.")
            return
        }
        let expected = try ImageIODecoder.decodeSynchronously(url).image
        try #require(expected.width == actual.width && expected.height == actual.height)

        var failing = 0
        var worst = 0
        for i in stride(from: 0, to: actual.bytes.count, by: 4) {
            var pixelWorst = 0
            for k in 0..<3 {
                pixelWorst = max(pixelWorst, abs(Int(actual.bytes[i + k]) - Int(expected.bytes[i + k])))
            }
            worst = max(worst, pixelWorst)
            if pixelWorst > manifest.tolerance.channel { failing += 1 }
        }
        let fraction = Double(failing) / Double(actual.width * actual.height)
        #expect(fraction <= manifest.tolerance.maxFailingFraction,
                "\(failing) pixels differ by more than \(manifest.tolerance.channel) (worst \(worst))")
        if fraction > manifest.tolerance.maxFailingFraction {
            let diffURL = FileManager.default.temporaryDirectory.appending(path: "sphaera-actual-\(c.file)")
            try? Self.writePNG(actual, to: diffURL)
            Issue.record("Actual render written to \(diffURL.path)")
        }
    }

    // MARK: On-demand drawing

    @Test func redrawsOnlyWhenSomethingChanges() throws {
        let renderer = try MetalPanoramaRenderer()
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 64, height: 32))
        renderer.attach(to: view)
        #expect(view.isPaused)
        #expect(view.enableSetNeedsDisplay)

        let start = renderer.redrawRequests
        let a = try Viewpoint(yaw: 10, pitch: 0, fov: 75)
        renderer.draw(a)
        renderer.draw(a)
        #expect(renderer.redrawRequests == start + 1)
        renderer.draw(try Viewpoint(yaw: 11, pitch: 0, fov: 75))
        #expect(renderer.redrawRequests == start + 2)
        try renderer.show(.panorama(try Self.syntheticPanorama()), image: Self.seamImage(width: 64, height: 32))
        #expect(renderer.redrawRequests == start + 3)
    }

    @Test func drawsBlackBeforeAPanoramaIsShown() throws {
        let renderer = try MetalPanoramaRenderer()
        let image = try renderer.renderImage(try Viewpoint(yaw: 0, pitch: 0, fov: 75), width: 8, height: 8)
        #expect(image.rgba(x: 4, y: 4) == (0, 0, 0, 255))
    }

    // MARK: Helpers

    /// What the window shows for `photo`: detection.md, as the core decides it.
    static func detected(_ photo: Photo) -> Viewer.Content {
        switch PanoramaDetector.detect(photo) {
        case let .panorama(panorama): .panorama(panorama)
        case let .flat(flat): .flat(flat)
        }
    }

    static func decodedFixture(_ name: String) throws -> DecodedPhoto<PixelBuffer> {
        try ImageIODecoder.decodeSynchronously(fixtures.appending(path: "panoramas/\(name)"))
    }

    static func writePNG(_ image: PixelBuffer, to url: URL) throws {
        let provider = try #require(CGDataProvider(data: image.bytes as CFData))
        let cgImage = try #require(CGImage(
            width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: image.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cgImage, nil)
        try #require(CGImageDestinationFinalize(destination))
    }
}

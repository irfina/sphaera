import Foundation
import Metal
import Testing
import ViewerCore
@testable import Sphaera

/// Phase-02 T6: partial panoramas, flat photos, tiles, the preview swap, export and upload
/// failure, against shared/spec/projection.md §6–§10.
@MainActor
@Suite struct RendererContentTests {
    typealias Fixtures = MetalPanoramaRendererTests

    // MARK: §6 partial mapping on the GPU (projection.json partialCases)

    struct PartialCase: Decodable, Sendable, CustomStringConvertible {
        struct Crop: Decodable, Sendable { let lonMin, lonSpan, latMax, latSpan: Double }
        struct ViewValue: Decodable, Sendable { let yaw, pitch, fov: Double }
        struct Size: Decodable, Sendable { let width, height: Double }
        struct Point: Decodable, Sendable { let x, y: Double }
        let name: String
        let crop: Crop
        let view: ViewValue
        let viewSize: Size
        let ndc: Point
        let longitude, latitude: Double
        let inside: Bool
        let u, v: Double?
        var description: String { name }
    }

    struct PartialFile: Decodable {
        struct Tolerance: Decodable { let degrees: Double; let uv: Double }
        let tolerance: Tolerance
        let partialCases: [PartialCase]
    }

    nonisolated static let partial = try? JSONDecoder().decode(
        PartialFile.self,
        from: Data(contentsOf: Fixtures.fixtures.appending(path: "core-cases/projection.json")))

    @Test func partialCasesLoad() throws {
        #expect(try #require(Self.partial).partialCases.count == 10)
    }

    @Test(arguments: partial?.partialCases ?? [])
    func shaderCropMappingMatchesSpec(_ c: PartialCase) throws {
        let tolerance = try #require(Self.partial).tolerance
        let renderer = try MetalPanoramaRenderer()
        let crop = try CropArea(lonMin: c.crop.lonMin, lonSpan: c.crop.lonSpan,
                                latMax: c.crop.latMax, latSpan: c.crop.latSpan)
        let result = try renderer.project(
            [SIMD2(Float(c.ndc.x), Float(c.ndc.y))], viewpoint: try Viewpoint(yaw: c.view.yaw, pitch: c.view.pitch, fov: c.view.fov),
            width: c.viewSize.width, height: c.viewSize.height, crop: crop)[0]
        let longitude = Double(result.projected.x), latitude = Double(result.projected.y)
        #expect(abs(remainder(longitude - c.longitude, 360)) <= tolerance.degrees, "λ \(longitude)")
        #expect(abs(latitude - c.latitude) <= tolerance.degrees, "φ \(latitude)")
        #expect((result.cropped.z == 1) == c.inside)
        if let u = c.u, let v = c.v {
            // u is compared modulo 1 where the crop wraps (projection.md §7 notes).
            #expect(abs(remainder(Double(result.cropped.x) - u, 1)) <= tolerance.uv, "u \(result.cropped.x)")
            #expect(abs(Double(result.cropped.y) - v) <= tolerance.uv, "v \(result.cropped.y)")
        }
    }

    @Test func uniformsMatchTheShaderLayout() {
        #expect(MemoryLayout<PanoramaUniforms>.stride == 96)
        #expect(MemoryLayout<PanoramaUniforms>.offset(of: \.crop) == 32)
        #expect(MemoryLayout<PanoramaUniforms>.offset(of: \.mode) == 64)
        #expect(MemoryLayout<PanoramaUniforms>.offset(of: \.tileOverlap) == 84)
    }

    // MARK: §6, §10 background

    @Test func outsideTheCropIsTheBackgroundColour() throws {
        let renderer = try MetalPanoramaRenderer()
        let decoded = try Fixtures.decodedFixture("partial-2400x1000.jpg")
        let content = Fixtures.detected(decoded.photo)
        #expect(content.panorama?.projection.crop != nil)
        try renderer.show(content, image: decoded.image)
        // Facing the uncovered gap (λ 100°…220°): all background.
        let gap = try renderer.renderImage(try Viewpoint(yaw: 160, pitch: 0, fov: 30), width: 64, height: 36)
        for (x, y) in [(0, 0), (32, 18), (63, 35)] {
            #expect(gap.rgba(x: x, y: y) == (31, 31, 31, 255), "(\(x), \(y)) is \(gap.rgba(x: x, y: y))")
        }
        // The centre of the crop is the photo.
        let centre = try renderer.renderImage(try Viewpoint(yaw: 340, pitch: 0, fov: 75), width: 64, height: 36)
        #expect(centre.rgba(x: 33, y: 17) != (31, 31, 31, 255))
    }

    // MARK: §9 flat photos

    /// A 4:3 photo in a 16:9 view: fitted to the height, letterboxed left and right, whatever the view.
    @Test(arguments: [(640, 360), (64, 36)])
    func flatPhotoIsFittedAndLetterboxed(_ size: (width: Int, height: Int)) throws {
        let renderer = try MetalPanoramaRenderer()
        let decoded = try Fixtures.decodedFixture("flat-1600x1200.png")
        let content = Fixtures.detected(decoded.photo)
        guard case .flat = content else { Issue.record("not flat"); return }
        try renderer.show(content, image: decoded.image)

        let a = try renderer.renderImage(nil, width: size.width, height: size.height)
        let b = try renderer.renderImage(try Viewpoint(yaw: 123, pitch: 40, fov: 30), width: size.width, height: size.height)
        #expect(a.bytes == b.bytes, "a flat photo ignores the view")

        // Photo width = h · 4/3; the bars are (w − h·4/3) / 2 wide.
        let bar = (size.width - size.height * 4 / 3) / 2
        let mid = size.height / 2
        #expect(a.rgba(x: 0, y: mid) == (31, 31, 31, 255))
        #expect(a.rgba(x: bar - 2, y: mid) == (31, 31, 31, 255))
        #expect(a.rgba(x: size.width - 1, y: mid) == (31, 31, 31, 255))
        #expect(a.rgba(x: bar + 2, y: mid) != (31, 31, 31, 255))
        #expect(a.rgba(x: size.width / 2, y: 0) != (31, 31, 31, 255), "fitted to the full height")
    }

    // MARK: §8 tiles

    /// A tiled upload draws the same pixels as one texture, including across tile edges and the
    /// seam, magnified and minified.
    @Test(arguments: [
        (yaw: 268.6, pitch: 1.4, fov: 30.0),    // tile corner, mip 0
        (yaw: 268.6, pitch: 1.4, fov: 110.0),   // tile corner, minified
        (yaw: 180.3, pitch: -20.0, fov: 110.0), // the seam, minified
        (yaw: 10.0, pitch: -40.0, fov: 90.0),   // the bottom tile row
    ])
    func tilesMatchASingleTexture(_ v: (yaw: Double, pitch: Double, fov: Double)) throws {
        let decoded = try Fixtures.decodedFixture("grid-8192x4096.png")
        let content = Fixtures.detected(decoded.photo)
        let single = try MetalPanoramaRenderer()
        try single.show(content, image: decoded.image)
        let tiled = try MetalPanoramaRenderer(maxTextureSize: 2048)
        try tiled.show(content, image: decoded.image)
        #expect(single.textureCount == 1)
        #expect(tiled.textureCount == 15)  // S = 2016: 5 × 3

        let view = try Viewpoint(yaw: v.yaw, pitch: v.pitch, fov: v.fov)
        let a = try single.renderImage(view, width: 640, height: 360)
        let b = try tiled.renderImage(view, width: 640, height: 360)
        let diff = Self.difference(a, b)
        // Tiles stop at mip level 4 (§8), so the views keep away from the poles, where a single
        // texture would pick coarser levels. Elsewhere only rounding differs.
        #expect(diff.worst <= 3, "worst channel difference \(diff.worst) at \(diff.at)")
    }

    @Test func tileOverlapWrapsOnlyWhenThePhotoDoes() throws {
        // 2 × 1 tiles of a 100-wide image: left half red, right half blue.
        let width = 100, height = 20
        var bytes = Data(count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                bytes[i] = x < 50 ? 255 : 0
                bytes[i + 2] = x < 50 ? 0 : 255
                bytes[i + 3] = 255
            }
        }
        let image = PixelBuffer(width: width, height: height, bytesPerRow: width * 4, bytes: bytes)
        let renderer = try MetalPanoramaRenderer(maxTextureSize: 64)  // S = 32: 4 × 1 tiles
        for wraps in [true, false] {
            let upload = try renderer.uploader.upload(image, wraps: wraps)
            #expect(upload.cols == 4 && upload.rows == 1)
            // The first tile's left overlap: the right edge (blue) when wrapping, else red.
            let tile = upload.textures[0]
            var pixel = [UInt8](repeating: 0, count: 4)
            tile.getBytes(&pixel, bytesPerRow: 4 * tile.width, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0)
            #expect(wraps ? pixel[2] == 255 : pixel[0] == 255, "wraps \(wraps): \(pixel)")
            // Top overlap repeats the top row; the interior starts at (16, 16).
            tile.getBytes(&pixel, bytesPerRow: 4 * tile.width, from: MTLRegionMake2D(16, 0, 1, 1), mipmapLevel: 0)
            #expect(pixel[0] == 255)
        }
    }

    // MARK: Upload failure is reported (phase-01 STATE note)

    @Test func anImageTheGPUCannotHoldFailsTheUpload() async throws {
        // Too many tiles to bind stands in for an allocation failure: same error, same path.
        let renderer = try MetalPanoramaRenderer(maxTextureSize: 64)
        let image = Fixtures.seamImage(width: 2048, height: 1024)
        await #expect(throws: PhotoDecodeError.notEnoughMemory) {
            try await renderer.upload(image, wraps: true)
        }
    }

    // MARK: §8 preview → full swap

    /// The preview and the full image draw the same scene at the same view, so swapping them
    /// cannot jump: only sharpness changes.
    @Test func previewAndFullImageDrawTheSameView() throws {
        let url = Fixtures.fixtures.appending(path: "panoramas/grid-8192x4096.png")
        let preview = try #require(try ImageIODecoder.decodePreviewSynchronously(url))
        let full = try ImageIODecoder.decodeSynchronously(url)
        #expect(preview.image.width == 4096)
        let content = Fixtures.detected(full.photo)

        let renderer = try MetalPanoramaRenderer()
        let view = try Viewpoint(yaw: 30, pitch: 10, fov: 90)
        try renderer.show(content, image: preview.image)
        let before = try renderer.renderImage(view, width: 320, height: 180)
        try renderer.show(content, image: full.image)
        let after = try renderer.renderImage(view, width: 320, height: 180)
        #expect(renderer.textureWidth == 8192)
        // Same colours in the same places: the mean difference is small.
        #expect(Self.difference(before, after).mean < 2.0)
    }

    // MARK: Export path (US-15)

    @Test func renderViewIsTheCurrentView() throws {
        let renderer = try MetalPanoramaRenderer()
        let decoded = try Fixtures.decodedFixture("grid-2048x1024.png")
        try renderer.show(Fixtures.detected(decoded.photo), image: decoded.image)
        #expect(renderer.renderView(width: 64, height: 32) == nil, "no view yet")
        let view = try Viewpoint(yaw: 45, pitch: 10, fov: 60)
        renderer.draw(view)
        let exported = try #require(renderer.renderView(width: 320, height: 160))
        #expect(exported.width == 320 && exported.height == 160)
        #expect(exported.bytes == (try renderer.renderImage(view, width: 320, height: 160)).bytes)
    }

    // MARK: D3: the largest photo opens, tiled

    /// About 5 GB at its peak, which beside the rest of the suite gets the test host killed on a
    /// 16 GB Mac. Run on its own: `TEST_RUNNER_SPHAERA_LARGE_TESTS=1` with
    /// `-only-testing:ViewerTests/RendererContentTests/the32768x16384PhotoDecodesAndDrawsTiled`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SPHAERA_LARGE_TESTS"] == "1",
                   "opt-in: TEST_RUNNER_SPHAERA_LARGE_TESTS=1"))
    func the32768x16384PhotoDecodesAndDrawsTiled() async throws {
        try await LargeImages.oneAtATime {
            try await decodeAndDrawTheLargest()
        }
    }

    private func decodeAndDrawTheLargest() async throws {
        let url = try TempImages.write(width: 32768, height: 16384, type: .png, grey: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = try MetalPanoramaRenderer()
        do {
            let decoded = try await ImageIODecoder().decode(url)
            #expect(decoded.image.width == 32768 && decoded.image.height == 16384)
            let upload = try await renderer.upload(decoded.image, wraps: true)
            renderer.show(Fixtures.detected(decoded.photo), upload: upload)
        }
        #expect(renderer.textureCount == 6)  // S = 16352: 3 × 2
        let image = try renderer.renderImage(try Viewpoint(yaw: 0, pitch: 0, fov: 75), width: 64, height: 36)
        let p = image.rgba(x: 32, y: 18)
        // The generated mid grey, not black: every tile was decoded and drawn.
        #expect(abs(Int(p.r) - Int(p.g)) <= 1 && p.r > 100, "\(p)")
    }

    // MARK: Helpers

    static func difference(_ a: PixelBuffer, _ b: PixelBuffer) -> (worst: Int, mean: Double, at: String) {
        var worst = 0, total = 0, at = "-"
        for i in stride(from: 0, to: a.bytes.count, by: 4) {
            for k in 0..<3 {
                let d = abs(Int(a.bytes[i + k]) - Int(b.bytes[i + k]))
                total += d
                if d > worst { worst = d; at = "(\((i / 4) % a.width), \((i / 4) / a.width))" }
            }
        }
        return (worst, Double(total) / Double(a.bytes.count / 4 * 3), at)
    }
}

extension Viewer.Content {
    var panorama: Panorama? {
        if case let .panorama(panorama) = self { return panorama }
        return nil
    }
}

/// Tests that hold a 32768 × 16384 image take turns: two at once (about 5 GB each) push a 16 GB
/// Mac into memory pressure, where ImageIO quietly fails to decode.
actor LargeImages {
    private static let shared = LargeImages()
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    static func oneAtATime<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        await shared.acquire()
        do {
            let result = try await body()
            await shared.release()
            return result
        } catch {
            await shared.release()
            throw error
        }
    }

    private func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func release() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }
}

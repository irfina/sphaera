import Foundation
import Testing
import ViewerCore
@testable import Sphaera

/// projection.md §5 "Sampling gradients" and "Pole samples" (US-08 "look sharp"): the zenith and
/// nadir are as sharp as the rest of the photo. Near a pole one screen pixel spans many texels
/// along u but few along v; sampling from dfdx(u) blurred the cap into a radial smear (owner's
/// finding on a real drone panorama), and leaving the extra texels out aliased thin lines.
@MainActor
@Suite struct PoleSamplingTests {
    /// The area checked: within this many pixels of the view's centre.
    static let radius = 48

    /// A view and the pattern's period (gnomonic units).
    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        let fov: Double
        let width: Int
        let height: Int
        let period: Double
        /// Largest mean difference (of 255) allowed between the pole and the equator.
        let maxError: Double
        var testDescription: String { name }
        /// One texel covers more than a screen pixel: mip level 0.
        static let magnified = Case(
            name: "magnified", fov: 90, width: 640, height: 360, period: 0.05, maxError: 1)
        /// About three texels per pixel, as a 15520 × 7760 drone panorama is shown at the default
        /// FOV, with a pattern of about 5.6 pixels' period: where the old sampling smeared. The
        /// pole's polar texel grid and the equator's square one resample the pattern a little
        /// differently, so even §5 differs by about 3.1 here, evenly over the view; the old
        /// sampling (gradients from dfdx(u), shortened at 16×) differed by 4.4 and drew an X
        /// through the pole with 112% of the equator's detail.
        static let minified = Case(
            name: "minified", fov: 110, width: 320, height: 180, period: 0.05, maxError: 3.6)
    }

    /// A camera at the centre looking straight at a pole sees the same gnomonic projection as one
    /// looking at the equator, and `patterns` lays the same checkerboard on both. So the pole must
    /// render like the equator, where the footprint is ordinary: no smear, no aliasing.
    @Test(arguments: [Case.magnified, Case.minified], [-90.0, 90.0])
    func thePoleLooksLikeTheEquator(_ c: Case, pitch: Double) throws {
        let renderer = try Self.renderer(period: c.period)
        let pole = try renderer.renderImage(try Viewpoint(yaw: 0, pitch: pitch, fov: c.fov), width: c.width, height: c.height)
        let equator = try renderer.renderImage(try Viewpoint(yaw: 0, pitch: 0, fov: c.fov), width: c.width, height: c.height)
        let ratio = Self.detail(pole) / Self.detail(equator)
        let error = Self.meanError(pole, equator)
        try Self.dump("pole\(Int(pitch))-\(c.name)-vs-equator", pole, equator, ratio: ratio, error: error)
        #expect(ratio > 0.93, "the pole keeps \(Int(ratio * 100))% of the equator's detail")
        #expect(ratio < 1.07, "the pole has \(Int(ratio * 100))% of the equator's detail")
        #expect(error < c.maxError, "mean difference from the equator \(error) of 255")
    }

    /// Magnified, the pole must also match a supersampled render of the full-resolution photo:
    /// what each pixel should show, neither blurred nor aliased. (Minified, trilinear filtering
    /// is softer than that box-filtered reference anywhere on the sphere, so the equator is the
    /// fairer reference there.)
    @Test(arguments: [-90.0, 90.0])
    func thePoleMatchesASupersampledReference(pitch: Double) throws {
        let c = Case.magnified
        let renderer = try Self.renderer(period: c.period)
        let view = try Viewpoint(yaw: 45, pitch: pitch, fov: c.fov)
        let rendered = try renderer.renderImage(view, width: c.width, height: c.height)
        let image = Self.patterns(width: 2048, height: 1024, period: c.period)
        let reference = Self.supersampledReference(image, view: view, width: c.width, height: c.height)
        let ratio = Self.detail(rendered) / Self.detail(reference)
        let error = Self.meanError(rendered, reference)
        try Self.dump("pole\(Int(pitch))-magnified-vs-reference", rendered, reference, ratio: ratio, error: error)
        #expect(ratio > 0.85, "the pole keeps \(Int(ratio * 100))% of the reference's detail")
        #expect(ratio < 1.2, "the pole has \(Int(ratio * 100))% of the reference's detail")
        #expect(error < 2, "mean difference from the reference \(error) of 255")
    }

    /// A renderer showing `patterns`. The grid fixture only lends its Photo (2048 × 1024,
    /// detected as a full panorama): its caps are flat colour, which hides any blur.
    static func renderer(period: Double) throws -> MetalPanoramaRenderer {
        let decoded = try MetalPanoramaRendererTests.decodedFixture("grid-2048x1024.png")
        let renderer = try MetalPanoramaRenderer()
        let image = patterns(width: decoded.image.width, height: decoded.image.height, period: period)
        try renderer.show(MetalPanoramaRendererTests.detected(decoded.photo), image: image)
        return renderer
    }

    /// With SPHAERA_POLE_DUMP set to a folder: both images and the numbers, for a look by eye.
    static func dump(_ tag: String, _ a: PixelBuffer, _ b: PixelBuffer, ratio: Double, error: Double) throws {
        guard let dir = ProcessInfo.processInfo.environment["SPHAERA_POLE_DUMP"] else { return }
        try MetalPanoramaRendererTests.writePNG(a, to: URL(fileURLWithPath: "\(dir)/\(tag)-a.png"))
        try MetalPanoramaRendererTests.writePNG(b, to: URL(fileURLWithPath: "\(dir)/\(tag)-b.png"))
        try "detail \(ratio), error \(error)\n".write(toFile: "\(dir)/\(tag).txt", atomically: true, encoding: .utf8)
    }

    /// A generated equirectangular image: the same smooth checkerboard (cos · cos, `period` in
    /// gnomonic units; 0.05 is about 2.9° or 16 texels at 2048 × 1024) lying flat around each
    /// pole and around (λ 0°, φ 0°), mid grey elsewhere. Seen straight on, each patch projects to
    /// the same screen image. It is smooth because near a pole a texel is far narrower along u
    /// than a screen pixel: hard edges there would be finer than any photo holds.
    static func patterns(width: Int, height: Int, period: Double) -> PixelBuffer {
        let bytesPerRow = width * PixelBuffer.bytesPerPixel
        var bytes = Data(count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes { raw in
            let out = raw.bindMemory(to: UInt8.self)
            for y in 0..<height {
                let lat = (0.5 - (Double(y) + 0.5) / Double(height)) * .pi
                for x in 0..<width {
                    let lon = ((Double(x) + 0.5) / Double(width) - 0.5) * 2 * .pi
                    // The ray of §1, §2.
                    let d = SIMD3(cos(lat) * sin(lon), sin(lat), -cos(lat) * cos(lon))
                    // Its gnomonic coordinates on the plane touching the pole or the equator patch.
                    var plane: (Double, Double)?
                    if abs(lat) > .pi / 4 {
                        plane = (d.x / abs(d.y), d.z / abs(d.y))
                    } else if abs(lon) < .pi / 4 {
                        plane = (d.x / -d.z, d.y / -d.z)
                    }
                    var rgb: (UInt8, UInt8, UInt8) = (128, 128, 128)
                    if let (a, b) = plane {
                        let t = 0.5 + 0.5 * cos(2 * .pi * a / period) * cos(2 * .pi * b / period)
                        func mix(_ dark: Double) -> UInt8 { UInt8((dark + (240 - dark) * t).rounded()) }
                        rgb = (mix(200), mix(40), mix(30))
                    }
                    let i = y * bytesPerRow + x * PixelBuffer.bytesPerPixel
                    out[i] = rgb.0; out[i + 1] = rgb.1; out[i + 2] = rgb.2; out[i + 3] = 255
                }
            }
        }
        return PixelBuffer(width: width, height: height, bytesPerRow: bytesPerRow, bytes: bytes)
    }

    /// The pixels within `radius` of the centre of a `width` × `height` view.
    static func disk(width: Int, height: Int, radius: Int = radius, _ body: (Int, Int) -> Void) {
        let cx = width / 2, cy = height / 2
        for y in (cy - radius)...(cy + radius) {
            for x in (cx - radius)...(cx + radius)
            where (x - cx) * (x - cx) + (y - cy) * (y - cy) <= radius * radius {
                body(x, y)
            }
        }
    }

    typealias RGBA = (UInt8, UInt8, UInt8, UInt8)

    static func difference(_ a: RGBA, _ b: RGBA) -> Int {
        abs(Int(a.0) - Int(b.0)) + abs(Int(a.1) - Int(b.1)) + abs(Int(a.2) - Int(b.2))
    }

    /// Sum of absolute neighbour differences (R+G+B) in the disk: how much detail it shows.
    static func detail(_ image: PixelBuffer) -> Double {
        var sum = 0
        disk(width: image.width, height: image.height) { x, y in
            let p = image.rgba(x: x, y: y)
            sum += difference(p, image.rgba(x: x + 1, y: y)) + difference(p, image.rgba(x: x, y: y + 1))
        }
        return Double(sum)
    }

    /// Mean absolute difference per channel (of 255) in the disk.
    static func meanError(_ a: PixelBuffer, _ b: PixelBuffer) -> Double {
        var sum = 0, count = 0
        disk(width: a.width, height: a.height) { x, y in
            sum += difference(a.rgba(x: x, y: y), b.rgba(x: x, y: y))
            count += 3
        }
        return Double(sum) / Double(count)
    }

    static func linear(_ v: UInt8) -> Double {
        let s = Double(v) / 255
        return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
    }

    static func encoded(_ l: Double) -> UInt8 {
        let s = l <= 0.0031308 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055
        return UInt8(min(max(s * 255 + 0.5, 0), 255))
    }

    /// projection.md §3, §4, §1 on the CPU for the disk only: 8 × 8 rays per pixel, each sampled
    /// bilinearly from the full-resolution photo (repeat on u, clamp on v), averaged in linear
    /// light as the GPU filters the sRGB texture. Pixels outside the disk (+ 1) are black.
    static func supersampledReference(_ image: PixelBuffer, view: Viewpoint, width w: Int, height h: Int) -> PixelBuffer {
        let yaw = view.yaw * .pi / 180, pitch = view.pitch * .pi / 180
        let tanH = tan(view.fov * .pi / 360), tanV = tanH * Double(h) / Double(w)
        let f = SIMD3(cos(pitch) * sin(yaw), sin(pitch), -cos(pitch) * cos(yaw))
        let r = SIMD3(cos(yaw), 0, sin(yaw))
        let u = SIMD3(-sin(pitch) * sin(yaw), cos(pitch), sin(pitch) * cos(yaw))
        let (iw, ih) = (Double(image.width), Double(image.height))

        // The photo in linear light, so each sample is cheap.
        var photo = [SIMD3<Double>](repeating: .zero, count: image.width * image.height)
        for y in 0..<image.height {
            for x in 0..<image.width {
                let p = image.rgba(x: x, y: y)
                photo[y * image.width + x] = SIMD3(linear(p.0), linear(p.1), linear(p.2))
            }
        }
        func at(_ px: Int, _ py: Int) -> SIMD3<Double> {
            photo[py * image.width + ((px % image.width) + image.width) % image.width]
        }

        let n = 8
        let bytesPerRow = w * PixelBuffer.bytesPerPixel
        var bytes = Data(count: bytesPerRow * h)
        bytes.withUnsafeMutableBytes { raw in
            let out = raw.bindMemory(to: UInt8.self)
            disk(width: w, height: h, radius: radius + 1) { x, y in  // + 1: `detail` reads the right and lower neighbours
                var sum = SIMD3<Double>.zero
                for sy in 0..<n {
                    for sx in 0..<n {
                        let nx = (Double(x) + (Double(sx) + 0.5) / Double(n)) / Double(w) * 2 - 1
                        let ny = 1 - (Double(y) + (Double(sy) + 0.5) / Double(n)) / Double(h) * 2
                        var ray = f + nx * tanH * r + ny * tanV * u
                        ray /= (ray * ray).sum().squareRoot()
                        let lon = atan2(ray.x, -ray.z), lat = asin(min(max(ray.y, -1), 1))
                        let tu = (0.5 + lon / (2 * .pi)) * iw - 0.5
                        let tv = min(max((0.5 - lat / .pi) * ih - 0.5, 0), ih - 1)
                        let x0 = Int(floor(tu)), y0 = min(Int(floor(tv)), image.height - 2)
                        let fx = tu - floor(tu), fy = tv - Double(y0)
                        let top = at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx
                        let bottom = at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx
                        sum += top * (1 - fy) + bottom * fy
                    }
                }
                let c = sum / Double(n * n)
                let i = y * bytesPerRow + x * 4
                out[i] = encoded(c.x); out[i + 1] = encoded(c.y); out[i + 2] = encoded(c.z); out[i + 3] = 255
            }
        }
        return PixelBuffer(width: w, height: h, bytesPerRow: bytesPerRow, bytes: bytes)
    }
}

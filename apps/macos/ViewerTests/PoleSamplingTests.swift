import Foundation
import Testing
import ViewerCore
@testable import Sphaera

/// projection.md §5 "Poles" (phase-02 T13, US-08 "look sharp"): the zenith and nadir are as
/// sharp as the photo. Near a pole one screen pixel spans many texels along u but few along v;
/// choosing one mip level from the longer axis blurred the whole cap (owner's finding, M-checks).
@MainActor
@Suite struct PoleSamplingTests {
    static let size = (width: 640, height: 360)
    /// The area checked: within this many pixels of the pole, where the old sampling blurred.
    static let radius = 48

    /// Straight down and straight up on the 2048 × 1024 grid, against a supersampled render of
    /// the full-resolution photo: what each pixel should show, neither blurred nor aliased.
    @Test(arguments: [-90.0, 90.0])
    func thePoleMatchesASupersampledReference(pitch: Double) throws {
        let decoded = try MetalPanoramaRendererTests.decodedFixture("grid-2048x1024.png")
        let renderer = try MetalPanoramaRenderer()
        try renderer.show(MetalPanoramaRendererTests.detected(decoded.photo), image: decoded.image)
        let view = try Viewpoint(yaw: 45, pitch: pitch, fov: 90)
        let rendered = try renderer.renderImage(view, width: Self.size.width, height: Self.size.height)
        let reference = Self.supersampledReference(decoded.image, view: view)
        if let dir = ProcessInfo.processInfo.environment["SPHAERA_POLE_DUMP"] {
            try MetalPanoramaRendererTests.writePNG(rendered, to: URL(fileURLWithPath: "\(dir)/pole\(Int(pitch))-gpu.png"))
            try MetalPanoramaRendererTests.writePNG(reference, to: URL(fileURLWithPath: "\(dir)/pole\(Int(pitch))-ref.png"))
        }

        let ratio = Self.detail(rendered) / Self.detail(reference)
        #expect(ratio > 0.85, "the pole keeps \(Int(ratio * 100))% of the reference's detail")
        #expect(ratio < 1.2, "the pole has \(Int(ratio * 100))% of the reference's detail")
        let error = Self.meanError(rendered, reference)
        if let dir = ProcessInfo.processInfo.environment["SPHAERA_POLE_DUMP"] {
            try "detail \(ratio), error \(error)\n".write(
                toFile: "\(dir)/pole\(Int(pitch)).txt", atomically: true, encoding: .utf8)
        }
        #expect(error < 2, "mean difference from the reference \(error) of 255")
    }

    /// The pixels within `radius` of the view's centre.
    static func disk(radius: Int = radius, _ body: (Int, Int) -> Void) {
        let cx = size.width / 2, cy = size.height / 2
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
        disk { x, y in
            let p = image.rgba(x: x, y: y)
            sum += difference(p, image.rgba(x: x + 1, y: y)) + difference(p, image.rgba(x: x, y: y + 1))
        }
        return Double(sum)
    }

    /// Mean absolute difference per channel (of 255) in the disk.
    static func meanError(_ a: PixelBuffer, _ b: PixelBuffer) -> Double {
        var sum = 0, count = 0
        disk { x, y in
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
    static func supersampledReference(_ image: PixelBuffer, view: Viewpoint) -> PixelBuffer {
        let (w, h) = (size.width, size.height)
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
            disk(radius: radius + 1) { x, y in  // + 1: `detail` reads the right and lower neighbours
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

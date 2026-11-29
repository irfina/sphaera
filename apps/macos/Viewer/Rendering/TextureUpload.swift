import Metal
import ViewerCore

/// An image on the GPU: one texture, or a grid of tiles (projection.md §8). Immutable once made;
/// Metal textures may be read from any thread.
struct UploadedImage: @unchecked Sendable {
    let width: Int
    let height: Int
    /// One texture, or `cols × rows` tiles in row-major order.
    let textures: [MTLTexture]
    /// 0 for a single texture.
    let cols: Int
    let rows: Int
    /// §8 S, the interior size of a tile; 0 for a single texture.
    let tileInterior: Int

    var isTiled: Bool { cols > 0 }
}

/// Builds `UploadedImage`s. Runs off the main thread: it only touches the device and queue,
/// which Metal allows from any thread.
struct TextureUploader: @unchecked Sendable {
    /// projection.md §8 `TILE_OVERLAP`.
    static let tileOverlap = 16
    /// §8: tiles sample mip levels 0–4 only.
    static let tileMipLevels = 5

    let device: MTLDevice
    let queue: MTLCommandQueue
    /// §8 T. Tests lower it to tile small images.
    let maxTextureSize: Int
    /// The tile count the shader can bind (`MAX_TILES` in Panorama.metal).
    let maxTiles: Int

    /// The largest 2D texture side of `device`: 16384 on Apple silicon and every Mac GPU since
    /// the Mac2 family; older ones allow 8192.
    static func maxTextureSize(of device: MTLDevice) -> Int {
        device.supportsFamily(.apple3) || device.supportsFamily(.mac2) ? 16384 : 8192
    }

    func upload(_ image: PixelBuffer, wraps: Bool) throws(PhotoDecodeError) -> UploadedImage {
        guard image.width > 0, image.height > 0, image.bytes.count >= image.bytesPerRow * image.height
        else { throw .damaged }
        if image.width <= maxTextureSize && image.height <= maxTextureSize {
            return try single(image)
        }
        return try tiled(image, wraps: wraps)
    }

    /// Shared on Apple silicon; managed where the GPU has its own memory.
    var cpuWritableStorage: MTLStorageMode {
        device.hasUnifiedMemory ? .shared : .managed
    }

    /// Copies straight into a CPU-writable texture (no staging buffer, so no second copy of a
    /// large image), then fills the mip chain on the GPU.
    private func single(_ image: PixelBuffer) throws(PhotoDecodeError) -> UploadedImage {
        let texture = try makeTexture(width: image.width, height: image.height, mipLevels: nil)
        image.bytes.withUnsafeBytes { raw in
            texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height),
                            mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: image.bytesPerRow)
        }
        try generateMipmaps([texture])
        return UploadedImage(width: image.width, height: image.height, textures: [texture],
                             cols: 0, rows: 0, tileInterior: 0)
    }

    /// §8: tiles of interior S = T − 2·overlap, each with `tileOverlap` pixels copied from its
    /// neighbours on every side. At the left and right edges the overlap wraps when the photo
    /// does; otherwise, and at the top and bottom, the edge pixels repeat.
    private func tiled(_ image: PixelBuffer, wraps: Bool) throws(PhotoDecodeError) -> UploadedImage {
        let overlap = Self.tileOverlap
        let interior = maxTextureSize - 2 * overlap
        let cols = (image.width + interior - 1) / interior
        let rows = (image.height + interior - 1) / interior
        guard cols * rows <= maxTiles else { throw .notEnoughMemory }

        var textures: [MTLTexture] = []
        for r in 0..<rows {
            for c in 0..<cols {
                let xs = (c * interior - overlap)..<(min((c + 1) * interior, image.width) + overlap)
                let ys = (r * interior - overlap)..<(min((r + 1) * interior, image.height) + overlap)
                let texture = try makeTexture(width: xs.count, height: ys.count, mipLevels: Self.tileMipLevels)
                copy(image, xs: xs, ys: ys, into: texture, wraps: wraps)
                textures.append(texture)
            }
        }
        try generateMipmaps(textures)
        return UploadedImage(width: image.width, height: image.height, textures: textures,
                             cols: cols, rows: rows, tileInterior: interior)
    }

    /// Copies the photo pixels at columns `xs` and rows `ys` (which may reach past the photo's
    /// edges by the overlap) into `texture`. The part inside the photo is copied straight from
    /// the photo's buffer; the edge strips go through a small staging buffer.
    private func copy(_ image: PixelBuffer, xs: Range<Int>, ys: Range<Int>, into texture: MTLTexture, wraps: Bool) {
        let bpp = PixelBuffer.bytesPerPixel
        let innerX = max(xs.lowerBound, 0)..<min(xs.upperBound, image.width)
        let innerY = max(ys.lowerBound, 0)..<min(ys.upperBound, image.height)
        let xParts = [xs.lowerBound..<innerX.lowerBound, innerX, innerX.upperBound..<xs.upperBound]
        let yParts = [ys.lowerBound..<innerY.lowerBound, innerY, innerY.upperBound..<ys.upperBound]

        func sourceX(_ x: Int) -> Int {
            wraps ? ((x % image.width) + image.width) % image.width : min(max(x, 0), image.width - 1)
        }
        func sourceY(_ y: Int) -> Int { min(max(y, 0), image.height - 1) }

        image.bytes.withUnsafeBytes { raw in
            let base = raw.baseAddress!
            for px in xParts where !px.isEmpty {
                for py in yParts where !py.isEmpty {
                    let region = MTLRegionMake2D(px.lowerBound - xs.lowerBound, py.lowerBound - ys.lowerBound,
                                                 px.count, py.count)
                    if px == innerX && py == innerY {
                        texture.replace(region: region, mipmapLevel: 0,
                                        withBytes: base + py.lowerBound * image.bytesPerRow + px.lowerBound * bpp,
                                        bytesPerRow: image.bytesPerRow)
                        continue
                    }
                    let rowBytes = px.count * bpp
                    var staging = [UInt8](repeating: 0, count: rowBytes * py.count)
                    staging.withUnsafeMutableBytes { out in
                        for (j, y) in py.enumerated() {
                            let sourceRow = base + sourceY(y) * image.bytesPerRow
                            for (i, x) in px.enumerated() {
                                (out.baseAddress! + j * rowBytes + i * bpp)
                                    .copyMemory(from: sourceRow + sourceX(x) * bpp, byteCount: bpp)
                            }
                        }
                        texture.replace(region: region, mipmapLevel: 0, withBytes: out.baseAddress!, bytesPerRow: rowBytes)
                    }
                }
            }
        }
    }

    private func makeTexture(width: Int, height: Int, mipLevels: Int?) throws(PhotoDecodeError) -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: width, height: height, mipmapped: true)
        if let mipLevels { descriptor.mipmapLevelCount = min(mipLevels, descriptor.mipmapLevelCount) }
        descriptor.usage = .shaderRead
        descriptor.storageMode = cpuWritableStorage
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw .notEnoughMemory
        }
        texture.label = "Photo \(width)×\(height)"
        return texture
    }

    private func generateMipmaps(_ textures: [MTLTexture]) throws(PhotoDecodeError) {
        guard let commandBuffer = queue.makeCommandBuffer(),
              let blit = commandBuffer.makeBlitCommandEncoder()
        else { throw .notEnoughMemory }
        for texture in textures { blit.generateMipmaps(for: texture) }
        blit.endEncoding()
        commandBuffer.commit()
        // Waiting is fine off the main thread, and it is the only way to learn that the GPU ran
        // out of memory here instead of drawing black mip levels later.
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else { throw .notEnoughMemory }
    }
}

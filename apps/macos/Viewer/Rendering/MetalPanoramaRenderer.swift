import Foundation
import Metal
import MetalKit
import OSLog
import ViewerCore

enum RendererError: Error, Equatable {
    case noDevice
    case setupFailed(String)
    case renderFailed
}

/// Uniforms for Panorama.metal. Must match `PanoramaUniforms` there field for field
/// (96 bytes, 16-byte aligned in both languages).
struct PanoramaUniforms {
    var yaw: Float = 0
    var pitch: Float = 0
    var tanH: Float = 1
    var tanV: Float = 1
    var viewSize: SIMD2<Float>
    var imageSize: SIMD2<Float> = SIMD2(1, 1)
    /// projection.md §6 lonMin, lonSpan, latMax, latSpan in radians.
    var crop: SIMD4<Float> = SIMD4(-.pi, 2 * .pi, .pi / 2, .pi)
    var background: SIMD4<Float> = MetalPanoramaRenderer.backgroundLinear
    var mode: UInt32 = 0
    var wraps: UInt32 = 1
    var cols: UInt32 = 0
    var rows: UInt32 = 0
    var tileInterior: Float = 0
    var tileOverlap: Float = 0

    static let flatMode: UInt32 = 1

    /// projection.md §4: tanH from the horizontal FOV, tanV derived from the aspect ratio.
    init(_ view: Viewpoint?, width: Double, height: Double) {
        viewSize = SIMD2(Float(width), Float(height))
        guard let view else { return }
        let tanH = tan(view.fov * .pi / 360)
        yaw = Float(view.yaw * .pi / 180)
        pitch = Float(view.pitch * .pi / 180)
        self.tanH = Float(tanH)
        tanV = Float(tanH * height / width)
    }

    /// projection.md §6: the crop area of a partial panorama; nil is the whole sphere.
    mutating func setCrop(_ area: CropArea?) {
        guard let area else { return }
        let radians = { (degrees: Double) in Float(degrees * .pi / 180) }
        crop = SIMD4(radians(area.lonMin), radians(area.lonSpan), radians(area.latMax), radians(area.latSpan))
        wraps = area.lonSpan == 360 ? 1 : 0
    }
}

/// The Metal adapter for the `PanoramaRenderer` port (ARCHITECTURE.md §1): one full-screen
/// triangle whose fragment shader follows shared/spec/projection.md, for panoramas (full and
/// partial) and flat photos alike.
///
/// Drawing is on demand. An attached `MTKView` is paused and redraws only when `show` or a
/// changed Viewpoint asks for it (or AppKit resizes it), so an idle viewer costs no GPU time.
/// While inertia runs, the caller's per-frame `draw` calls carry a new Viewpoint each time.
@MainActor
final class MetalPanoramaRenderer: PanoramaRenderer {
    typealias Image = PixelBuffer
    typealias Upload = UploadedImage

    /// sRGB target, so the sRGB texture round-trips without a colour shift.
    static let colorPixelFormat: MTLPixelFormat = .bgra8Unorm_srgb
    /// Must match `MAX_TILES` in Panorama.metal.
    static let maxTiles = 16
    /// projection.md §5 `POLE_ANISOTROPY`. Must match `POLE_ANISOTROPY` in Panorama.metal.
    static let poleAnisotropy = 16
    /// projection.md §10 `BACKGROUND`, sRGB (31, 31, 31).
    nonisolated static let backgroundSRGB: UInt8 = 31
    /// The same colour in linear light, which the sRGB target encodes back to 31.
    nonisolated static let backgroundLinear: SIMD4<Float> = {
        let c = Double(backgroundSRGB) / 255
        let linear = Float(pow((c + 0.055) / 1.055, 2.4))
        return SIMD4(linear, linear, linear, 1)
    }()

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let projectPipeline: MTLComputePipelineState
    private let wrapSampler: MTLSamplerState
    private let clampSampler: MTLSamplerState
    private let tileSampler: MTLSamplerState
    nonisolated let uploader: TextureUploader
    private static let log = Logger(subsystem: "io.github.irfina.sphaera", category: "Rendering")

    private var image: UploadedImage?
    private(set) var content: Viewer.Content?
    private(set) var viewpoint: Viewpoint?

    private weak var view: MTKView?
    private var viewDelegate: ViewDelegate?
    /// How many redraws have been requested. Tests use it to check the on-demand rule.
    private(set) var redrawRequests = 0

    /// `maxTextureSize` overrides the device's limit, so tests can tile small images.
    init(device: MTLDevice? = MTLCreateSystemDefaultDevice(), maxTextureSize: Int? = nil) throws(RendererError) {
        guard let device, let queue = device.makeCommandQueue() else { throw .noDevice }
        self.device = device
        self.queue = queue
        uploader = TextureUploader(
            device: device, queue: queue,
            maxTextureSize: maxTextureSize ?? TextureUploader.maxTextureSize(of: device),
            maxTiles: Self.maxTiles)

        let library: MTLLibrary
        do {
            library = try device.makeDefaultLibrary(bundle: Bundle(for: MetalPanoramaRenderer.self))
        } catch {
            throw .setupFailed("shader library: \(error)")
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "Panorama"
        descriptor.vertexFunction = library.makeFunction(name: "panoramaVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "panoramaFragment")
        descriptor.colorAttachments[0].pixelFormat = Self.colorPixelFormat
        guard let project = library.makeFunction(name: "projectPoints") else {
            throw .setupFailed("projectPoints missing")
        }
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            projectPipeline = try device.makeComputePipelineState(function: project)
        } catch {
            throw .setupFailed("pipeline: \(error)")
        }

        // projection.md §5, §6, §9: linear with mipmaps. Repeat on u wraps a full panorama's
        // seam; a partial panorama or flat photo clamps. Tiles clamp (their overlap holds the
        // neighbouring pixels) and stop at mip level 4 (§8).
        func makeSampler(wrapU: Bool, maxLevel: Float) throws(RendererError) -> MTLSamplerState {
            let s = MTLSamplerDescriptor()
            s.minFilter = .linear
            s.magFilter = .linear
            s.mipFilter = .linear
            s.sAddressMode = wrapU ? .repeat : .clampToEdge
            s.tAddressMode = .clampToEdge
            s.lodMaxClamp = maxLevel
            s.maxAnisotropy = MetalPanoramaRenderer.poleAnisotropy  // §5 poles
            guard let sampler = device.makeSamplerState(descriptor: s) else { throw .setupFailed("sampler") }
            return sampler
        }
        wrapSampler = try makeSampler(wrapU: true, maxLevel: .greatestFiniteMagnitude)
        clampSampler = try makeSampler(wrapU: false, maxLevel: .greatestFiniteMagnitude)
        tileSampler = try makeSampler(wrapU: false, maxLevel: Float(TextureUploader.tileMipLevels - 1))
    }

    // MARK: PanoramaRenderer

    /// Off the main thread (ARCHITECTURE.md §4): a 16384 × 8192 copy takes a noticeable time.
    @concurrent
    nonisolated func upload(_ image: PixelBuffer, wraps: Bool) async throws(PhotoDecodeError) -> UploadedImage {
        try uploader.upload(image, wraps: wraps)
    }

    /// The caller can drop the decoded pixels afterwards: only the textures remain.
    func show(_ content: Viewer.Content, upload: UploadedImage) {
        image = upload
        self.content = content
        requestRedraw()
    }

    func reshow(_ content: Viewer.Content) {
        self.content = content
        requestRedraw()
    }

    func draw(_ viewpoint: Viewpoint) {
        guard viewpoint != self.viewpoint else { return }
        self.viewpoint = viewpoint
        requestRedraw()
    }

    func renderView(width: Int, height: Int) -> PixelBuffer? {
        guard uniforms(viewpoint: viewpoint, width: Double(width), height: Double(height)) != nil else { return nil }
        return try? renderImage(viewpoint, width: width, height: height)
    }

    /// For tests: uploads on the calling thread, then shows.
    func show(_ content: Viewer.Content, image: PixelBuffer) throws(PhotoDecodeError) {
        show(content, upload: try uploader.upload(image, wraps: content.wraps))
    }

    var panorama: Panorama? {
        if case let .panorama(panorama) = content { return panorama }
        return nil
    }

    /// The uploaded image's width in pixels, for tests; nil with none.
    var textureWidth: Int? { image?.width }
    /// How many textures hold the image: 1, or the tile count.
    var textureCount: Int { image?.textures.count ?? 0 }

    // MARK: On-screen

    /// Makes `view` show this renderer. The view is paused and draws only on request.
    func attach(to view: MTKView) {
        view.device = device
        view.colorPixelFormat = Self.colorPixelFormat
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.framebufferOnly = true
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        let delegate = ViewDelegate(renderer: self)
        view.delegate = delegate
        viewDelegate = delegate
        self.view = view
        requestRedraw()
    }

    private func requestRedraw() {
        redrawRequests += 1
        view?.needsDisplay = true
    }

    fileprivate func render(in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = queue.makeCommandBuffer()
        else { return }
        let size = view.drawableSize
        encode(commandBuffer, pass: pass, viewpoint: viewpoint, width: Double(size.width), height: Double(size.height))
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// The uniforms for the current content, or nil when there is nothing to draw.
    private func uniforms(viewpoint: Viewpoint?, width: Double, height: Double) -> PanoramaUniforms? {
        guard let image, let content, width > 0, height > 0 else { return nil }
        var u: PanoramaUniforms
        switch content {
        case let .panorama(panorama):
            guard let viewpoint else { return nil }
            u = PanoramaUniforms(viewpoint, width: width, height: height)
            u.setCrop(panorama.projection.crop)
        case .flat:
            u = PanoramaUniforms(nil, width: width, height: height)
            u.mode = PanoramaUniforms.flatMode
            u.wraps = 0
        }
        u.imageSize = SIMD2(Float(image.width), Float(image.height))
        u.cols = UInt32(image.cols)
        u.rows = UInt32(image.rows)
        u.tileInterior = Float(image.tileInterior)
        u.tileOverlap = Float(TextureUploader.tileOverlap)
        return u
    }

    private func encode(
        _ commandBuffer: MTLCommandBuffer, pass: MTLRenderPassDescriptor,
        viewpoint: Viewpoint?, width: Double, height: Double
    ) {
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        if let image, var uniforms = uniforms(viewpoint: viewpoint, width: width, height: height) {
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PanoramaUniforms>.stride, index: 0)
            encoder.setFragmentTextures(image.textures, range: 0..<image.textures.count)
            encoder.setFragmentSamplerStates([wrapSampler, clampSampler, tileSampler], range: 0..<3)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
    }

    // MARK: Offscreen (export, tests, golden renders)

    /// Renders the current content at `viewpoint` (ignored for a flat photo) into an RGBA8 sRGB
    /// buffer, waiting for the GPU.
    func renderImage(_ viewpoint: Viewpoint?, width: Int, height: Int) throws(RendererError) -> PixelBuffer {
        guard width > 0, height > 0 else { throw .renderFailed }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.colorPixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = uploader.cpuWritableStorage
        guard let target = device.makeTexture(descriptor: descriptor),
              let commandBuffer = queue.makeCommandBuffer()
        else { throw .renderFailed }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].storeAction = .store
        encode(commandBuffer, pass: pass, viewpoint: viewpoint, width: Double(width), height: Double(height))
        if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: target)
            blit.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else { throw .renderFailed }

        let bytesPerRow = width * PixelBuffer.bytesPerPixel
        var bytes = Data(count: bytesPerRow * height)
        bytes.withUnsafeMutableBytes { raw in
            target.getBytes(raw.baseAddress!, bytesPerRow: bytesPerRow,
                            from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            // BGRA → RGBA, the PixelBuffer layout.
            let p = raw.bindMemory(to: UInt8.self)
            for i in stride(from: 0, to: p.count, by: 4) { p.swapAt(i, i + 2) }
        }
        return PixelBuffer(width: width, height: height, bytesPerRow: bytesPerRow, bytes: bytes)
    }

    /// Runs the shader's projection (projection.md §2–§4, §6) at NDC points. Each result is
    /// (λ°, φ°, u, v) with §1's u and v, then (u_c, v_c, inside, 0) for `crop` (nil: the whole sphere).
    /// Lets tests check `shared/fixtures/core-cases/projection.json` against the GPU code itself.
    func project(_ ndc: [SIMD2<Float>], viewpoint: Viewpoint, width: Double, height: Double, crop: CropArea? = nil)
        throws(RendererError) -> [(projected: SIMD4<Float>, cropped: SIMD4<Float>)]
    {
        guard !ndc.isEmpty else { return [] }
        var uniforms = PanoramaUniforms(viewpoint, width: width, height: height)
        uniforms.setCrop(crop)
        let outLength = 2 * ndc.count * MemoryLayout<SIMD4<Float>>.stride
        guard let input = device.makeBuffer(bytes: ndc, length: ndc.count * MemoryLayout<SIMD2<Float>>.stride),
              let output = device.makeBuffer(length: outLength, options: .storageModeShared),
              let commandBuffer = queue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder()
        else { throw .renderFailed }
        encoder.setComputePipelineState(projectPipeline)
        encoder.setBytes(&uniforms, length: MemoryLayout<PanoramaUniforms>.stride, index: 0)
        encoder.setBuffer(input, offset: 0, index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        encoder.dispatchThreads(MTLSize(width: ndc.count, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else { throw .renderFailed }
        let result = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: 2 * ndc.count)
        return (0..<ndc.count).map { (result[2 * $0], result[2 * $0 + 1]) }
    }
}

extension Viewer.Content {
    /// projection.md §8: a tiled image's left and right overlap wraps only when the photo's
    /// edges meet, which is a full panorama or a 360° band.
    var wraps: Bool {
        switch self {
        case let .panorama(panorama): panorama.projection.crop.map { $0.lonSpan == 360 } ?? true
        case .flat: false
        }
    }
}

/// MTKView needs an NSObject delegate; this forwards to the renderer.
@MainActor
private final class ViewDelegate: NSObject, MTKViewDelegate {
    private unowned let renderer: MetalPanoramaRenderer

    init(renderer: MetalPanoramaRenderer) {
        self.renderer = renderer
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        view.needsDisplay = true
    }

    func draw(in view: MTKView) {
        renderer.render(in: view)
    }
}

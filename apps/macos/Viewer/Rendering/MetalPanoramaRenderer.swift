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
/// (4 floats + float2: 24 bytes, 8-byte aligned in both languages).
struct PanoramaUniforms {
    var yaw: Float
    var pitch: Float
    var tanH: Float
    var tanV: Float
    var viewSize: SIMD2<Float>

    /// projection.md §4: tanH from the horizontal FOV, tanV derived from the aspect ratio.
    init(_ view: Viewpoint, width: Double, height: Double) {
        let tanH = tan(view.fov * .pi / 360)
        yaw = Float(view.yaw * .pi / 180)
        pitch = Float(view.pitch * .pi / 180)
        self.tanH = Float(tanH)
        tanV = Float(tanH * height / width)
        viewSize = SIMD2(Float(width), Float(height))
    }
}

/// The Metal adapter for the `PanoramaRenderer` port (ARCHITECTURE.md §1): one full-screen
/// triangle whose fragment shader follows shared/spec/projection.md.
///
/// Drawing is on demand. An attached `MTKView` is paused and redraws only when `show` or a
/// changed Viewpoint asks for it (or AppKit resizes it), so an idle viewer costs no GPU time.
/// While inertia runs, the caller's per-frame `draw` calls carry a new Viewpoint each time.
@MainActor
final class MetalPanoramaRenderer: PanoramaRenderer {
    typealias Image = PixelBuffer

    /// sRGB target, so the sRGB texture round-trips without a colour shift.
    static let colorPixelFormat: MTLPixelFormat = .bgra8Unorm_srgb

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let projectPipeline: MTLComputePipelineState
    private let sampler: MTLSamplerState
    private static let log = Logger(subsystem: "io.github.irfina.sphaera", category: "Rendering")

    private var texture: MTLTexture?
    private(set) var panorama: Panorama?
    private(set) var viewpoint: Viewpoint?

    private weak var view: MTKView?
    private var viewDelegate: ViewDelegate?
    /// How many redraws have been requested. Tests use it to check the on-demand rule.
    private(set) var redrawRequests = 0

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws(RendererError) {
        guard let device, let queue = device.makeCommandQueue() else { throw .noDevice }
        self.device = device
        self.queue = queue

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

        // projection.md §5: linear with mipmaps, repeat on u (wraps the seam), clamp on v.
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .repeat
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            throw .setupFailed("sampler")
        }
        self.sampler = sampler
    }

    // MARK: PanoramaRenderer

    /// Uploads the pixels and generates mipmaps on the GPU. The caller can drop `image`
    /// afterwards: the renderer keeps only the texture (a 16384 × 8192 buffer is 512 MB).
    func show(_ panorama: Panorama, image: PixelBuffer) {
        if let texture = makeTexture(image) {
            self.texture = texture
        } else {
            // Only on allocation failure: the decoder already rejects oversized images.
            // Draw nothing rather than the previous photo under the new photo's title.
            Self.log.error("Texture upload failed for \(image.width) × \(image.height)")
            self.texture = nil
        }
        self.panorama = panorama
        requestRedraw()
    }

    /// The uploaded texture's width, for tests; nil with none.
    var textureWidth: Int? { texture?.width }

    func draw(_ viewpoint: Viewpoint) {
        guard viewpoint != self.viewpoint else { return }
        self.viewpoint = viewpoint
        requestRedraw()
    }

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

    private func encode(
        _ commandBuffer: MTLCommandBuffer, pass: MTLRenderPassDescriptor,
        viewpoint: Viewpoint?, width: Double, height: Double
    ) {
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        if let texture, let viewpoint, width > 0, height > 0 {
            var uniforms = PanoramaUniforms(viewpoint, width: width, height: height)
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PanoramaUniforms>.stride, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
    }

    // MARK: Offscreen (tests, golden renders)

    /// Renders the current panorama at `viewpoint` into an RGBA8 sRGB buffer, waiting for the GPU.
    func renderImage(_ viewpoint: Viewpoint, width: Int, height: Int) throws(RendererError) -> PixelBuffer {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.colorPixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = cpuReadableStorage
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

    /// Runs the shader's projection (projection.md §2–§4) at NDC points: (λ°, φ°, u, v) each.
    /// Lets tests check `shared/fixtures/core-cases/projection.json` against the GPU code itself.
    func project(_ ndc: [SIMD2<Float>], viewpoint: Viewpoint, width: Double, height: Double)
        throws(RendererError) -> [SIMD4<Float>]
    {
        guard !ndc.isEmpty else { return [] }
        var uniforms = PanoramaUniforms(viewpoint, width: width, height: height)
        let outLength = ndc.count * MemoryLayout<SIMD4<Float>>.stride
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
        let result = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: ndc.count)
        return Array(UnsafeBufferPointer(start: result, count: ndc.count))
    }

    // MARK: Textures

    /// Shared on Apple silicon; managed where the GPU has its own memory.
    private var cpuReadableStorage: MTLStorageMode {
        device.hasUnifiedMemory ? .shared : .managed
    }

    /// Copies straight into a CPU-writable texture (no staging buffer, so no second copy of a
    /// large image), then fills the mip chain on the GPU. The queue runs in order, so the first
    /// draw sees the finished mips without waiting here.
    private func makeTexture(_ image: PixelBuffer) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: image.width, height: image.height, mipmapped: true)
        descriptor.usage = .shaderRead
        descriptor.storageMode = cpuReadableStorage
        guard image.bytes.count >= image.bytesPerRow * image.height,
              let texture = device.makeTexture(descriptor: descriptor)
        else { return nil }
        texture.label = "Panorama"
        image.bytes.withUnsafeBytes { raw in
            texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height),
                            mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: image.bytesPerRow)
        }
        guard let commandBuffer = queue.makeCommandBuffer(),
              let blit = commandBuffer.makeBlitCommandEncoder()
        else { return nil }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commandBuffer.commit()
        return texture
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

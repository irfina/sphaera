/// Port: draws what a Viewer shows: a panorama from a Viewpoint, or a flat photo fitted to the
/// view (projection.md). The core never touches pixels or the GPU.
@MainActor
public protocol PanoramaRenderer: AnyObject {
    /// Decoded pixels, as the decoder produces them.
    associatedtype Image: Sendable
    /// Pixels already on the GPU, ready to show.
    associatedtype Upload: Sendable

    /// Copies `image` to the GPU off the main thread, split into tiles when it is larger than
    /// the GPU allows (projection.md §8). `wraps` says whether the left and right edges meet
    /// (lonSpan = 360°). Throws `.notEnoughMemory` when the textures can't be allocated, so the
    /// open fails like any other (US-12) instead of drawing nothing.
    nonisolated func upload(_ image: Image, wraps: Bool) async throws(PhotoDecodeError) -> Upload

    /// Replaces what is shown, and its pixels.
    func show(_ content: Viewer.Content, upload: Upload)
    /// Keeps the pixels but shows them as `content` (View › Show as Panorama, detection.md §4).
    func reshow(_ content: Viewer.Content)
    /// Draws the current panorama at `view`. A flat photo ignores it (projection.md §9).
    func draw(_ view: Viewpoint)
    /// The current content and view rendered offscreen at a size in pixels (US-15); nil on failure.
    func renderView(width: Int, height: Int) -> Image?
}

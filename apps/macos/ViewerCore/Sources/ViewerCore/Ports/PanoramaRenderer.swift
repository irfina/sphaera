/// Port: draws a Panorama from a Viewpoint. The core never touches pixels or the GPU.
@MainActor
public protocol PanoramaRenderer: AnyObject {
    associatedtype Image: Sendable
    /// Replaces the displayed panorama and its pixels.
    func show(_ panorama: Panorama, image: Image)
    /// Draws the current panorama at `view`.
    func draw(_ view: Viewpoint)
}

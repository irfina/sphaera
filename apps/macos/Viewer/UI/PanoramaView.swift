import MetalKit
import QuartzCore
import SwiftUI
import ViewerCore

/// Hosts the renderer's view in SwiftUI. The renderer decides when the view redraws.
struct PanoramaView: NSViewRepresentable {
    let model: ViewerModel
    let renderer: MetalPanoramaRenderer

    func makeNSView(context: Context) -> InteractivePanoramaView {
        let view = InteractivePanoramaView(frame: .zero)
        view.model = model
        renderer.attach(to: view)
        if let size = ViewSize(width: Double(view.bounds.width), height: Double(view.bounds.height)) {
            model.apply(.resized(size))
        }
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityIdentifier("panorama")
        return view
    }

    func updateNSView(_ view: InteractivePanoramaView, context: Context) {
        view.model = model
    }
}

/// Turns pointer, scroll and pinch events into core intents (US-02, US-03, US-05), and ticks
/// inertia from a display link only while the core says it is animating.
final class InteractivePanoramaView: MTKView {
    weak var model: ViewerModel?

    private var lastDragLocation: CGPoint?
    private var inertiaLink: CADisplayLink?
    private var lastTickTime: CFTimeInterval?

    override var acceptsFirstResponder: Bool { true }

    /// A partial panorama is constrained to the view size (camera.md §10), so the core hears of every change.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if let size = ViewSize(width: Double(newSize.width), height: Double(newSize.height)) {
            model?.apply(.resized(size))
        }
    }

    // MARK: Drag and double-click

    override func mouseDown(with event: NSEvent) {
        guard let model, !model.isEmpty else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(self)
        stopInertiaLink()
        if event.clickCount == 2 {
            lastDragLocation = nil
            model.apply(.reset)
            return
        }
        lastDragLocation = convert(event.locationInWindow, from: nil)
        model.apply(.dragBegan(time: event.timestamp))
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model, let previous = lastDragLocation,
              let size = ViewSize(width: Double(bounds.width), height: Double(bounds.height))
        else { return }
        let location = convert(event.locationInWindow, from: nil)
        lastDragLocation = location
        let delta = InputMapping.dragDelta(from: previous, to: location)
        model.apply(.dragMoved(dx: delta.dx, dy: delta.dy, time: event.timestamp, viewSize: size))
    }

    override func mouseUp(with event: NSEvent) {
        guard let model, lastDragLocation != nil else { return }
        lastDragLocation = nil
        NSCursor.pop()
        model.apply(.dragEnded(time: event.timestamp))
        startInertiaLinkIfNeeded(from: event.timestamp)
    }

    // MARK: Zoom

    override func scrollWheel(with event: NSEvent) {
        guard let model, !model.isEmpty else { return super.scrollWheel(with: event) }
        let notches = InputMapping.wheelNotches(
            scrollingDeltaY: Double(event.scrollingDeltaY),
            hasPreciseScrollingDeltas: event.hasPreciseScrollingDeltas)
        guard notches != 0 else { return }
        model.apply(.wheel(notches: notches))
    }

    override func magnify(with event: NSEvent) {
        guard let model, !model.isEmpty else { return super.magnify(with: event) }
        model.apply(.pinch(scale: InputMapping.pinchScale(magnification: Double(event.magnification))))
    }

    // MARK: Inertia

    /// Event timestamps and display-link timestamps share the host-time clock, so the first
    /// tick covers exactly the time since release.
    private func startInertiaLinkIfNeeded(from time: TimeInterval) {
        guard model?.viewer.isAnimating == true, inertiaLink == nil else { return }
        lastTickTime = time
        let link = displayLink(target: self, selector: #selector(inertiaTick(_:)))
        link.add(to: .main, forMode: .common)
        inertiaLink = link
    }

    @objc private func inertiaTick(_ link: CADisplayLink) {
        guard let model else { return stopInertiaLink() }
        // Clamped so a stalled frame (window moved to another display, app hidden) can't jump.
        let dt = min(max(link.timestamp - (lastTickTime ?? link.timestamp), 0), 0.1)
        lastTickTime = link.timestamp
        model.apply(.tick(dt: dt))
        if !model.viewer.isAnimating { stopInertiaLink() }
    }

    private func stopInertiaLink() {
        inertiaLink?.invalidate()
        inertiaLink = nil
        lastTickTime = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopInertiaLink() }
    }
}

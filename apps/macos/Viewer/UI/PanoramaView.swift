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

/// Turns pointer, scroll, pinch and key events into core intents (US-02 to US-05, US-09), and
/// ticks inertia and held arrow keys from a display link only while the core says it is animating.
final class InteractivePanoramaView: MTKView {
    weak var model: ViewerModel?

    private var lastDragLocation: CGPoint?
    private var animationLink: CADisplayLink?
    private var lastTickTime: CFTimeInterval?
    private var resignKeyObserver: (any NSObjectProtocol)?

    override var acceptsFirstResponder: Bool { true }

    /// A flat photo is static (D2): drag, zoom, keys and reset do nothing on it.
    private var hasPanorama: Bool { model?.viewer.panorama != nil }

    /// A partial panorama is constrained to the view size (camera.md §10), so the core hears of every change.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if let size = ViewSize(width: Double(newSize.width), height: Double(newSize.height)) {
            model?.apply(.resized(size))
        }
    }

    // MARK: Drag and double-click

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let model, hasPanorama else { return super.mouseDown(with: event) }
        stopAnimationLink()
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
        startAnimationLinkIfNeeded(from: event.timestamp)
    }

    // MARK: Zoom

    override func scrollWheel(with event: NSEvent) {
        guard let model, hasPanorama else { return super.scrollWheel(with: event) }
        let notches = InputMapping.wheelNotches(
            scrollingDeltaY: Double(event.scrollingDeltaY),
            hasPreciseScrollingDeltas: event.hasPreciseScrollingDeltas)
        guard notches != 0 else { return }
        model.apply(.wheel(notches: notches))
    }

    override func magnify(with event: NSEvent) {
        guard let model, hasPanorama else { return super.magnify(with: event) }
        model.apply(.pinch(scale: InputMapping.pinchScale(magnification: Double(event.magnification))))
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        guard let model, let action = KeyMapping.action(
            keyCode: event.keyCode, characters: event.characters, modifiers: event.modifierFlags)
        else { return super.keyDown(with: event) }
        switch action {
        case let .arrow(key):
            // Turning is driven by time on `tick`, not by OS key repeats (camera.md §7).
            guard !event.isARepeat else { return }
            model.apply(.arrowKeyDown(key))
            startAnimationLinkIfNeeded(from: event.timestamp)
        case let .zoom(zoom):
            model.apply(.keyZoom(zoom))
        case let .step(step):
            Task { await model.step(step) }
        }
    }

    override func keyUp(with event: NSEvent) {
        guard let model, case let .arrow(key)? = KeyMapping.action(
            keyCode: event.keyCode, characters: event.characters, modifiers: event.modifierFlags)
        else { return super.keyUp(with: event) }
        model.apply(.arrowKeyUp(key))
    }

    /// Escape leaves full screen (US-10). macOS doesn't do this by itself; outside full screen
    /// Escape is passed on as usual.
    override func cancelOperation(_ sender: Any?) {
        guard let window, window.styleMask.contains(.fullScreen) else { return super.cancelOperation(sender) }
        window.toggleFullScreen(sender)
    }

    /// Key-up goes to whoever has focus, so a key held while focus moves elsewhere would stay
    /// down for the core. Release them all when this view stops hearing keys.
    private func releaseHeldKeys() {
        guard let model else { return }
        for key in model.viewer.heldArrowKeys { model.apply(.arrowKeyUp(key)) }
    }

    override func resignFirstResponder() -> Bool {
        releaseHeldKeys()
        return super.resignFirstResponder()
    }

    // MARK: Inertia and held keys

    /// Event timestamps and display-link timestamps share the host-time clock, so the first
    /// tick covers exactly the time since release or key-down.
    private func startAnimationLinkIfNeeded(from time: TimeInterval) {
        guard model?.viewer.isAnimating == true, animationLink == nil else { return }
        lastTickTime = time
        let link = displayLink(target: self, selector: #selector(animationTick(_:)))
        link.add(to: .main, forMode: .common)
        animationLink = link
    }

    @objc private func animationTick(_ link: CADisplayLink) {
        advanceAnimation(to: link.timestamp)
    }

    /// One frame at host time `time`. Internal so tests can drive frames without a display.
    func advanceAnimation(to time: CFTimeInterval) {
        guard let model else { return stopAnimationLink() }
        // Clamped so a stalled frame (window moved to another display, app hidden) can't jump.
        let dt = min(max(time - (lastTickTime ?? time), 0), 0.1)
        lastTickTime = time
        model.apply(.tick(dt: dt))
        if !model.viewer.isAnimating { stopAnimationLink() }
    }

    /// True while frames are being ticked, for tests.
    var isAnimationRunning: Bool { animationLink != nil }

    private func stopAnimationLink() {
        animationLink?.invalidate()
        animationLink = nil
        lastTickTime = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer = resignKeyObserver { NotificationCenter.default.removeObserver(observer) }
        resignKeyObserver = nil
        guard let window else { return stopAnimationLink() }
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseHeldKeys() }
        }
        // Keys reach the photo without a click first (US-04).
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, window.firstResponder === window || window.firstResponder == nil else { return }
            window.makeFirstResponder(self)
        }
    }
}

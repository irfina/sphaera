import Foundation

/// The one open-photo session in a window (ARCHITECTURE.md §3). All view changes go through it.
///
/// A value type with synchronous transitions: the adapter asks the decoder for the photo
/// between `open(_:)` and `finishLoading(_:with:)`, so no access to the Viewer spans an `await`.
public struct Viewer: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case empty
        case loading(URL)
        case showing(Panorama)
    }

    /// Identifies one `open(_:)` call, so a late result from an earlier open is ignored.
    public struct LoadRequest: Equatable, Hashable, Sendable {
        public let id: Int
        public let url: URL
    }

    public enum Intent: Equatable, Sendable {
        case dragBegan(time: Double)
        case dragMoved(dx: Double, dy: Double, time: Double, viewSize: ViewSize)
        case dragEnded(time: Double)
        /// Wheel or scroll zoom in notches; positive zooms in (camera.md §6).
        case wheel(notches: Double)
        case pinch(scale: Double)
        case reset
        /// An arrow key went down (camera.md §7). OS key repeats are ignored; turning happens on `tick`.
        case arrowKeyDown(ArrowKey)
        case arrowKeyUp(ArrowKey)
        /// One "+" or "−" key-down event, including OS key repeats (camera.md §7).
        case keyZoom(KeyZoom)
        /// One animation frame of `dt` seconds; advances inertia and held arrow keys.
        /// The first `dt` after a key-down is measured from the key-down event.
        case tick(dt: Double)
    }

    private var pending: LoadRequest?
    private var nextRequestID = 0
    public private(set) var panorama: Panorama?
    /// The current view. Nil until a photo has been shown.
    public private(set) var view: Viewpoint?
    public private(set) var inertia: Inertia = .none
    private var drag: DragTracker?
    /// Arrow keys held now. Kept across opens, since the keys are still physically down.
    public private(set) var heldArrowKeys: Set<ArrowKey> = []
    /// The error from the most recent failed load, cleared by the next `open(_:)`.
    public private(set) var lastLoadError: PhotoDecodeError?

    public init() {}

    public var state: State {
        if let pending { return .loading(pending.url) }
        if let panorama { return .showing(panorama) }
        return .empty
    }

    /// True while the view changes without input, so the renderer must keep drawing.
    public var isAnimating: Bool { inertia.isActive || isKeyTurning }

    /// True while arrow keys turn the view, so the adapter keeps sending `tick`.
    public var isKeyTurning: Bool { !KeyDirection(held: heldArrowKeys).isNone }

    /// Starts loading a photo. The previous panorama, if any, stays visible and usable.
    public mutating func open(_ url: URL) -> LoadRequest {
        nextRequestID += 1
        let request = LoadRequest(id: nextRequestID, url: url)
        pending = request
        lastLoadError = nil
        inertia = .none
        drag = nil
        return request
    }

    /// Completes `request`. A failure keeps the previous state (US-12). Stale requests are ignored.
    public mutating func finishLoading(_ request: LoadRequest, with result: Result<Photo, PhotoDecodeError>) {
        guard request == pending else { return }
        pending = nil
        switch result {
        case .success(let photo):
            // Every photo is a full panorama in phase-01; US-06 adds detection.
            panorama = Panorama(photo: photo, projection: .full)
            view = Camera.reset(to: photo)
            inertia = .none
            drag = nil
        case .failure(let error):
            lastLoadError = error
        }
    }

    public mutating func apply(_ intent: Intent) {
        // Key state is tracked even with nothing shown, so a key released while loading isn't stuck.
        switch intent {
        case let .arrowKeyDown(key): heldArrowKeys.insert(key)
        case let .arrowKeyUp(key): heldArrowKeys.remove(key)
        default: break
        }
        guard let panorama, let current = view else { return }
        switch intent {
        case .dragBegan:
            inertia = .none
            drag = DragTracker()
        case let .dragMoved(dx, dy, time, viewSize):
            if drag == nil {
                inertia = .none
                drag = DragTracker()
            }
            drag?.record(dx: dx, dy: dy, at: time, view: current, viewSize: viewSize)
            view = Camera.drag(current, dx: dx, dy: dy, viewSize: viewSize)
        case let .dragEnded(time):
            if let velocity = drag?.releaseVelocity(at: time) {
                inertia = Inertia(velocity: velocity)
            }
            drag = nil
        case let .wheel(notches):
            // Zooming does not cancel inertia (camera.md §5).
            view = Camera.zoom(current, notches: notches)
        case let .pinch(scale):
            view = Camera.zoom(current, pinchScale: scale)
        case .reset:
            view = Camera.reset(to: panorama.photo)
            inertia = .none
            drag = nil
        case .arrowKeyDown:
            // Pressing an arrow key cancels drag inertia (camera.md §7).
            inertia = .none
        case .arrowKeyUp:
            // Releasing stops at once: there is no keyboard inertia.
            break
        case let .keyZoom(zoom):
            // Zooming does not cancel inertia (camera.md §5).
            view = Camera.keyZoom(current, zoom)
        case let .tick(dt):
            let turned = Camera.keyTurn(current, direction: KeyDirection(held: heldArrowKeys), dt: dt)
            let step = Camera.inertiaStep(turned, inertia, dt: dt)
            view = step.view
            inertia = step.inertia
        }
    }
}

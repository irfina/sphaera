import Foundation

/// The one open-photo session in a window (ARCHITECTURE.md §3). All view changes go through it.
///
/// A value type with synchronous transitions: the adapter asks the decoder for the photo
/// between `open(_:)` and `finishLoading(_:with:)`, so no access to the Viewer spans an `await`.
public struct Viewer: Equatable, Sendable {
    /// What a window shows once a photo has opened (detection.md §2).
    public enum Content: Equatable, Hashable, Sendable {
        case panorama(Panorama)
        case flat(FlatPhoto)

        public var photo: Photo {
            switch self {
            case let .panorama(panorama): panorama.photo
            case let .flat(flat): flat.photo
            }
        }
    }

    public enum State: Equatable, Sendable {
        case empty
        case loading(URL)
        case showing(Content)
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
        /// The view's size in points changed; a partial panorama is constrained again (camera.md §10).
        case resized(ViewSize)
        /// View › Show as Panorama: only for a photo detected as flat (detection.md §4).
        case showAsPanorama
        /// One animation frame of `dt` seconds; advances inertia and held arrow keys.
        /// The first `dt` after a key-down is measured from the key-down event.
        case tick(dt: Double)
    }

    /// The newest open, until its full image arrives.
    private var pending: LoadRequest?
    /// True once `pending` has shown a preview: it is then showing, not loading.
    private var pendingShowsPreview = false
    private var nextRequestID = 0
    public private(set) var content: Content?
    /// True while a flat photo is shown as a panorama by choice (detection.md §4, §6).
    public private(set) var isShownAsPanoramaByChoice = false
    /// The current view of a panorama. Nil with no photo, and for a flat photo (static, D2).
    public private(set) var view: Viewpoint?
    /// The latest view size in points, from `resized` or a drag. Nil until the adapter reports one.
    public private(set) var viewSize: ViewSize?
    public private(set) var inertia: Inertia = .none
    private var drag: DragTracker?
    /// Arrow keys held now. Kept across opens, since the keys are still physically down.
    public private(set) var heldArrowKeys: Set<ArrowKey> = []
    /// The error from the most recent failed load, cleared by the next `open(_:)`.
    public private(set) var lastLoadError: PhotoDecodeError?

    public init() {}

    public var state: State {
        if let pending, !pendingShowsPreview { return .loading(pending.url) }
        if let content { return .showing(content) }
        return .empty
    }

    public var panorama: Panorama? {
        if case let .panorama(panorama) = content { return panorama }
        return nil
    }

    public var photo: Photo? { content?.photo }

    /// What the info panel says (detection.md §6).
    public var shownAs: ShownAs? {
        switch content {
        case nil: nil
        case .flat: .flat
        case let .panorama(panorama):
            if isShownAsPanoramaByChoice { .panoramaByChoice }
            else if panorama.projection.crop != nil { .partialPanorama }
            else { .panorama }
        }
    }

    /// True for a flat photo not yet overridden, so View › Show as Panorama is enabled.
    public var canShowAsPanorama: Bool {
        if case .flat = content { return true }
        return false
    }

    /// True while a full image is still expected for a preview that is already shown.
    public var isAwaitingFullImage: Bool { pending != nil && pendingShowsPreview }

    /// True while the view changes without input, so the renderer must keep drawing.
    public var isAnimating: Bool { view != nil && (inertia.isActive || isKeyTurning) }

    /// True while arrow keys turn the view, so the adapter keeps sending `tick`.
    public var isKeyTurning: Bool { view != nil && !KeyDirection(held: heldArrowKeys).isNone }

    private var coverage: Coverage? {
        guard let crop = panorama?.projection.crop, let viewSize else { return nil }
        return Coverage(crop: crop, viewSize: viewSize)
    }

    /// Starts loading a photo. The previous photo, if any, stays visible and usable.
    public mutating func open(_ url: URL) -> LoadRequest {
        nextRequestID += 1
        let request = LoadRequest(id: nextRequestID, url: url)
        pending = request
        pendingShowsPreview = false
        lastLoadError = nil
        inertia = .none
        drag = nil
        return request
    }

    /// Shows a quick, downscaled decode of `request`'s photo (projection.md §8). The full image
    /// follows through `finishLoading`, which keeps the view. Returns false for a stale request.
    @discardableResult
    public mutating func showPreview(_ request: LoadRequest, photo: Photo) -> Bool {
        guard request == pending, !pendingShowsPreview else { return false }
        pendingShowsPreview = true
        show(photo)
        return true
    }

    /// Completes `request` with its full image. A failure keeps what was shown before (US-12);
    /// after a preview, that is the preview. Returns false for a stale request, which is ignored.
    @discardableResult
    public mutating func finishLoading(_ request: LoadRequest, with result: Result<Photo, PhotoDecodeError>) -> Bool {
        guard request == pending else { return false }
        let hadPreview = pendingShowsPreview
        pending = nil
        pendingShowsPreview = false
        switch result {
        case .success(let photo):
            // After a preview the metadata is the same, so the view stays where the user put it.
            if !hadPreview || photo != content?.photo { show(photo) }
        case .failure(let error):
            lastLoadError = error
        }
        return true
    }

    private mutating func show(_ photo: Photo) {
        switch PanoramaDetector.detect(photo) {
        case let .panorama(panorama): content = .panorama(panorama)
        case let .flat(flat): content = .flat(flat)
        }
        isShownAsPanoramaByChoice = false
        resetView()
    }

    private mutating func resetView() {
        view = panorama.map { Camera.defaultView(for: $0, viewSize: viewSize) }
        inertia = .none
        drag = nil
    }

    public mutating func apply(_ intent: Intent) {
        // Key state and size are tracked even with nothing shown, so a key released while
        // loading isn't stuck and the first photo opens constrained to the right size.
        switch intent {
        case let .arrowKeyDown(key): heldArrowKeys.insert(key)
        case let .arrowKeyUp(key): heldArrowKeys.remove(key)
        case let .resized(size): viewSize = size
        case let .dragMoved(_, _, _, size): viewSize = size
        case .showAsPanorama:
            if case let .flat(flat) = content {
                content = .panorama(Panorama(photo: flat.photo, projection: .full))
                isShownAsPanoramaByChoice = true
                resetView()
            }
            return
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
            view = Camera.drag(current, dx: dx, dy: dy, viewSize: viewSize, coverage: coverage)
        case let .dragEnded(time):
            if let velocity = drag?.releaseVelocity(at: time) {
                inertia = Inertia(velocity: velocity)
            }
            drag = nil
        case let .wheel(notches):
            // Zooming does not cancel inertia (camera.md §5).
            view = Camera.zoom(current, notches: notches, coverage: coverage)
        case let .pinch(scale):
            view = Camera.zoom(current, pinchScale: scale, coverage: coverage)
        case .reset:
            view = Camera.defaultView(for: panorama, viewSize: viewSize)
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
            view = Camera.keyZoom(current, zoom, coverage: coverage)
        case .resized:
            view = Camera.constrain(current, coverage)
        case .showAsPanorama:
            break
        case let .tick(dt):
            let turned = Camera.keyTurn(
                current, direction: KeyDirection(held: heldArrowKeys), dt: dt, coverage: coverage)
            let step = Camera.inertiaStep(turned, inertia, dt: dt, coverage: coverage)
            view = step.view
            inertia = step.inertia
        }
    }
}

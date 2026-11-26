import AppKit
import ViewerCore

/// AppKit event values → core inputs, as camera.md §4 and §6 define the conversions. Unit
/// conversions only: every viewing constant comes from ViewerCore (ARCHITECTURE.md §4).
enum InputMapping {
    /// camera.md §4 wants x right, y down. AppKit view coordinates have y up.
    static func dragDelta(from previous: CGPoint, to current: CGPoint) -> (dx: Double, dy: Double) {
        (Double(current.x - previous.x), -Double(current.y - previous.y))
    }

    /// camera.md §6: a mouse wheel reports notches; a trackpad reports points. The sign is used
    /// as the OS reports it, so the user's scroll-direction setting is respected.
    static func wheelNotches(scrollingDeltaY: Double, hasPreciseScrollingDeltas: Bool) -> Double {
        hasPreciseScrollingDeltas
            ? scrollingDeltaY / CameraConstants.preciseScrollPointsPerNotch
            : scrollingDeltaY
    }

    /// camera.md §6: s = 1 + magnification. Fingers apart is positive, which zooms in.
    static func pinchScale(magnification: Double) -> Double {
        1 + magnification
    }
}

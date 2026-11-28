import Foundation

/// What a partial panorama's view is kept inside: its crop area at the current view size
/// (camera.md §10). Full panoramas have no coverage and skip the clamp.
public struct Coverage: Equatable, Hashable, Sendable {
    public let crop: CropArea
    /// The view size in points.
    public let viewSize: ViewSize

    public init(crop: CropArea, viewSize: ViewSize) {
        self.crop = crop
        self.viewSize = viewSize
    }

    /// The result of a clamp, and whether it changed each axis (inertia stops that axis, §5).
    struct Clamped {
        let view: Viewpoint
        let yawClamped: Bool
        let pitchClamped: Bool
    }

    /// §10 for anything but a turn: zoom, resize, default view, reset.
    func constrain(_ view: Viewpoint) -> Viewpoint {
        let pitch = constrainPitch(view.pitch, fov: view.fov)
        guard let range = yawRange(pitch: pitch, fov: view.fov) else { return with(view, yaw: view.yaw, pitch: pitch) }
        if let centre = range.centre { return with(view, yaw: centre, pitch: pitch) }

        let o = Angle.normalise(view.yaw - crop.lonMin)
        if o >= range.low && o <= range.high { return with(view, yaw: view.yaw, pitch: pitch) }
        // Outside: to the nearer end, measured around the circle.
        let gapMiddle = crop.lonSpan + (360 - crop.lonSpan) / 2
        let clamped = (o < range.low || o >= gapMiddle) ? range.low : range.high
        return with(view, yaw: crop.lonMin + clamped, pitch: pitch)
    }

    /// §10 for a turn (drag, inertia, key turn): `previous` was inside, and `turned` is
    /// `previous` turned by `deltaYaw` (before normalising) with pitch already limited to ±90°.
    /// The turn is added without wrapping, so it can never jump the uncovered gap.
    func constrainTurn(from previous: Viewpoint, to turned: Viewpoint, deltaYaw: Double) -> Clamped {
        let pitch = constrainPitch(turned.pitch, fov: turned.fov)
        let pitchClamped = pitch != turned.pitch
        guard let range = yawRange(pitch: pitch, fov: turned.fov) else {
            return Clamped(view: with(turned, yaw: turned.yaw, pitch: pitch), yawClamped: false, pitchClamped: pitchClamped)
        }
        if let centre = range.centre {
            return Clamped(view: with(turned, yaw: centre, pitch: pitch), yawClamped: true, pitchClamped: pitchClamped)
        }

        var o0 = Angle.normalise(previous.yaw - crop.lonMin)
        // Rounding can put an edge view a hair to the left of lonMin, which reads as near 360.
        if o0 > crop.lonSpan + (360 - crop.lonSpan) / 2 { o0 -= 360 }
        let o = o0 + deltaYaw
        if o >= range.low && o <= range.high {
            return Clamped(view: with(turned, yaw: turned.yaw, pitch: pitch), yawClamped: false, pitchClamped: pitchClamped)
        }
        let clamped = Angle.clamp(o, range.low, range.high)
        return Clamped(view: with(turned, yaw: crop.lonMin + clamped, pitch: pitch), yawClamped: true, pitchClamped: pitchClamped)
    }

    private var tanV: (Double) -> Double {
        { fov in tan(Angle.radians(fov) / 2) * viewSize.height / viewSize.width }
    }

    /// Step 1: the top and bottom edge midpoints reach pitch ± halfV.
    private func constrainPitch(_ pitch: Double, fov: Double) -> Double {
        let halfV = Angle.degrees(atan(tanV(fov)))
        let lo = crop.latMin <= -90 ? -90 : crop.latMin + halfV
        let hi = crop.latMax >= 90 ? 90 : crop.latMax - halfV
        guard lo <= hi else { return (crop.latMin + crop.latMax) / 2 }
        return Angle.clamp(pitch, lo, hi)
    }

    private struct YawRange {
        let low: Double
        let high: Double
        /// Set when the crop is narrower than the view: the yaw that centres it.
        let centre: Double?
    }

    /// Step 2: the allowed offsets from lonMin, or nil when the crop goes all the way round.
    private func yawRange(pitch theta: Double, fov: Double) -> YawRange? {
        guard crop.lonSpan < 360 else { return nil }
        let tanH = tan(Angle.radians(fov) / 2)
        let t = Angle.radians(abs(theta))
        let e = Angle.degrees(atan2(tanH, cos(t) - tanV(fov) * sin(t)))
        if 2 * e >= crop.lonSpan {
            return YawRange(low: 0, high: 0, centre: crop.lonMin + crop.lonSpan / 2)
        }
        return YawRange(low: e, high: crop.lonSpan - e, centre: nil)
    }

    private func with(_ view: Viewpoint, yaw: Double, pitch: Double) -> Viewpoint {
        Viewpoint(clamping: yaw, pitch: pitch, fov: view.fov)
    }
}

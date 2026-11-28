import Foundation

/// An angular velocity in degrees per second.
public struct AngularVelocity: Equatable, Hashable, Sendable {
    public var yaw: Double
    public var pitch: Double

    public static let zero = AngularVelocity(yaw: 0, pitch: 0)

    public init(yaw: Double, pitch: Double) {
        self.yaw = yaw
        self.pitch = pitch
    }

    public var speed: Double { (yaw * yaw + pitch * pitch).squareRoot() }
}

/// Inertia after a drag (camera.md §5). Inactive once the velocity is zero.
public struct Inertia: Equatable, Hashable, Sendable {
    public let velocity: AngularVelocity
    /// Seconds since the inertia started.
    public let elapsed: Double

    public static let none = Inertia(velocity: .zero, elapsed: 0)

    public init(velocity: AngularVelocity, elapsed: Double = 0) {
        self.velocity = velocity
        self.elapsed = elapsed
    }

    public var isActive: Bool { velocity != .zero }
}

/// Pure camera functions from camera.md. Time is always passed in; nothing reads a clock.
public enum Camera {
    /// projection.md §4: the vertical FOV for a horizontal `fov` and a view size.
    public static func verticalFOV(_ fov: Double, viewSize: ViewSize) -> Double {
        let half = tan(Angle.radians(fov) / 2) * viewSize.height / viewSize.width
        return Angle.degrees(2 * atan(half))
    }

    /// The angle change a pointer delta produces, before clamping or normalising (camera.md §4).
    /// x is to the right and y is down.
    public static func dragDelta(
        _ view: Viewpoint, dx: Double, dy: Double, viewSize: ViewSize
    ) -> (yaw: Double, pitch: Double) {
        let yaw = -(dx / viewSize.width) * view.fov
        let pitch = (dy / viewSize.height) * verticalFOV(view.fov, viewSize: viewSize)
        return (yaw, pitch)
    }

    /// camera.md §4.
    public static func drag(_ view: Viewpoint, dx: Double, dy: Double, viewSize: ViewSize) -> Viewpoint {
        guard dx.isFinite, dy.isFinite else { return view }
        let delta = dragDelta(view, dx: dx, dy: dy, viewSize: viewSize)
        return Viewpoint(clamping: view.yaw + delta.yaw, pitch: view.pitch + delta.pitch, fov: view.fov)
    }

    /// camera.md §6, wheel and scroll. `notches` is positive for zooming in.
    public static func zoom(_ view: Viewpoint, notches z: Double) -> Viewpoint {
        guard z.isFinite else { return view }
        let fov = view.fov * pow(2, -z / CameraConstants.wheelNotchesPerHalving)
        return Viewpoint(clamping: view.yaw, pitch: view.pitch, fov: fov)
    }

    /// camera.md §6, pinch. `scale` > 1 means the fingers moved apart, which zooms in.
    public static func zoom(_ view: Viewpoint, pinchScale s: Double) -> Viewpoint {
        guard s.isFinite, s > 0 else { return view }
        return Viewpoint(clamping: view.yaw, pitch: view.pitch, fov: view.fov / s)
    }

    /// camera.md §5 "Step": exact integration, so results don't depend on frame rate.
    public static func inertiaStep(
        _ view: Viewpoint, _ inertia: Inertia, dt: Double
    ) -> (view: Viewpoint, inertia: Inertia) {
        guard inertia.isActive, dt.isFinite, dt > 0 else { return (view, inertia) }
        let tau = CameraConstants.inertiaTau
        let k = exp(-dt / tau)
        let travel = tau * (1 - k)
        let v = inertia.velocity

        let rawPitch = view.pitch + v.pitch * travel
        let next = Viewpoint(clamping: view.yaw + v.yaw * travel, pitch: rawPitch, fov: view.fov)
        let hitPitchLimit = next.pitch != rawPitch

        let velocity = AngularVelocity(yaw: v.yaw * k, pitch: hitPitchLimit ? 0 : v.pitch * k)
        let elapsed = inertia.elapsed + dt
        let stopped = velocity.speed < CameraConstants.inertiaStopSpeed
            || elapsed >= CameraConstants.inertiaMaxDuration
        return (next, Inertia(velocity: stopped ? .zero : velocity, elapsed: elapsed))
    }

    /// camera.md §7: one time step while arrow keys are held. Yaw wraps; pitch is clamped.
    public static func keyTurn(_ view: Viewpoint, direction: KeyDirection, dt: Double) -> Viewpoint {
        guard !direction.isNone, dt.isFinite, dt > 0 else { return view }
        let step = CameraConstants.keyTurnRate * dt
        return Viewpoint(
            clamping: view.yaw + Double(direction.x) * step,
            pitch: view.pitch + Double(direction.y) * step,
            fov: view.fov
        )
    }

    /// camera.md §7: one "+" or "−" key step; fov is clamped.
    public static func keyZoom(_ view: Viewpoint, _ zoom: KeyZoom) -> Viewpoint {
        let step = zoom == .zoomIn ? -CameraConstants.keyZoomStep : CameraConstants.keyZoomStep
        return Viewpoint(clamping: view.yaw, pitch: view.pitch, fov: view.fov + step)
    }

    /// camera.md §8: the default view for the photo. Callers also cancel inertia.
    public static func reset(to photo: Photo) -> Viewpoint {
        Viewpoint.default(for: photo.info.gpano)
    }
}

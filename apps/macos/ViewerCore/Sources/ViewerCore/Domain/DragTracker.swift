/// Records a drag's recent angle changes and turns them into a release velocity (camera.md §5).
public struct DragTracker: Equatable, Sendable {
    struct Sample: Equatable, Sendable {
        let time: Double
        let yaw: Double
        let pitch: Double
    }

    private(set) var samples: [Sample] = []

    public init() {}

    /// Records the angle change one pointer sample produced, measured before clamping.
    public mutating func record(dx: Double, dy: Double, at time: Double, view: Viewpoint, viewSize: ViewSize) {
        guard dx.isFinite, dy.isFinite, time.isFinite else { return }
        let delta = Camera.dragDelta(view, dx: dx, dy: dy, viewSize: viewSize)
        samples.append(Sample(time: time, yaw: delta.yaw, pitch: delta.pitch))
        // Release is never earlier than the newest sample, so anything older than the window
        // before it can never count again.
        let oldest = time - CameraConstants.velocityWindow
        samples.removeAll { $0.time < oldest }
    }

    /// The inertia velocity at release, or nil when the drag ends without inertia.
    public func releaseVelocity(at releaseTime: Double) -> AngularVelocity? {
        guard let last = samples.last, releaseTime - last.time <= CameraConstants.stillTime else {
            return nil
        }
        let start = releaseTime - CameraConstants.velocityWindow
        let window = samples.filter { $0.time >= start && $0.time <= releaseTime }
        guard window.count >= 2, let first = window.first, let newest = window.last else { return nil }
        let duration = newest.time - first.time
        guard duration > 0 else { return nil }

        var velocity = AngularVelocity(
            yaw: window.reduce(0) { $0 + $1.yaw } / duration,
            pitch: window.reduce(0) { $0 + $1.pitch } / duration
        )
        let speed = velocity.speed
        guard speed >= CameraConstants.inertiaMinStartSpeed else { return nil }
        if speed > CameraConstants.inertiaMaxStartSpeed {
            let scale = CameraConstants.inertiaMaxStartSpeed / speed
            velocity = AngularVelocity(yaw: velocity.yaw * scale, pitch: velocity.pitch * scale)
        }
        return velocity
    }
}

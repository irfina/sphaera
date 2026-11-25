import Foundation

/// Where the camera looks: camera.md §1. Angles in degrees; `fov` is horizontal.
///
/// The initialiser validates, so an invalid viewpoint cannot exist (ARCHITECTURE.md §4).
/// Yaw is normalised rather than rejected, because every yaw names a valid direction.
public struct Viewpoint: Equatable, Hashable, Sendable {
    public let yaw: Double
    public let pitch: Double
    public let fov: Double

    public enum Invalid: Error, Equatable, Sendable {
        case notFinite
        case pitchOutOfRange(Double)
        case fovOutOfRange(Double)
    }

    public init(yaw: Double, pitch: Double, fov: Double) throws(Invalid) {
        guard yaw.isFinite, pitch.isFinite, fov.isFinite else { throw .notFinite }
        guard (CameraConstants.pitchMin...CameraConstants.pitchMax).contains(pitch) else {
            throw .pitchOutOfRange(pitch)
        }
        guard (CameraConstants.fovMin...CameraConstants.fovMax).contains(fov) else {
            throw .fovOutOfRange(fov)
        }
        self.init(unchecked: yaw, pitch: pitch, fov: fov)
    }

    /// For Camera, which clamps before constructing. Values must be finite.
    init(clamping yaw: Double, pitch: Double, fov: Double) {
        self.init(
            unchecked: yaw,
            pitch: Angle.clamp(pitch, CameraConstants.pitchMin, CameraConstants.pitchMax),
            fov: Angle.clamp(fov, CameraConstants.fovMin, CameraConstants.fovMax)
        )
    }

    private init(unchecked yaw: Double, pitch: Double, fov: Double) {
        self.yaw = Angle.normalise(yaw)
        self.pitch = pitch
        self.fov = fov
    }

    /// The default view of camera.md §3.
    public static func `default`(for gpano: GPano?) -> Viewpoint {
        let yaw: Double
        if let initial = gpano?.initialViewHeadingDegrees {
            yaw = initial - (gpano?.poseHeadingDegrees ?? 0)
        } else {
            yaw = 0
        }
        return Viewpoint(clamping: yaw, pitch: 0, fov: CameraConstants.fovDefault)
    }
}

/// The size of the view in points. Both sides are finite and greater than zero.
public struct ViewSize: Equatable, Hashable, Sendable {
    public let width: Double
    public let height: Double

    /// Returns nil for an empty or non-finite size, such as a minimised window.
    public init?(width: Double, height: Double) {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        self.width = width
        self.height = height
    }
}

enum Angle {
    /// Maps any finite angle into [0, 360). Never returns 360 or −0.
    static func normalise(_ degrees: Double) -> Double {
        var r = degrees.truncatingRemainder(dividingBy: 360)
        if r < 0 { r += 360 }
        // A tiny negative remainder plus 360 can round to exactly 360.
        if r >= 360 { r -= 360 }
        return r == 0 ? 0 : r
    }

    static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    static func degrees(_ radians: Double) -> Double { radians * 180 / .pi }
}

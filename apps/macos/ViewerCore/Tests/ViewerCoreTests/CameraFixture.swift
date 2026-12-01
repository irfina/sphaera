import Foundation
@testable import ViewerCore

/// Decodes shared/fixtures/core-cases/camera.json, read in place so both cores share one copy.
struct CameraFixture: Decodable, Sendable {
    struct Tolerance: Decodable, Sendable {
        let degrees: Double
        let degreesPerSecond: Double
        let seconds: Double
    }

    struct Constants: Decodable, Sendable, Equatable {
        let fovMin, fovMax, fovDefault, pitchMin, pitchMax: Double
        let wheelNotchesPerHalving, preciseScrollPointsPerNotch: Double
        let webPixelsPerNotch, webLinesPerNotch, webPinchPixelsPerE: Double
        let velocityWindow, stillTime: Double
        let inertiaMinStartSpeed, inertiaMaxStartSpeed, inertiaTau, inertiaStopSpeed, inertiaMaxDuration: Double
        let keyTurnRate, keyZoomStep: Double
    }

    struct ViewValue: Decodable, Sendable {
        let yaw, pitch, fov: Double
        func make() throws -> Viewpoint { try Viewpoint(yaw: yaw, pitch: pitch, fov: fov) }
    }

    struct Size: Decodable, Sendable {
        let width, height: Double
        var viewSize: ViewSize { ViewSize(width: width, height: height)! }
    }

    struct Velocity: Decodable, Sendable {
        let yaw, pitch: Double
    }

    struct DragCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let before: ViewValue
        let dx, dy: Double
        let viewSize: Size
        let after: ViewValue
        var description: String { name }
    }

    struct WheelCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let before: ViewValue
        let z: Double
        let after: ViewValue
        var description: String { name }
    }

    struct PinchCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let before: ViewValue
        let scale: Double
        let after: ViewValue
        var description: String { name }
    }

    struct InertiaValue: Decodable, Sendable {
        let velocity: Velocity
        let elapsed: Double
        let active: Bool?
    }

    struct InertiaStepCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let before: ViewValue
        let inertia: InertiaValue
        let dt: Double
        let after: ViewValue
        let inertiaAfter: InertiaValue
        var description: String { name }
    }

    struct Sample: Decodable, Sendable {
        let t, dx, dy: Double
    }

    struct ReleaseCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let view: ViewValue
        let viewSize: Size
        let samples: [Sample]
        let releaseTime: Double
        let velocity: Velocity?
        var description: String { name }
    }

    struct GPanoValue: Decodable, Sendable {
        let poseHeadingDegrees: Double?
        let initialViewHeadingDegrees: Double?
    }

    struct DefaultViewCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let gpano: GPanoValue?
        let after: ViewValue
        var description: String { name }
    }

    struct Direction: Decodable, Sendable {
        let x, y: Int
    }

    struct KeyTurnCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let before: ViewValue
        let direction: Direction
        let dt: Double
        let after: ViewValue
        var description: String { name }
    }

    struct KeyZoomCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let before: ViewValue
        /// The character typed, as camera.md §7 maps it.
        let key: String
        let after: ViewValue
        var description: String { name }
    }

    struct Crop: Decodable, Sendable {
        let id: String?
        let lonMin, lonSpan, latMax, latSpan: Double
    }

    /// camera.md §10: one operation on a partial panorama. Fields depend on `op`.
    struct CoverageCase: Decodable, Sendable, CustomStringConvertible {
        let name: String
        let crop: Crop
        let before: ViewValue?
        let viewSize: Size
        let op: String
        let dx, dy, z, dt: Double?
        let key: String?
        let direction: Direction?
        let inertia: InertiaValue?
        let inertiaAfter: InertiaValue?
        let gpano: GPanoValue?
        let after: ViewValue
        var description: String { name }
    }

    let tolerance: Tolerance
    let constants: Constants
    let drag: [DragCase]
    let wheel: [WheelCase]
    let pinch: [PinchCase]
    let inertiaStep: [InertiaStepCase]
    let release: [ReleaseCase]
    let defaultView: [DefaultViewCase]
    let keyTurn: [KeyTurnCase]
    let keyZoom: [KeyZoomCase]
    let coverage: [CoverageCase]

    static let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // ViewerCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // ViewerCore
        .deletingLastPathComponent()  // macos
        .deletingLastPathComponent()  // apps
        .deletingLastPathComponent()  // repo root
        .appending(path: "shared/fixtures/core-cases/camera.json")

    static func load() throws -> CameraFixture {
        try JSONDecoder().decode(CameraFixture.self, from: Data(contentsOf: url))
    }

    /// Nil if the file is missing or malformed; `fixtureLoads` then fails with the reason.
    static let shared: CameraFixture? = try? load()
}

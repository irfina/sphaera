import Foundation
import Testing
@testable import ViewerCore

/// Runs every case in shared/fixtures/core-cases/camera.json (ARCHITECTURE.md §2 parity).
@Suite struct CameraCaseTests {
    static let fixture = CameraFixture.shared
    static var tol: Double { fixture?.tolerance.degrees ?? 1e-4 }
    static var velTol: Double { fixture?.tolerance.degreesPerSecond ?? 1e-4 }

    @Test func fixtureLoads() throws {
        let fixture = try CameraFixture.load()
        #expect(!fixture.drag.isEmpty)
        #expect(!fixture.wheel.isEmpty)
        #expect(!fixture.pinch.isEmpty)
        #expect(!fixture.inertiaStep.isEmpty)
        #expect(!fixture.release.isEmpty)
        #expect(!fixture.defaultView.isEmpty)
        #expect(!fixture.keyTurn.isEmpty)
        #expect(!fixture.keyZoom.isEmpty)
        #expect(!fixture.coverage.isEmpty)
    }

    @Test func constantsMatchTheSpecTable() throws {
        let c = try #require(Self.fixture).constants
        let code = CameraFixture.Constants(
            fovMin: CameraConstants.fovMin, fovMax: CameraConstants.fovMax,
            fovDefault: CameraConstants.fovDefault,
            pitchMin: CameraConstants.pitchMin, pitchMax: CameraConstants.pitchMax,
            wheelNotchesPerHalving: CameraConstants.wheelNotchesPerHalving,
            preciseScrollPointsPerNotch: CameraConstants.preciseScrollPointsPerNotch,
            webPixelsPerNotch: CameraConstants.webPixelsPerNotch,
            webLinesPerNotch: CameraConstants.webLinesPerNotch,
            webPinchPixelsPerE: CameraConstants.webPinchPixelsPerE,
            velocityWindow: CameraConstants.velocityWindow, stillTime: CameraConstants.stillTime,
            inertiaMinStartSpeed: CameraConstants.inertiaMinStartSpeed,
            inertiaMaxStartSpeed: CameraConstants.inertiaMaxStartSpeed,
            inertiaTau: CameraConstants.inertiaTau, inertiaStopSpeed: CameraConstants.inertiaStopSpeed,
            inertiaMaxDuration: CameraConstants.inertiaMaxDuration,
            keyTurnRate: CameraConstants.keyTurnRate, keyZoomStep: CameraConstants.keyZoomStep
        )
        #expect(code == c)
    }

    @Test(arguments: fixture?.drag ?? [])
    func drag(_ c: CameraFixture.DragCase) throws {
        let result = Camera.drag(try c.before.make(), dx: c.dx, dy: c.dy, viewSize: c.viewSize.viewSize)
        expectViewpoint(result, c.after)
    }

    @Test(arguments: fixture?.wheel ?? [])
    func wheel(_ c: CameraFixture.WheelCase) throws {
        expectViewpoint(Camera.zoom(try c.before.make(), notches: c.z), c.after)
    }

    @Test(arguments: fixture?.pinch ?? [])
    func pinch(_ c: CameraFixture.PinchCase) throws {
        expectViewpoint(Camera.zoom(try c.before.make(), pinchScale: c.scale), c.after)
    }

    @Test(arguments: fixture?.inertiaStep ?? [])
    func inertiaStep(_ c: CameraFixture.InertiaStepCase) throws {
        let start = Inertia(
            velocity: AngularVelocity(yaw: c.inertia.velocity.yaw, pitch: c.inertia.velocity.pitch),
            elapsed: c.inertia.elapsed
        )
        let (view, inertia) = Camera.inertiaStep(try c.before.make(), start, dt: c.dt)
        expectViewpoint(view, c.after)
        #expect(abs(inertia.velocity.yaw - c.inertiaAfter.velocity.yaw) <= Self.velTol)
        #expect(abs(inertia.velocity.pitch - c.inertiaAfter.velocity.pitch) <= Self.velTol)
        #expect(abs(inertia.elapsed - c.inertiaAfter.elapsed) <= (Self.fixture?.tolerance.seconds ?? 1e-9))
        if let active = c.inertiaAfter.active {
            #expect(inertia.isActive == active)
        }
    }

    @Test(arguments: fixture?.release ?? [])
    func release(_ c: CameraFixture.ReleaseCase) throws {
        let view = try c.view.make()
        var tracker = DragTracker()
        for s in c.samples {
            tracker.record(dx: s.dx, dy: s.dy, at: s.t, view: view, viewSize: c.viewSize.viewSize)
        }
        let velocity = tracker.releaseVelocity(at: c.releaseTime)
        if let expected = c.velocity {
            let v = try #require(velocity)
            #expect(abs(v.yaw - expected.yaw) <= Self.velTol)
            #expect(abs(v.pitch - expected.pitch) <= Self.velTol)
        } else {
            #expect(velocity == nil)
        }
    }

    @Test(arguments: fixture?.defaultView ?? [])
    func defaultView(_ c: CameraFixture.DefaultViewCase) throws {
        let gpano = c.gpano.map {
            GPano(poseHeadingDegrees: $0.poseHeadingDegrees, initialViewHeadingDegrees: $0.initialViewHeadingDegrees)
        }
        expectViewpoint(Viewpoint.default(for: gpano), c.after)

        // Reset (US-05) returns the same default view for a photo with this metadata.
        let photo = Photo(
            url: URL(fileURLWithPath: "/fixture.jpg"),
            info: try PhotoInfo(fileName: "fixture.jpg", pixelWidth: 2048, pixelHeight: 1024, gpano: gpano)
        )
        let panorama = Panorama(photo: photo, projection: .full)
        expectViewpoint(Camera.defaultView(for: panorama, viewSize: ViewSize(width: 1600, height: 900)), c.after)
    }

    @Test(arguments: fixture?.keyTurn ?? [])
    func keyTurn(_ c: CameraFixture.KeyTurnCase) throws {
        let direction = KeyDirection(x: c.direction.x, y: c.direction.y)
        expectViewpoint(Camera.keyTurn(try c.before.make(), direction: direction, dt: c.dt), c.after)
    }

    @Test(arguments: fixture?.keyZoom ?? [])
    func keyZoom(_ c: CameraFixture.KeyZoomCase) throws {
        let zoom = try #require(KeyZoom(character: c.key), "unmapped key \(c.key)")
        expectViewpoint(Camera.keyZoom(try c.before.make(), zoom), c.after)
    }

    /// camera.md §10: every operation on a partial panorama, through the Camera API.
    @Test(arguments: fixture?.coverage ?? [])
    func coverage(_ c: CameraFixture.CoverageCase) throws {
        let crop = try CropArea(lonMin: c.crop.lonMin, lonSpan: c.crop.lonSpan, latMax: c.crop.latMax, latSpan: c.crop.latSpan)
        let size = c.viewSize.viewSize
        let coverage = Coverage(crop: crop, viewSize: size)
        let before = try c.before?.make()
        let result: Viewpoint
        switch c.op {
        case "drag":
            let dx = try #require(c.dx), dy = try #require(c.dy)
            result = Camera.drag(try #require(before), dx: dx, dy: dy, viewSize: size, coverage: coverage)
        case "wheel":
            let z = try #require(c.z)
            result = Camera.zoom(try #require(before), notches: z, coverage: coverage)
        case "keyZoom":
            let zoom = try #require(c.key.flatMap(KeyZoom.init(character:)))
            result = Camera.keyZoom(try #require(before), zoom, coverage: coverage)
        case "keyTurn":
            let d = try #require(c.direction)
            let dt = try #require(c.dt)
            result = Camera.keyTurn(try #require(before), direction: KeyDirection(x: d.x, y: d.y),
                                    dt: dt, coverage: coverage)
        case "resize":
            result = Camera.constrain(try #require(before), coverage)
        case "inertiaStep":
            let i = try #require(c.inertia)
            let start = Inertia(velocity: AngularVelocity(yaw: i.velocity.yaw, pitch: i.velocity.pitch), elapsed: i.elapsed)
            let dt = try #require(c.dt)
            let step = Camera.inertiaStep(try #require(before), start, dt: dt, coverage: coverage)
            result = step.view
            let expected = try #require(c.inertiaAfter)
            #expect(abs(step.inertia.velocity.yaw - expected.velocity.yaw) <= Self.velTol)
            #expect(abs(step.inertia.velocity.pitch - expected.velocity.pitch) <= Self.velTol)
            #expect(abs(step.inertia.elapsed - expected.elapsed) <= (Self.fixture?.tolerance.seconds ?? 1e-9))
            if let active = expected.active { #expect(step.inertia.isActive == active) }
        case "defaultView":
            let gpano = c.gpano.map {
                GPano(poseHeadingDegrees: $0.poseHeadingDegrees, initialViewHeadingDegrees: $0.initialViewHeadingDegrees)
            }
            let photo = Photo(url: URL(fileURLWithPath: "/partial.jpg"),
                              info: try PhotoInfo(fileName: "partial.jpg", pixelWidth: 2400, pixelHeight: 1000, gpano: gpano))
            result = Camera.defaultView(for: Panorama(photo: photo, projection: .partial(crop)), viewSize: size)
        default:
            Issue.record("unknown op \(c.op)")
            return
        }
        expectViewpoint(result, c.after)
    }

    private func expectViewpoint(
        _ view: Viewpoint, _ expected: CameraFixture.ViewValue, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        // Yaw is compared on the circle, so 359.99999 matches 0.
        let yawDiff = abs(view.yaw - expected.yaw).truncatingRemainder(dividingBy: 360)
        #expect(min(yawDiff, 360 - yawDiff) <= Self.tol, "yaw \(view.yaw) ≠ \(expected.yaw)", sourceLocation: sourceLocation)
        #expect(abs(view.pitch - expected.pitch) <= Self.tol, "pitch \(view.pitch) ≠ \(expected.pitch)", sourceLocation: sourceLocation)
        #expect(abs(view.fov - expected.fov) <= Self.tol, "fov \(view.fov) ≠ \(expected.fov)", sourceLocation: sourceLocation)
    }
}

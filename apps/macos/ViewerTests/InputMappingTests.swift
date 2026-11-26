import CoreGraphics
import Testing
import ViewerCore
@testable import Sphaera

/// AppKit → core conversions (camera.md §4 and §6, phase-01 T8).
@Suite struct InputMappingTests {
    /// AppKit's y axis points up; the core wants y down, so moving the pointer up is negative dy.
    @Test func dragDeltaFlipsY() {
        let delta = InputMapping.dragDelta(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 25, y: 4))
        #expect(delta.dx == 15)
        #expect(delta.dy == 6)
    }

    /// Dragging the pointer down turns the view up (camera.md §4: the scene follows the pointer).
    @Test func draggingDownLooksUp() throws {
        let delta = InputMapping.dragDelta(from: CGPoint(x: 0, y: 100), to: CGPoint(x: 0, y: 50))
        let size = try #require(ViewSize(width: 800, height: 400))
        let view = Camera.drag(try Viewpoint(yaw: 0, pitch: 0, fov: 75), dx: delta.dx, dy: delta.dy, viewSize: size)
        #expect(view.pitch > 0)
    }

    @Test func mouseWheelReportsNotches() {
        #expect(InputMapping.wheelNotches(scrollingDeltaY: 2, hasPreciseScrollingDeltas: false) == 2)
        #expect(InputMapping.wheelNotches(scrollingDeltaY: -1, hasPreciseScrollingDeltas: false) == -1)
    }

    @Test func trackpadScrollIsScaledByTheCoreConstant() {
        let points = CameraConstants.preciseScrollPointsPerNotch
        #expect(InputMapping.wheelNotches(scrollingDeltaY: points, hasPreciseScrollingDeltas: true) == 1)
        #expect(InputMapping.wheelNotches(scrollingDeltaY: -points / 2, hasPreciseScrollingDeltas: true) == -0.5)
    }

    /// Scroll up (positive) zooms in; the sign is never inverted (camera.md §6).
    @Test func scrollUpZoomsIn() throws {
        let notches = InputMapping.wheelNotches(scrollingDeltaY: 1, hasPreciseScrollingDeltas: false)
        #expect(Camera.zoom(try Viewpoint(yaw: 0, pitch: 0, fov: 75), notches: notches).fov < 75)
    }

    @Test func pinchOutZoomsIn() throws {
        #expect(InputMapping.pinchScale(magnification: 0.5) == 1.5)
        let view = Camera.zoom(try Viewpoint(yaw: 0, pitch: 0, fov: 75), pinchScale: InputMapping.pinchScale(magnification: 0.5))
        #expect(abs(view.fov - 50) < 1e-9)
    }
}

import Foundation
import Testing
@testable import ViewerCore

/// US-04 in the core: key mapping (camera.md §7) and held keys driven by `tick`.
@Suite struct KeyboardTests {
    let size = ViewSize(width: 1600, height: 900)!
    let url = URL(fileURLWithPath: "/photos/a.jpg")

    func showing() throws -> Viewer {
        var viewer = Viewer()
        let request = viewer.open(url)
        let info = try PhotoInfo(fileName: "a.jpg", pixelWidth: 2048, pixelHeight: 1024, gpano: nil)
        viewer.finishLoading(request, with: .success(Photo(url: url, info: info)))
        return viewer
    }

    @Test(arguments: [
        ("+", KeyZoom.zoomIn), ("=", .zoomIn), ("-", .zoomOut), ("\u{2212}", .zoomOut),
    ])
    func zoomCharacters(_ character: String, _ zoom: KeyZoom) {
        #expect(KeyZoom(character: character) == zoom)
    }

    @Test(arguments: ["0", "a", "_", "", "++", " "])
    func otherCharactersAreNotZoomKeys(_ character: String) {
        #expect(KeyZoom(character: character) == nil)
    }

    @Test func heldKeysMakeADirection() {
        #expect(KeyDirection(held: []) == .none)
        #expect(KeyDirection(held: [.right]) == KeyDirection(x: 1, y: 0))
        #expect(KeyDirection(held: [.left, .down]) == KeyDirection(x: -1, y: -1))
        #expect(KeyDirection(held: [.left, .right, .up]) == KeyDirection(x: 0, y: 1))
        #expect(KeyDirection(held: Set(ArrowKey.allCases)) == .none)
        #expect(KeyDirection(x: 5, y: -3) == KeyDirection(x: 1, y: -1))
    }

    /// "Arrow keys turn the view": holding Right turns at KEY_TURN_RATE, whatever the frame rate.
    @Test func holdingRightTurnsAtTheKeyRate() throws {
        var viewer = try showing()
        viewer.apply(.arrowKeyDown(.right))
        #expect(viewer.isAnimating)
        for _ in 0..<30 { viewer.apply(.tick(dt: 1.0 / 60)) }
        #expect(abs(viewer.view!.yaw - 45) < 1e-9)

        var fast = try showing()
        fast.apply(.arrowKeyDown(.right))
        for _ in 0..<60 { fast.apply(.tick(dt: 1.0 / 120)) }
        #expect(abs(fast.view!.yaw - 45) < 1e-9)
    }

    @Test func keyRepeatDoesNotSpeedUpTurning() throws {
        var viewer = try showing()
        for _ in 0..<10 { viewer.apply(.arrowKeyDown(.up)) }
        viewer.apply(.tick(dt: 0.1))
        #expect(abs(viewer.view!.pitch - 9) < 1e-9)
    }

    @Test func releasingStopsAtOnce() throws {
        var viewer = try showing()
        viewer.apply(.arrowKeyDown(.left))
        viewer.apply(.tick(dt: 0.1))
        viewer.apply(.arrowKeyUp(.left))
        #expect(!viewer.isAnimating)
        let stopped = viewer.view
        viewer.apply(.tick(dt: 0.1))
        #expect(viewer.view == stopped)
        #expect(abs(stopped!.yaw - 351) < 1e-9)
    }

    @Test func releasingOneOfTwoKeysKeepsTurningTheOtherWay() throws {
        var viewer = try showing()
        viewer.apply(.arrowKeyDown(.left))
        viewer.apply(.arrowKeyDown(.right))
        viewer.apply(.tick(dt: 0.5))
        #expect(viewer.view!.yaw == 0)
        viewer.apply(.arrowKeyUp(.left))
        viewer.apply(.tick(dt: 0.5))
        #expect(abs(viewer.view!.yaw - 45) < 1e-9)
    }

    @Test func pitchStopsAtTheLimit() throws {
        var viewer = try showing()
        viewer.apply(.arrowKeyDown(.down))
        viewer.apply(.tick(dt: 2))
        #expect(viewer.view!.pitch == -90)
    }

    @Test func arrowKeyCancelsDragInertia() throws {
        var viewer = try showing()
        viewer.apply(.dragBegan(time: 0))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 0.00, viewSize: size))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 0.02, viewSize: size))
        viewer.apply(.dragEnded(time: 0.03))
        #expect(viewer.inertia.isActive)
        viewer.apply(.arrowKeyDown(.up))
        #expect(!viewer.inertia.isActive)
    }

    /// "Keys zoom the view": one step per key-down, clamped, inertia kept.
    @Test func zoomKeysStepTheFOV() throws {
        var viewer = try showing()
        viewer.apply(.keyZoom(.zoomIn))
        #expect(viewer.view!.fov == 65)
        viewer.apply(.keyZoom(.zoomOut))
        viewer.apply(.keyZoom(.zoomOut))
        #expect(viewer.view!.fov == 85)
        for _ in 0..<10 { viewer.apply(.keyZoom(.zoomIn)) }
        #expect(viewer.view!.fov == CameraConstants.fovMin)
    }

    @Test func zoomKeyDoesNotCancelInertia() throws {
        var viewer = try showing()
        viewer.apply(.dragBegan(time: 0))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 0.00, viewSize: size))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 0.02, viewSize: size))
        viewer.apply(.dragEnded(time: 0.03))
        viewer.apply(.keyZoom(.zoomIn))
        #expect(viewer.inertia.isActive)
    }

    @Test func keysReleasedWhileEmptyAreNotStuck() throws {
        var viewer = Viewer()
        viewer.apply(.arrowKeyDown(.right))
        viewer.apply(.arrowKeyUp(.right))
        #expect(viewer.heldArrowKeys.isEmpty)
        viewer.apply(.keyZoom(.zoomIn))
        #expect(viewer.view == nil)
    }
}

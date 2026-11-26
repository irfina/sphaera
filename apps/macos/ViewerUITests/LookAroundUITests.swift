import XCTest

/// US-02, US-03 and US-05 through real input events (phase-01 T8). The exact angles are
/// covered by the core's camera.json cases; these check that each input reaches the core and
/// moves the picture the right way. Feel (inertia, trackpad pinch) is a manual check.
@MainActor
final class LookAroundUITests: XCTestCase {
    private var app: XCUIApplication!
    private var panorama: XCUIElement!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let window = UITestSupport.open(UITestSupport.grid, in: app)
        panorama = UITestSupport.panorama(in: window)
        XCTAssertTrue(panorama.waitForExistence(timeout: 5))
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: self.panorama)) })
    }

    /// Drags a third of the width to the right: the scene moves with the pointer, so the
    /// red yaw-0 marker leaves the centre towards the right. Holding still before release
    /// means no inertia (US-02), so the marker stays where the drag left it.
    private func dragRight() {
        let start = panorama.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = panorama.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.5))
        start.click(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// US-02 "Dragging turns the view" (direction) and US-05 via the "0" key.
    func testDragMovesTheSceneWithThePointerAndZeroResets() {
        dragRight()
        // The scene followed the pointer: the marker moved right, by about the drag (a third
        // of the width, so to roughly 0.8; the mapping is linear in angle, not in pixels).
        var markerX: Double?
        XCTAssertTrue(UITestSupport.eventually {
            markerX = UITestSupport.redCentreX(of: self.panorama, y: 0.53)
            return (markerX ?? 0) > 0.7
        }, "red marker did not move right with the pointer: centre x \(String(describing: markerX))")

        app.typeKey("0", modifierFlags: [])
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: self.panorama)) },
                      "\"0\" did not reset the view")
    }

    /// US-05 via double-click and via View › Reset View.
    func testDoubleClickAndMenuReset() {
        dragRight()
        XCTAssertTrue(UITestSupport.eventually { !UITestSupport.isRed(UITestSupport.centreColour(of: self.panorama)) })
        panorama.doubleClick()
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: self.panorama)) },
                      "double-click did not reset the view")

        dragRight()
        XCTAssertTrue(UITestSupport.eventually { !UITestSupport.isRed(UITestSupport.centreColour(of: self.panorama)) })
        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Reset View"].click()
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: self.panorama)) },
                      "View › Reset View did not reset the view")
    }

    /// US-03: scrolling up zooms in. At fov 75 a point 12% of the width right of centre is
    /// about 10.4° off-axis, just outside the 10° red marker; zoomed in, it falls inside.
    /// XCUITest scrolls as a trackpad (precise deltas, in points): 120 pt is 3 notches.
    func testScrollUpZoomsIn() {
        let probe = { UITestSupport.colour(of: self.panorama, x: 0.62, y: 0.53) }
        XCTAssertFalse(UITestSupport.isRed(probe()), "probe point already red before zooming")
        panorama.scroll(byDeltaX: 0, deltaY: 120)
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(probe()) }, "scrolling up did not zoom in")
    }
}

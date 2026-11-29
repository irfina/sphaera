import XCTest

/// US-04, US-06 (override) and US-09 in the running app (phase-02 T8). XCUITest can't hold a
/// key down, so holding an arrow is covered by `KeyboardInputTests`; here a single "+" proves
/// keys reach the photo without a click first.
@MainActor
final class KeyboardAndBrowseUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// US-04 "Keys zoom the view", straight after File › Open, with no click on the photo.
    /// Same probe as `LookAroundUITests.testScrollUpZoomsIn`: zoomed in, it falls on the marker.
    func testPlusZoomsWithoutClickingFirst() {
        let app = UITestSupport.launch()
        let panorama = UITestSupport.panorama(in: UITestSupport.open(UITestSupport.grid, in: app))
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: panorama)) })
        let probe = { UITestSupport.colour(of: panorama, x: 0.62, y: 0.53) }
        XCTAssertFalse(UITestSupport.isRed(probe()))
        for _ in 0..<3 { app.typeKey("+", modifierFlags: []) }
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(probe()) }, "\"+\" did not zoom in")
    }

    /// US-09 "Next and previous": "]", "[", Page Down, Page Up and the Go menu. The fixtures
    /// folder in natural order has gpano-heading…, grid-2048x1024.png, grid-8192x4096.png.
    func testBracketsPageKeysAndGoMenuStepThroughTheFolder() {
        let app = UITestSupport.launch()
        UITestSupport.open(UITestSupport.grid, in: app)

        func expectTitle(_ title: String, after action: String) {
            XCTAssertTrue(app.windows[title].waitForExistence(timeout: 10), "\(action) did not show \(title)")
        }
        app.typeKey("]", modifierFlags: [])
        expectTitle("grid-8192x4096.png", after: "]")
        app.typeKey("[", modifierFlags: [])
        expectTitle("grid-2048x1024.png", after: "[")
        app.typeKey(.pageUp, modifierFlags: [])
        expectTitle("gpano-heading-2048x1024.jpg", after: "Page Up")
        app.typeKey(.pageDown, modifierFlags: [])
        expectTitle("grid-2048x1024.png", after: "Page Down")
        app.menuBars.menuBarItems["Go"].click()
        app.menuBars.menuItems["Next Photo"].click()
        expectTitle("grid-8192x4096.png", after: "Go › Next Photo")
        app.menuBars.menuBarItems["Go"].click()
        app.menuBars.menuItems["Previous Photo"].click()
        expectTitle("grid-2048x1024.png", after: "Go › Previous Photo")
    }

    /// US-09 "Ends of the sequence", both ways: the fixtures folder starts at
    /// aspect-2020x1000.png and ends at partial-2400x1000.jpg.
    func testSteppingWrapsAtBothEnds() {
        let app = UITestSupport.launch()
        UITestSupport.open(UITestSupport.panoramas.appending(path: "aspect-2020x1000.png"), in: app)
        app.typeKey("[", modifierFlags: [])
        XCTAssertTrue(app.windows["partial-2400x1000.jpg"].waitForExistence(timeout: 10), "first → last")
        app.typeKey("]", modifierFlags: [])
        XCTAssertTrue(app.windows["aspect-2020x1000.png"].waitForExistence(timeout: 10), "last → first")
    }

    /// US-07 "View is limited to the covered area": dragging far in every direction on the
    /// partial fixture (λ −140°…100°, φ −40°…60°) never brings the background into view at
    /// the edge the drag uncovers.
    func testDraggingAPartialPanoramaStopsAtItsEdges() {
        let app = UITestSupport.launch()
        let panorama = UITestSupport.panorama(in: UITestSupport.open(
            UITestSupport.panoramas.appending(path: "partial-2400x1000.jpg"), in: app))
        XCTAssertTrue(panorama.waitForExistence(timeout: 5))

        // (drag from, drag to, the edge point that would show background without the clamp)
        let cases: [(CGVector, CGVector, (x: Double, y: Double), String)] = [
            (CGVector(dx: 0.1, dy: 0.5), CGVector(dx: 0.9, dy: 0.5), (0.02, 0.5), "left"),
            (CGVector(dx: 0.9, dy: 0.5), CGVector(dx: 0.1, dy: 0.5), (0.98, 0.5), "right"),
            (CGVector(dx: 0.5, dy: 0.1), CGVector(dx: 0.5, dy: 0.9), (0.5, 0.02), "top"),
            (CGVector(dx: 0.5, dy: 0.9), CGVector(dx: 0.5, dy: 0.1), (0.5, 0.98), "bottom"),
        ]
        for (from, to, edge, name) in cases {
            for _ in 0..<3 {
                panorama.coordinate(withNormalizedOffset: from).click(
                    forDuration: 0.1, thenDragTo: panorama.coordinate(withNormalizedOffset: to),
                    withVelocity: .fast, thenHoldForDuration: 0.3)
            }
            let colour = UITestSupport.colour(of: panorama, x: edge.x, y: edge.y)
            XCTAssertFalse(UITestSupport.isBackground(colour), "background showed at the \(name) edge: \(String(describing: colour))")
        }
    }

    /// US-06 "Ordinary photo": View › Show as Panorama is offered only for a flat photo, and
    /// Reset View isn't, since a flat photo has no view (D2).
    func testShowAsPanoramaIsEnabledOnlyForAFlatPhoto() {
        let app = UITestSupport.launch()
        UITestSupport.open(UITestSupport.grid, in: app)
        app.menuBars.menuBarItems["View"].click()
        XCTAssertFalse(app.menuBars.menuItems["Show as Panorama"].isEnabled)
        XCTAssertTrue(app.menuBars.menuItems["Reset View"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])

        UITestSupport.open(UITestSupport.panoramas.appending(path: "flat-1600x1200.png"), in: app)
        app.menuBars.menuBarItems["View"].click()
        XCTAssertTrue(app.menuBars.menuItems["Show as Panorama"].isEnabled)
        XCTAssertFalse(app.menuBars.menuItems["Reset View"].isEnabled)
        app.menuBars.menuItems["Show as Panorama"].click()

        app.menuBars.menuBarItems["View"].click()
        XCTAssertFalse(app.menuBars.menuItems["Show as Panorama"].isEnabled)
        XCTAssertTrue(app.menuBars.menuItems["Reset View"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
    }
}

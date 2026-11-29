import XCTest

/// US-14 in the running app (phase-02 T10). Drop onto one of two windows can't be driven by
/// XCUITest and is a manual check; drop and File › Open share `ViewerModel.open`.
@MainActor
final class MultipleWindowsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = UITestSupport.launch()
    }

    /// Brings a window forward by its Window menu item, so nothing overlaps it in screenshots.
    private func bringForward(_ title: String) {
        app.menuBars.menuBarItems["Window"].click()
        app.menuBars.menuBarItems["Window"].menuItems[title].click()
    }

    private func dragRight(_ panorama: XCUIElement) {
        panorama.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click(
            forDuration: 0.1, thenDragTo: panorama.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// "Open a photo in a new window": the first window keeps its photo and its view.
    func testFileOpenFromAPhotoWindowOpensANewWindow() {
        let first = UITestSupport.open(UITestSupport.grid, in: app)
        let firstPanorama = UITestSupport.panorama(in: first)
        dragRight(firstPanorama)
        var markerX: Double?
        XCTAssertTrue(UITestSupport.eventually {
            markerX = UITestSupport.redCentreX(of: firstPanorama, y: 0.53); return (markerX ?? 0) > 0.7
        })

        let second = UITestSupport.open(UITestSupport.panoramas.appending(path: "grid-8192x4096.png"), in: app)
        XCTAssertEqual(app.windows.count, 2)
        XCTAssertTrue(UITestSupport.eventually {
            UITestSupport.isRed(UITestSupport.centreColour(of: UITestSupport.panorama(in: second)))
        }, "the new window is not in its default view")

        bringForward("grid-2048x1024.png")
        XCTAssertTrue(first.exists, "first window lost its photo")
        let after = UITestSupport.redCentreX(of: firstPanorama, y: 0.53)
        XCTAssertEqual(after ?? 0, markerX ?? 1, accuracy: 0.02, "first window's view changed")
    }

    /// "Open an empty new window".
    func testNewWindowIsEmpty() {
        UITestSupport.open(UITestSupport.grid, in: app)
        app.typeKey("n", modifierFlags: .command)
        let empty = app.windows["Sphaera"]
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        XCTAssertTrue(empty.staticTexts["Open a 360° photo"].exists)
        XCTAssertEqual(app.windows.count, 2)

        // File › Open in an empty window opens in that window.
        UITestSupport.open(UITestSupport.panoramas.appending(path: "grid-8192x4096.png"), in: app)
        XCTAssertEqual(app.windows.count, 2)
        XCTAssertFalse(app.windows["Sphaera"].exists)
    }

    /// "Windows are independent" and "Close one window".
    func testDraggingOneWindowLeavesTheOtherAndClosingOneKeepsTheOther() {
        let first = UITestSupport.open(UITestSupport.grid, in: app)
        let second = UITestSupport.open(UITestSupport.panoramas.appending(path: "grid-8192x4096.png"), in: app)
        let secondPanorama = UITestSupport.panorama(in: second)
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: secondPanorama)) })

        dragRight(secondPanorama)
        XCTAssertTrue(UITestSupport.eventually { (UITestSupport.redCentreX(of: secondPanorama, y: 0.53) ?? 0) > 0.7 })

        bringForward("grid-2048x1024.png")
        let firstPanorama = UITestSupport.panorama(in: first)
        XCTAssertTrue(UITestSupport.isRed(UITestSupport.centreColour(of: firstPanorama)),
                      "dragging the second window moved the first")

        bringForward("grid-8192x4096.png")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(second.waitForNonExistence(timeout: 10))
        XCTAssertTrue(first.exists)
        XCTAssertTrue(UITestSupport.isRed(UITestSupport.centreColour(of: firstPanorama)),
                      "closing the second window changed the first")
    }
}

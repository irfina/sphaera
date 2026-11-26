import XCTest

/// US-01 in the running app (phase-01 T7): the empty state, and File › Open through the real
/// open panel. Drag and drop from Finder can't be driven by XCUITest; it's a manual check in
/// VERIFICATION.md, and `ViewerModelTests` covers the code path it shares with File › Open.
@MainActor
final class OpenPhotoUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// US-01 "Empty state".
    func testEmptyStateShowsAPromptToOpenOrDrop() {
        let app = XCUIApplication()
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))

        XCTAssertTrue(window.staticTexts["Open a 360° photo"].exists)
        XCTAssertTrue(window.staticTexts["Choose File › Open, or drop a photo here."].exists)
        XCTAssertTrue(window.buttons["Open…"].exists)
        XCTAssertEqual(window.title, "Sphaera")
    }

    /// US-01 "Open from the File menu": the photo is shown in the default view, and the window
    /// title is the file name. The typed path contains "0", which also proves the bare "0"
    /// Reset View shortcut doesn't swallow typing in the open panel.
    func testFileOpenShowsThePhotoInTheDefaultView() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

        let window = UITestSupport.open(UITestSupport.grid, in: app)
        XCTAssertTrue(window.staticTexts["Open a 360° photo"].waitForNonExistence(timeout: 10))

        // Default view: yaw 0 puts the red marker at the centre (shared/fixtures/README.md).
        let panorama = UITestSupport.panorama(in: window)
        XCTAssertTrue(panorama.waitForExistence(timeout: 5))
        let centre = UITestSupport.centreColour(of: panorama)
        XCTAssertTrue(UITestSupport.isRed(centre), "centre is \(String(describing: centre)), expected the red yaw-0 marker")
    }
}

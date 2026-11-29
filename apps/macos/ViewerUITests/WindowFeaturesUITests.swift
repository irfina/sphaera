import AppKit
import XCTest

/// US-10, US-11 and US-12 in the running app (phase-02 T9). "No app chrome" in full screen is
/// a manual check: XCUITest can't reliably tell a hidden menu bar from a missing one.
@MainActor
final class WindowFeaturesUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// US-10 "Enter and leave full screen": View › Enter Full Screen fills the screen, Escape
    /// returns to the previous size, and the view direction is the same throughout.
    func testFullScreenAndEscapeKeepTheView() {
        let app = UITestSupport.launch()
        let window = UITestSupport.open(UITestSupport.grid, in: app)
        let panorama = UITestSupport.panorama(in: window)
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: panorama)) })
        let windowed = window.frame

        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Enter Full Screen"].click()
        let screen = NSScreen.main?.frame.size ?? .zero
        XCTAssertTrue(UITestSupport.eventually(timeout: 10) {
            window.frame.width >= screen.width - 1 && window.frame.height >= screen.height - 40
        }, "window \(window.frame) did not fill the screen \(screen)")
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: panorama)) },
                      "view direction changed entering full screen")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(UITestSupport.eventually(timeout: 10) { window.frame.size == windowed.size },
                      "Escape did not return to \(windowed.size): \(window.frame.size)")
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: panorama)) },
                      "view direction changed leaving full screen")
    }

    /// US-11 "Show information panel", and the panel following Next Photo.
    func testShowInfoListsTheFactsAndFollowsBrowsing() {
        let app = UITestSupport.launch()
        var window = UITestSupport.open(UITestSupport.panoramas.appending(path: "partial-2400x1000.jpg"), in: app)
        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Show Info"].click()

        // Windows are found by title, so the element is looked up again after browsing.
        func value(_ id: String) -> String? {
            let element = window.staticTexts["info.\(id)"]
            return element.waitForExistence(timeout: 5) ? element.value as? String ?? element.label : nil
        }
        XCTAssertEqual(value("fileName"), "partial-2400x1000.jpg")
        XCTAssertEqual(value("pixelSize"), "2400 × 1000 pixels")
        XCTAssertNotNil(value("fileSize"))
        XCTAssertTrue(value("captureDate")?.contains("2026") == true)
        XCTAssertEqual(value("cameraModel"), "Sphaera Synthetic Camera")
        XCTAssertEqual(value("shownAs"), "Partial panorama")

        app.typeKey("]", modifierFlags: [])
        window = app.windows["aspect-2020x1000.png"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue(UITestSupport.eventually { value("fileName") == "aspect-2020x1000.png" })
        XCTAssertEqual(value("shownAs"), "Panorama")
        XCTAssertFalse(window.staticTexts["info.cameraModel"].exists, "a photo without a camera model has no Camera row")
    }

    /// US-12 "Unsupported or corrupt file": stepping to a truncated photo names it, says why,
    /// and keeps the previous photo shown.
    func testADamagedPhotoIsNamedAndThePreviousOneStays() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sphaera-ui-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let good = dir.appending(path: "a-good.png")
        try FileManager.default.copyItem(at: UITestSupport.grid, to: good)
        let bytes = try Data(contentsOf: UITestSupport.grid)
        try bytes.prefix(bytes.count / 2).write(to: dir.appending(path: "b-broken.png"))

        let app = UITestSupport.launch()
        let window = UITestSupport.open(good, in: app)
        app.typeKey("]", modifierFlags: [])

        XCTAssertTrue(app.staticTexts["“b-broken.png” can't be opened"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["The file is damaged or incomplete."].exists)
        app.buttons["OK"].firstMatch.click()
        XCTAssertEqual(window.title, "a-good.png")
        XCTAssertTrue(UITestSupport.isRed(UITestSupport.centreColour(of: UITestSupport.panorama(in: window))))
    }
}

import AppKit
import ImageIO
import XCTest

/// US-15 through the real menu and save panel (phase-02 T11). The pixels, the untouched
/// original and write failures are checked in `ExportTests`.
@MainActor
final class ExportUITests: XCTestCase {
    private var app: XCUIApplication!
    private var dir: URL!

    override func setUp() async throws {
        continueAfterFailure = false
        dir = FileManager.default.temporaryDirectory.appending(path: "sphaera-ui-export-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        app = UITestSupport.launch()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func exportItem() -> XCUIElement {
        app.menuBars.menuBarItems["File"].click()
        return app.menuBars.menuItems["Export View…"]
    }

    /// "Nothing to export".
    func testExportIsUnavailableWithNoPhoto() {
        XCTAssertFalse(exportItem().isEnabled)
        app.typeKey(.escape, modifierFlags: [])
    }

    /// Opens the save panel with ⇧⌘E; returns its sheet once the suggested name is in place.
    private func openSavePanel(in window: XCUIElement) -> XCUIElement {
        app.typeKey("e", modifierFlags: [.command, .shift])
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        return sheet
    }

    /// "Export the view to a JPEG file": the suggested name, and a file at the view's size in
    /// pixels. The typed name contains "0" and "]", which are bare-key menu shortcuts: they
    /// must reach the name field (PLAN.md Scope notes).
    func testExportWritesAJPEGAtTheViewsPixelSize() throws {
        let window = UITestSupport.open(UITestSupport.grid, in: app)
        let panorama = UITestSupport.panorama(in: window)
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: panorama)) })

        let sheet = openSavePanel(in: window)
        let nameField = sheet.textFields.firstMatch
        XCTAssertEqual(nameField.value as? String, "grid-2048x1024-view.jpg")

        app.typeKey("a", modifierFlags: .command)
        app.typeText("view-0].jpg")
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeText(dir.path)
        app.typeKey(.return, modifierFlags: [])
        sheet.buttons["Save"].click()

        let url = dir.appending(path: "view-0].jpg")
        XCTAssertTrue(UITestSupport.eventually(timeout: 10) { FileManager.default.fileExists(atPath: url.path) },
                      "no file at \(url.path): \(String(describing: try? FileManager.default.contentsOfDirectory(atPath: dir.path)))")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let scale = window.screenshot().image.representations.first.map { Double($0.pixelsWide) / Double(window.frame.width) } ?? 2
        XCTAssertEqual(Double(image.width), Double(panorama.frame.width) * scale, accuracy: 1)
        XCTAssertEqual(Double(image.height), Double(panorama.frame.height) * scale, accuracy: 1)
        // The view is unchanged, and the export shows it: the red marker at its centre.
        XCTAssertTrue(UITestSupport.isRed(UITestSupport.centreColour(of: panorama)))
        XCTAssertTrue(UITestSupport.isRed(UITestSupport.rgb(of: image, x: Int(Double(image.width) * 0.53), y: Int(Double(image.height) * 0.53))))
    }

    /// "Cancel the export": nothing is written and the view is unchanged.
    func testCancelWritesNothing() throws {
        let window = UITestSupport.open(UITestSupport.grid, in: app)
        let panorama = UITestSupport.panorama(in: window)
        XCTAssertTrue(UITestSupport.eventually { UITestSupport.isRed(UITestSupport.centreColour(of: panorama)) })

        let sheet = openSavePanel(in: window)
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeText(dir.path)
        app.typeKey(.return, modifierFlags: [])
        sheet.buttons["Cancel"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))

        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
        XCTAssertTrue(UITestSupport.isRed(UITestSupport.centreColour(of: panorama)))
        XCTAssertTrue(exportItem().isEnabled, "Export View… stays available after a cancel")
        app.typeKey(.escape, modifierFlags: [])
    }
}

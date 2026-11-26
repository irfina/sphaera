import AppKit
import XCTest

/// US-01 in the running app (phase-01 T7): the empty state, and File › Open through the real
/// open panel. Drag and drop from Finder can't be driven by XCUITest; it's a manual check in
/// VERIFICATION.md, and `ViewerModelTests` covers the code path it shares with File › Open.
@MainActor
final class OpenPhotoUITests: XCTestCase {
    static let fixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // ViewerUITests
        .deletingLastPathComponent()  // macos
        .deletingLastPathComponent()  // apps
        .deletingLastPathComponent()  // repo root
        .appending(path: "shared/fixtures/panoramas/grid-2048x1024.png")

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
    /// title is the file name.
    func testFileOpenShowsThePhotoInTheDefaultView() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Open…"].click()

        // In the open panel, ⌘⇧G goes to a typed path; Return there selects the file.
        let openButton = app.buttons["Open"].firstMatch
        XCTAssertTrue(openButton.waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeText(Self.fixture.path)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(openButton.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        openButton.click()

        let window = app.windows[Self.fixture.lastPathComponent]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "window title is not the file name")
        XCTAssertTrue(window.staticTexts["Open a 360° photo"].waitForNonExistence(timeout: 10))

        // Default view: yaw 0 puts the red marker at the centre (shared/fixtures/README.md).
        // Sample just off centre, away from the grid lines that cross there.
        let panorama = window.descendants(matching: .any)["panorama"]
        XCTAssertTrue(panorama.waitForExistence(timeout: 5))
        let image = try XCTUnwrap(panorama.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let offset = image.width * 3 / 100
        let (r, g, b) = try XCTUnwrap(Self.rgb(of: image, x: image.width / 2 + offset, y: image.height / 2 + offset))
        XCTAssertTrue(r > 150 && g < 90 && b < 90, "centre is (\(r), \(g), \(b)), expected the red yaw-0 marker")
    }

    /// One pixel as sRGB 8-bit, whatever the screenshot's own format.
    static func rgb(of image: CGImage, x: Int, y: Int) -> (Int, Int, Int)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Shift the image so (x, y), counted from the top, lands on the 1×1 context.
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }
}

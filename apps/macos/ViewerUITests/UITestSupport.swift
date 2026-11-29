import AppKit
import XCTest

/// Shared steps for the UI tests: opening a fixture through File › Open and reading colours
/// off the rendered panorama.
@MainActor
enum UITestSupport {
    static let panoramas = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // ViewerUITests
        .deletingLastPathComponent()  // macos
        .deletingLastPathComponent()  // apps
        .deletingLastPathComponent()  // repo root
        .appending(path: "shared/fixtures/panoramas")

    static let grid = panoramas.appending(path: "grid-2048x1024.png")

    /// Launches the app and waits for its first window. Every UI test starts here.
    ///
    /// Saved window state is ignored, so windows left minimized or closed by a manual session
    /// can't change what a test sees. On 2026-11-29 the app launched under test with no
    /// visible window on three runs in a row, cause unknown (phase-02 STATE.md). If that
    /// happens again, the failure carries a screenshot and the app's state.
    @discardableResult
    static func launch(file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        if !app.windows.firstMatch.waitForExistence(timeout: 10) {
            XCTContext.runActivity(named: "No window after launch") { activity in
                let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                screenshot.name = "Screen with no Sphaera window"
                screenshot.lifetime = .keepAlways
                activity.add(screenshot)
            }
            XCTFail("No window after launch: app state \(app.state.rawValue) (4 = running in foreground), "
                    + "\(app.windows.count) windows", file: file, line: line)
        }
        return app
    }

    /// Opens `url` with File › Open… and the real open panel. Returns the photo's window.
    @discardableResult
    static func open(_ url: URL, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Open…"].click()

        // In the open panel, ⌘⇧G goes to a typed path; Return there selects the file.
        let openButton = app.buttons["Open"].firstMatch
        XCTAssertTrue(openButton.waitForExistence(timeout: 10), file: file, line: line)
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeText(url.path)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(openButton.wait(for: \.isEnabled, toEqual: true, timeout: 10), file: file, line: line)
        openButton.click()

        let window = app.windows[url.lastPathComponent]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "window title is not the file name", file: file, line: line)
        return window
    }

    static func panorama(in window: XCUIElement) -> XCUIElement {
        window.descendants(matching: .any)["panorama"]
    }

    /// The colour at a point given as fractions of the panorama's width and height from its
    /// top-left corner, as sRGB 0–255.
    static func colour(of panorama: XCUIElement, x: Double, y: Double) -> (r: Int, g: Int, b: Int)? {
        guard let image = panorama.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        return rgb(of: image, x: Int(Double(image.width) * x), y: Int(Double(image.height) * y))
    }

    /// Just off the centre, clear of the grid lines that cross there.
    static func centreColour(of panorama: XCUIElement) -> (r: Int, g: Int, b: Int)? {
        colour(of: panorama, x: 0.53, y: 0.53)
    }

    /// Where the red marker is along the row at `y`, as the mean x of its red pixels (0 = left
    /// edge, 1 = right edge). Nil when no red is in that row.
    static func redCentreX(of panorama: XCUIElement, y: Double) -> Double? {
        guard let image = panorama.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        let row = Int(Double(image.height) * y)
        let xs = stride(from: 0, to: image.width, by: 2).filter { isRed(rgb(of: image, x: $0, y: row)) }
        guard !xs.isEmpty else { return nil }
        return Double(xs.reduce(0, +)) / Double(xs.count) / Double(image.width)
    }

    static func isRed(_ c: (r: Int, g: Int, b: Int)?) -> Bool {
        guard let c else { return false }
        return c.r > 150 && c.g < 90 && c.b < 90
    }

    /// The renderer's background, sRGB (31, 31, 31) (projection.md §10), allowing for the
    /// screenshot's colour conversion.
    static func isBackground(_ c: (r: Int, g: Int, b: Int)?) -> Bool {
        guard let c else { return false }
        return [c.r, c.g, c.b].allSatisfy { abs($0 - 31) <= 4 }
    }

    /// Polls until `predicate` holds, for changes that land on the next frames.
    static func eventually(timeout: TimeInterval = 5, _ predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if predicate() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        } while Date() < deadline
        return false
    }

    /// One pixel as sRGB 8-bit, whatever the screenshot's own format.
    static func rgb(of image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int)? {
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

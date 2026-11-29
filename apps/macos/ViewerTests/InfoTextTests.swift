import Foundation
import Testing
import ViewerCore
@testable import Sphaera

/// US-11 wording (phase-02 T9). Locale-dependent parts are checked with a fixed locale.
@MainActor
@Suite struct InfoTextTests {
    @Test func rowsForAPhotoWithEverything() throws {
        var date = DateComponents(year: 2026, month: 11, day: 29, hour: 10, minute: 30, second: 0)
        date.timeZone = TimeZone(secondsFromGMT: 7 * 3600)
        let info = try PhotoInfo(fileName: "p.jpg", pixelWidth: 2400, pixelHeight: 1000,
                                 byteSize: 1_234_567, captureDate: date, cameraModel: "Cam")
        let rows = InfoText.rows(for: info, shownAs: .partialPanorama)
        #expect(rows.map(\.id) == ["fileName", "pixelSize", "fileSize", "captureDate", "cameraModel", "shownAs"])
        #expect(rows[0].value == "p.jpg")
        #expect(rows[1].value == "2400 × 1000 pixels")
        #expect(rows[4].value == "Cam")
        #expect(rows[5].value == "Partial panorama")
    }

    /// "when present": no capture date or camera row for a file without them.
    @Test func absentFactsHaveNoRow() throws {
        let info = try PhotoInfo(fileName: "g.png", pixelWidth: 2048, pixelHeight: 1024)
        #expect(InfoText.rows(for: info, shownAs: .panorama).map(\.id) == ["fileName", "pixelSize", "shownAs"])
    }

    /// detection.md §6.
    @Test func shownAsLabels() {
        #expect(InfoText.label(.panorama) == "Panorama")
        #expect(InfoText.label(.partialPanorama) == "Partial panorama")
        #expect(InfoText.label(.flat) == "Flat photo")
        #expect(InfoText.label(.panoramaByChoice) == "Panorama (shown as panorama by choice)")
    }

    /// The recorded wall-clock time is shown as is, whatever this Mac's time zone; a recorded
    /// offset is shown beside it.
    @Test func captureDateIsTheRecordedWallClockTime() throws {
        let locale = Locale(identifier: "en_US_POSIX")
        let floating = DateComponents(year: 2026, month: 11, day: 29, hour: 10, minute: 30, second: 5)
        let text = try #require(InfoText.captureDate(floating, locale: locale))
        #expect(text.contains("2026") && text.contains("10:30:05"), "\(text)")
        #expect(!text.contains("UTC"))

        var zoned = floating
        zoned.timeZone = TimeZone(secondsFromGMT: -(5 * 3600 + 30 * 60))
        let withZone = try #require(InfoText.captureDate(zoned, locale: locale))
        #expect(withZone.contains("10:30:05") && withZone.hasSuffix("(UTC−05:30)"), "\(withZone)")
    }

    /// The info panel follows the window's photo when browsing (model level; the panel reads it).
    @Test func modelInfoFollowsBrowsing() async throws {
        let model = ViewerModel()
        await model.open(ViewerModelTests.panoramas.appending(path: "partial-2400x1000.jpg"))
        #expect(model.viewer.shownAs == .partialPanorama)
        #expect(model.viewer.photo?.info.cameraModel == "Sphaera Synthetic Camera")
        await model.step(.next)
        #expect(model.viewer.photo?.info.fileName == "aspect-2020x1000.png")
        #expect(model.viewer.shownAs == .panorama)
    }

    /// The Viewpoint is untouched by a resize of a full panorama, as in a full-screen transition (US-10).
    @Test func resizingKeepsAFullPanoramasView() async throws {
        let model = ViewerModel()
        await model.open(ViewerModelTests.panoramas.appending(path: "grid-2048x1024.png"))
        model.apply(.keyZoom(.zoomIn))
        model.apply(.dragMoved(dx: 120, dy: 40, time: 0, viewSize: try #require(ViewSize(width: 800, height: 500))))
        let before = model.viewer.view
        model.apply(.resized(try #require(ViewSize(width: 1728, height: 1117))))
        model.apply(.resized(try #require(ViewSize(width: 800, height: 500))))
        #expect(model.viewer.view == before)
    }
}

import Foundation
import Testing
@testable import ViewerCore

/// Runs every case in shared/fixtures/core-cases/detection.json (detection.md §2–§3).
@Suite struct DetectionCaseTests {
    struct Fixture: Decodable, Sendable {
        struct Tolerance: Decodable, Sendable { let degrees: Double }
        struct GPanoValue: Decodable, Sendable {
            let projectionType: String?
            let poseHeadingDegrees, initialViewHeadingDegrees: Double?
            let fullPanoWidthPixels, fullPanoHeightPixels: Double?
            let croppedAreaImageWidthPixels, croppedAreaImageHeightPixels: Double?
            let croppedAreaLeftPixels, croppedAreaTopPixels: Double?

            var gpano: GPano {
                GPano(
                    projectionType: projectionType, poseHeadingDegrees: poseHeadingDegrees,
                    initialViewHeadingDegrees: initialViewHeadingDegrees,
                    fullPanoWidthPixels: fullPanoWidthPixels, fullPanoHeightPixels: fullPanoHeightPixels,
                    croppedAreaImageWidthPixels: croppedAreaImageWidthPixels,
                    croppedAreaImageHeightPixels: croppedAreaImageHeightPixels,
                    croppedAreaLeftPixels: croppedAreaLeftPixels, croppedAreaTopPixels: croppedAreaTopPixels)
            }
        }
        struct Crop: Decodable, Sendable { let lonMin, lonSpan, latMax, latSpan: Double }
        struct Expected: Decodable, Sendable {
            let kind: String
            let projection: String?
            let crop: Crop?
        }
        struct Case: Decodable, Sendable, CustomStringConvertible {
            let name: String
            let width, height: Int
            let gpano: GPanoValue?
            let expected: Expected
            var description: String { name }
        }
        let tolerance: Tolerance
        let cases: [Case]
    }

    static let url = CameraFixture.url.deletingLastPathComponent().appending(path: "detection.json")
    static let fixture: Fixture? = try? JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))

    @Test func fixtureLoads() throws {
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: Self.url))
        #expect(fixture.cases.count >= 14)
    }

    @Test(arguments: fixture?.cases ?? [])
    func detect(_ c: Fixture.Case) throws {
        let info = try PhotoInfo(fileName: "x.jpg", pixelWidth: c.width, pixelHeight: c.height, gpano: c.gpano?.gpano)
        let photo = Photo(url: URL(fileURLWithPath: "/x.jpg"), info: info)
        let tol = Self.fixture?.tolerance.degrees ?? 1e-4
        switch (PanoramaDetector.detect(photo), c.expected.kind) {
        case (.flat(let flat), "flat"):
            #expect(flat.photo == photo)
        case (.panorama(let panorama), "panorama"):
            #expect(panorama.photo == photo)
            switch (panorama.projection, c.expected.projection) {
            case (.full, "full"):
                break
            case (.partial(let crop), "partial"):
                let e = try #require(c.expected.crop)
                #expect(abs(crop.lonMin - e.lonMin) <= tol)
                #expect(abs(crop.lonSpan - e.lonSpan) <= tol)
                #expect(abs(crop.latMax - e.latMax) <= tol)
                #expect(abs(crop.latSpan - e.latSpan) <= tol)
            case (let got, let want):
                Issue.record("projection \(got), expected \(want ?? "nil")")
            }
        case (let got, let want):
            Issue.record("detected \(got), expected \(want)")
        }
    }

    @Test func cropAreaRejectsInvalidDegrees() {
        #expect(throws: CropArea.Invalid.lonSpanOutOfRange(0)) { try CropArea(lonMin: 0, lonSpan: 0, latMax: 0, latSpan: 10) }
        #expect(throws: CropArea.Invalid.lonSpanOutOfRange(361)) { try CropArea(lonMin: 0, lonSpan: 361, latMax: 0, latSpan: 10) }
        #expect(throws: CropArea.Invalid.latitudeOutOfRange) { try CropArea(lonMin: 0, lonSpan: 90, latMax: 91, latSpan: 10) }
        #expect(throws: CropArea.Invalid.latitudeOutOfRange) { try CropArea(lonMin: 0, lonSpan: 90, latMax: 0, latSpan: 91) }
        #expect(throws: CropArea.Invalid.notFinite) { try CropArea(lonMin: .nan, lonSpan: 90, latMax: 0, latSpan: 10) }
    }
}

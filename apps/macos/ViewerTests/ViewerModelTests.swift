import Foundation
import Testing
import ViewerCore
@testable import Sphaera

/// The window's model: opening (File › Open and drag and drop share `open`), title, failures,
/// and keeping the renderer in step with the core (phase-01 T7, US-01, US-05).
@MainActor
@Suite struct ViewerModelTests {
    nonisolated static let panoramas = MetalPanoramaRendererTests.fixtures.appending(path: "panoramas")

    @Test func startsEmpty() {
        let model = ViewerModel()
        #expect(model.isEmpty)
        #expect(model.title == "Sphaera")
    }

    @Test func openShowsThePhotoInTheDefaultView() async throws {
        let model = ViewerModel()
        await model.open(Self.panoramas.appending(path: "grid-2048x1024.png"))

        #expect(!model.isEmpty)
        #expect(model.title == "grid-2048x1024.png")
        #expect(model.viewer.view == (try Viewpoint(yaw: 0, pitch: 0, fov: 75)))
        let renderer = try #require(model.renderer)
        #expect(renderer.panorama == model.viewer.panorama)
        #expect(renderer.viewpoint == model.viewer.view)
    }

    /// US-08 "Something is visible quickly": a wide photo goes preview → full, and ends on
    /// the full-size texture in the view it opened with.
    @Test func aWidePhotoEndsOnTheFullImage() async throws {
        let model = ViewerModel()
        await model.open(Self.panoramas.appending(path: "grid-8192x4096.png"))
        #expect(!model.viewer.isAwaitingFullImage)
        #expect(model.viewer.photo?.info.pixelWidth == 8192)
        #expect(model.viewer.view == (try Viewpoint(yaw: 0, pitch: 0, fov: 75)))
        let renderer = try #require(model.renderer)
        #expect(renderer.textureWidth == 8192)
    }

    /// US-01 "Open by drag and drop": a new photo replaces the current one, in its own default view.
    @Test func openReplacesTheCurrentPhoto() async throws {
        let model = ViewerModel()
        await model.open(Self.panoramas.appending(path: "grid-2048x1024.png"))
        model.apply(.wheel(notches: 3))
        await model.open(Self.panoramas.appending(path: "gpano-heading-2048x1024.jpg"))

        #expect(model.title == "gpano-heading-2048x1024.jpg")
        #expect(model.viewer.view == (try Viewpoint(yaw: 90, pitch: 0, fov: 75)))
        #expect(model.renderer?.viewpoint == model.viewer.view)
    }

    @Test func aFailedOpenKeepsTheCurrentPhotoAndReportsIt() async throws {
        let model = ViewerModel()
        await model.open(Self.panoramas.appending(path: "grid-2048x1024.png"))
        let shown = model.viewer.panorama

        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-missing-\(UUID()).jpg")
        await model.open(url)

        #expect(model.viewer.panorama == shown)
        #expect(model.title == "grid-2048x1024.png")
        #expect(model.openFailure?.fileName == url.lastPathComponent)
        #expect(model.openFailure?.error == .missing)
    }

    @Test func aFailedFirstOpenStaysEmpty() async throws {
        let url = try TempImages.write(width: 8, height: 4, type: .tiff)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = ViewerModel()
        await model.open(url)

        #expect(model.isEmpty)
        #expect(model.openFailure?.error == .unsupportedFormat)
    }

    @Test func errorMessagesArePlain() {
        #expect(PhotoDecodeError.unsupportedFormat.message == "Sphaera opens JPEG, PNG and HEIC photos.")
        #expect(PhotoDecodeError.tooLarge(width: 20000, height: 10000).message.contains("20000 × 10000"))
    }
}

/// US-09 and US-06's override through the window's model (phase-02 T8).
@MainActor
@Suite struct BrowsingAndOverrideTests {
    /// Three generated photos named so natural order differs from plain string order.
    private static func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sphaera-browse-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in ["pano-2.png", "pano-10.png", "pano-1.png"] {
            let url = try TempImages.write(width: 64, height: 32, type: .png)
            try FileManager.default.moveItem(at: url, to: dir.appending(path: name))
        }
        try Data("notes".utf8).write(to: dir.appending(path: "notes.txt"))
        return dir
    }

    /// US-09 "Next and previous" and "Ends of the sequence".
    @Test func nextAndPreviousStepInNaturalOrderAndWrap() async throws {
        let dir = try Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = ViewerModel()
        await model.open(dir.appending(path: "pano-2.png"))
        #expect(model.canStep)

        model.apply(.wheel(notches: 3))
        await model.step(.next)
        #expect(model.title == "pano-10.png")
        #expect(model.viewer.view == (try Viewpoint(yaw: 0, pitch: 0, fov: 75)), "opens in its default view")
        #expect(model.renderer?.viewpoint == model.viewer.view)

        await model.step(.next)
        #expect(model.title == "pano-1.png", "wraps from the last to the first")
        await model.step(.previous)
        #expect(model.title == "pano-10.png")
    }

    /// folder.md §4: a member removed since the listing fails with the US-12 message, the
    /// current photo stays, and the next step goes past it.
    @Test func aMissingMemberIsReportedAndPassedNextTime() async throws {
        let dir = try Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = ViewerModel()
        await model.open(dir.appending(path: "pano-1.png"))
        try FileManager.default.removeItem(at: dir.appending(path: "pano-2.png"))

        await model.step(.next)
        #expect(model.title == "pano-1.png")
        #expect(model.openFailure?.fileName == "pano-2.png")
        #expect(model.openFailure?.error == .missing)
        await model.step(.next)
        #expect(model.title == "pano-10.png")
    }

    @Test func aPhotoAloneInItsFolderCannotStep() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sphaera-alone-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "only.png")
        try FileManager.default.moveItem(at: try TempImages.write(width: 64, height: 32, type: .png), to: url)
        let model = ViewerModel()
        await model.open(url)
        #expect(!model.canStep)
        await model.step(.next)
        #expect(model.title == "only.png")
    }

    /// US-06 "Ordinary photo": flat and static, and View › Show as Panorama shows the same
    /// pixels as a full panorama in its default view.
    @Test func showAsPanoramaOverridesAFlatPhoto() async throws {
        let model = ViewerModel()
        await model.open(ViewerModelTests.panoramas.appending(path: "flat-1600x1200.png"))
        #expect(!model.hasPanorama)
        #expect(model.viewer.canShowAsPanorama)
        #expect(model.viewer.view == nil)

        model.apply(.showAsPanorama)
        #expect(model.hasPanorama)
        #expect(!model.viewer.canShowAsPanorama)
        #expect(model.viewer.shownAs == .panoramaByChoice)
        #expect(model.renderer?.panorama == model.viewer.panorama)
        #expect(model.renderer?.viewpoint == model.viewer.view)
    }

    @Test func showAsPanoramaIsNotOfferedForAPanorama() async throws {
        let model = ViewerModel()
        await model.open(ViewerModelTests.panoramas.appending(path: "grid-2048x1024.png"))
        #expect(!model.viewer.canShowAsPanorama)
    }
}

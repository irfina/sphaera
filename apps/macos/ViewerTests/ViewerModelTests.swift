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

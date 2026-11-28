import Foundation
import Testing
@testable import ViewerCore

/// T3: detection, flat photos, the override, partial panoramas and previews, through `Viewer`.
@Suite struct ViewerContentTests {
    let size = ViewSize(width: 1600, height: 900)!
    let urlA = URL(fileURLWithPath: "/photos/a.jpg")
    let urlB = URL(fileURLWithPath: "/photos/b.jpg")
    /// detection.md §7 "partial": crop P.
    let partialGPano = GPano(
        projectionType: "equirectangular",
        fullPanoWidthPixels: 3600, fullPanoHeightPixels: 1800,
        croppedAreaImageWidthPixels: 2400, croppedAreaImageHeightPixels: 1000,
        croppedAreaLeftPixels: 400, croppedAreaTopPixels: 300)

    func photo(_ url: URL, _ width: Int, _ height: Int, gpano: GPano? = nil) throws -> Photo {
        Photo(url: url, info: try PhotoInfo(fileName: url.lastPathComponent, pixelWidth: width, pixelHeight: height, gpano: gpano))
    }

    func showing(_ photo: Photo, size: ViewSize? = nil) -> Viewer {
        var viewer = Viewer()
        if let size { viewer.apply(.resized(size)) }
        let request = viewer.open(photo.url)
        viewer.finishLoading(request, with: .success(photo))
        return viewer
    }

    /// US-06 "Ordinary photo": flat, static, and Show as Panorama is offered.
    @Test func ordinaryPhotoIsFlatAndStatic() throws {
        let flat = try photo(urlA, 1600, 1200)
        var viewer = showing(flat, size: size)
        #expect(viewer.state == .showing(.flat(FlatPhoto(photo: flat))))
        #expect(viewer.shownAs == .flat)
        #expect(viewer.canShowAsPanorama)
        #expect(viewer.view == nil)

        viewer.apply(.dragBegan(time: 0))
        viewer.apply(.dragMoved(dx: 100, dy: 0, time: 0.01, viewSize: size))
        viewer.apply(.wheel(notches: 2))
        viewer.apply(.keyZoom(.zoomIn))
        viewer.apply(.arrowKeyDown(.right))
        viewer.apply(.tick(dt: 0.5))
        viewer.apply(.reset)
        #expect(viewer.view == nil)
        #expect(!viewer.isAnimating)
        #expect(viewer.state == .showing(.flat(FlatPhoto(photo: flat))))
    }

    /// detection.md §4: the override shows a full panorama in its default view, until reopened.
    @Test func showAsPanoramaOverridesUntilReopened() throws {
        let flat = try photo(urlA, 1600, 1200)
        var viewer = showing(flat, size: size)
        viewer.apply(.showAsPanorama)
        #expect(viewer.panorama == Panorama(photo: flat, projection: .full))
        #expect(viewer.shownAs == .panoramaByChoice)
        #expect(!viewer.canShowAsPanorama)
        #expect(viewer.view == (try Viewpoint(yaw: 0, pitch: 0, fov: 75)))
        viewer.apply(.wheel(notches: 1))
        #expect(viewer.view?.fov != 75)

        let request = viewer.open(urlA)
        viewer.finishLoading(request, with: .success(flat))
        #expect(viewer.shownAs == .flat)
    }

    @Test func showAsPanoramaDoesNothingForAPanorama() throws {
        let pano = try photo(urlA, 2048, 1024)
        var viewer = showing(pano)
        viewer.apply(.wheel(notches: 1))
        let before = viewer.view
        viewer.apply(.showAsPanorama)
        #expect(viewer.shownAs == .panorama)
        #expect(viewer.view == before)
    }

    /// US-06 "Photo with GPano metadata" and "2:1 photo without metadata".
    @Test func panoramasAreDetected() throws {
        #expect(showing(try photo(urlA, 3000, 1000, gpano: GPano(projectionType: "equirectangular"))).shownAs == .panorama)
        #expect(showing(try photo(urlA, 2048, 1024)).shownAs == .panorama)
        #expect(showing(try photo(urlA, 2048, 1024, gpano: GPano(projectionType: "cylindrical"))).shownAs == .flat)
    }

    /// US-07: a partial panorama opens facing its crop centre and stays inside its crop.
    @Test func partialPanoramaIsPlacedAndLimited() throws {
        var viewer = showing(try photo(urlA, 2400, 1000, gpano: partialGPano), size: size)
        #expect(viewer.shownAs == .partialPanorama)
        #expect(abs(viewer.view!.yaw - 340) < 1e-9)

        // camera.md §10 "Drag stops at the right edge", via the Viewer.
        viewer.apply(.dragMoved(dx: -100_000, dy: 0, time: 0, viewSize: size))
        #expect(abs(viewer.view!.yaw - 62.5) < 1e-4)
        viewer.apply(.arrowKeyDown(.right))
        viewer.apply(.tick(dt: 1))
        #expect(abs(viewer.view!.yaw - 62.5) < 1e-4)
        viewer.apply(.arrowKeyUp(.right))

        // A narrower window can't reveal more: the resize pulls the view back inside.
        viewer.apply(.wheel(notches: -3))
        let wide = viewer.view!
        viewer.apply(.resized(ViewSize(width: 900, height: 1600)!))
        #expect(viewer.view != wide)
        #expect(abs(viewer.view!.pitch - 10) < 1e-4)
    }

    @Test func partialOpenedBeforeTheSizeIsKnownIsConstrainedOnResize() throws {
        var viewer = showing(try photo(urlA, 2400, 1000, gpano: partialGPano))
        viewer.apply(.reset)
        viewer.apply(.resized(ViewSize(width: 900, height: 1600)!))
        #expect(abs(viewer.view!.pitch - 10) < 1e-4)
    }

    @Test func inertiaStopsAtTheCropEdge() throws {
        var viewer = showing(try photo(urlA, 2400, 1000, gpano: partialGPano), size: size)
        viewer.apply(.dragMoved(dx: -100_000, dy: 0, time: 0, viewSize: size))
        viewer.apply(.dragBegan(time: 1))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 1.00, viewSize: size))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 1.02, viewSize: size))
        viewer.apply(.dragEnded(time: 1.03))
        #expect(viewer.isAnimating)
        viewer.apply(.tick(dt: 1.0 / 60))
        #expect(!viewer.isAnimating)
        #expect(abs(viewer.view!.yaw - 62.5) < 1e-4)
    }

    /// US-08 "Something is visible quickly": the preview shows, the full image keeps the view.
    @Test func previewThenFullKeepsTheView() throws {
        let pano = try photo(urlA, 16384, 8192)
        var viewer = Viewer()
        let request = viewer.open(urlA)
        let accepted = viewer.showPreview(request, photo: pano)
        #expect(accepted)
        #expect(viewer.state == .showing(.panorama(Panorama(photo: pano, projection: .full))))
        #expect(viewer.isAwaitingFullImage)
        viewer.apply(.dragMoved(dx: 200, dy: 100, time: 0, viewSize: size))
        let moved = viewer.view

        let finished = viewer.finishLoading(request, with: .success(pano))
        #expect(finished)
        #expect(viewer.view == moved)
        #expect(!viewer.isAwaitingFullImage)
    }

    @Test func lateResultsFromAnEarlierOpenAreIgnored() throws {
        var viewer = Viewer()
        let first = viewer.open(urlA)
        viewer.showPreview(first, photo: try photo(urlA, 2048, 1024))
        let second = viewer.open(urlB)
        let lateFull = viewer.finishLoading(first, with: .success(try photo(urlA, 2048, 1024)))
        let latePreview = viewer.showPreview(first, photo: try photo(urlA, 2048, 1024))
        #expect(!lateFull)
        #expect(!latePreview)
        #expect(viewer.state == .loading(urlB))
        let current = viewer.finishLoading(second, with: .success(try photo(urlB, 1600, 1200)))
        #expect(current)
        #expect(viewer.photo?.url == urlB)
    }

    @Test func fullDecodeFailingAfterAPreviewKeepsThePreview() throws {
        let pano = try photo(urlA, 2048, 1024)
        var viewer = Viewer()
        let request = viewer.open(urlA)
        viewer.showPreview(request, photo: pano)
        viewer.finishLoading(request, with: .failure(.damaged))
        #expect(viewer.photo == pano)
        #expect(viewer.lastLoadError == .damaged)
    }

    /// US-11: the info the panel shows.
    @Test func photoInfoCarriesTheNewFields() throws {
        let date = DateComponents(year: 2026, month: 5, day: 4, hour: 13, minute: 2, second: 1)
        let info = try PhotoInfo(fileName: "a.jpg", pixelWidth: 4, pixelHeight: 2, byteSize: 1234,
                                 captureDate: date, cameraModel: "  Synthetic Cam  ")
        #expect(info.byteSize == 1234)
        #expect(info.captureDate == date)
        #expect(info.cameraModel == "Synthetic Cam")
        #expect(try PhotoInfo(fileName: "a.jpg", pixelWidth: 4, pixelHeight: 2, cameraModel: "  ").cameraModel == nil)
        #expect(try PhotoInfo(fileName: "a.jpg", pixelWidth: 4, pixelHeight: 2, byteSize: -1).byteSize == nil)
    }
}

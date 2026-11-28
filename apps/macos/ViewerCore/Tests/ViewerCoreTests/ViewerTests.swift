import Foundation
import Testing
@testable import ViewerCore

@Suite struct ViewerTests {
    let size = ViewSize(width: 1600, height: 900)!
    let urlA = URL(fileURLWithPath: "/photos/a.jpg")
    let urlB = URL(fileURLWithPath: "/photos/b.jpg")

    func photo(_ url: URL, gpano: GPano? = nil) throws -> Photo {
        Photo(url: url, info: try PhotoInfo(
            fileName: url.lastPathComponent, pixelWidth: 2048, pixelHeight: 1024, gpano: gpano))
    }

    func showing(_ url: URL, gpano: GPano? = nil) throws -> Viewer {
        var viewer = Viewer()
        let request = viewer.open(url)
        viewer.finishLoading(request, with: .success(try photo(url, gpano: gpano)))
        return viewer
    }

    /// Drags left fast enough to leave inertia running.
    func fling(_ viewer: inout Viewer) {
        viewer.apply(.dragBegan(time: 0))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 0.00, viewSize: size))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 0.02, viewSize: size))
        viewer.apply(.dragEnded(time: 0.03))
    }

    @Test func startsEmpty() {
        let viewer = Viewer()
        #expect(viewer.state == .empty)
        #expect(viewer.view == nil)
    }

    @Test func openingGoesThroughLoadingToShowingAtTheDefaultView() throws {
        var viewer = Viewer()
        let request = viewer.open(urlA)
        #expect(viewer.state == .loading(urlA))
        let gpano = GPano(poseHeadingDegrees: 30, initialViewHeadingDegrees: 120)
        viewer.finishLoading(request, with: .success(try photo(urlA, gpano: gpano)))
        #expect(viewer.state == .showing(.panorama(Panorama(photo: try photo(urlA, gpano: gpano), projection: .full))))
        #expect(viewer.view == (try Viewpoint(yaw: 90, pitch: 0, fov: 75)))
    }

    @Test func failedLoadFromEmptyStaysEmpty() {
        var viewer = Viewer()
        let request = viewer.open(urlA)
        viewer.finishLoading(request, with: .failure(.damaged))
        #expect(viewer.state == .empty)
        #expect(viewer.lastLoadError == .damaged)
    }

    @Test func failedLoadKeepsThePreviousPanoramaAndView() throws {
        var viewer = try showing(urlA)
        viewer.apply(.wheel(notches: 2))
        let before = viewer.view
        let request = viewer.open(urlB)
        viewer.finishLoading(request, with: .failure(.tooLarge(width: 32768, height: 16384)))
        #expect(viewer.state == .showing(.panorama(Panorama(photo: try photo(urlA), projection: .full))))
        #expect(viewer.view == before)
    }

    @Test func aStaleLoadResultIsIgnored() throws {
        var viewer = Viewer()
        let first = viewer.open(urlA)
        let second = viewer.open(urlB)
        viewer.finishLoading(first, with: .success(try photo(urlA)))
        #expect(viewer.state == .loading(urlB))
        viewer.finishLoading(second, with: .success(try photo(urlB)))
        #expect(viewer.panorama?.photo.url == urlB)
    }

    @Test func intentsDoNothingWithoutAPanorama() {
        var viewer = Viewer()
        viewer.apply(.wheel(notches: 1))
        viewer.apply(.reset)
        #expect(viewer.view == nil)
    }

    /// US-05 "Reset to the default view".
    @Test func resetReturnsToTheDefaultViewAndStopsInertia() throws {
        var viewer = try showing(urlA, gpano: GPano(initialViewHeadingDegrees: 45))
        viewer.apply(.dragBegan(time: 0))
        for i in 0..<4 {
            viewer.apply(.dragMoved(dx: -40, dy: 20, time: Double(i) * 0.02, viewSize: size))
        }
        viewer.apply(.dragEnded(time: 0.07))
        viewer.apply(.pinch(scale: 1.5))
        #expect(viewer.isAnimating)
        #expect(viewer.view != (try Viewpoint(yaw: 45, pitch: 0, fov: 75)))

        viewer.apply(.reset)
        #expect(viewer.view == (try Viewpoint(yaw: 45, pitch: 0, fov: 75)))
        #expect(!viewer.isAnimating)
    }

    /// US-02 "Inertia after release": a fast fling keeps turning, then settles within a second.
    @Test func fastFlingSettlesWithinOneSecond() throws {
        var viewer = try showing(urlA)
        viewer.apply(.dragBegan(time: 0))
        for i in 0..<5 {
            viewer.apply(.dragMoved(dx: -400, dy: 0, time: Double(i) * 0.01, viewSize: size))
        }
        viewer.apply(.dragEnded(time: 0.045))
        #expect(viewer.isAnimating)

        var frames = 0
        while viewer.isAnimating && frames < 1000 {
            let before = viewer.view
            viewer.apply(.tick(dt: 1.0 / 60))
            #expect(viewer.view != before)
            frames += 1
        }
        #expect(Double(frames) / 60 <= CameraConstants.inertiaMaxDuration + 1e-9)
    }

    @Test func releaseWithoutMovingStopsAtOnce() throws {
        var viewer = try showing(urlA)
        viewer.apply(.dragBegan(time: 0))
        viewer.apply(.dragMoved(dx: -100, dy: 0, time: 0.01, viewSize: size))
        viewer.apply(.dragEnded(time: 0.5))
        #expect(!viewer.isAnimating)
    }

    @Test func newDragCancelsInertiaButZoomDoesNot() throws {
        var viewer = try showing(urlA)
        fling(&viewer)
        #expect(viewer.isAnimating)
        viewer.apply(.wheel(notches: 1))
        #expect(viewer.isAnimating)
        viewer.apply(.dragBegan(time: 0.1))
        #expect(!viewer.isAnimating)
    }

    @Test func openingAnotherPhotoCancelsInertia() throws {
        var viewer = try showing(urlA)
        fling(&viewer)
        #expect(viewer.isAnimating)
        _ = viewer.open(urlB)
        #expect(!viewer.isAnimating)
    }
}

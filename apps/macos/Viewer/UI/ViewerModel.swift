import Foundation
import Observation
import ViewerCore

/// One window's viewer: the core `Viewer`, plus the adapters that decode and draw for it.
///
/// A thin shell (ARCHITECTURE.md §4): it forwards to the core and pushes the resulting Viewpoint
/// to the renderer. It holds no viewing rules of its own.
@MainActor
@Observable
final class ViewerModel {
    private(set) var viewer = Viewer()
    /// Nil when this Mac has no usable Metal device; the window then says so.
    @ObservationIgnored let renderer: MetalPanoramaRenderer?
    @ObservationIgnored private let decoder = ImageIODecoder()
    /// The newest open request, so a slow decode that finishes late doesn't reach the renderer.
    @ObservationIgnored private var latestRequest: Viewer.LoadRequest?

    var isImporterPresented = false
    /// The failed open to report, with the file name. Cleared when the alert is dismissed.
    var openFailure: OpenFailure?

    struct OpenFailure: Identifiable, Equatable {
        let id = UUID()
        let fileName: String
        let error: PhotoDecodeError
    }

    init() {
        renderer = try? MetalPanoramaRenderer()
    }

    var title: String { viewer.photo?.info.fileName ?? "Sphaera" }
    var isEmpty: Bool { viewer.state == .empty }
    var isLoading: Bool {
        if case .loading = viewer.state { return true }
        return false
    }

    /// File › Open and drag and drop both end here (US-01). The new photo replaces the current
    /// one in its default view; a failure keeps the current one (core invariant, US-12).
    func open(_ url: URL) async {
        await load(viewer.open(url))
    }

    /// Decodes `request`: a preview first for a wide photo (US-08 "Something is visible quickly"),
    /// then the full image, which the core shows without moving the view.
    private func load(_ request: Viewer.LoadRequest) async {
        latestRequest = request
        // A failed preview is not reported: the full decode fails the same way and says why.
        if let preview = try? await decoder.decodePreview(request.url), request == latestRequest,
           viewer.showPreview(request, photo: preview.photo) {
            upload(preview.image)
            syncRenderer()
        }
        guard request == latestRequest else { return }

        let result: Result<DecodedPhoto<PixelBuffer>, PhotoDecodeError>
        do {
            result = .success(try await decoder.decode(request.url))
        } catch {
            result = .failure(error)
        }
        guard request == latestRequest else { return }
        latestRequest = nil

        viewer.finishLoading(request, with: result.map(\.photo))
        switch result {
        case .success(let decoded):
            upload(decoded.image)
        case .failure(let error):
            openFailure = OpenFailure(fileName: request.url.lastPathComponent, error: error)
        }
        syncRenderer()
    }

    /// Sends the shown photo's pixels to the renderer. The decoded pixels go out of scope after
    /// this, so only the texture remains.
    private func upload(_ image: PixelBuffer) {
        // Until T6 draws flat photos, a flat one is drawn as a full panorama (interim).
        switch viewer.content {
        case let .panorama(panorama)?: renderer?.show(panorama, image: image)
        case let .flat(flat)?: renderer?.show(Panorama(photo: flat.photo, projection: .full), image: image)
        case nil: break
        }
    }

    /// Input from the window (T8). The core decides the new view; the renderer follows.
    func apply(_ intent: Viewer.Intent) {
        viewer.apply(intent)
        syncRenderer()
    }

    private func syncRenderer() {
        if let view = viewer.view {
            renderer?.draw(view)
        } else if case .flat = viewer.content {
            // Interim until T6's flat mode: a fixed view of the stand-in full panorama.
            renderer?.draw(Viewpoint.default(for: nil))
        }
    }
}

extension PhotoDecodeError {
    /// Plain wording for phase-01. US-12 (phase-02) owns the full error experience.
    var message: String {
        switch self {
        case .damaged:
            "The file is damaged or incomplete."
        case .missing:
            "The file is no longer there. It may have been moved or deleted."
        case .noPermission:
            "You don't have permission to read this file."
        case .unsupportedFormat:
            "Sphaera opens JPEG, PNG and HEIC photos."
        case let .tooLarge(width, height):
            "This photo is \(width) × \(height) pixels. Sphaera opens photos up to \(ImageIODecoder.maxSide) pixels on a side and \(ImageIODecoder.maxSide) × \(ImageIODecoder.maxSide / 2) pixels in all."
        }
    }
}

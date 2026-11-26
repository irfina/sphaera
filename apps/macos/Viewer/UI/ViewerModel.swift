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

    var title: String { viewer.panorama?.photo.info.fileName ?? "Sphaera" }
    var isEmpty: Bool { viewer.state == .empty }
    var isLoading: Bool {
        if case .loading = viewer.state { return true }
        return false
    }

    /// File › Open and drag and drop both end here (US-01). The new photo replaces the current
    /// one in its default view; a failure keeps the current one (core invariant, US-12).
    func open(_ url: URL) async {
        let request = viewer.open(url)
        latestRequest = request
        let result: Result<DecodedPhoto<PixelBuffer>, PhotoDecodeError>
        do {
            result = .success(try await decoder.decode(url))
        } catch {
            result = .failure(error)
        }
        guard request == latestRequest else { return }
        latestRequest = nil

        viewer.finishLoading(request, with: result.map(\.photo))
        switch result {
        case .success(let decoded):
            if let panorama = viewer.panorama {
                // The decoded pixels go out of scope after this, so only the texture remains.
                renderer?.show(panorama, image: decoded.image)
            }
        case .failure(let error):
            openFailure = OpenFailure(fileName: url.lastPathComponent, error: error)
        }
        syncRenderer()
    }

    /// Input from the window (T8). The core decides the new view; the renderer follows.
    func apply(_ intent: Viewer.Intent) {
        viewer.apply(intent)
        syncRenderer()
    }

    private func syncRenderer() {
        if let view = viewer.view { renderer?.draw(view) }
    }
}

extension PhotoDecodeError {
    /// Plain wording for phase-01. US-12 (phase-02) owns the full error experience.
    var message: String {
        switch self {
        case .unreadable:
            "The file can't be read. It may be damaged or no longer available."
        case .unsupportedFormat:
            "Sphaera opens JPEG, PNG and HEIC photos."
        case let .tooLarge(width, height):
            "This photo is \(width) × \(height) pixels. Sphaera opens photos up to \(ImageIODecoder.maxDimension) pixels on each side."
        }
    }
}

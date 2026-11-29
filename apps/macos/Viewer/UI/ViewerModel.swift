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
    @ObservationIgnored private let folderReader: any FolderReader
    /// The newest open request, so a slow decode that finishes late doesn't reach the renderer.
    @ObservationIgnored private var latestRequest: Viewer.LoadRequest?

    var isImporterPresented = false
    /// View › Show Info (US-11). Per window; stays open while browsing.
    var isInfoShown = false
    /// The failed open to report, with the file name. Cleared when the alert is dismissed.
    var openFailure: OpenFailure?

    /// The failed export to report, with the chosen file name (US-15).
    var exportFailure: ExportFailure?
    /// True while the export save panel is up: its text field must get every key, so the
    /// bare-key menu items step aside (PLAN.md Scope notes).
    var isExportPanelShown = false

    struct ExportFailure: Identifiable, Equatable {
        let id = UUID()
        let fileName: String
        let error: ExportError
    }

    struct OpenFailure: Identifiable, Equatable {
        let id = UUID()
        let fileName: String
        let error: PhotoDecodeError
    }

    init(folderReader: any FolderReader = FileManagerFolderReader()) {
        renderer = try? MetalPanoramaRenderer()
        self.folderReader = folderReader
    }

    var title: String { viewer.photo?.info.fileName ?? "Sphaera" }
    var isEmpty: Bool { viewer.state == .empty }
    /// False with no photo and for a flat photo, which is static (D2).
    var hasPanorama: Bool { viewer.panorama != nil }
    /// True when the shown photo's folder has another photo to step to (US-09).
    var canStep: Bool { (viewer.sequence?.members.count ?? 0) > 1 }
    var isLoading: Bool {
        if case .loading = viewer.state { return true }
        return false
    }

    /// File › Open and drag and drop both end here (US-01). The new photo replaces the current
    /// one in its default view; a failure keeps the current one (core invariant, US-12).
    /// The photo's folder is listed while it decodes; it becomes the sequence for Next and
    /// Previous only if the photo opens (US-09, folder.md §4).
    func open(_ url: URL) async {
        let request = viewer.open(url)
        async let listed: Void = readFolder(for: request)
        await load(request)
        await listed
    }

    /// Go › Next Photo / Previous Photo (US-09): the photo opens in its default view. A
    /// failure is reported like any open and keeps the current photo (folder.md §4).
    func step(_ step: FolderSequence.Step) async {
        guard let request = viewer.step(step) else { return }
        await load(request)
    }

    /// File › Export View…'s suggested name: the photo's name with "-view.jpg" for its extension.
    var suggestedExportName: String? {
        guard let name = viewer.photo?.info.fileName else { return nil }
        return (name as NSString).deletingPathExtension + "-view.jpg"
    }

    /// Exports exactly what the window shows (US-15): the view's size in points × `scale`
    /// (the window's backing scale factor), from the renderer's offscreen path, so no chrome,
    /// panels or overlays. The view is not changed. A failure is reported, never thrown.
    func export(to url: URL, scale: Double) async {
        do throws(ExportError) {
            guard let photo = viewer.photo, let size = viewer.viewSize, let renderer else { throw .renderFailed }
            let width = Int((size.width * scale).rounded())
            let height = Int((size.height * scale).rounded())
            guard let image = renderer.renderView(width: width, height: height) else { throw .renderFailed }
            try await JPEGWriter.write(image, to: url, original: photo.url)
        } catch {
            exportFailure = ExportFailure(fileName: url.lastPathComponent, error: error)
        }
    }

    /// A folder that can't be listed is never set, so the sequence is just the photo (folder.md §4).
    private func readFolder(for request: Viewer.LoadRequest) async {
        guard let entries = try? await folderReader.entries(in: request.url.deletingLastPathComponent())
        else { return }
        viewer.setFolder(entries, for: request)
    }

    /// Decodes `request`: a preview first for a wide photo (US-08 "Something is visible quickly"),
    /// then the full image, which the core shows without moving the view. Pixels go to the GPU
    /// before the core switches, so a photo whose textures can't be allocated fails like any
    /// other open and the current photo stays (US-12).
    private func load(_ request: Viewer.LoadRequest) async {
        latestRequest = request
        // A failed preview is not reported: the full decode fails the same way and says why.
        if let preview = try? await decoder.decodePreview(request.url), request == latestRequest,
           let upload = try? await upload(preview), request == latestRequest,
           viewer.showPreview(request, photo: preview.photo) {
            show(upload)
        }
        guard request == latestRequest else { return }

        let result: Result<(Photo, UploadedImage?), PhotoDecodeError>
        do {
            let decoded = try await decoder.decode(request.url)
            guard request == latestRequest else { return }
            result = .success((decoded.photo, try await upload(decoded)))
        } catch {
            result = .failure(error)
        }
        guard request == latestRequest else { return }
        latestRequest = nil

        viewer.finishLoading(request, with: result.map(\.0))
        switch result {
        case .success((_, let upload)):
            if let upload { show(upload) }
        case .failure(let error):
            openFailure = OpenFailure(fileName: request.url.lastPathComponent, error: error)
        }
        syncRenderer()
    }

    /// Copies decoded pixels to the GPU off the main thread; nil without a renderer. The
    /// decoded pixels go out of scope after this, so only the textures remain.
    private func upload(_ decoded: DecodedPhoto<PixelBuffer>) async throws(PhotoDecodeError) -> UploadedImage? {
        guard let renderer else { return nil }
        let wraps = switch PanoramaDetector.detect(decoded.photo) {
        case let .panorama(panorama): Viewer.Content.panorama(panorama).wraps
        case .flat: false
        }
        return try await renderer.upload(decoded.image, wraps: wraps)
    }

    private func show(_ upload: UploadedImage) {
        guard let content = viewer.content else { return }
        renderer?.show(content, upload: upload)
        syncRenderer()
    }

    /// Input from the window (T8). The core decides the new view; the renderer follows.
    func apply(_ intent: Viewer.Intent) {
        let before = viewer.content
        viewer.apply(intent)
        // Show as Panorama keeps the pixels and changes how they are drawn.
        if let content = viewer.content, content != before { renderer?.reshow(content) }
        syncRenderer()
    }

    /// A flat photo has no view: the renderer fits it by itself (projection.md §9).
    private func syncRenderer() {
        if let view = viewer.view { renderer?.draw(view) }
    }
}

extension PhotoDecodeError {
    /// Why the file couldn't be opened (US-12), in words that say what the user can do about it.
    /// The alert's title names the file.
    var message: String {
        switch self {
        case .damaged:
            "The file is damaged or incomplete."
        case .missing:
            "The file is no longer there. It may have been moved or deleted."
        case .noPermission:
            "You don't have permission to read this file."
        case .notEnoughMemory:
            "There isn't enough graphics memory to show this photo."
        case .unsupportedFormat:
            "Sphaera opens JPEG, PNG and HEIC photos."
        case let .tooLarge(width, height):
            "This photo is \(width) × \(height) pixels. Sphaera opens photos up to \(ImageIODecoder.maxSide) pixels on a side and \(ImageIODecoder.maxSide) × \(ImageIODecoder.maxSide / 2) pixels in all."
        }
    }
}

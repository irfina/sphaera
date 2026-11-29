import CryptoKit
import Foundation
import ImageIO
import Testing
import ViewerCore
@testable import Sphaera

/// US-15 through the window's model (phase-02 T11). The save panel, cancel and the disabled
/// menu item are in `ExportUITests`.
@MainActor
@Suite struct ExportTests {
    nonisolated static let panoramas = ViewerModelTests.panoramas

    private static func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sphaera-export-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func opened(_ name: String, url: URL? = nil) async throws -> ViewerModel {
        let model = ViewerModel()
        model.apply(.resized(try #require(ViewSize(width: 400, height: 250))))
        await model.open(url ?? Self.panoramas.appending(path: name))
        return model
    }

    private static func decode(_ url: URL) throws -> (CGImage, [CFString: Any]) {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        return (image, properties)
    }

    /// Mean absolute difference per channel, 0–255, between a JPEG and the RGBA render.
    private static func meanDifference(_ image: CGImage, _ render: PixelBuffer) throws -> Double {
        var pixels = [UInt8](repeating: 0, count: render.width * render.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: render.width, height: render.height, bitsPerComponent: 8,
            bytesPerRow: render.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: render.width, height: render.height))
        let expected = [UInt8](render.bytes)
        var total = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            for c in 0..<3 { total += abs(Int(pixels[i + c]) - Int(expected[i + c])) }
        }
        return Double(total) / Double(pixels.count / 4 * 3)
    }

    /// "Export the view to a JPEG file": the size is the view's in points × the scale, and the
    /// pixels are the current view (same render as on screen, up to JPEG loss).
    @Test func exportWritesTheCurrentViewAtFullPixelDensity() async throws {
        let model = try await opened("grid-2048x1024.png")
        model.apply(.keyZoom(.zoomIn))
        model.apply(.dragMoved(dx: 60, dy: 20, time: 0, viewSize: try #require(ViewSize(width: 400, height: 250))))
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "grid-2048x1024-view.jpg")

        await model.export(to: url, scale: 2)
        #expect(model.exportFailure == nil)
        let (image, properties) = try Self.decode(url)
        #expect(image.width == 800 && image.height == 500)
        // ImageIO always writes ColorSpace and the pixel size; nothing else may be there.
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        #expect(Set(exif.keys).isSubset(of: [kCGImagePropertyExifColorSpace, kCGImagePropertyExifPixelXDimension,
                                             kCGImagePropertyExifPixelYDimension]), "\(exif.keys)")
        #expect((image.colorSpace?.name as String?) == (CGColorSpace.sRGB as String))

        let render = try #require(model.renderer).renderImage(model.viewer.view, width: 800, height: 500)
        let difference = try Self.meanDifference(image, render)
        #expect(difference < 3, "mean difference \(difference) from the on-screen render")
    }

    /// Flat photos export the fitted view (PLAN.md Scope notes).
    @Test func aFlatPhotoExportsTheFittedView() async throws {
        let model = try await opened("flat-1600x1200.png")
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "flat-view.jpg")
        await model.export(to: url, scale: 1)
        #expect(model.exportFailure == nil)
        let (image, _) = try Self.decode(url)
        #expect(image.width == 400 && image.height == 250)
        let render = try #require(model.renderer).renderImage(nil, width: 400, height: 250)
        #expect(try Self.meanDifference(image, render) < 3)
    }

    /// An original with capture date, camera model and GPano: none of it reaches the export.
    @Test func noMetadataIsCopiedFromTheOriginal() async throws {
        let model = try await opened("partial-2400x1000.jpg")
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "partial-view.jpg")
        await model.export(to: url, scale: 1)
        let (_, properties) = try Self.decode(url)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        #expect(exif[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] == nil)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceCopyMetadataAtIndex(source, 0, nil).flatMap {
            CGImageMetadataCopyTagWithPath($0, nil, "GPano:ProjectionType" as CFString)
        } == nil)
    }

    /// "The original photo is untouched": bytes, modification date and the view are the same.
    @Test func theOriginalAndTheViewAreUntouched() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let original = dir.appending(path: "photo.png")
        try FileManager.default.copyItem(at: Self.panoramas.appending(path: "grid-2048x1024.png"), to: original)
        let model = try await opened("", url: original)
        model.apply(.wheel(notches: 2))
        let hash = SHA256.hash(data: try Data(contentsOf: original))
        let modified = try original.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let view = model.viewer.view

        await model.export(to: dir.appending(path: "photo-view.jpg"), scale: 2)
        #expect(model.exportFailure == nil)
        #expect(SHA256.hash(data: try Data(contentsOf: original)) == hash)
        #expect(try original.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == modified)
        #expect(model.viewer.view == view)
        #expect(model.renderer?.viewpoint == view)
    }

    /// Exporting onto the open photo itself (say, renamed to .jpg in the panel) is refused.
    @Test func theOpenPhotoIsNeverOverwritten() async throws {
        let dir = try Self.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let original = dir.appending(path: "photo.jpg")
        try FileManager.default.copyItem(at: Self.panoramas.appending(path: "gpano-heading-2048x1024.jpg"), to: original)
        let model = try await opened("", url: original)
        let before = try Data(contentsOf: original)

        await model.export(to: dir.appending(path: "./photo.jpg"), scale: 1)
        #expect(model.exportFailure?.error == .wouldReplaceOriginal)
        #expect(try Data(contentsOf: original) == before)
    }

    /// "Export cannot be written": the message names the file and says why.
    @Test func aReadOnlyFolderIsReported() async throws {
        let dir = try Self.tempDir()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        let model = try await opened("grid-2048x1024.png")
        let url = dir.appending(path: "grid-view.jpg")

        await model.export(to: url, scale: 1)
        #expect(model.exportFailure?.fileName == "grid-view.jpg")
        #expect(model.exportFailure?.error == .noPermission)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func suggestedNameReplacesTheExtension() async throws {
        #expect(ViewerModel().suggestedExportName == nil)
        let model = try await opened("partial-2400x1000.jpg")
        #expect(model.suggestedExportName == "partial-2400x1000-view.jpg")
    }
}

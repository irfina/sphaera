import Foundation
import Testing
import ViewerCore
@testable import Sphaera

/// T7: the folder reader against a temporary folder of generated files (US-09, folder.md §1).
@MainActor
@Suite struct FileManagerFolderReaderTests {
    /// A fresh folder with `files` (empty contents unless an image is generated) and cleanup.
    final class TempFolder {
        let url = FileManager.default.temporaryDirectory.appending(path: "sphaera-folder-\(UUID())", directoryHint: .isDirectory)
        init(_ files: [String] = []) throws {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            for name in files { try Data().write(to: url.appending(path: name)) }
        }
        func photo(_ name: String) throws -> URL {
            let source = try TempImages.write(width: 64, height: 32, type: .png)
            let target = url.appending(path: name)
            try FileManager.default.moveItem(at: source, to: target)
            return target
        }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    @Test func listsNamesAndWhetherEachIsARegularFile() async throws {
        let folder = try TempFolder(["b.jpg", ".hidden.jpg", "notes.txt"])
        try FileManager.default.createDirectory(at: folder.url.appending(path: "sub.jpg"), withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: folder.url.appending(path: "link.png"),
                                                   withDestinationURL: folder.url.appending(path: "b.jpg"))
        try FileManager.default.createSymbolicLink(at: folder.url.appending(path: "broken.png"),
                                                   withDestinationURL: folder.url.appending(path: "gone.png"))

        let entries = try await FileManagerFolderReader().entries(in: folder.url)
        let byName = Dictionary(uniqueKeysWithValues: entries.map { ($0.name, $0.isRegularFile) })
        #expect(byName == [
            "b.jpg": true, ".hidden.jpg": true, "notes.txt": true,
            "sub.jpg": false, "link.png": true, "broken.png": false,
        ])
    }

    /// Ordering and skipping come from the core: hidden, unsupported and folder entries are not
    /// members, and the rest are in natural order.
    @Test func theCoreBuildsTheSequenceFromTheListing() async throws {
        let folder = try TempFolder(["photo10.jpg", "photo2.JPG", "._photo3.jpg", "readme.txt", "photo1.heic"])
        try FileManager.default.createDirectory(at: folder.url.appending(path: "photo0.jpg"), withIntermediateDirectories: false)
        let opened = folder.url.appending(path: "photo2.JPG")
        let entries = try await FileManagerFolderReader().entries(in: folder.url)
        let sequence = FolderSequence(opened: opened, entries: entries)
        #expect(sequence.members.map(\.lastPathComponent) == ["photo1.heic", "photo2.JPG", "photo10.jpg"])
        #expect(sequence.index == 1)
    }

    @Test func aMissingFolderThrows() async {
        let missing = FileManager.default.temporaryDirectory.appending(path: "sphaera-none-\(UUID())")
        await #expect(throws: (any Error).self) {
            try await FileManagerFolderReader().entries(in: missing)
        }
    }

    /// Opening a photo reads its folder: the sequence holds its neighbours once it shows.
    @Test func openingAPhotoReadsItsFolder() async throws {
        let folder = try TempFolder()
        let a = try folder.photo("a.png")
        _ = try folder.photo("b.png")
        _ = try folder.photo("c.png")
        let model = ViewerModel()
        await model.open(a)
        #expect(model.viewer.sequence?.members.map(\.lastPathComponent) == ["a.png", "b.png", "c.png"])
        #expect(model.viewer.sequence?.index == 0)
    }

    @Test func aSinglePhotoFolderIsASequenceOfOne() async throws {
        let folder = try TempFolder()
        let only = try folder.photo("only.png")
        let model = ViewerModel()
        await model.open(only)
        #expect(model.viewer.sequence?.members == [only])
    }
}

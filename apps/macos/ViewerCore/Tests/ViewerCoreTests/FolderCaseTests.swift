import Foundation
import Testing
@testable import ViewerCore

/// Runs every case in shared/fixtures/core-cases/folder.json (folder.md), and US-09 via `Viewer`.
@Suite struct FolderCaseTests {
    struct Fixture: Decodable, Sendable {
        struct SortCase: Decodable, Sendable, CustomStringConvertible {
            let name: String
            let names, expected: [String]
            var description: String { name }
        }
        struct Entry: Decodable, Sendable {
            let name: String
            let regularFile: Bool
        }
        struct MembersCase: Decodable, Sendable, CustomStringConvertible {
            let name: String
            let entries: [Entry]
            let opened: String
            let expected: [String]
            var description: String { name }
        }
        struct StepCase: Decodable, Sendable, CustomStringConvertible {
            let name: String
            let sequence: [String]
            let current, step, expected: String
            var description: String { name }
        }
        let sort: [SortCase]
        let members: [MembersCase]
        let step: [StepCase]
    }

    static let url = CameraFixture.url.deletingLastPathComponent().appending(path: "folder.json")
    static let fixture: Fixture? = try? JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    static let folder = URL(fileURLWithPath: "/photos/trip", isDirectory: true)

    @Test func fixtureLoads() throws {
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: Self.url))
        #expect(!fixture.sort.isEmpty && !fixture.members.isEmpty && !fixture.step.isEmpty)
    }

    @Test(arguments: fixture?.sort ?? [])
    func sort(_ c: Fixture.SortCase) {
        #expect(c.names.sorted(by: FolderSequence.naturalOrder) == c.expected)
        // Any input order gives the same result, so the order is total.
        #expect(c.names.reversed().sorted(by: FolderSequence.naturalOrder) == c.expected)
    }

    @Test(arguments: fixture?.members ?? [])
    func members(_ c: Fixture.MembersCase) {
        let opened = Self.folder.appending(path: c.opened)
        let sequence = FolderSequence(
            opened: opened, entries: c.entries.map { FolderEntry(name: $0.name, isRegularFile: $0.regularFile) })
        #expect(sequence.members.map(\.lastPathComponent) == c.expected)
        #expect(sequence.current == opened)
    }

    @Test(arguments: fixture?.step ?? [])
    func step(_ c: Fixture.StepCase) {
        let entries = c.sequence.map { FolderEntry(name: "\($0).jpg", isRegularFile: true) }
        let sequence = FolderSequence(opened: Self.folder.appending(path: "\(c.current).jpg"), entries: entries)
        let moved = sequence.stepped(c.step == "next" ? .next : .previous)
        #expect(moved.current.lastPathComponent == "\(c.expected).jpg")
    }

    // MARK: Viewer

    let names = ["IMG_1.jpg", "IMG_2.jpg", "IMG_10.jpg"]
    var entries: [FolderEntry] { names.map { FolderEntry(name: $0, isRegularFile: true) } }
    func url(_ name: String) -> URL { Self.folder.appending(path: name) }

    func photo(_ url: URL) throws -> Photo {
        Photo(url: url, info: try PhotoInfo(fileName: url.lastPathComponent, pixelWidth: 2048, pixelHeight: 1024))
    }

    func showing(_ name: String) throws -> Viewer {
        var viewer = Viewer()
        let request = viewer.open(url(name))
        viewer.setFolder(entries, for: request)
        viewer.finishLoading(request, with: .success(try photo(url(name))))
        return viewer
    }

    /// US-09 "Next and previous": in natural order, each in its default view.
    @Test func nextAndPreviousOpenInTheDefaultView() throws {
        var viewer = try showing("IMG_2.jpg")
        viewer.apply(.wheel(notches: 3))
        let nextStep = viewer.step(.next)
        let next = try #require(nextStep)
        #expect(next.url == url("IMG_10.jpg"))
        viewer.finishLoading(next, with: .success(try photo(next.url)))
        #expect(viewer.photo?.url == url("IMG_10.jpg"))
        #expect(viewer.view == Viewpoint.default(for: nil))

        let previousStep = viewer.step(.previous)
        let previous = try #require(previousStep)
        #expect(previous.url == url("IMG_2.jpg"))
    }

    /// US-09 "Ends of the sequence".
    @Test func stepsWrapAtBothEnds() throws {
        var viewer = try showing("IMG_10.jpg")
        let s1 = viewer.step(.next)
        #expect(s1?.url == url("IMG_1.jpg"))
        let s2 = viewer.step(.previous)
        #expect(s2?.url == url("IMG_10.jpg"))
    }

    @Test func singlePhotoStepsDoNothing() throws {
        var viewer = Viewer()
        let request = viewer.open(url("IMG_1.jpg"))
        viewer.finishLoading(request, with: .success(try photo(url("IMG_1.jpg"))))
        let s3 = viewer.step(.next)
        #expect(s3 == nil)
        #expect(viewer.state == .showing(.panorama(Panorama(photo: try photo(url("IMG_1.jpg")), projection: .full))))
    }

    @Test func nothingToStepWhenEmpty() {
        var viewer = Viewer()
        let s4 = viewer.step(.next)
        #expect(s4 == nil)
    }

    /// folder.md §4: a failed member keeps the previous photo, and the next step goes past it.
    @Test func aFailedStepStillMovesThePosition() throws {
        var viewer = try showing("IMG_1.jpg")
        let failingStep = viewer.step(.next)
        let failing = try #require(failingStep)
        viewer.finishLoading(failing, with: .failure(.missing))
        #expect(viewer.photo?.url == url("IMG_1.jpg"))
        #expect(viewer.lastLoadError == .missing)
        let s5 = viewer.step(.next)
        #expect(s5?.url == url("IMG_10.jpg"))
    }

    /// A failed File › Open keeps the shown photo's folder, not the failed file's.
    @Test func aFailedOpenKeepsThePreviousSequence() throws {
        var viewer = try showing("IMG_1.jpg")
        let other = URL(fileURLWithPath: "/elsewhere/x.jpg")
        let request = viewer.open(other)
        viewer.setFolder([FolderEntry(name: "y.jpg", isRegularFile: true)], for: request)
        viewer.finishLoading(request, with: .failure(.damaged))
        let s6 = viewer.step(.next)
        #expect(s6?.url == url("IMG_2.jpg"))
    }

    @Test func aListingThatArrivesAfterThePhotoStillApplies() throws {
        var viewer = Viewer()
        let request = viewer.open(url("IMG_2.jpg"))
        viewer.finishLoading(request, with: .success(try photo(url("IMG_2.jpg"))))
        viewer.setFolder(entries, for: request)
        let s7 = viewer.step(.previous)
        #expect(s7?.url == url("IMG_1.jpg"))
    }

    @Test func aListingForAnOlderOpenIsIgnored() throws {
        var viewer = Viewer()
        let first = viewer.open(url("IMG_2.jpg"))
        let second = viewer.open(URL(fileURLWithPath: "/elsewhere/x.jpg"))
        viewer.setFolder(entries, for: first)
        viewer.finishLoading(second, with: .success(try photo(second.url)))
        let s8 = viewer.step(.next)
        #expect(s8 == nil)
    }
}

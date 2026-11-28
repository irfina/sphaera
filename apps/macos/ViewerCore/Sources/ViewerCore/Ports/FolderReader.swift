import Foundation

/// Port: lists the folder that holds a photo (folder.md §1). Implementations run off the main
/// thread and only list; the core decides membership and order.
public protocol FolderReader: Sendable {
    /// The entries of `folder`. Throws when the folder can't be listed; the sequence is then
    /// only the opened photo (folder.md §4).
    func entries(in folder: URL) async throws -> [FolderEntry]
}

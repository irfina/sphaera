import Foundation
import ViewerCore

/// The `FolderReader` adapter (US-09): lists a folder with `FileManager`. The sandbox is off
/// this phase (D1), so the folder of any opened photo can be read without asking.
///
/// It only lists: hidden files, extensions and order are the core's rules (folder.md §1–§2).
struct FileManagerFolderReader: FolderReader {
    @concurrent
    func entries(in folder: URL) async throws -> [FolderEntry] {
        try Self.entriesSynchronously(in: folder)
    }

    static func entriesSynchronously(in folder: URL) throws -> [FolderEntry] {
        // No .skipsHiddenFiles: the core drops names starting with "." on both platforms.
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [])
        return urls.map { url in
            FolderEntry(name: url.lastPathComponent, isRegularFile: isRegularFile(url))
        }
    }

    /// folder.md §1: a regular file after following symbolic links. A folder or package is not;
    /// neither is a broken link.
    private static func isRegularFile(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values?.isSymbolicLink == true else { return values?.isRegularFile == true }
        let target = url.resolvingSymlinksInPath()
        return (try? target.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }
}

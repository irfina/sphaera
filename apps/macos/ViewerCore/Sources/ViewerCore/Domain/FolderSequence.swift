import Foundation

/// One entry the `FolderReader` adapter listed (folder.md §1).
public struct FolderEntry: Equatable, Hashable, Sendable {
    public let name: String
    /// A regular file after following symbolic links: not a folder, package or broken link.
    public let isRegularFile: Bool

    public init(name: String, isRegularFile: Bool) {
        self.name = name
        self.isRegularFile = isRegularFile
    }
}

/// The photos of one folder in natural order, and where the open photo is (folder.md, US-09).
/// Never empty: it always holds the photo that was opened.
public struct FolderSequence: Equatable, Hashable, Sendable {
    public let members: [URL]
    public let index: Int

    public enum Step: Equatable, Hashable, Sendable {
        case next, previous
    }

    /// The extensions that make an entry a member (folder.md §1), compared case-insensitively.
    public static let memberExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif"]

    /// Just the opened photo: before the folder is read, or when it can't be (folder.md §4).
    public init(single url: URL) {
        members = [url]
        index = 0
    }

    /// folder.md §1–§2: the members of `entries` in `opened`'s folder, sorted, positioned at `opened`.
    public init(opened: URL, entries: [FolderEntry]) {
        let folder = opened.deletingLastPathComponent()
        let openedName = opened.lastPathComponent
        var names = entries.filter { $0.name != openedName && Self.isMember($0) }.map(\.name)
        names.append(openedName)
        names.sort(by: Self.naturalOrder)
        members = names.map { $0 == openedName ? opened : folder.appending(path: $0, directoryHint: .notDirectory) }
        index = names.firstIndex(of: openedName)!
    }

    private init(members: [URL], index: Int) {
        self.members = members
        self.index = index
    }

    public var current: URL { members[index] }

    /// folder.md §3: wraps at both ends; with one member, the same photo.
    public func stepped(_ step: Step) -> FolderSequence {
        let n = members.count
        let i = step == .next ? (index + 1) % n : (index - 1 + n) % n
        return FolderSequence(members: members, index: i)
    }

    static func isMember(_ entry: FolderEntry) -> Bool {
        guard entry.isRegularFile, !entry.name.hasPrefix(".") else { return false }
        let name = entry.name as NSString
        let ext = name.pathExtension.lowercased()
        // "jpg" alone has no extension: NSString reports "" for it.
        return memberExtensions.contains(ext)
    }

    // MARK: Natural sort (folder.md §2)

    /// True when `a` sorts before `b`. A total order: different names never tie.
    public static func naturalOrder(_ a: String, _ b: String) -> Bool {
        let x = Array(a.precomposedStringWithCanonicalMapping.unicodeScalars)
        let y = Array(b.precomposedStringWithCanonicalMapping.unicodeScalars)
        switch compareChunks(x, y) {
        case .less: return true
        case .greater: return false
        case .equal: return lexicographic(x, y) == .less
        }
    }

    enum Order { case less, equal, greater }

    private static func isDigit(_ s: Unicode.Scalar) -> Bool { ("0"..."9").contains(s) }

    private static func chunks(_ s: [Unicode.Scalar]) -> [ArraySlice<Unicode.Scalar>] {
        var result: [ArraySlice<Unicode.Scalar>] = []
        var start = 0
        while start < s.count {
            let digit = isDigit(s[start])
            var end = start + 1
            while end < s.count, isDigit(s[end]) == digit { end += 1 }
            result.append(s[start..<end])
            start = end
        }
        return result
    }

    private static func compareChunks(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> Order {
        let ca = chunks(a), cb = chunks(b)
        for (x, y) in zip(ca, cb) {
            let xd = isDigit(x.first!), yd = isDigit(y.first!)
            let order: Order
            switch (xd, yd) {
            case (true, true): order = compareNumbers(x, y)
            case (false, false): order = lexicographic(x.map(fold), y.map(fold))
            case (true, false): order = .less
            case (false, true): order = .greater
            }
            if order != .equal { return order }
        }
        return ca.count == cb.count ? .equal : (ca.count < cb.count ? .less : .greater)
    }

    private static func compareNumbers(_ a: ArraySlice<Unicode.Scalar>, _ b: ArraySlice<Unicode.Scalar>) -> Order {
        let x = a.drop(while: { $0 == "0" }), y = b.drop(while: { $0 == "0" })
        if x.count != y.count { return x.count < y.count ? .less : .greater }
        return lexicographic(Array(x), Array(y))
    }

    private static func fold(_ s: Unicode.Scalar) -> Unicode.Scalar {
        ("A"..."Z").contains(s) ? Unicode.Scalar(s.value + 32)! : s
    }

    private static func lexicographic(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> Order {
        for (x, y) in zip(a, b) where x != y { return x.value < y.value ? .less : .greater }
        return a.count == b.count ? .equal : (a.count < b.count ? .less : .greater)
    }
}

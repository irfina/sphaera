/// An arrow key (camera.md §7). Adapters map platform key codes to these.
public enum ArrowKey: Hashable, Sendable, CaseIterable {
    case left, right, up, down
}

/// The turn direction from the arrow keys held (camera.md §7): each axis is −1, 0 or +1.
/// x is to the right and y is up.
public struct KeyDirection: Equatable, Hashable, Sendable {
    public let x: Int
    public let y: Int

    public static let none = KeyDirection(x: 0, y: 0)

    /// Values outside −1…+1 are clamped, so a direction never turns faster than `KEY_TURN_RATE`.
    public init(x: Int, y: Int) {
        self.x = max(-1, min(1, x))
        self.y = max(-1, min(1, y))
    }

    /// Held keys count as 1 and released keys as 0, so opposite keys cancel.
    public init(held: Set<ArrowKey>) {
        func count(_ key: ArrowKey) -> Int { held.contains(key) ? 1 : 0 }
        self.init(x: count(.right) - count(.left), y: count(.up) - count(.down))
    }

    public var isNone: Bool { x == 0 && y == 0 }
}

/// A "+" or "−" key step (camera.md §7).
public enum KeyZoom: Equatable, Hashable, Sendable {
    case zoomIn, zoomOut

    /// Maps the character a key produced: "+" and "=" zoom in; "-" and "−" zoom out.
    /// Keypad plus and minus produce "+" and "-". Anything else is nil, so it isn't swallowed.
    public init?(character: String) {
        switch character {
        case "+", "=": self = .zoomIn
        case "-", "\u{2212}": self = .zoomOut
        default: return nil
        }
    }
}

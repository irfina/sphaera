import AppKit
import ViewerCore

/// AppKit event values → core inputs, as camera.md §4 and §6 define the conversions. Unit
/// conversions only: every viewing constant comes from ViewerCore (ARCHITECTURE.md §4).
enum InputMapping {
    /// camera.md §4 wants x right, y down. AppKit view coordinates have y up.
    static func dragDelta(from previous: CGPoint, to current: CGPoint) -> (dx: Double, dy: Double) {
        (Double(current.x - previous.x), -Double(current.y - previous.y))
    }

    /// camera.md §6: a mouse wheel reports notches; a trackpad reports points. The sign is used
    /// as the OS reports it, so the user's scroll-direction setting is respected.
    static func wheelNotches(scrollingDeltaY: Double, hasPreciseScrollingDeltas: Bool) -> Double {
        hasPreciseScrollingDeltas
            ? scrollingDeltaY / CameraConstants.preciseScrollPointsPerNotch
            : scrollingDeltaY
    }

    /// camera.md §6: s = 1 + magnification. Fingers apart is positive, which zooms in.
    static func pinchScale(magnification: Double) -> Double {
        1 + magnification
    }
}

/// Key events → core inputs (camera.md §7, US-09). Arrow and page keys are matched on the key
/// code, since they type no character; zoom keys on the character typed (PLAN.md Scope notes).
enum KeyMapping {
    enum Action: Equatable {
        case arrow(ArrowKey)
        case zoom(KeyZoom)
        case step(FolderSequence.Step)
    }

    // Carbon virtual key codes (kVK_*), which don't depend on the keyboard layout.
    static let leftArrow: UInt16 = 123
    static let rightArrow: UInt16 = 124
    static let downArrow: UInt16 = 125
    static let upArrow: UInt16 = 126
    static let pageUp: UInt16 = 116
    static let pageDown: UInt16 = 121

    /// Nil for anything else, and for any key with ⌘, ⌃ or ⌥ held, so menu shortcuts and
    /// system keys are left alone. Shift is allowed: some layouts need it to type "+".
    static func action(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags) -> Action? {
        guard modifiers.intersection([.command, .control, .option]).isEmpty else { return nil }
        switch keyCode {
        case leftArrow: return .arrow(.left)
        case rightArrow: return .arrow(.right)
        case downArrow: return .arrow(.down)
        case upArrow: return .arrow(.up)
        case pageDown: return .step(.next)
        case pageUp: return .step(.previous)
        default: return characters.flatMap(KeyZoom.init(character:)).map(Action.zoom)
        }
    }
}

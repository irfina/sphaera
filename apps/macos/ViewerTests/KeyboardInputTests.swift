import AppKit
import Testing
import ViewerCore
@testable import Sphaera

/// US-04 and US-09 key input through `InteractivePanoramaView` (phase-02 T8). The angles are
/// the core's (camera.json keyboard cases); these check each key reaches the core, and that
/// holding an arrow turns by time from the key-down, not by OS key repeats.
@MainActor
@Suite struct KeyboardInputTests {
    nonisolated static let panoramas = ViewerModelTests.panoramas

    // MARK: Mapping

    @Test func arrowAndPageKeysMapByKeyCode() {
        #expect(KeyMapping.action(keyCode: KeyMapping.leftArrow, characters: "\u{F702}", modifiers: []) == .arrow(.left))
        #expect(KeyMapping.action(keyCode: KeyMapping.rightArrow, characters: nil, modifiers: []) == .arrow(.right))
        #expect(KeyMapping.action(keyCode: KeyMapping.upArrow, characters: nil, modifiers: []) == .arrow(.up))
        #expect(KeyMapping.action(keyCode: KeyMapping.downArrow, characters: nil, modifiers: []) == .arrow(.down))
        #expect(KeyMapping.action(keyCode: KeyMapping.pageDown, characters: nil, modifiers: []) == .step(.next))
        #expect(KeyMapping.action(keyCode: KeyMapping.pageUp, characters: nil, modifiers: []) == .step(.previous))
    }

    /// "+" with or without Shift, "=", "-", "−" and the keypad keys (which type "+" and "-").
    @Test(arguments: [("+", KeyZoom.zoomIn), ("=", .zoomIn), ("-", .zoomOut), ("\u{2212}", .zoomOut)])
    func zoomKeysMapByCharacter(character: String, zoom: KeyZoom) {
        #expect(KeyMapping.action(keyCode: 24, characters: character, modifiers: []) == .zoom(zoom))
        #expect(KeyMapping.action(keyCode: 24, characters: character, modifiers: .shift) == .zoom(zoom))
        #expect(KeyMapping.action(keyCode: 69, characters: character, modifiers: .numericPad) == .zoom(zoom))
    }

    /// ⌘−, ⌃→ and the like belong to menus and the system.
    @Test func modifiedKeysAndOtherCharactersAreLeftAlone() {
        #expect(KeyMapping.action(keyCode: 27, characters: "-", modifiers: .command) == nil)
        #expect(KeyMapping.action(keyCode: KeyMapping.rightArrow, characters: nil, modifiers: .control) == nil)
        #expect(KeyMapping.action(keyCode: KeyMapping.leftArrow, characters: nil, modifiers: .option) == nil)
        #expect(KeyMapping.action(keyCode: 0, characters: "a", modifiers: []) == nil)
        #expect(KeyMapping.action(keyCode: 29, characters: "0", modifiers: []) == nil)
    }

    // MARK: Through the view

    func makeView(opening name: String) async throws -> (ViewerModel, InteractivePanoramaView) {
        let model = ViewerModel()
        await model.open(Self.panoramas.appending(path: name))
        let view = InteractivePanoramaView(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        view.model = model
        model.apply(.resized(try #require(ViewSize(width: 800, height: 400))))
        return (model, view)
    }

    func key(_ keyCode: UInt16, _ characters: String, down: Bool = true, at time: TimeInterval,
                     repeat isRepeat: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: time,
            windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: isRepeat, keyCode: keyCode))
    }

    /// US-04 "Arrow keys turn the view": 90°/s, measured from the key-down; repeats add nothing.
    @Test func holdingAnArrowTurnsByTime() async throws {
        let (model, view) = try await makeView(opening: "grid-2048x1024.png")
        view.keyDown(with: try key(KeyMapping.rightArrow, "\u{F703}", at: 100))
        #expect(view.isAnimationRunning)
        for i in 1...5 { view.advanceAnimation(to: 100 + 0.1 * Double(i)) }
        view.keyDown(with: try key(KeyMapping.rightArrow, "\u{F703}", at: 100.5, repeat: true))
        view.keyUp(with: try key(KeyMapping.rightArrow, "\u{F703}", down: false, at: 100.5))
        view.advanceAnimation(to: 100.6)

        let yaw = try #require(model.viewer.view?.yaw)
        #expect(abs(yaw - 45) < 1e-6, "0.5 s at 90°/s turns 45°, got \(yaw)")
        #expect(!view.isAnimationRunning)
        #expect(model.renderer?.viewpoint == model.viewer.view)
    }

    /// US-04 "Keys zoom the view".
    @Test func plusAndMinusZoom() async throws {
        let (model, view) = try await makeView(opening: "grid-2048x1024.png")
        view.keyDown(with: try key(24, "+", at: 1))
        let zoomedIn = try #require(model.viewer.view?.fov)
        #expect(zoomedIn < 75)
        view.keyDown(with: try key(27, "-", at: 2))
        view.keyDown(with: try key(27, "-", at: 3))
        #expect(try #require(model.viewer.view?.fov) > 75)
    }

    /// D2: a flat photo is static, so arrows start nothing and zoom keys change nothing.
    @Test func keysDoNothingOnAFlatPhoto() async throws {
        let (model, view) = try await makeView(opening: "flat-1600x1200.png")
        view.keyDown(with: try key(KeyMapping.leftArrow, "\u{F702}", at: 1))
        view.keyDown(with: try key(24, "+", at: 1))
        #expect(!view.isAnimationRunning)
        #expect(model.viewer.view == nil)
        view.keyUp(with: try key(KeyMapping.leftArrow, "\u{F702}", down: false, at: 2))
        #expect(model.viewer.heldArrowKeys.isEmpty)
    }

    /// Focus leaving the view releases held arrows, so none stays stuck down.
    @Test func losingFocusReleasesHeldArrows() async throws {
        let (model, view) = try await makeView(opening: "grid-2048x1024.png")
        view.keyDown(with: try key(KeyMapping.upArrow, "\u{F700}", at: 1))
        #expect(model.viewer.heldArrowKeys == [.up])
        _ = view.resignFirstResponder()
        #expect(model.viewer.heldArrowKeys.isEmpty)
    }
}

extension KeyboardInputTests {
    /// US-04: "pitch limits from US-02 still apply" while an arrow is held.
    @Test func holdingUpStopsAtThePitchLimit() async throws {
        let (model, view) = try await makeView(opening: "grid-2048x1024.png")
        view.keyDown(with: try key(KeyMapping.upArrow, "\u{F700}", at: 0))
        for i in 1...30 { view.advanceAnimation(to: 0.1 * Double(i)) }
        #expect(model.viewer.view?.pitch == 90)
    }

    /// US-07: held arrows stop at a partial panorama's edge, as dragging does (camera.md §10).
    @Test func holdingAnArrowStopsAtAPartialPanoramasEdge() async throws {
        let (model, view) = try await makeView(opening: "partial-2400x1000.jpg")
        let before = try #require(model.viewer.view)
        view.keyDown(with: try key(KeyMapping.leftArrow, "\u{F702}", at: 0))
        for i in 1...60 { view.advanceAnimation(to: 0.1 * Double(i)) }
        let stopped = try #require(model.viewer.view)
        #expect(stopped != before)
        view.advanceAnimation(to: 6.1)
        #expect(model.viewer.view == stopped, "kept turning past the edge")
    }
}

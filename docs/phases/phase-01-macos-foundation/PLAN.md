# PLAN — phase-01-macos-foundation

> Implements **US-01, US-02, US-03, US-05** on **macOS**. The Windows side of these stories is phase-03 (ROADMAP.md).
> Structure, stack and conventions: ARCHITECTURE.md. Progress: STATE.md. "Done" is decided only in VERIFICATION.md.

## Goal

Open a photo on macOS and look around it: drag, zoom and reset. Do this on top of a pure `ViewerCore` and a Metal renderer, both driven by `shared/spec` and `shared/fixtures`, so phase-03 can port to Windows against the same spec.

## Scenario coverage

Every scenario of the phase's stories must be claimed by a task before the phase can pass verification.

| Story | Scenario | Task(s) |
|---|---|---|
| US-01 | Open from the File menu | T5, T7 |
| US-01 | Open by drag and drop | T5, T7 |
| US-01 | Empty state | T7 |
| US-02 | Dragging turns the view | T2, T4, T8 |
| US-02 | Yaw wraps around | T2, T4, T6, T8 |
| US-02 | Pitch stops at straight up and straight down | T2, T4, T8 |
| US-02 | Inertia after release | T2, T4, T8 |
| US-03 | Zoom with scroll wheel or trackpad pinch | T2, T4, T8 |
| US-03 | Zoom stays within limits | T2, T4, T8 |
| US-05 | Reset to the default view | T4, T5, T8 |

## Scope notes

- **Every opened photo is treated as a full panorama.** "Given a panorama is open" is satisfied by opening a 2:1 equirectangular fixture. Detection and the flat-photo fallback are US-06 (phase-02).
- **Images up to 16384 × 8192 are uploaded as a single texture.** Larger images fail with a plain error. Tiling and progressive loading are US-08 (phase-02); full error UX is US-12 (phase-02).
- **Single window.** The app uses `WindowGroup`, so US-14 (phase-02) needs no rework, but multi-window behaviour isn't verified here.
- Deployment target: **macOS 14**, the working assumption from PRODUCT.md open question 1.

## Deviations from ARCHITECTURE.md

- **`Viewer.State.loading` holds the URL, not a `Photo`** (§3 says `loading(Photo)`). A Photo carries its decoded size and metadata, which don't exist until decoding finishes. Found in T4; the Windows core should do the same. Proposed for ARCHITECTURE.md §3 at the owner's discretion.
- **UI tests live in their own target and folder, `ViewerUITests/`** (§2 lists UI tests under `ViewerTests/`). XCUITest needs a UI-testing bundle that drives the app from outside, so it can't share the app-hosted unit-test target. T7.
- **`Viewer` opens in two synchronous steps** (`open(_:)` returns a `LoadRequest`; the adapter decodes and calls `finishLoading(_:with:)`). An `async` mutating method on a value held by the UI would hold exclusive access across the `await`, and input during loading would then trap. T4.

## Decisions needed before starting

- ~~**D1: Install XcodeGen.**~~ Resolved 2026-11-25: XcodeGen dropped in favour of a committed Xcode project (ARCHITECTURE.md §1 and §5).
- ~~**D2: Bundle identifier.**~~ Resolved 2026-11-25: `io.github.irfina.sphaera` (tests: `io.github.irfina.sphaera.tests`). The repo will be hosted under the GitHub account `irfina`.

## Tasks

### T1: macOS project scaffold (implements: setup for US-01, US-02, US-03, US-05)
Covers scenarios: none directly (prerequisite)

- [x] `apps/macos/Sphaera.xcodeproj` (objectVersion 77, written directly and validated with `xcodebuild`) and committed: app target `Viewer` with product name **Sphaera**, unit test target `ViewerTests` hosted by the app, macOS 14, Swift 6 strict concurrency
- [x] Use folder-synchronized groups for `Viewer/` and `ViewerTests/`, so adding or moving files never edits `project.pbxproj`
- [x] Shared scheme `Sphaera` (committed under `xcshareddata/`) so `xcodebuild` and other contributors see it
- [x] `apps/macos/ViewerCore/Package.swift`: library + `ViewerCoreTests`, Foundation and `simd` only
- [x] App target depends on the local `ViewerCore` package
- [x] Folder skeleton from ARCHITECTURE.md §2: each folder (`Rendering/`, `Imaging/`, `Files/`, `UI/`) is created by the task that adds its first file. Git does not track empty folders, and a placeholder file inside a synchronized group would be copied into the app bundle.
- [x] Add build and test commands to CLAUDE.md "Commands"
- [x] Confirm a fresh clone builds and tests with `xcodebuild` (2026-11-25: core 1/1, app 2/2 passed, no untracked files)
- [x] Owner opens `apps/macos/Sphaera.xcodeproj` in Xcode and confirms it loads without upgrade prompts or project-file changes (2026-11-25: ⌘R and ⌘U succeeded, `git status` clean)

### T2: Shared spec, camera and projection (implements US-02, US-03)
Covers scenarios: "Dragging turns the view", "Yaw wraps around", "Pitch stops at straight up and straight down", "Inertia after release", "Zoom with scroll wheel or trackpad pinch", "Zoom stays within limits"

- [x] `shared/spec/projection.md`:
  - Coordinate frame: right-handed, +Y up, yaw 0° = image centre, yaw increasing to the right
  - The view ray for each pixel from (yaw, pitch, horizontal FOV, aspect)
  - Ray → (longitude, latitude) → texture UV
  - Seam handling at longitude ±180°
- [x] `shared/spec/camera.md`:
  - Drag mapping: a full-width drag = the horizontal FOV, with the grab direction defined
  - Pitch clamp ±90°, yaw normalisation to [0°, 360°)
  - Inertia: decay model and constants, settling within 1 second
  - Zoom step per wheel tick and per pinch delta
  - FOV clamp [30°, 110°] and the default view
  - Keyboard turn and zoom (US-04, implemented in phase-02) so both cores share one definition
- [x] All constants live in one table in `camera.md`. ViewerCore holds the only code copy (ARCHITECTURE.md §4).
- [x] Worked examples in both specs, computed numerically; T3 turns them into machine-readable fixtures

### T3: Shared fixtures (implements US-02, US-03, US-05)
Covers scenarios: supports all T2 scenarios with test data

- [x] `shared/fixtures/tools/make-fixtures.swift`: a CoreGraphics script that generates synthetic 2:1 panoramas into `shared/fixtures/panoramas/`:
  - A labelled longitude/latitude grid (10° minor, 30° major, labels at every 30° intersection)
  - Distinct colours at the zenith (magenta), nadir (cyan) and yaw 0° (red), 90° (green), 180° (blue) and 270° (yellow). Seam markers and labels are split across both edges, so they read whole only when the seam wraps correctly.
  - Sizes 2048×1024 and 8192×4096 (PNG)
- [x] A fixture with a GPano `InitialViewHeadingDegrees` value, to test the default view's yaw: `gpano-heading-2048x1024.jpg` (Pose 30°, InitialView 120°, so default yaw 90°). XMP read back through ImageIO.
- [x] `shared/fixtures/panoramas/manifest.json`: each fixture's size, GPano fields and expected default view, for T5's decoder tests
- [x] `shared/fixtures/core-cases/camera.json`: table-driven input → expected `Viewpoint` cases for drag, wrap, clamp, zoom, inertia and reset (38 cases), plus the camera.md §2 constants. Release-velocity cases cover stop, window, cap, minimum speed and single sample.
- [x] `shared/fixtures/core-cases/projection.json`: the projection.md §7 worked examples. projection.md promised them; T6 uses them.
- [x] All spec worked examples (camera.md §9, projection.md §7) recomputed independently before writing the fixtures; all matched
- [x] `shared/fixtures/golden/`: reference renders at known views (generated by T6, then reviewed and committed). Seven cases in `golden/manifest.json`, with the shared tolerance.

### T4: ViewerCore domain and use cases (implements US-02, US-03, US-05)
Covers scenarios: all of US-02 and US-03, and "Reset to the default view"

- [x] `Viewpoint` value object (named `View` until 2026-11-25; see ARCHITECTURE.md §5) with validating initialiser (FOV, pitch and yaw invariants from ARCHITECTURE.md §3). Out-of-range FOV or pitch throws; yaw is normalised, since every yaw is a valid direction.
- [x] `Camera` service: `drag`, `zoom` (wheel notches and pinch scale), `inertiaStep`, `reset(to:)`. Pure functions with time passed in, not read from a clock. `DragTracker` turns timestamped drag samples into the release velocity (camera.md §5).
- [x] `Photo`, `PhotoInfo` (file name, pixel size, GPano headings), `Panorama`, and `Projection.full`
- [x] `Viewer` aggregate: states `empty` / `loading` / `showing`; `open(_:)` + `finishLoading(_:with:)`, `apply(intent)`; a failed load keeps the previous state; a late result from an earlier open is ignored
- [x] Ports: `PhotoDecoder` (generic over the platform image type, typed `PhotoDecodeError`), `PanoramaRenderer`
- [x] `ViewerCoreTests` runs every case in `shared/fixtures/core-cases/camera.json` (38/38), checks the constant table against the code, and covers the Viewer state machine

### T5: ImageIO decoder adapter (implements US-01, US-05)
Covers scenarios: "Open from the File menu", "Open by drag and drop", "Reset to the default view" (initial heading)

- [x] `Imaging/ImageIODecoder`: implements `PhotoDecoder`; decodes JPEG, PNG and HEIC off the main thread (`@concurrent`) into a `PixelBuffer` (RGBA8, sRGB, premultiplied, rows top to bottom, ready for `.rgba8Unorm_srgb`)
- [x] Reads GPano `InitialViewHeadingDegrees` and `PoseHeadingDegrees` from XMP to set the default view's yaw. Matched by namespace, so any XMP prefix works.
- [x] Rejects images larger than 16384 px on either side with `PhotoDecodeError.tooLarge`, checked from the header before decoding (see Scope notes). Other formats → `unsupportedFormat`; missing or corrupt files → `unreadable`.
- [x] Tests (`ImageIODecoderTests`, 12): decodes every manifest fixture and checks size, GPano, default view and each marker's colour (orientation, seam edges, byte order); heading fixture opens at yaw 90°; HEIC, the 16384/16385 width boundary and the error cases use images generated at test time

### T6: Metal renderer (implements US-02, US-03)
Covers scenarios: "Yaw wraps around" (no visible seam), and the visual result of all US-02 and US-03 scenarios

- [x] `Rendering/MetalPanoramaRenderer` implements `PanoramaRenderer`: one full-screen triangle and an MSL fragment shader (`Rendering/Panorama.metal`) that follows `projection.md`. A `projectPoints` compute kernel runs the same projection function, so `projection.json` is checked on the GPU (9/9).
- [x] Texture sampling with a repeat address mode horizontally, and a fix for the mipmap/derivative seam at ±180°. The seam test fails with the fix disabled; it needs views shifted off exact yaw 180, because there the seam falls between 2×2 pixel quads and no derivative crosses it.
- [x] Offscreen render path for tests; golden-image tests at fixed views, with a per-pixel tolerance, against `shared/fixtures/golden/`
- [x] Redraws only when the Viewpoint changes or inertia is active (no constant 60 fps loop while idle): the `MTKView` is paused with `enableSetNeedsDisplay`; `draw` with an unchanged Viewpoint is a no-op. While inertia is active, T8 calls `draw` each frame with the new Viewpoint.

### T7: Window, empty state, File › Open, drag and drop (implements US-01)
Covers scenarios: "Open from the File menu", "Open by drag and drop", "Empty state"

- [x] SwiftUI `WindowGroup` with the Metal view (`UI/PanoramaView`, `NSViewRepresentable` over `MTKView`); one `UI/ViewerModel` per window ties the core `Viewer` to the decoder and renderer
- [x] Empty state: a centred prompt to open or drop a photo, with an Open… button
- [x] File › Open (⌘O) with `fileImporter`, filtered to supported types; the command reaches the focused window through `focusedSceneValue`
- [x] Drag and drop with `dropDestination(for: URL.self)`; the dropped photo replaces the current one. Any file is accepted, so an unsupported one gets a plain alert instead of a silent refusal (full error UX is US-12).
- [x] Window title = file name
- [x] UI tests: empty state shows the prompt; opening a fixture sets the title and shows the default view (`ViewerUITests/OpenPhotoUITests`, 2 tests, File › Open through the real open panel). Model tests: `ViewerModelTests`, 6.

### T8: Input mapping (implements US-02, US-03, US-05)
Covers scenarios: all of US-02 and US-03, and "Reset to the default view"

- [x] Pointer drag → `Camera.drag`, with the scene moving with the pointer; release velocity → inertia. `UI/InteractivePanoramaView` (an `MTKView` subclass) sends `Viewer.Intent`s through `ViewerModel.apply(_:)`; a display link runs only while `viewer.isAnimating`, its first tick timed from the release event.
- [x] Release without movement → no inertia (the core's `STILL_TIME` rule; camera.json release cases)
- [x] Scroll wheel and trackpad pinch (`magnify`) → `Camera.zoom`, converted in `UI/InputMapping` per camera.md §6
- [x] Reset: View › Reset View menu item, the "0" key (the menu item's shortcut), and double-click → `Camera.reset`. The open-panel UI test types a path containing "0", so it also checks the bare shortcut doesn't swallow typing there.
- [x] The UI layer contains no viewing constants; all of them come from ViewerCore (`InputMapping` uses `CameraConstants.preciseScrollPointsPerNotch`)
- [x] Tests: `InputMappingTests` (6) and `LookAroundUITests` (3: drag direction and "0" reset, double-click and menu reset, scroll zoom)
- [x] Manual check list for VERIFICATION.md (M1–M6, 2026-11-26): drag feel, inertia stop time, pinch on a trackpad, mouse-wheel zoom step, trackpad scroll-zoom speed (`PRECISE_SCROLL_POINTS_PER_NOTCH` is still a first guess), drop from Finder (T7). Owner runs these in T9.

### T9: Phase verification
- [x] Create VERIFICATION.md: for each scenario in the coverage table, record the evidence (test name or manual check), the result, and the date
- [x] Mirror results into the ROADMAP.md matrix. US-01, 02, 03 and 05 stay "In progress" until phase-03 also passes.

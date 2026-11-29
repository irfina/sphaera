# PLAN — phase-02-macos-complete

> Implements **US-04, US-06, US-07, US-08, US-09, US-10, US-11, US-12, US-14, US-15** on **macOS**. The Windows side of these stories is phase-04 (ROADMAP.md). US-13 is phase-05.
> Structure, stack and conventions: ARCHITECTURE.md. Progress: STATE.md. "Done" is decided only in VERIFICATION.md.

## Goal

Finish the v1 stories on macOS: keyboard control, panorama detection with a flat fallback, partial and very large panoramas, folder browsing, full screen, photo info, clear errors, multiple windows and view export. Every new viewing rule is written into `shared/spec/` and `shared/fixtures/` first, so phase-04 can port to Windows against the final spec.

## Scenario coverage

Every scenario of the phase's stories must be claimed by a task before the phase can pass verification.

| Story | Scenario | Task(s) |
|---|---|---|
| US-04 | Arrow keys turn the view | T1, T2, T8 |
| US-04 | Keys zoom the view | T1, T2, T8 |
| US-06 | Photo with GPano metadata | T1, T3, T5 |
| US-06 | 2:1 photo without metadata | T1, T3, T5 |
| US-06 | Ordinary photo | T1, T3, T6, T8 |
| US-07 | Cropped panorama is placed by its metadata | T1, T3, T5, T6 |
| US-07 | View is limited to the covered area | T1, T3, T8 |
| US-08 | Photo larger than the GPU texture limit | T1, T5, T6, T13 |
| US-08 | Something is visible quickly | T1, T3, T5, T6, T8 |
| US-09 | Next and previous | T1, T4, T7, T8 |
| US-09 | Ends of the sequence | T1, T4, T7 |
| US-10 | Enter and leave full screen | T9 |
| US-11 | Show information panel | T3, T5, T9 |
| US-12 | Unsupported or corrupt file | T3, T5, T9 |
| US-14 | Open a photo in a new window | T10 |
| US-14 | Open an empty new window | T10 |
| US-14 | Windows are independent | T10 |
| US-14 | Drag and drop targets one window | T10 |
| US-14 | Close one window | T10 |
| US-15 | Export the view to a JPEG file | T6, T11 |
| US-15 | The original photo is untouched | T11 |
| US-15 | Cancel the export | T11 |
| US-15 | Export cannot be written | T11 |
| US-15 | Nothing to export | T11 |

## Scope notes

- **"+" and "−" (US-04)** are matched on the character typed, so "+" works with or without Shift on layouts that need it; "=" (unshifted "+" on US layouts), "-" and the keypad keys map to the same intents. Bare keys, like "0" in phase-01, so they must not swallow typing in dialogs (same check as phase-01 T8).
- **Escape leaves full screen (US-10).** macOS doesn't do this by default; the window handles Escape itself, only while in full screen.
- **File › Open in an empty window (US-14)** opens in that window. Only a window already showing a photo sends File › Open to a new window. Drop always targets the window it lands on.
- **Export size (US-15)** = the view's size in points × the window's `backingScaleFactor`. JPEG quality 0.9, sRGB, no metadata copied from the original.
- **Folder sequence (US-09)** is read when a photo opens and not watched for changes. A file that has gone missing when stepped to fails with the US-12 message and the sequence moves past it next time.
- **Flat photos** (US-06 "Ordinary photo") are static (D2): drag, zoom, keys and reset do nothing; Show Info, browsing, full screen and export work, and export writes the fitted view.

## Deviations from ARCHITECTURE.md

- **`CropArea` holds degrees, not GPano pixels (T3).** ARCHITECTURE.md §3 says it holds the full and cropped pixel sizes and offsets. The core stores the derived area (lonMin, lonSpan, latMax, latSpan) instead, built by `CropArea(gpano:)` from the pixels per detection.md §3, because camera.md §10, projection.md §6 and the `coverage` fixtures are all written in degrees and a crop given in degrees has no pixel form. The invariant (crop inside the full panorama, sizes > 0) is enforced on the pixels by `CropArea(gpano:)` and on the degrees by the validating initialiser.

- **`PanoramaRenderer` port reshaped (T6).** ARCHITECTURE.md §3 lists the port as "draw a Panorama from a Viewpoint". It now takes a `Viewer.Content` (panorama or flat photo), uploads off the main thread (`upload(_:wraps:)`, which throws `PhotoDecodeError.notEnoughMemory` when textures can't be allocated, so the failure is an ordinary US-12 open failure that keeps the previous photo), and adds `reshow` (Show as Panorama keeps the pixels) and `renderView` (US-15 export). `PhotoDecodeError` gains `notEnoughMemory`.

## Decisions needed before starting

- ~~**D1: App Sandbox (blocks T7).**~~ Resolved 2026-11-29: sandbox stays off this phase; revisit with PRODUCT.md open question 4 before phase-05.
  Was: US-09 reads sibling files of the opened photo. With the sandbox on, that needs the user to grant the folder (or a security-scoped bookmark per folder); with it off, `FileManager` just reads it. Recommendation: **keep the sandbox off in this phase** and settle it with PRODUCT.md open question 4 (distribution) before phase-05. The `FolderReader` port keeps the choice local to `Files/`.
- ~~**D2: Input on flat photos (blocks T3).**~~ Resolved 2026-11-29: flat photos are static (recommendation accepted).
  Was: US-06 says a flat photo is "shown flat, fitted to the window" and nothing more. Recommendation: **a flat photo is static**: drag, zoom, keys and reset do nothing; Show Info, browsing, full screen and export work as usual (export writes the fitted view). Pan and zoom on flat photos would need new stories.
- ~~**D3: Upper size limit and large fixtures (blocks T1's tiling section).**~~ Resolved 2026-11-29: up to 32768 × 16384, larger is rejected; large fixtures generated at test time.
  Was: C-5 sets a floor of 16384 × 8192, not a ceiling. Recommendation: **support up to 32768 × 16384** (about 2 GB of RGBA8 on the GPU) and reject anything larger with the US-12 message "too large". Fixtures at 16384 × 8192 and 32768 × 16384 are **generated at test time** rather than committed (each is tens of MB even as PNG). "Smooth" in US-08 is checked against PRODUCT.md open question 3's working assumption, 60 fps.

## Tasks

### T1: Shared spec and fixtures (implements US-04, US-06, US-07, US-08, US-09)
Covers scenarios: supports the core and renderer scenarios of every story in this phase (CLAUDE.md workflow rule 5)

- [x] `shared/spec/detection.md` (new): GPano `ProjectionType` = "equirectangular" → panorama; another ProjectionType → flat; else 2:1 ± 1% (integer test) → panorama; else flat. Crop fields → crop area in degrees, with a validity rule (a bad crop falls back to full). Override, orientation and the US-11 labels.
- [x] `shared/spec/projection.md` §6 partial panoramas, §8 large images and previews (limits from D3, tiles with a 16 px overlap and mip levels 0–4, preview swap), §9 flat photos (fit, up or down), §10 `BACKGROUND` sRGB (31, 31, 31); partial worked examples in §7
- [x] `shared/spec/camera.md`: §10 coverage clamp (pitch from the edge midpoints, yaw from the pole-side corners; turns clamp without wrapping so they can't jump the gap); §3 default yaw = the crop centre for partial panoramas; §5 the clamp stops inertia on that axis; §7 keyboard detail (held keys, time-driven, characters not key codes); keyboard rows in §9
- [x] `shared/spec/folder.md` (new): members, a locale-free natural sort with a total tie-break, wrap, and what happens when a stepped-to photo fails
- [x] `shared/fixtures/core-cases/`: `camera.json` gains `keyTurn` (8), `keyZoom` (5) and `coverage` (23); new `detection.json` (22) and `folder.json` (11 sort, 5 members, 6 step); `projection.json` gains `partialCases` (10). Existing cases unchanged.
- [x] `shared/fixtures/panoramas/` (via `tools/make-fixtures.swift`): partial (crop P, with synthetic EXIF), band (crop B), GPano-marked 3:1, `aspect-2020x1000` / `aspect-2021x1000`, a 4:3 flat photo and the same photo stored sideways with EXIF orientation 6. Manifest schema 2 adds `shownAs`, `markers`, `crop`, `orientation`, `exif`. The phase-01 files regenerate byte-identical. Large images are generated at test time (D3; README).
- [x] `ImageIODecoderTests.decodesFixture` runs only the full grid panoramas (`shownAs == "panorama" && markers`) until T5 covers the rest
- [x] Spec worked examples recomputed independently before writing the fixtures: a separate script (rotation matrices, brute-force sampling of 16 000 screen-border points per case, fractions, key-based sort) agreed with every case. Every case that should stop at an edge touches it to within 1e-4°.

### T2: Keyboard in ViewerCore (implements US-04)
Covers scenarios: "Arrow keys turn the view", "Keys zoom the view"

- [x] `Camera.keyTurn(direction:dt:)` and `Camera.keyZoom(_:)` per camera.md §7; `Viewer.Intent`s for key down / key up / tick, so holding a key is time-driven like inertia
- [x] Core tests run the keyboard cases in `camera.json`; the constants check covers `KEY_TURN_RATE` and `KEY_ZOOM_STEP`

### T3: Detection, projections and flat photos in ViewerCore (implements US-06, US-07, US-08, US-11, US-12)
Covers scenarios: all of US-06; "Cropped panorama is placed by its metadata", "View is limited to the covered area"; core side of "Something is visible quickly", "Show information panel", "Unsupported or corrupt file"

- [x] `PanoramaDetector` per detection.md; `Projection.partial(CropArea)` with validating initialiser; `FlatPhoto`; `Viewer.showing(Panorama | FlatPhoto)` and a "Show as Panorama" intent
- [x] Coverage clamp in `Camera` for partial panoramas
- [x] `PhotoInfo` gains byte size, capture date, camera model, and the shown-as kind (panorama, partial panorama, flat)
- [x] `Viewer` accepts a preview, then the full image, for the same open without changing the Viewpoint; a late full image from an earlier open is ignored
- [x] `PhotoDecodeError` cases carry enough to say *why* (unsupported format, damaged, too large with size, missing, no permission)
- [x] Core tests run `detection.json` and the coverage-clamp cases

### T4: Folder sequence in ViewerCore (implements US-09)
Covers scenarios: "Next and previous", "Ends of the sequence"

- [x] `FolderSequence` value object (natural sort, wrap) and `FolderReader` port; `Viewer` next / previous intents open in the default view
- [x] Core tests run `folder.json`

### T5: ImageIO decoder (implements US-06, US-07, US-08, US-11, US-12)
Covers scenarios: decoder side of US-06, "Cropped panorama is placed by its metadata", both US-08 scenarios, "Show information panel", "Unsupported or corrupt file"

- [x] Read GPano `ProjectionType`, `FullPanoWidthPixels`, `FullPanoHeightPixels`, `CroppedAreaImageWidthPixels`, `CroppedAreaImageHeightPixels`, `CroppedAreaLeftPixels`, `CroppedAreaTopPixels`; EXIF capture date and camera model; file size
- [x] Preview decode (≤ 4096 px wide, subsampled via `kCGImageSourceThumbnailMaxPixelSize`) first, then full decode, both off the main thread
- [x] Replace phase-01's 16384 limit with D3's
- [x] Map every failure to a specific `PhotoDecodeError`
- [x] Tests against every new manifest fixture, the large generated images, and corrupt, truncated, empty, wrong-extension and unreadable files

### T6: Metal renderer (implements US-06, US-07, US-08, US-15)
Covers scenarios: render side of "Ordinary photo", "Cropped panorama is placed by its metadata", both US-08 scenarios; the pixels of "Export the view to a JPEG file"

- [x] Partial mapping and background colour in `Panorama.metal`, checked against the new `projection.json` cases on the GPU
- [x] Flat mode: the photo fitted to the view, letterboxed in the background colour
- [x] Tiling: textures split by the device's max texture size; the shader picks the tile; no seams at tile edges
- [x] Preview → full texture swap without a visible jump
- [x] `PanoramaRenderer` gains an export path: render the current view offscreen at a given pixel size and return the image (reuses the phase-01 offscreen test path)
- [x] Texture allocation failure is reported through the port instead of drawing black (phase-01 STATE note)
- [x] Golden renders: partial panorama, flat photo, tiled image across a tile edge (recorded, reviewed by eye, committed)

### T7: Folder reader adapter (implements US-09)
Covers scenarios: "Next and previous", "Ends of the sequence"

- [x] `Files/FileManagerFolderReader` implements `FolderReader` per D1, off the main thread
- [x] Tests with a temporary folder of generated files: ordering, unsupported and hidden files skipped, single-photo folder

### T8: Keyboard, browsing and flat-photo input (implements US-04, US-06, US-07, US-09)
Covers scenarios: "Arrow keys turn the view", "Keys zoom the view", "Ordinary photo" (override), "View is limited to the covered area", "Next and previous"

- [x] Arrow keys held → key intents with a display link running only while a key is down; "+" / "−" per Scope notes
- [x] "]" / Page Down → next, "[" / Page Up → previous, also as menu items (Go › Next Photo / Previous Photo)
- [x] View › Show as Panorama, enabled only for a flat photo
- [x] Input on flat photos per D2
- [x] UI tests: arrow-key turn and pitch limit, "+" / "−", next / previous and wrap across a generated folder, Show as Panorama; dragging a partial panorama stops at the edge (held arrows: hosted `KeyboardInputTests`, since XCUITest can't hold a key)

### T9: Full screen, info panel and errors (implements US-10, US-11, US-12)
Covers scenarios: "Enter and leave full screen", "Show information panel", "Unsupported or corrupt file"

- [x] View › Enter Full Screen (⌃⌘F, the system item) and Escape to leave; the Viewpoint is untouched across the transition, even as the view resizes
- [x] View › Show Info: a panel (inspector or HUD) with file name, pixel size, file size, capture date and camera model when present, and the shown-as kind; updates when browsing
- [x] Error alert names the file and gives the reason per `PhotoDecodeError`; the previous photo stays shown. Replaces phase-01's plain alert.
- [x] UI tests for each; manual check for full screen (XCUITest can't reliably assert "no app chrome")

### T10: Multiple windows (implements US-14)
Covers scenarios: all of US-14

- [x] File › Open from a window showing a photo opens a new window (`openWindow(value:)` with the URL); from an empty window, in place (Scope notes)
- [x] File › New Window (⌘N) opens in the empty state
- [x] Each window owns its `ViewerModel`, renderer and folder sequence; full screen is per window
- [x] UI tests: open in a new window keeps the first window's title and view; New Window is empty; drag in one window leaves the other unchanged; closing one leaves the other. Manual check for drop onto one of two windows.

### T11: Export the view (implements US-15)
Covers scenarios: all of US-15

- [x] File › Export View… (⇧⌘E), disabled with no photo open; `NSSavePanel` suggesting `<name>-view.jpg`
- [x] Render via T6's export path at the size in Scope notes; write with `CGImageDestination` off the main thread; never to the photo's own URL
- [x] Write failure → alert naming the file and the reason
- [x] Tests: exported file's pixel size and content against an offscreen render of the same view; the original's bytes and modification date unchanged; Viewpoint unchanged; cancel writes nothing; read-only folder → error; menu item disabled when empty

### T12: Phase verification
- [x] UI tests launch through `UITestSupport.launch()`: saved window state ignored (`-ApplePersistenceIgnoreState YES`), and a screenshot plus app state attached if no window appears (2026-11-29 flake, STATE.md)
- [x] Create VERIFICATION.md: for each scenario in the coverage table, the evidence (test name or manual check), the result and the date
- [x] Manual checks for the owner (keyboard feel, large-photo smoothness and preview swap, full screen, drop onto one of two windows, export by eye)
- [x] Mirror results into the ROADMAP.md matrix. Stories stay "In progress" until phase-04 also passes.

### T13: Sharp poles (implements US-08)
Owner's finding during the manual checks (2026-11-29): looking straight down on a real 15520 × 7760 drone panorama, the nadir was a blurred radial smear; the photo itself is sharp there. Near a pole one screen pixel spans thousands of texels along u but a few along v, and the sampler picked one mip level from the longer axis.
- [x] projection.md §5 "Poles": anisotropic filtering (`POLE_ANISOTROPY` = 16) and the u gradient shortened to at most 16 × the v footprint (replaces "no special case is needed")
- [x] Metal: `maxAnisotropy` on all three samplers; the gradient shortening in `panoramaFragment`, after the seam fix
- [x] Tests: `PoleSamplingTests` (straight down and straight up against an 8 × 8 supersampled CPU render: detail 85–120% of the reference, mean error < 2/255; before the fix 65–67% and 4.6–5.0)
- [x] Re-record goldens: nadir, zenith, band-bottom, partial-edges, seam-minified, tiled-minified, yaw90-wide (sharper caps and oblique labels; reviewed by eye). The other five are unchanged.
- [ ] Owner: M8 in VERIFICATION.md


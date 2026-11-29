# STATE — phase-02-macos-complete

> Live progress and resume point. Update before stopping work.

**Status:** T1–T11 and T13 done. T12: every scenario passes on the automated evidence and the owner's M1–M7; M8 (the T13 pole fix, by eye) waits on the owner.
**Resume at:** T12/T13, recording the owner's M8 result in VERIFICATION.md. If it passes, set the phase result to Pass and ask the owner before moving the phase to archive/.

## Blockers

None. (2026-11-29: test runs hung waiting for automation mode until the owner approved it; if they hang again, check `AutomationModeUI` for a prompt first.)

## Waiting on owner

Spec choices made in T1 where the stories leave room. Each is reversible before T3–T5 implement it:
- detection.md §2 rule 2: a file whose GPano `ProjectionType` is something else (for example `cylindrical`) is **flat even if it is 2:1**.
- camera.md §3: with no heading, a partial panorama opens facing **the centre of its crop** (the image centre the user sees), not yaw 0.
- camera.md §10: zooming out is not limited on a partial panorama; past the crop's size the view centres it and shows background.
- projection.md §9: flat photos are fitted **up as well as down**, so a small photo fills the window.
- projection.md §10: background colour sRGB (31, 31, 31).
- detection.md §5: EXIF orientation is applied to every photo (resolves the phase-01 note below for flat photos).
- folder.md §2: our own locale-free natural sort, not Finder's; §4: a failed step still moves the position, so the next step goes past the bad file.

## Environment (carried over from phase-01, checked 2026-11-25)

- Xcode 27.2, Swift 6.4.2, macOS 27.2.1, Apple Silicon (arm64)
- UI tests need macOS automation mode (approved 2026-11-26).
- Metal Toolchain 27B47 installed; reinstall after an Xcode update.

## Waiting on owner (T12)

- Manual check M8 in VERIFICATION.md: the T13 pole fix on a real panorama, and smoothness again. (M1–M7 passed 2026-11-29.)
- The T8 brief `handoff-T8.md` was not found in the repo or the home folder on 2026-11-29; T8–T12 were done from PLAN.md at the owner's word. If the brief turns up, check it for anything PLAN.md lacks.

## App notes (T8–T11)

- Keys: arrows, "+" / "−" and Page Up / Page Down are handled in `InteractivePanoramaView.keyDown` (`KeyMapping`); "0", "[" and "]" are menu shortcuts. The view takes first responder when it joins a window, so keys work without a click. Held arrows are released when the view loses focus or the window resigns key, so none gets stuck.
- Bare-key menu items are disabled when no viewer window is focused (open panel) and while the export save sheet is up (`isExportPanelShown`); the sheet keeps the window focused for SwiftUI. `ExportUITests` types "0]" into the name field to prove it.
- Windows: `WindowGroup(for: WindowOpen.self)`. `WindowOpen` carries a UUID because SwiftUI brings an existing window forward for an equal value, and a window may have browsed away from the URL it opened with. A File › Open from a photo window that then fails leaves its new window empty, with the alert; the first window keeps its photo.
- Export: `ViewerModel.export(to:scale:)` → `renderer.renderView` → `JPEGWriter` (encoded in memory, written atomically off the main thread; write errors mapped from Cocoa/POSIX codes). Refuses the open photo's own file, by path and file identity. ImageIO always writes EXIF ColorSpace and pixel size into a JPEG; nothing from the original is copied.
- Escape leaves full screen via `cancelOperation` on the panorama view; outside full screen it is passed on.

## Renderer notes (T6)

- One fragment shader for every content: `mode` 0 projects (§1–§6, crop in radians; the whole sphere for `full`), `mode` 1 fits a flat photo (§9). Outside the crop or the fitted rect: `BACKGROUND`, passed as linear light so the sRGB target writes 31.
- The §5 seam fix now applies to the crop's wrap point too, so a partial panorama's gap edge doesn't pick the smallest mip.
- Tiles: separate textures bound as `array<texture2d<half>, 16>`; `TextureUploader` copies the interior straight from the decoded buffer and only the overlap strips through a staging buffer. 32768 × 16384 on a 16384 GPU is 3 × 2 tiles. Tiles stop at mip level 4 (§8), so near the poles a tiled render keeps finer lines than a single texture; the tiled-vs-single test keeps away from the poles.
- **Poles (T13):** the sampler picked the mip level from the u footprint, which near a pole is thousands of texels per pixel, so the cap blurred to a radial smear (the old nadir/zenith goldens show it). Now anisotropic (16) with the u gradient shortened to ≤ 16 × the v footprint (projection.md §5). Checked on the owner's drone photo with a throwaway test (not committed: the photo is theirs). `PoleSamplingTests` compares against an 8 × 8 supersampled CPU render; a plain full-resolution reference rewards aliasing, so don't use one.
- Upload waits for mip generation and checks the command buffer, so a GPU allocation failure is `.notEnoughMemory`, not black.
- **Decoder fix found here:** a `CGContext` of 2 GB or more draws nothing without an error, and 32768 × 16384 RGBA is exactly 2 GB, so the T5 decoder returned an all-zero image at the D3 maximum. It now draws in strips of ≤ 1 GB, and rejects an opaque image still at alpha 0 after drawing (ImageIO also fails silently under memory pressure) as `.notEnoughMemory`.
- The full 32768 × 16384 decode-and-draw test peaks near 5 GB and gets the test host killed beside the rest of the suite on this 16 GB Mac, so it is opt-in: `TEST_RUNNER_SPHAERA_LARGE_TESTS=1 xcodebuild … test-without-building "-only-testing:ViewerTests/RendererContentTests/the32768x16384PhotoDecodesAndDrawsTiled()"`. Passed 2026-11-29. Swift Testing names need the `()` in `-only-testing`; without it nothing runs and the run still "succeeds".
- Golden renders added: partial-edges, band-bottom, flat-fitted, tiled-edge, tiled-minified (reviewed by eye). The seven phase-01 goldens are unchanged.

## Decoder notes (T5)

- ImageIO decodes truncated and corrupt files without error, filling the rest grey. `FileIntegrity` (Imaging/) rejects them as `.damaged` from each format's own markers: PNG chunk CRCs and IEND (system zlib's `crc32`; zlib ships in the macOS SDK, so no dependency), JPEG SOI/EOI. A JPEG with corrupt entropy data but intact markers still opens with grey areas, because JPEG has no checksum. HEIC is left to ImageIO.
- ImageIO reports **no properties** for a file over about 2^29 pixels, which is MAX_PIXELS. `DeclaredSize` reads the PNG IHDR or JPEG SOF so the reason is "too large", not "damaged". A HEIC over the limit still says "damaged" (no ispe parser); acceptable for v1, revisit if it comes up.
- Text that ImageIO can't identify (`not an image` named .jpg) is `.unsupportedFormat`; an empty file is `.damaged`; a folder is `.unsupportedFormat`.

## Carried over from phase-01

- EXIF orientation is ignored (now specified in detection.md §5; T5 applies it). Only the first image in a file is read; still out of scope.
- Window size and position are not restored. Not required by any story.
- App Sandbox off (D1: stays off this phase); signing ad hoc (phase-05).
- UI-test flake: the app launched under test with no visible window, so every UI test failed at its first `waitForExistence`. Seen once in phase-01, and on three runs in a row on 2026-11-29 around 00:15 (clean HEAD too). The owner saw the window appear only after clicking the Dock icon. Not reproduced: quitting with the window minimized, or with it closed, then running the tests both passed. The unified log kept nothing from that period. Hardened: UI tests now ignore saved window state and, if it happens again, attach a screenshot and the app's state to the failure. Read that attachment before changing anything.

## Log

- 2026-11-29  Phase created; PLAN.md written (T1–T12, 24 scenarios across 10 stories). D1–D3 open.
- 2026-11-29  D1–D3 resolved: owner accepted all three recommendations.
- 2026-11-29  T1 done: detection.md and folder.md (new); projection.md §6, §8–§10; camera.md §3, §5, §7, §10. Fixtures: 36 camera cases, 22 detection, 22 folder, 10 partial projection, 7 new photos (manifest schema 2). Independent recheck passed. Core 26/26; hosted app tests pass; UI tests blocked (flake, see Carried over).
- 2026-11-29  UI-test blocker cleared without a code change: full app suite passed (hosted + 5 UI tests). Recorded as an environmental flake.
- 2026-11-29  Owner: the window only appeared after a Dock click. Two reproduction attempts (minimized, closed) passed. Added UITestSupport.launch() (ignore saved state, diagnostics). App suite passes: hosted + 5 UI tests.
- 2026-11-29  T2 done: `ArrowKey`, `KeyDirection`, `KeyZoom(character:)` ("+", "=", "-", "−"), `Camera.keyTurn` / `keyZoom`; `Viewer` intents `arrowKeyDown` / `arrowKeyUp` / `keyZoom`, held keys turn on `tick` and count in `isAnimating`; an arrow key cancels inertia, a zoom key doesn't. Held keys are tracked even with no photo, and kept across opens. The coverage clamp for key turns waits for T3. Core 40/40 (13 keyboard fixture cases); app suite passes (hosted + 5 UI tests).
- 2026-11-29  T3 done: `PanoramaDetector`, `CropArea` (degrees; PLAN deviation), `Projection.partial`, `FlatPhoto`, `ShownAs`; `Viewer.State.showing(Content)` with `.panorama` / `.flat`, `showAsPanorama`, `resized(ViewSize)`, `showPreview` then `finishLoading` (keeps the view; a full-decode failure after a preview keeps the preview and reports the error). Coverage clamp in `Coverage` + optional `coverage:` on every Camera op; inertia stops an axis the clamp touches. `GPano` gains `ProjectionType` and the six crop fields (as Double, so non-integers reach detection); `PhotoInfo` gains byte size, capture date (`DateComponents`, no invented time zone) and camera model. `PhotoDecodeError`: `unsupportedFormat`, `damaged`, `tooLarge`, `missing`, `noPermission` (replaces `unreadable`). `Camera.reset(to:)` became `Camera.defaultView(for:viewSize:)`. App adapted minimally (see Interim). Core 55/55 (all 22 detection and 23 coverage cases); app suite passes (hosted + 5 UI tests).
- 2026-11-29  T4 done: `FolderSequence` (members per folder.md §1, NFC natural sort with ASCII-only case folding and a scalar tie-break, wrapping `stepped`), `FolderEntry`, `FolderReader` port. `Viewer`: `setFolder(_:for:)` (the listing may arrive before or after the photo; one for an older open is ignored), `step(.next / .previous) -> LoadRequest?` (nil with one member). A File › Open adopts its folder only once its photo shows, so a failed open keeps the previous photo's sequence; a step moves the position before decoding, so a failed member is passed next time. Core 67/67 (all 22 folder cases); app builds.
- 2026-11-29  T5 done: decoder reads GPano ProjectionType and crop fields, EXIF DateTimeOriginal (+ OffsetTimeOriginal when present) and TIFF Model, file size; decodes upright via ImageIO's thumbnail transform (orientation fixture matches the upright one); D3 limits checked from the header; `decodePreview` (≤ 4096 wide, nil for smaller photos) added to the `PhotoDecoder` port; `ViewerModel` shows the preview, then the full image without moving the view. Full error mapping, see Decoder notes. Tests: all 10 manifest fixtures, generated 16384 × 8192 (full + preview) and 32768 × 16384 (preview), header-declared oversize PNG/JPEG, truncated PNG/JPEG, corrupt PNG, empty, wrong extension, unreadable, folder, missing. Core 67/67; app suite passes (hosted + 5 UI tests).
- 2026-11-29  T6 done: partial mapping and `BACKGROUND`, flat mode (interim flat-as-full removed), tiles per §8, upload off the main thread with allocation failure reported as `.notEnoughMemory` (port reshaped, PLAN deviation), `renderView` for export. Decoder now draws in strips (2 GB `CGContext` limit, see Renderer notes). Tests: 10 partial projection cases on the GPU, uniform layout, background, flat fit and letterbox, tiled vs single texture at 4 views, overlap wrap, upload failure, preview/full swap, export path, 5 new goldens; opt-in 32768 × 16384 full decode passes alone. Core 67/67; hosted app tests pass.
- 2026-11-29  Test runs hung waiting for automation mode; owner approved it and runs work again.
- 2026-11-29  T7 done: `Files/FileManagerFolderReader` (lists every entry, hidden included, with regular-file-after-links; the core filters and sorts), `ViewerModel.open` lists the folder alongside the decode. Tests: listing kinds (hidden, folder, link, broken link), core sequence from a real listing, missing folder throws, open reads neighbours, single-photo folder. Hosted app tests 122 passed, 1 skipped (the opt-in large test).
- 2026-11-29  UI suite after T7: 4 of 5 passed; `testDragMovesTheSceneWithThePointerAndZeroResets` failed once with "Failed to look up screen 3: Failed to match screen with displayID 3" (XCUITest display lookup) and passed on rerun. Environmental; watch for it.
- 2026-11-29  T8 done: arrow keys on a display link timed from the key-down, "+"/"−" by character, ]/[ and Page Down/Up plus Go › Next/Previous Photo, View › Show as Panorama (flat only), flat photos static (Reset View disabled). Tests: `KeyboardInputTests` (hosted, drives frames directly since XCUITest can't hold a key), `BrowsingAndOverrideTests`, `KeyboardAndBrowseUITests` (5).
- 2026-11-29  T9 done: Escape leaves full screen; View › Show Info (⌘I) inspector (`InfoPanel`, `InfoText`); export and open alerts name the file and give the reason. Tests: `InfoTextTests`, `WindowFeaturesUITests` (3).
- 2026-11-29  T10 done: value-based windows, File › Open → new window from a photo window, in place from an empty one; ⌘N empty. Tests: `MultipleWindowsUITests` (3).
- 2026-11-29  T11 done: File › Export View… (⇧⌘E). Tests: `ExportTests` (7), `ExportUITests` (3).
- 2026-11-29  Full run: core 67/67; app 171 passed, 1 skipped (19 UI tests), no flakes.
- 2026-11-29  T12: VERIFICATION.md written (24 scenarios: 15 Pass, 9 pending manual checks M1–M7); ROADMAP matrix: phase-02 stories In progress.
- 2026-11-29  Owner: M1–M7 pass. Finding: a real drone panorama's nadir was a blurred radial smear.
- 2026-11-29  T13 done: projection.md §5 "Poles" (anisotropic sampling, u gradient shortened); `PoleSamplingTests`; 7 goldens re-recorded and reviewed. M8 added for the owner.
- 2026-11-29  Full run after T13: core 67/67; app hosted 154 passed, 1 skipped; UI 19/19 (rerun after the runner hung once before connecting). Golden manifest was never committed (owner's global gitignore lists manifest.json); `.gitignore` now re-includes fixture manifests.

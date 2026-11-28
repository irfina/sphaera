# STATE — phase-02-macos-complete

> Live progress and resume point. Update before stopping work.

**Status:** T1–T5 done. T6–T12 not started.
**Resume at:** T6 (Metal renderer). T7 (folder reader adapter) is also unblocked.

## Blockers

None.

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

## Interim app code to replace

- `ViewerModel` shows a **flat** photo as a full panorama at the default view (`renderer.show(Panorama(… .full))`, `draw(Viewpoint.default(for: nil))`) because the renderer has no flat mode yet. T6 replaces it with the flat draw; T8 wires View › Show as Panorama (`Viewer.Intent.showAsPanorama`).
- The renderer draws partial panoramas as full until T6's partial mapping. The core already clamps their view (camera.md §10).
- The decoder now accepts up to 32768 × 16384, but the renderer still uploads one texture (limit 16384), so anything wider than 16384 fails the upload and draws nothing until T6's tiles. T6 should also full-decode the generated 32768 × 16384 image (T5 tests only preview it, to keep the suite's memory down).
- `ViewerModel` doesn't call `Viewer.setFolder` yet; T7 adds the reader, T8 the Next/Previous commands.

## Decoder notes (T5)

- ImageIO decodes truncated and corrupt files without error, filling the rest grey. `FileIntegrity` (Imaging/) rejects them as `.damaged` from each format's own markers: PNG chunk CRCs and IEND (system zlib's `crc32`; zlib ships in the macOS SDK, so no dependency), JPEG SOI/EOI. A JPEG with corrupt entropy data but intact markers still opens with grey areas, because JPEG has no checksum. HEIC is left to ImageIO.
- ImageIO reports **no properties** for a file over about 2^29 pixels, which is MAX_PIXELS. `DeclaredSize` reads the PNG IHDR or JPEG SOF so the reason is "too large", not "damaged". A HEIC over the limit still says "damaged" (no ispe parser); acceptable for v1, revisit if it comes up.
- Text that ImageIO can't identify (`not an image` named .jpg) is `.unsupportedFormat`; an empty file is `.damaged`; a folder is `.unsupportedFormat`.

## Carried over from phase-01

- Renderer `show` can't report texture allocation failure through the port (now T6).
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

# STATE — phase-04-web-complete

> Live progress and resume point. Update before stopping work.

**Status:** T1 and T2 done 2026-12-03. T3–T14 not started.
**Resume at:** T3. Owner's answers to D1–D3 (PLAN.md "Decisions needed") are still open; T2–T9, T11 and T12 don't wait on them; T10 waits on D1 and T13 on D3.

## Blockers

- **Playwright Firefox won't launch** (carried from phase-03; details in `docs/phases/archive/phase-03-web-foundation/STATE.md` "Blockers"). Firefox 159 from Playwright 1.65.2 exits at launch on macOS 27.2, headless ("Could not find profile folder") and headed (a sandbox-extension error). Route: D3.

## Waiting on owner

- **D1–D3** in PLAN.md (raised 2026-12-03): how File › Open reaches a new tab; verifying US-13's HTTPS clause in phase-07; the route to Firefox evidence.

## Environment (checked 2026-12-03)

- macOS 27.2, Apple Silicon; Node 24.14.0, npm 11.13.0
- TypeScript 7.0.2, Playwright 1.65.2; browsers: Chrome Headless Shell 159, WebKit 27.2, Firefox 159 (does not launch)
- The owner has Chrome and Safari, no Firefox

## Notes for later tasks

Carried from phase-03:

- The web core API is `apps/web/core/src/index.ts`. Ports return `Result` values and never reject. `Viewer.open(file)` takes the DOM `File` (it satisfies `PhotoFile`); intent times are seconds on one clock (`event.timeStamp / 1000`).
- `ViewerPage` (app/UI) owns the open flow and mirrors the Viewer (`#sync`). All input goes through `page.apply(intent)`; `CanvasInput` wires the canvas, and `page.animateFrom(time)` ticks inertia. Arrow keys can reuse `animateFrom` from the key-down `timeStamp`. Shortcuts are ignored while the alert is open; the modal alert also makes the canvas inert.
- The macOS sources are the reference for the port: `apps/macos/ViewerCore/Sources/ViewerCore/Domain/` for the core (including `resized`, keyboard intents, `CropArea`, `FolderSequence`) and `apps/macos/Viewer/Rendering/` for flat mode, tiling and export.
- Playwright's Chromium renders WebGL with SwiftShader unless launched with `--use-angle=metal`, which `playwright.config.ts` passes on macOS.
- WebKit decodes truncated files silently as partly grey; `ImageHeader.ts`'s integrity checks are what reject them there. `imageOrientation: "none"` is an alias of `"from-image"` in browsers; use `"flipY"` to test orientation handling.
- Safari keeps ⌘O for itself (phase-03 W9); File › Open in the page's menu is the way in. HEIC opens in Safari (W11).
- `WEB_PIXELS_PER_NOTCH`, `WEB_LINES_PER_NOTCH` and `WEB_PINCH_PIXELS_PER_E` passed the manual feel checks in Chrome and Safari (phase-03 W3–W5).
- `.claude/launch.json` (untracked) starts the dev server for the desktop app's browser pane on port 4360.
- Planting a core file that imports `app/` makes `tsc -b` write `.js` files next to `app/` sources; delete them after such an experiment.

Added by T1 (projection.md §11, rows "Tile upload", "Preview", "Allocation failure", "Export"):

- Tiles come from one `ImageBitmap` via `UNPACK_SKIP_PIXELS` / `UNPACK_SKIP_ROWS` (WebGL2 ignores `UNPACK_ROW_LENGTH` for `ImageBitmap` sources); reset both to 0 afterwards. Repeated (non-wrapping) edges have no source rectangle in the bitmap: they are built in a typed array from the edge row/column read with an `OffscreenCanvas` 2D context. The `tiled-edge` golden is what proves that path is exact.
- Tiled textures set `TEXTURE_MAX_LEVEL` = 4. One `getError()` after the whole upload; any error → delete that photo's textures, "not enough memory".
- Export reuses the renderer's offscreen `RGBA8` path (the golden-test readback in `WebGLPanoramaRenderer.ts`) at the canvas's backing size, then `OffscreenCanvas.convertToBlob` JPEG 0.9. Size limit: `MAX_TEXTURE_SIZE` / `MAX_VIEWPORT_DIMS`, else "The view couldn't be rendered."

Added by T2:

- `Viewer` intents `arrowKeyDown`, `arrowKeyUp`, `keyZoom` and `resized`; getters `heldArrowKeys` and `isKeyTurning`; `isAnimating` now includes held keys. `tick` turns by held keys, then steps inertia, as ViewerCore does. Held keys survive an open.
- `resized` only records `viewSize` for now: T3 adds `Camera.constrain` with coverage, and `defaultView` taking the view size. The adapter doesn't send `resized` or the key intents yet (T8).

## Log

- 2026-12-03  Phase created after phase-03 passed with Firefox as an accepted gap. PLAN.md written: 28 scenarios across US-04, 06–15 plus phase-03's ten in Firefox; decisions D1–D3 raised.
- 2026-12-03  T1: web rows added to projection.md §11 (tile upload, preview, allocation failure, export). No formula, constant or fixture changes.
- 2026-12-03  T2: keyboard and resize intents in the web Viewer; `core/tests/keyboard.test.ts` mirrors KeyboardTests.swift's Viewer cases. 88 core tests pass.

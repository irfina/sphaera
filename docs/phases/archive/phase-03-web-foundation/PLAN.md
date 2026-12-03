# PLAN — phase-03-web-foundation

> Implements **US-01, US-02, US-03, US-05** on the **web**. The macOS side of these stories is phase-01 (archived); the Windows side is phase-05 (ROADMAP.md).
> Structure, stack and conventions: ARCHITECTURE.md (§1 "Web app"). Progress: STATE.md. "Done" is decided only in VERIFICATION.md.

## Goal

Open a photo in the browser and look around it: drag, zoom and reset. Do this on top of a pure TypeScript core and a WebGL2 renderer that pass the same `shared/fixtures` as the macOS app, in Chromium, Firefox and WebKit. phase-04 then adds the remaining stories on this base.

Unlike phase-01, the spec and fixtures are final (phase-02). This phase ports them; it should not need to change them, except to add the web rows that the specs' per-platform tables lack (T1).

## Scenario coverage

Every scenario of the phase's stories must be claimed by a task before the phase can pass verification. Each scenario is verified in Chromium, Firefox and WebKit (Playwright) and by the owner in Chrome, Firefox and Safari.

| Story | Scenario | Task(s) |
|---|---|---|
| US-01 | Open from the File menu | T4, T6 |
| US-01 | Open by drag and drop | T4, T6 |
| US-01 | Empty state | T6 |
| US-02 | Dragging turns the view | T1, T3, T5, T7 |
| US-02 | Yaw wraps around | T3, T5, T7 |
| US-02 | Pitch stops at straight up and straight down | T3, T5, T7 |
| US-02 | Inertia after release | T3, T7 |
| US-03 | Zoom with scroll wheel or trackpad pinch | T1, T3, T5, T7 |
| US-03 | Zoom stays within limits | T3, T5, T7 |
| US-05 | Reset to the default view | T3, T4, T7 |

## Scope notes

- **Every opened photo is treated as a full panorama**, as in phase-01. Detection, flat photos and partial panoramas (US-06, US-07) are phase-04; so are their golden cases (`partial-edges`, `band-bottom`, `flat-fitted`).
- **No tiling yet.** A photo larger than the WebGL2 `MAX_TEXTURE_SIZE` fails with a plain error naming the limit. Tiling, the preview and the `tiled-*` golden cases are US-08 (phase-04). The macOS phase-01 limit was 16384; here it is whatever the browser reports, often 8192 or 16384.
- **Core port covers what these stories use, plus all of `camera.json` except `coverage`.** The keyboard cases are pure functions in the same file, so they are ported now; the keys themselves are wired in phase-04 (US-04). `coverage` needs `CropArea` (US-07, phase-04).
- **One tab.** Multiple windows (US-14), folder browsing (US-09), full screen, info, errors and export are phase-04. Opening a second photo replaces the first in the same tab.
- **No service worker or manifest yet** (US-13 *(web)* is phase-04). The dev server serves the files; nothing is cached.
- **Browsers:** current Chrome, Edge, Firefox and Safari on desktop (PRODUCT.md C-2). Automated tests use Playwright's Chromium, Firefox and WebKit builds; WebKit stands in for Safari, so the owner's manual checks in real Safari are what count for it.

## Deviations from ARCHITECTURE.md

- **Web core names where TypeScript can't mirror Swift (T3, 2026-12-03).** §3 asks for the same names in every core. TypeScript has no overloading by argument label, so Swift's `Camera.zoom(_:notches:)` and `zoom(_:pinchScale:)` are `Camera.zoomNotches` and `Camera.zoomPinch`. The core can't name the DOM `File` (§2 boundary), so `Photo` holds a `PhotoFile` (`{ name }`, which a `File` satisfies) where Swift holds a `URL`; `loading` holds that file reference, as in the macOS core (phase-01 deviation). Swift's internal `Viewpoint(clamping:)` is the public `Viewpoint.clamped`, which still can't build an invalid view.

- **Shaders in a TypeScript module (T5, 2026-12-03).** §2's tree says "shaders .glsl". The build is `tsc` only (§1), which can't import a `.glsl` file, and fetching one at run time would make creating the renderer asynchronous and add a request that can fail. The GLSL lives as template strings in `app/Rendering/panoramaShaders.ts`, which also lets the fragment shader and the projection test hook share one `project()` by composition.

## Decisions needed before starting

- ~~**D1: Dev dependencies (blocks T2).**~~ Resolved 2026-12-01: the owner approved both `typescript` and `@playwright/test` as dev dependencies.
  Was: CLAUDE.md requires asking before adding a third-party dependency. ARCHITECTURE.md §1 proposes exactly two, both dev-only, neither shipped to users:
  - `typescript`: the compiler (`tsc`), for type checking and emitting the ES modules the browser loads.
  - `@playwright/test`: runs renderer, decoder and UI tests in real Chromium, Firefox and WebKit. `npx playwright install` downloads the three browser builds (about 500 MB, into `~/Library/Caches/ms-playwright`; 1.2 GB in practice, T2).
  Without Playwright, renderer and UI tests could not run in Firefox or WebKit, and the golden-image checks would be manual. Recommendation: **approve both**, versions pinned in `package-lock.json`.
- ~~**D2: Where the menu lives (blocks T6).**~~ Resolved 2026-12-01: option (a), a thin File/View menu bar that fades out over the photo.
  Was: A browser page has no OS menu bar, but the stories name File › Open, View › Reset View and so on (USER-STORIES.md "Web mapping"). Options: (a) a thin menu bar across the top with File and View menus, which fades out over the photo while it isn't being used and comes back on pointer movement near the top or Alt; (b) a single "⋯" button that opens a menu. Recommendation: **(a)**: it matches the menu names in the stories and the desktop apps, and keeps "the photo is the interface" (PRODUCT.md principle 3).

## Tasks

### T1: Spec web rows (implements US-02, US-03)
Covers scenarios: "Dragging turns the view", "Zoom with scroll wheel or trackpad pinch"

Spec first (CLAUDE.md workflow rule 5). These add the web adapter's conversions; no shared formula changes.

- [x] `shared/spec/camera.md` §6 table: web rows for `wheel` in pixel, line and page mode, trackpad pinch as `wheel` with `ctrlKey` (Chromium, Firefox) and as Safari `gesturechange`; the DOM sign (z = −`deltaY`), one event = one step, and the Chromium Ctrl + mouse wheel limitation. Each row's feel is checked in the owner's manual checks (T8).
- [x] `camera.md` §4: drag uses `PointerEvent` `clientX`/`clientY` deltas and the canvas size in CSS pixels; §7: web keyboard notes for phase-04 (`KeyboardEvent.key`, `repeat` ignored for turning, release held arrows on `blur`).
- [x] `shared/spec/projection.md` §11 "WebGL2 port": texture origin with `UNPACK_FLIP_Y_WEBGL` false, bottom-left `gl_FragCoord` (no y flip; flip `readPixels` in tests), `dFdx`/`dFdy` and `textureGrad`, sRGB (`SRGB8_ALPHA8` textures, and the shader encodes its output to sRGB because the canvas framebuffer doesn't), anisotropy through the extension, `MAX_TEXTURE_SIZE`, context loss.
- [x] Spec headers in `camera.md`, `projection.md`, `detection.md` and `folder.md` name the web core ("Shared by all apps").
- [x] `folder.md` §1: web membership for an opened or dropped folder (direct children only), several files, or a single file (no sequence). Needed by phase-04, written now with the other web rules.
- [x] New constants `WEB_PIXELS_PER_NOTCH` (100), `WEB_LINES_PER_NOTCH` (3) and `WEB_PINCH_PIXELS_PER_E` (100) in camera.md §2, `camera.json`'s constants table and ViewerCore's `CameraConstants`, so every core keeps one table. ViewerCore tests 67/67.

### T2: Web project scaffold (implements: setup for US-01, US-02, US-03, US-05)
Covers scenarios: none directly (prerequisite).

- [x] `apps/web/package.json` (private, `"type": "module"`, Node ≥ 24) with `typescript` 7.0.2 and `@playwright/test` 1.65.2 as exact devDependencies; `package-lock.json` committed
- [x] `tsconfig.base.json` (strict, `erasableSyntaxOnly`, `rewriteRelativeImportExtensions`, `types: []`); `core/tsconfig.json` with `lib: ["ES2023"]` only, so DOM and Node APIs don't type-check in the core (checked with a planted `document` and `process`)
- [x] `app/tsconfig.json` (DOM lib, references the core) emitting ES modules to `dist/app`, mirroring the source folders so `../core/src/…` imports resolve to `dist/core/src/…`; `core/tests/tsconfig.json` and `tests/tsconfig.json` type-check the tests without emitting
- [x] `tools/serve.mjs`: dependency-free static server for `apps/web/` and, read-only at `/shared/`, the repository's `shared/` folder; 127.0.0.1 only; refuses paths outside both roots (smoke test)
- [x] npm scripts: `build` (`tsc -b` plus the two test type-checks), `test:core` (`node --test`), `test:browser` (`playwright test`, which builds and starts the server), `serve`
- [x] `.gitignore`: `node_modules/`, `apps/web/dist/`, Playwright output, `*.tsbuildinfo`
- [x] Web commands in CLAUDE.md "Commands"
- [x] Boundary test (`core/tests/boundary.test.ts`, from T3's list): no core source imports from outside `core/`. Checked against a planted bare, named, re-export and dynamic import; the first version missed the bare `import "…"` form and was fixed.
- [x] Smoke tests (`tests/smoke.spec.ts`): the app module loads without errors and WebGL2 is available; fixtures are served; traversal is refused
- [x] Fresh-copy check (2026-12-03, copy of the tracked and new files): `npm ci`, build and core tests pass; browser tests 6/6 in Chromium and WebKit; no untracked files beyond the ignored `dist/`, `node_modules/`, `test-results/`
- [ ] **Firefox:** Playwright's Firefox 159 build exits at launch with "Could not find profile folder" on this Mac (macOS 27.2), even launched directly with an existing profile folder, outside the shell sandbox, and after a forced reinstall. The two smoke tests that don't open a page pass in the Firefox project. See STATE.md "Blockers".

### T3: Web core (implements US-02, US-03, US-05)
Covers scenarios: all of US-02 and US-03, and "Reset to the default view"

A port of ViewerCore's phase-01 types, with the same names (ARCHITECTURE.md §3). Read the Swift sources for the deviations already found there (PLAN.md of phase-01: `loading` holds the file reference, two-step open).

- [x] `Viewpoint` with validating factory (throws on out-of-range FOV or pitch; normalises yaw)
- [x] `Camera`: `drag`, `zoom` (notches and pinch scale), `inertiaStep`, `reset`, `keyTurn`, `keyZoom`; time passed in. `DragTracker` for release velocity (camera.md §5)
- [x] `Photo`, `PhotoInfo` (file name, pixel size, GPano headings), `Panorama`, `Projection.full`
- [x] `Viewer` aggregate: `empty` / `loading` / `showing`; `open` returns a load request and `finishLoading` completes it; a failed load keeps the previous state; a late result from an earlier open is ignored
- [x] Ports as TypeScript interfaces: `PhotoDecoder`, `PanoramaRenderer`
- [x] Tests (`node --test`): every `camera.json` case except `coverage`; the constants table against the code; the Viewer state machine (mirroring `ViewerTests.swift`); Viewpoint, PhotoInfo and key-mapping checks (mirroring `ViewpointTests.swift`, `KeyboardTests.swift`). Core tests 77/77 (2026-12-03)
- [x] Boundary test: no file under `core/src` imports from outside `core/` (done in T2)

### T4: Decoder adapter (implements US-01, US-05)
Covers scenarios: "Open from the File menu", "Open by drag and drop", "Reset to the default view" (initial heading)

- [x] `app/Imaging/`: decode a `File` in a Web Worker with `createImageBitmap(file, { imageOrientation: "from-image", premultiplyAlpha: "none", colorSpaceConversion: "default" })` and transfer the `ImageBitmap` back
- [x] Read the pixel size from the PNG IHDR or JPEG SOF header **before** decoding, and reject photos over `MAX_TEXTURE_SIZE` (phase scope) or the projection.md §8 limits
- [x] JPEG APP1 reader: find the XMP packet and read GPano `InitialViewHeadingDegrees` and `PoseHeadingDegrees`, matched by namespace URI, not prefix (as the macOS decoder does)
- [x] Errors map to the core's decode error values: unsupported format, unreadable, too large. HEIC is "unsupported format" where the browser can't decode it (PRODUCT.md open question 6)
- [ ] Playwright tests in all three engines: every manifest fixture decodes to its size, heading and default view; marker colours read back correctly (orientation, seam edges); the heading fixture opens at yaw 90°; truncated and non-image files fail with the right error

- Done 2026-12-03 in Chromium and WebKit (`tests/decoder.spec.ts`, `tests/imageHeader.spec.ts`; 58/58 with the smoke tests); Firefox blocked (STATE.md). Checked by breaking the decoder: flipping the image fails the marker probes, and without the integrity check WebKit opens truncated JPEGs and PNGs as if whole. Also reads PNG `iTXt` XMP and `eXIf` orientation (no fixture has either). Not covered: HEIC, which has no fixture (no synthetic HEIC can be generated without macOS tools); Chromium and Firefox don't decode it, so it is "unsupported format" there, and Safari's HEIC support is a manual check (T8).

### T5: WebGL2 renderer (implements US-02, US-03)
Covers scenarios: "Yaw wraps around" (no visible seam), and the visual result of all US-02 and US-03 scenarios

- [x] `app/Rendering/`: implements `PanoramaRenderer`. One full-screen triangle; the fragment shader follows projection.md §§1–5, ported from `apps/macos/Viewer/Rendering/Panorama.metal`, including the pole and seam handling and explicit gradients (`textureGrad`)
- [x] Texture: `SRGB8_ALPHA8`, mipmapped, `REPEAT` horizontally; anisotropic filtering at `MAX_ANISOTROPY` through `EXT_texture_filter_anisotropic` where present. If an engine lacks it, record the effect on the goldens as a deviation
- [x] Canvas sized in device pixels (`devicePixelRatio`), resized with `ResizeObserver`
- [x] `projection.json` checked on the GPU: render the cases' rays into an `RGBA32F` target (`EXT_color_buffer_float`) and read them back, the WebGL counterpart of the macOS `projectPoints` kernel
- [ ] Golden tests in all three engines against `shared/fixtures/golden/` with the manifest tolerance, for the full-panorama cases (default, seam, yaw90-wide, zenith, nadir, yaw270-zoomed, seam-minified). A failure is fixed in the shader, not by loosening the tolerance; an engine-specific difference that can't be fixed becomes a deviation here with the owner's agreement
- [x] Draw only when the Viewpoint changes or inertia is running; no idle `requestAnimationFrame` loop
- [x] WebGL context loss: restore and re-upload on `webglcontextrestored` (a GPU reset in the browser must not leave a black page)

- Done 2026-12-03 in Chromium and WebKit (`app/Rendering/`, `tests/renderer.spec.ts`; 30 renderer tests, 88/88 browser tests in all); Firefox blocked (STATE.md). All seven golden cases pass in both engines with the manifest tolerance unchanged, and both `projection.json` groups (`cases` and `partialCases`) pass at 1e-4° and 1e-6. Both engines have the anisotropy extension (level 16). Checked by breaking the shader: dropping the sRGB encode, sampling with the sampler's own derivatives, a Metal-style y flip, and a single pole sample each fail the goldens in both engines.
- Playwright's Chromium runs with `--use-angle=metal` on macOS (`playwright.config.ts`): without it, headless Chromium renders with SwiftShader, a CPU rasteriser, where both `projection.json` groups miss the 1e-4° tolerance and `yaw90-wide` fails (1015 pixels, worst 57). Desktop Chrome on a Mac uses the GPU, as the flag does.
- The shader carries the §6 crop mapping (checked by `partialCases`) but not flat photos (§9) or tiles (§8): phase-04 (US-06, US-08). The renderer keeps the shown `ImageBitmap` for re-upload after a context loss and closes it when replaced.

### T6: Page, empty state, File › Open, drag and drop (implements US-01)
Covers scenarios: "Open from the File menu", "Open by drag and drop", "Empty state". Blocked by D2.

- [x] `app/index.html` and `app/UI/`: full-window canvas, menu (per D2) with File › Open (Ctrl+O / ⌘O where the browser lets the page take it) and View › Reset View ("0")
- [x] Empty state: centred prompt to open or drop a photo, with an Open… button
- [x] File › Open through a hidden `<input type="file" accept="image/jpeg,image/png,image/heic">`
- [x] Drop anywhere on the page replaces the current photo; any file is accepted so an unsupported one gets a plain message (full error UX is US-12, phase-04)
- [x] Tab title = file name
- [ ] Playwright UI tests in all three engines: empty state shows the prompt; opening a fixture via the file input sets the title and shows the default view; a synthetic drop opens a photo

- Done 2026-12-03 in Chromium and WebKit (`app/index.html`, `app/styles.css`, `app/UI/`, `app/Files/`, `tests/ui.spec.ts`; 11 UI tests, 110/110 browser tests in all); Firefox blocked (STATE.md). Beyond the list: the File menu, its shortcut and the empty state's button each open the chooser; a failed open shows an alert naming the file and why (the macOS app's wording; "too large" names the browser's texture limit when that was the cause) and keeps the current photo; a damaged first photo leaves the empty state; the menu bar fades over a photo after 2 s and comes back near the top or on Alt; a stale open never reaches the renderer. Without WebGL2 the empty state says so and Open is disabled.
- Checked by breaking the page: showing a stale open's photo, and a menu bar that never fades, each fail their test. The first version of the stale test checked only the final state and missed the mutation (decodes finish in order, so the old photo flashed and was then replaced); it now records every image the renderer is asked to show.
- Found in Chromium: clicking a menu item closed the menu before the click landed (Chromium focuses buttons on click and the focus check ran mid-move); the bar now uses `relatedTarget`. WebKit, which doesn't focus buttons on click, never showed it.
- `window.sphaera` exposes the page's objects for tests; nothing in the app reads it.

### T7: Input mapping (implements US-02, US-03, US-05)
Covers scenarios: all of US-02 and US-03, and "Reset to the default view"

- [x] Pointer drag (Pointer Events with pointer capture) → `Camera.drag`; release velocity → inertia, run by `requestAnimationFrame` only while `viewer.isAnimating`, its first tick timed from the release event's `timeStamp`
- [x] Release without movement → no inertia (the core's still-time rule)
- [x] Wheel and pinch → `Camera.zoom` per the T1 rows; `preventDefault` so the page itself never scrolls or zooms
- [x] Reset: View › Reset View, "0" and double-click
- [x] No viewing constants in `app/`; all come from the core
- [ ] Tests: input conversion unit tests (in the browser); Playwright: drag direction and reset, double-click and menu reset, wheel zoom, in all three engines

- Done 2026-12-03 in Chromium and WebKit (`app/UI/InputMapping.ts`, `app/UI/CanvasInput.ts`, `ViewerPage.apply`/`animateFrom`, `tests/input.spec.ts`; 11 input tests, 132/132 browser tests in all); Firefox blocked (STATE.md). The conversions run in the page from the built module. Beyond the list: yaw wrap past 360°, both pitch limits, both FOV limits, a new drag and "0" each stopping inertia, Safari gesture events (synthetic: Playwright can't pinch), and no effect with no photo open.
- Checked by breaking the adapter: the wheel sign flipped, no inertia loop, no `preventDefault` on `wheel`, the drag measured in device pixels (fails in WebKit, whose profile has device scale 2), no double-click reset, and the gesture scale taken as is instead of as a ratio each fail tests.
- Adapter choices: wheel and gesture events are taken on the window, so nothing over the menu bar or empty state scrolls or zooms the page, but only those over the canvas zoom. A `ctrlKey` wheel during a Safari gesture is ignored, in case WebKit sends a pinch both ways. `pointercancel` ends a drag like a release. An inertia frame advances at most 0.1 s, the macOS display link's clamp; it is a frame-timing guard, not a camera.md constant. Each inertia tick draws on the next frame (the renderer draws on demand), one frame behind, as before T7.

### T8: Phase verification
- [x] Create VERIFICATION.md: for each scenario in the coverage table, the evidence per engine, the result and the date
- [x] Manual checks for the owner in Chrome, Firefox and Safari (done in Chrome and Safari 2026-12-03, all pass; Firefox accepted as a gap): drag feel, inertia stop time, trackpad pinch, mouse-wheel step, trackpad scroll-zoom speed, drop from Finder, and a side-by-side look against the macOS app on the same fixture
- [x] Mirror results into the ROADMAP.md matrix. US-01, 02, 03 and 05 stay "In progress" until phase-05 (Windows) also passes.

- VERIFICATION.md written 2026-12-03 at `fdbe4b1`: 77/77 core tests, 132/132 browser tests in Chromium and WebKit. Four scenarios pass in both engines on automated evidence alone. The other six wait on the owner's checks W1–W11, which add the STATE.md T8 notes (Retina sharpness, ⌘O, Safari pinch, double-click, HEIC in Safari). The ROADMAP matrix needed no change, since all four stories were already "In progress".
- **Firefox recorded as a gap (owner, 2026-12-03).** Chromium and WebKit are verified now. Every Firefox cell stays "Not verified", so the phase can't pass until Firefox evidence comes in, by any of the routes in STATE.md. The manual checks run in Chrome and Safari only until then.
- **Firefox gap accepted (owner, 2026-12-03).** After W1–W11 passed in Chrome and Safari, the owner accepted the gap: phase-03 passes on Chromium/Chrome and WebKit/Safari evidence, with every Firefox cell left "Not verified". Firefox evidence for US-01, 02, 03 and 05 (the browser suite with `--project=firefox`, and W1–W10 in a real Firefox) moves to phase-04's verification, together with phase-04's own stories.

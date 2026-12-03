# STATE — phase-03-web-foundation

> Live progress and resume point. Update before stopping work.

**Status:** Phase **passed** with Firefox as an accepted gap (owner, 2026-12-03): every scenario passes in Chromium/Chrome and WebKit/Safari, including W1–W11. Firefox evidence moves to phase-04.
**Resume at:** archived 2026-12-03. Next: create phase-04-web-complete, carrying the Firefox blocker and evidence (this file's Blockers) into it.

## Blockers

- **Playwright Firefox won't launch** (found in T2, 2026-12-03). Firefox 159 from Playwright 1.65.2 prints "Could not find profile folder" and exits with code 1, on any `-profile` folder and with `-CreateProfile`, inside and outside the shell sandbox, after `npx playwright install --force firefox`. Chromium (headless shell 159) and WebKit 27.2 run fine. Likely this Firefox build vs macOS 27.2. Headed (`headless: false`, 2026-12-03, inside the shell sandbox) also fails at launch, differently: "sandbox_extension_issue_file_to_process failed for …/plugin-container.app: 1 (Operation not permitted)", then a GPU Helper `_LSModifyNotification` error -50. Not yet tried: headed outside the shell sandbox, or a newer Playwright release. Until fixed, Firefox evidence for VERIFICATION.md has to come from the owner's manual checks in a real Firefox.

## Waiting on owner

- **Where Firefox evidence comes from** (raised 2026-12-03). The owner has no Firefox on this Mac, only Safari and Chrome, so the Blockers fallback ("the owner's manual checks in a real Firefox") has no source either. Playwright's Firefox is its own download and doesn't need a system Firefox, so this doesn't change the automated blocker. Options: install Firefox for the T8 manual checks; retry with a newer Playwright release; or verify Firefox on another machine. **Decided 2026-12-03: recorded as a gap** in VERIFICATION.md; Chromium and WebKit verified now, every Firefox cell "Not verified" until one of these routes is taken. **Gap accepted 2026-12-03:** phase-03 passes without Firefox; Firefox evidence moves to phase-04.

## Environment (checked 2026-12-03)

- macOS 27.2, Apple Silicon; Node 24.14.0, npm 11.13.0
- Playwright 1.65.2 browsers installed 2026-12-03: Chrome Headless Shell 159, Firefox 159 (does not launch, see Blockers), WebKit 27.2; 1.2 GB in `~/Library/Caches/ms-playwright`
- TypeScript resolved to 7.0.2 (the native compiler); `tsc -b` with project references, `erasableSyntaxOnly` and `rewriteRelativeImportExtensions` all work

## Notes for later tasks

- Playwright's Chromium renders WebGL with SwiftShader unless launched with `--use-angle=metal`, which `playwright.config.ts` passes on macOS. On SwiftShader the projection cases and `yaw90-wide` fail (PLAN.md T5). A Linux CI would need a GPU or a decision on SwiftShader.
- Planting a core file that imports `app/` makes `tsc -b` write `.js` files next to `app/` sources. Delete them if an experiment does this; a normal build never does.
- T7 / T8: `WEB_PIXELS_PER_NOTCH`, `WEB_LINES_PER_NOTCH` and `WEB_PINCH_PIXELS_PER_E` are first guesses, like `PRECISE_SCROLL_POINTS_PER_NOTCH` was. Tune them in the manual checks; a change edits camera.md §2, camera.json and every core's table.
- The macOS sources are the reference for the port: `apps/macos/ViewerCore/Sources/ViewerCore/Domain/` for the core and `apps/macos/Viewer/Rendering/Panorama.metal` for the shader, including the pole fix in commit 178ab76.
- Archived phase-01/02 documents use the old phase numbers (ROADMAP.md "Renumbered 2026-12-01").

- T4–T7: the core API is `apps/web/core/src/index.ts`. Ports return `Result` values and never reject. `Viewer.open(file)` takes the DOM `File` itself (it satisfies `PhotoFile`); decode that same `File`, then `finishLoading`. Intent times are seconds on one clock (`event.timeStamp / 1000`).
- Phase-04 adds to the core: `coverage`/`CropArea` and the camera.json `coverage` cases, flat content, previews, folder sequence, and the arrow-key/`resized` Viewer intents (the pure `Camera.keyTurn`/`keyZoom` already exist).

- `ViewerPage` (app/UI) owns the open flow and mirrors the Viewer (`#sync`: title, empty state, menus, `renderer.draw(view)`). All input goes through `page.apply(intent)`; `CanvasInput` wires the canvas, and `page.animateFrom(time)` ticks inertia. Phase-04's arrow keys can reuse `animateFrom` from the key-down `timeStamp`. Shortcuts are ignored while the alert is open; the modal alert also makes the canvas inert.
- T8: add to the manual checks: whether a trackpad pinch in real Safari zooms once per gesture (WebKit may also send ctrl-wheel; the adapter ignores those during a gesture), that double-click resets without first nudging the view, the grab cursor, "canvas sharp on a Retina display" in Chrome (headless Chromium's scale emulation doesn't reach `devicePixelContentBoxSize`), whether ⌘O / Ctrl+O reaches the page in each browser, and dropping a photo from Finder.
- `.claude/launch.json` (untracked) starts the dev server for the desktop app's browser pane on port 4360.
- Chromium decodes truncated files with an error, but WebKit decodes them silently as partly grey: the integrity checks in `ImageHeader.ts` are what reject them there. `imageOrientation: "none"` is now an alias of `"from-image"` in browsers, so it can't be used to test orientation handling; `"flipY"` can.

## Log

- 2026-12-01  Phase created after the owner added the web app to v1: PRODUCT.md, USER-STORIES.md (web mapping and *(web)* scenarios), ARCHITECTURE.md (web stack) and ROADMAP.md (renumbered; web before Windows) updated. PLAN.md written.
- 2026-12-01  D1 resolved: owner approved `typescript` and `@playwright/test` as dev dependencies.
- 2026-12-01  D2 resolved: fading File/View menu bar (option a).
- 2026-12-01  T1 done: web rows in camera.md §4/§6/§7, projection.md §11 (WebGL2 port), web folder membership in folder.md §1, spec headers. Three web constants added to camera.md §2, camera.json and ViewerCore; core tests 67/67.
- 2026-12-03  T2 done for Chromium and WebKit: package (typescript 7.0.2, @playwright/test 1.65.2), tsconfigs, dev server, npm scripts, .gitignore, CLAUDE.md commands, core boundary test, browser smoke tests. Fresh-copy check passes. Playwright Firefox fails to launch on macOS 27.2 (Blockers).
- 2026-12-03  T3 done: web core ported from ViewerCore (Viewpoint, Camera, DragTracker, keyboard mapping, Photo/PhotoInfo/GPano/Panorama, Viewer, ports). Core tests 77/77 (all camera.json groups but `coverage`); build and browser smoke tests pass in Chromium and WebKit. Naming deviations recorded in PLAN.md.
- 2026-12-03  T4 done for Chromium and WebKit: worker decoder (`createImageBitmap`, header size and limit checks before decoding, integrity checks, EXIF orientation, XMP GPano by namespace URI), 58/58 browser tests. Owner has no Firefox installed (Waiting on owner).
- 2026-12-03  T5 done for Chromium and WebKit: WebGL2 renderer ported from Panorama.metal (sRGB texture and output encode, §5 gradients and pole samples, anisotropy 16, on-demand drawing, device-pixel canvas, context-loss restore), projection.json on the GPU, all seven full-panorama goldens within the manifest tolerance; 88/88 browser tests. Chromium tests run on the GPU via `--use-angle=metal`.
- 2026-12-03  T6 done for Chromium and WebKit: page with full-window canvas, fading File/View menu bar, empty state, File › Open (menu, shortcut, button), drop anywhere, alert naming the file and reason, tab title; 110/110 browser tests. Shader-in-TS deviation recorded for T5.
- 2026-12-03  T7 done for Chromium and WebKit: canvas input (pointer drag with capture, inertia ticked by `requestAnimationFrame` only while animating, wheel and pinch per the camera.md §6 web rows including Safari gestures, double-click reset), conversions tested in the page; 132/132 browser tests, core 77/77. Mutation checks recorded in PLAN.md.
- 2026-12-03  T8: owner chose to record Firefox as a gap. VERIFICATION.md written at `fdbe4b1` (core 77/77; browser 132/132 in Chromium and WebKit; Firefox fails at launch). 4 of 10 scenarios pass in both engines; 6 wait on manual checks W1–W11. Phase not passed.
- 2026-12-03  Firefox retried headed: still fails at launch, with a sandbox-extension error (Blockers). Phase still waits on W1–W11.
- 2026-12-03  Owner's manual checks begun in Safari: W7 pass; W10 partial (heading fixture faces the green marker). Fixtures open in Safari. Chrome not started.
- 2026-12-03  Safari manual checks: W1–W5, W7, W9 (via the page's File › Open; Safari keeps ⌘O), W10, W11 (HEIC opens) pass. W6 not yet reported; Chrome W1–W10 to do.
- 2026-12-03  Manual checks done: Safari W6 pass; Chrome W1–W10 pass. All ten scenarios pass in Chromium/Chrome and WebKit/Safari. Only Firefox remains.
- 2026-12-03  Owner accepted the Firefox gap: phase-03 passes on Chromium/Chrome and WebKit/Safari. Firefox evidence for US-01/02/03/05 moves to phase-04 (PLAN.md deviation). Waiting on the owner's OK to archive.
- 2026-12-03  Owner approved archiving; moved to docs/phases/archive/.

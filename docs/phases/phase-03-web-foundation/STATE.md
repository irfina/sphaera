# STATE — phase-03-web-foundation

> Live progress and resume point. Update before stopping work.

**Status:** T1, T3 done; T2 and T4 done except Firefox (see Blockers).
**Resume at:** T5 (WebGL2 renderer). T6 can start too (needs T4, done).

## Blockers

- **Playwright Firefox won't launch** (found in T2, 2026-12-03). Firefox 159 from Playwright 1.65.2 prints "Could not find profile folder" and exits with code 1, on any `-profile` folder and with `-CreateProfile`, inside and outside the shell sandbox, after `npx playwright install --force firefox`. Chromium (headless shell 159) and WebKit 27.2 run fine. Likely this Firefox build vs macOS 27.2. Not yet tried: a newer Playwright release, or running headed. Until fixed, Firefox evidence for VERIFICATION.md has to come from the owner's manual checks in a real Firefox.

## Waiting on owner

- **Where Firefox evidence comes from** (raised 2026-12-03). The owner has no Firefox on this Mac, only Safari and Chrome, so the Blockers fallback ("the owner's manual checks in a real Firefox") has no source either. Playwright's Firefox is its own download and doesn't need a system Firefox, so this doesn't change the automated blocker. Options: install Firefox for the T8 manual checks; retry with a newer Playwright release; or verify Firefox on another machine. Needed before T8, not before T5–T7.

## Environment (checked 2026-12-03)

- macOS 27.2, Apple Silicon; Node 24.14.0, npm 11.13.0
- Playwright 1.65.2 browsers installed 2026-12-03: Chrome Headless Shell 159, Firefox 159 (does not launch, see Blockers), WebKit 27.2; 1.2 GB in `~/Library/Caches/ms-playwright`
- TypeScript resolved to 7.0.2 (the native compiler); `tsc -b` with project references, `erasableSyntaxOnly` and `rewriteRelativeImportExtensions` all work

## Notes for later tasks

- T5: Playwright's Chromium runs as Chrome Headless Shell; check which GL backend it uses before trusting a golden failure there (SwiftShader would differ from a GPU).
- Planting a core file that imports `app/` makes `tsc -b` write `.js` files next to `app/` sources. Delete them if an experiment does this; a normal build never does.
- T5: the canvas framebuffer isn't sRGB, so the shader encodes its output to sRGB itself (projection.md §11); a renderer without this renders too dark and fails every golden.
- T5: keep the decoded `ImageBitmap` for re-upload after WebGL context loss (projection.md §11); the macOS renderer drops its pixels after upload, the web one can't.
- T7 / T8: `WEB_PIXELS_PER_NOTCH`, `WEB_LINES_PER_NOTCH` and `WEB_PINCH_PIXELS_PER_E` are first guesses, like `PRECISE_SCROLL_POINTS_PER_NOTCH` was. Tune them in the manual checks; a change edits camera.md §2, camera.json and every core's table.
- The macOS sources are the reference for the port: `apps/macos/ViewerCore/Sources/ViewerCore/Domain/` for the core and `apps/macos/Viewer/Rendering/Panorama.metal` for the shader, including the pole fix in commit 178ab76.
- Archived phase-01/02 documents use the old phase numbers (ROADMAP.md "Renumbered 2026-12-01").

- T4–T7: the core API is `apps/web/core/src/index.ts`. Ports return `Result` values and never reject. `Viewer.open(file)` takes the DOM `File` itself (it satisfies `PhotoFile`); decode that same `File`, then `finishLoading`. Intent times are seconds on one clock (`event.timeStamp / 1000`).
- Phase-04 adds to the core: `coverage`/`CropArea` and the camera.json `coverage` cases, flat content, previews, folder sequence, and the arrow-key/`resized` Viewer intents (the pure `Camera.keyTurn`/`keyZoom` already exist).

- T6: `WorkerPhotoDecoder` (app/Imaging) takes `maxTextureSize` from the renderer. The caller owns each returned `ImageBitmap`: close it when `Viewer.finishLoading` returns false (stale), and keep the shown one for context-loss re-upload (T5 note above).
- Chromium decodes truncated files with an error, but WebKit decodes them silently as partly grey: the integrity checks in `ImageHeader.ts` are what reject them there. `imageOrientation: "none"` is now an alias of `"from-image"` in browsers, so it can't be used to test orientation handling; `"flipY"` can.

## Log

- 2026-12-01  Phase created after the owner added the web app to v1: PRODUCT.md, USER-STORIES.md (web mapping and *(web)* scenarios), ARCHITECTURE.md (web stack) and ROADMAP.md (renumbered; web before Windows) updated. PLAN.md written.
- 2026-12-01  D1 resolved: owner approved `typescript` and `@playwright/test` as dev dependencies.
- 2026-12-01  D2 resolved: fading File/View menu bar (option a).
- 2026-12-01  T1 done: web rows in camera.md §4/§6/§7, projection.md §11 (WebGL2 port), web folder membership in folder.md §1, spec headers. Three web constants added to camera.md §2, camera.json and ViewerCore; core tests 67/67.
- 2026-12-03  T2 done for Chromium and WebKit: package (typescript 7.0.2, @playwright/test 1.65.2), tsconfigs, dev server, npm scripts, .gitignore, CLAUDE.md commands, core boundary test, browser smoke tests. Fresh-copy check passes. Playwright Firefox fails to launch on macOS 27.2 (Blockers).
- 2026-12-03  T3 done: web core ported from ViewerCore (Viewpoint, Camera, DragTracker, keyboard mapping, Photo/PhotoInfo/GPano/Panorama, Viewer, ports). Core tests 77/77 (all camera.json groups but `coverage`); build and browser smoke tests pass in Chromium and WebKit. Naming deviations recorded in PLAN.md.
- 2026-12-03  T4 done for Chromium and WebKit: worker decoder (`createImageBitmap`, header size and limit checks before decoding, integrity checks, EXIF orientation, XMP GPano by namespace URI), 58/58 browser tests. Owner has no Firefox installed (Waiting on owner).

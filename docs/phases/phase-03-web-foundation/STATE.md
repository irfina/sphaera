# STATE — phase-03-web-foundation

> Live progress and resume point. Update before stopping work.

**Status:** T1 done.
**Resume at:** T2 (web project scaffold). All tasks are unblocked.

## Blockers

None.

## Waiting on owner

None.

## Environment (checked 2026-12-01)

- macOS 27.2, Apple Silicon; Node 24.14.0, npm 11.13.0
- Playwright browsers not installed yet (T2)

## Notes for later tasks

- T5: the canvas framebuffer isn't sRGB, so the shader encodes its output to sRGB itself (projection.md §11); a renderer without this renders too dark and fails every golden.
- T5: keep the decoded `ImageBitmap` for re-upload after WebGL context loss (projection.md §11); the macOS renderer drops its pixels after upload, the web one can't.
- T7 / T8: `WEB_PIXELS_PER_NOTCH`, `WEB_LINES_PER_NOTCH` and `WEB_PINCH_PIXELS_PER_E` are first guesses, like `PRECISE_SCROLL_POINTS_PER_NOTCH` was. Tune them in the manual checks; a change edits camera.md §2, camera.json and every core's table.
- The macOS sources are the reference for the port: `apps/macos/ViewerCore/Sources/ViewerCore/Domain/` for the core and `apps/macos/Viewer/Rendering/Panorama.metal` for the shader, including the pole fix in commit 178ab76.
- Archived phase-01/02 documents use the old phase numbers (ROADMAP.md "Renumbered 2026-12-01").

## Log

- 2026-12-01  Phase created after the owner added the web app to v1: PRODUCT.md, USER-STORIES.md (web mapping and *(web)* scenarios), ARCHITECTURE.md (web stack) and ROADMAP.md (renumbered; web before Windows) updated. PLAN.md written.
- 2026-12-01  D1 resolved: owner approved `typescript` and `@playwright/test` as dev dependencies.
- 2026-12-01  D2 resolved: fading File/View menu bar (option a).
- 2026-12-01  T1 done: web rows in camera.md §4/§6/§7, projection.md §11 (WebGL2 port), web folder membership in folder.md §1, spec headers. Three web constants added to camera.md §2, camera.json and ViewerCore; core tests 67/67.

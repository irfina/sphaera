# STATE — phase-04-web-complete

> Live progress and resume point. Update before stopping work.

**Status:** Phase created 2026-12-03. No task started.
**Resume at:** owner's answers to D1–D3 (PLAN.md "Decisions needed"). T1–T9, T11 and T12 don't wait on them and can start; T10 waits on D1 and T13 on D3.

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

## Log

- 2026-12-03  Phase created after phase-03 passed with Firefox as an accepted gap. PLAN.md written: 28 scenarios across US-04, 06–15 plus phase-03's ten in Firefox; decisions D1–D3 raised.

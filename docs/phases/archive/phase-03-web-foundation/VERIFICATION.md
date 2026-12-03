# VERIFICATION — phase-03-web-foundation

> Decides "done" for this phase on the **web**, against the Gherkin scenarios in USER-STORIES.md (with its "Web mapping").
> Each scenario needs evidence in Chromium, Firefox and WebKit (Playwright) and the owner's checks in Chrome, Firefox and Safari (PLAN.md).
> The macOS side of the same stories is phase-01 (archived); Windows is phase-05.

**Phase result:** Passed with an accepted gap: Firefox (2026-12-03).
- **Chromium and WebKit:** every scenario's automated evidence passes.
- **Owner's manual checks** W1–W11 pass in Chrome and Safari (2026-12-03), so every scenario passes in Chromium/Chrome and WebKit/Safari.
- **Firefox is a recorded gap.** The owner decided on 2026-12-03 to verify Chromium and WebKit now and leave Firefox unverified. Playwright's Firefox 159 doesn't launch on this Mac (STATE.md "Blockers"), and there is no Firefox installed for manual checks. Every Firefox cell below stays "Not verified". **The owner accepted this gap on 2026-12-03** after the manual checks passed (PLAN.md "Firefox gap accepted"); Firefox evidence for these scenarios moves to phase-04's verification.

## Test runs

All runs below are at commit `fdbe4b1` on a Mac with Apple Silicon, macOS 27.2.1, Node 24.14.0 and Playwright 1.65.2. Commands are run from `apps/web`.

| Date | Suite | Command | Result |
|---|---|---|---|
| 2026-12-03 | Build (type-check) | `npm run build` | Passed |
| 2026-12-03 | Web core | `npm run test:core` | 77/77 passed |
| 2026-12-03 | Browser, Chromium (Headless Shell 159, `--use-angle=metal`) and WebKit 27.2 | `npm run test:browser -- --project=chromium --project=webkit` | 132/132 passed (66 per engine) |
| 2026-12-03 | Browser, Firefox 159 | `npx playwright test tests/smoke.spec.ts --project=firefox` | Failed at launch: "Could not find profile folder" (STATE.md "Blockers") |

In the tables below, "Browser" means the browser suite in `apps/web/tests/`. Each file is named once and then cited by test title. "Core" means `apps/web/core/tests/` with the shared `camera.json` cases.

## Scenarios

**Pass** means every piece of evidence listed passes in that engine. For the scenarios that name a W-check, Pass also needs that check to pass in the matching browser (Chrome for Chromium, Safari for WebKit). **Not verified** means no evidence exists for that engine.

| Story | Scenario | Evidence | Chromium | WebKit | Firefox | Date |
|---|---|---|---|---|---|---|
| US-01 | Open from the File menu | `ui.spec.ts`: "Open from the File menu" (title = file name, default view, centre colour) and "File › Open's shortcut and the empty state's button both open the chooser". `decoder.spec.ts`: "every manifest fixture decodes" (10 fixtures). Manual: **W9** (the shortcut in a real browser) | Pass | Pass | Not verified | 2026-12-03 |
| US-01 | Open by drag and drop | `ui.spec.ts`: "Open by drag and drop", "a dropped photo opens on an empty page too", "dragging files over the page shows the drop target" (all with synthetic drops). Manual: **W6** (a real drop from Finder) | Pass | Pass | Not verified | 2026-12-03 |
| US-01 | Empty state | `ui.spec.ts`: "Empty state", "a damaged file on an empty page leaves the empty state" | Pass | Pass | Not verified | 2026-12-03 |
| US-02 | Dragging turns the view | Core: camera.json `drag` cases. `input.spec.ts`: "Dragging turns the view" (a quarter-width drag turns yaw by exactly fov/4) and the drag conversion in "pinch as ctrl-wheel…". `renderer.spec.ts`: golden renders, "the canvas shows the panorama". Manual: **W1**, **W10** | Pass | Pass | Not verified | 2026-12-03 |
| US-02 | Yaw wraps around | Core: camera.json yaw-wrap and inertia-wrap cases. `input.spec.ts`: "Yaw wraps around" (six drags, more than 360°). `renderer.spec.ts`: golden "seam near the centre" and "seam, minified, tilted down" | Pass | Pass | Not verified | 2026-12-03 |
| US-02 | Pitch stops at straight up and straight down | Core: camera.json zenith, nadir and inertia-at-the-limit cases. `input.spec.ts`: "Pitch stops at straight up and straight down" (exactly +90 and −90). `renderer.spec.ts`: golden "straight up" and "straight down, yaw 45" (no flip) | Pass | Pass | Not verified | 2026-12-03 |
| US-02 | Inertia after release | Core: camera.json `inertiaStep` and `release` cases; `ViewerTests` "a fast fling keeps turning, then settles within a second" and "release without moving stops at once". `input.spec.ts`: "Inertia after release" (the view keeps turning, frames stop on their own, a new drag stops it) and "Dragging turns the view" (a still release starts no frames). Manual: **W2** | Pass | Pass | Not verified | 2026-12-03 |
| US-03 | Zoom with scroll wheel or trackpad pinch | Core: camera.json `wheel` and `pinch` cases. `input.spec.ts`: both conversion tests (pixel, line and page mode, ctrl-wheel pinch, Safari scale ratio); "Zoom with the scroll wheel" (exact step, centred, `preventDefault`, plus a real `mouse.wheel`); "Zoom with a trackpad pinch" (synthetic, since Playwright can't pinch). Manual: **W3, W4, W5** | Pass | Pass | Not verified | 2026-12-03 |
| US-03 | Zoom stays within limits | Core: camera.json zoom-limit cases; `ViewpointTests` fov limits. `input.spec.ts`: "Zoom stays within limits" (exactly 30 and 110, including an oversized pinch). `renderer.spec.ts`: golden at FOV 110 ("yaw 90, widest") and at FOV 30 ("zoomed in, tilted up") | Pass | Pass | Not verified | 2026-12-03 |
| US-05 | Reset to the default view | Core: `ViewerTests` "reset returns to the default view and stops inertia"; camera.json `defaultView` cases. `input.spec.ts`: "Reset to the default view" (double-click, View › Reset View, and "0" during inertia). `ui.spec.ts`: "View › Reset View and "0" return to the default view". `decoder.spec.ts`: "the heading fixture opens facing the green marker at yaw 90°". Manual: **W10** | Pass | Pass | Not verified | 2026-12-03 |

## Manual checks (owner)

Start the app from `apps/web` with `npm run build && npm run serve`, then open http://127.0.0.1:4360/ in **Chrome** and **Safari**.
- Use `shared/fixtures/panoramas/grid-8192x4096.png` unless a check says otherwise.
- For each check, record Pass or Fail per browser, the date and any notes.
- A failed feel check (W1–W5) is fixed by tuning `shared/spec/camera.md` §2 first, then `camera.json` and every core (CLAUDE.md workflow rule 5). `WEB_PIXELS_PER_NOTCH`, `WEB_LINES_PER_NOTCH` and `WEB_PINCH_PIXELS_PER_E` are first guesses.
- The Firefox column stays "Not verified" (the gap recorded above).

| # | Scenario | Check | Chrome | Safari | Firefox | Date | Notes |
|---|---|---|---|---|---|---|---|
| W1 | Dragging turns the view | Drag with the mouse and with the trackpad. The grid stays under the pointer as if grabbed, with no lag or jumps. The cursor is an open hand, and a closed hand while dragging. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): pass. Chrome (owner): pass. |
| W2 | Inertia after release | Flick hard, then gently: the view glides and stops within about 1 s. Drag, hold still, then release: no glide. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): pass. Chrome (owner): pass. |
| W3 | Zoom (pinch) | Pinching out zooms in and pinching in zooms out, centred on the view, at a natural speed. In Safari, each pinch zooms once, with no double steps. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): pass. Chrome (owner): pass. |
| W4 | Zoom (mouse wheel) | With a notched mouse wheel, up zooms in and down zooms out, and one notch is a comfortable step. The page itself never scrolls or zooms. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): pass. Chrome (owner): pass. |
| W5 | Zoom (trackpad scroll) | A two-finger scroll up zooms in at a comfortable speed (`WEB_PIXELS_PER_NOTCH`), following the system's scroll direction. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): pass. Chrome (owner): pass. |
| W6 | Open by drag and drop | Drop a fixture from Finder onto the empty page, then drop a different one onto the open photo: it replaces the first, shows in its default view, and the tab title updates. Dropping a `.txt` shows a plain alert, and the photo stays. | Pass | Pass | Not verified | 2026-12-03 | Safari and Chrome (owner): pass. |
| W7 | Dragging turns the view (look) | Open `grid-8192x4096.png` side by side with the macOS app at the default view, then after a reset at the same window size. The two should look the same: no seam, no flip at the poles, and similar sharpness. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): looks the same as the macOS app, no seam, no flip at the poles. Chrome (owner): pass. |
| W8 | (renderer) | On a Retina display the canvas is sharp, not upscaled. Check this in Chrome: headless Chromium's scale emulation doesn't reach `devicePixelContentBoxSize`. | Pass | n/a | Not verified | 2026-12-03 | Chrome (owner): the canvas is sharp on Retina. |
| W9 | Open from the File menu | ⌘O opens the file chooser, or if the browser keeps the shortcut, File › Open in the page's menu still works. Note which happened. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): Safari keeps ⌘O (opens a file in a new tab); File › Open in the page's menu works. Chrome (owner): pass. |
| W10 | Reset to the default view | Turn and zoom, then double-click: the view returns to the default view without first nudging away. View › Reset View and "0" do the same. Open `gpano-heading-2048x1024.jpg`: it starts facing the green marker, and reset returns there. | Pass | Pass | Not verified | 2026-12-03 | Safari (owner): heading fixture opens facing the green marker; reset works. Chrome (owner): pass. |
| W11 | (decoder, PRODUCT.md open question 6) | Safari only: open a HEIC panorama of your own. Note whether it opens, or whether it shows the "unsupported format" alert. There is no HEIC fixture. | n/a | Pass | n/a | 2026-12-03 | Safari (owner): a HEIC panorama opens. |

## Engine notes

- **Chromium** runs headless with ANGLE's Metal backend, so it uses the GPU. On SwiftShader, the default, the projection cases and `yaw90-wide` fail (PLAN.md T5). A Linux CI would need a GPU or a decision about SwiftShader.
- **WebKit** stands in for Safari. Real Safari is checked only through W1–W11. WebKit's desktop profile has a device scale of 2, so it also exercises the CSS-pixel versus device-pixel handling.
- **Firefox:** see the phase result above. When it becomes available (phase-04), run the full browser suite with `--project=firefox` and do W1–W10 in Firefox, and record the results in phase-04's VERIFICATION.md.

## Not verified in this phase

- Keyboard navigation (US-04), detection and flat photos (US-06), partial panoramas (US-07), tiling of very large photos (US-08), folders (US-09), full screen (US-10), info (US-11), full error UX (US-12), offline and install (US-13 *(web)*), multiple windows (US-14) and export (US-15): phase-04.
- Edge: it shares Chromium's engine and is covered only by the Chromium evidence. PRODUCT.md C-2 lists it, but this phase's PLAN.md doesn't ask for a separate check.
- Windows: phase-05.

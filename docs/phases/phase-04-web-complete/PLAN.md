# PLAN — phase-04-web-complete

> Implements **US-04, US-06, US-07, US-08, US-09, US-10, US-11, US-12, US-13 *(web)*, US-14, US-15** on the **web**, and carries phase-03's Firefox evidence for **US-01, US-02, US-03, US-05**. The macOS side of these stories is phase-02 (archived); the Windows side is phase-06; US-13's hosting is phase-07 (ROADMAP.md).
> Structure, stack and conventions: ARCHITECTURE.md (§1 "Web app"). Progress: STATE.md. "Done" is decided only in VERIFICATION.md.

## Goal

Finish the v1 stories in the browser, on top of phase-03's core, WebGL2 renderer and page: keyboard control, detection with a flat fallback, partial and very large panoramas, folder browsing, full screen, photo info, clear errors, several tabs, view export, and offline use and install. The spec and fixtures are final (phase-02); this phase ports them and adds only web rows the specs lack (T1). It also closes phase-03's Firefox gap if a route opens (D3).

## Scenario coverage

Every scenario of the phase's stories must be claimed by a task before the phase can pass verification. Each scenario is verified in Chromium, Firefox and WebKit (Playwright) and by the owner in Chrome, Firefox and Safari. US-13's macOS and Windows scenarios don't apply to the web.

| Story | Scenario | Task(s) |
|---|---|---|
| US-04 | Arrow keys turn the view | T2, T8 |
| US-04 | Keys zoom the view | T2, T8 |
| US-06 | Photo with GPano metadata | T3, T5 |
| US-06 | 2:1 photo without metadata | T3, T5 |
| US-06 | Ordinary photo | T3, T6, T8 |
| US-07 | Cropped panorama is placed by its metadata | T3, T5, T6 |
| US-07 | View is limited to the covered area | T3, T8 |
| US-08 | Photo larger than the GPU texture limit | T1, T5, T6 |
| US-08 | Something is visible quickly | T1, T3, T5, T6 |
| US-09 | Next and previous | T4, T7, T8 |
| US-09 | Ends of the sequence | T4, T7 |
| US-09 | Open a folder or several photos *(web)* | T4, T7 |
| US-09 | A single photo has no sequence *(web)* | T7, T8 |
| US-10 | Enter and leave full screen | T9 |
| US-11 | Show information panel | T3, T5, T9 |
| US-12 | Unsupported or corrupt file | T3, T5, T9 |
| US-13 | Open and install the web app *(web)* | T12 (HTTPS clause: D2) |
| US-14 | Open a photo in a new window | T10 |
| US-14 | Open an empty new window | T10 |
| US-14 | Windows are independent | T10 |
| US-14 | Drag and drop targets one window | T10 |
| US-14 | Close one window | T10 |
| US-15 | Export the view to a JPEG file | T6, T11 |
| US-15 | The original photo is untouched | T11 |
| US-15 | Export as a download *(web)* | T11 |
| US-15 | Cancel the export | T11 |
| US-15 | Export cannot be written | T11 |
| US-15 | Nothing to export | T11 |
| US-01, 02, 03, 05 | phase-03's ten scenarios, **Firefox only** | T13 |

## Scope notes

- **Same behaviour as phase-02**, through the spec: "+"/"−" matched on characters (camera.md §7), flat photos static (phase-02 D2), the folder sequence read once when opened, a member that fails when reached gives the US-12 message, export JPEG quality 0.9 in sRGB with no metadata copied.
- **"Window" is a tab** (USER-STORIES.md "Web mapping"). Tabs are independent by construction: each runs its own page, `Viewer` and renderer. How File › Open reaches a new tab is D1.
- **Shortcuts the browser keeps** (⌘O in Safari, found in phase-03 W9; likely ⌘N and ⌃⌘F) are not overridden; the page's menu item is the way in, as the web mapping allows. Bare keys ("0", "+", "−", "F", arrows, "[", "]") must not fire while focus is in a dialog or the info panel's text.
- **Full screen (US-10)** uses the Fullscreen API on the page's root element, entered from View › Full Screen or "F"; the browser itself leaves on Escape. The menu bar is hidden in full screen until the pointer reaches the top, as over a photo now.
- **Export (US-15)** size = the canvas's size in device pixels (what is on screen, at `devicePixelRatio`). Where `showSaveFilePicker` exists (Chromium), the save-dialog scenarios apply; elsewhere "Export as a download" replaces them, so "Cancel the export" and "Export cannot be written" are verified in Chromium/Chrome only and marked n/a for Firefox and WebKit/Safari.
- **Large photos (US-08):** the spec limits (projection.md §8: 32768 per side, 536 870 912 pixels) apply unchanged. A browser that can't decode or allocate a photo within those limits reports US-12 "too large" or "not enough memory" naming the browser's limit, as phase-03 does for `MAX_TEXTURE_SIZE`; C-5's 16384 × 8192 must open in every target browser. Large images are generated at test time (phase-02 D3), not committed.
- **Offline (US-13 *(web)*)** caches only the app's own files. No other request is ever made (C-3); a test fails on any request outside the app's origin and on any request carrying photo data.
- **Edge** shares Chromium's engine and is covered by the Chromium evidence, as in phase-03.

## Deviations from ARCHITECTURE.md

None yet. phase-03's deviations (web core names, shaders in a TypeScript module) still hold.

## Decisions needed before starting

- **D1: How File › Open reaches a new tab (blocks T10).** US-14 says File › Open from a window showing a photo opens it in a new window. A page may open a tab only during a user gesture, and the file chooser's result arrives after the gesture has usually expired, so opening the tab then is likely to be blocked. Options:
  - (a) **Choose here, then open:** the chooser runs in the current tab. On a choice, open a new tab and hand it the `File` with `postMessage` (same origin, in memory: nothing leaves the machine). If the browser blocks the tab, show a one-button prompt "Open in a new tab", whose click is a fresh gesture.
  - (b) **Open the tab first:** File › Open on a tab showing a photo opens a new tab at once, and the chooser appears there. The new tab can't show the chooser without its own gesture, so the user clicks Open… again in it.
  - (c) **Same tab:** File › Open always replaces the photo in the current tab, and only File › New Window opens a tab. This changes the scenario's behaviour on the web, so it needs a USER-STORIES.md amendment.
  Recommendation: **(a)**. It matches the scenario in one step wherever the browser allows it, and still in two clicks where it doesn't. T10 measures which browsers block it.
- **D2: The HTTPS clause of US-13 *(web)* (affects T12 and T14).** "Loads over HTTPS with no browser security warning" needs a real host, which is PRODUCT.md open question 5 and ROADMAP.md's phase-07 ("web hosting"). Recommendation: **this phase verifies install and offline use on the local server** (`127.0.0.1` is a secure context, so service workers and install work there), and the HTTPS clause is verified in phase-07. The scenario then shows "Partial" here, and ROADMAP.md already lists US-13 under phase-07.
- **D3: Route to Firefox evidence (blocks T13).** Playwright 1.65.2's Firefox doesn't launch on macOS 27.2, headless or headed (archived phase-03 STATE.md "Blockers"), and there is no Firefox on this Mac for manual checks. Options: (a) update `@playwright/test` to the newest release, which may bring a Firefox build that launches (a version change of an approved dependency, not a new one); (b) the owner installs Firefox for the manual checks; (c) verify on another machine; (d) accept the gap again for this phase. Recommendation: **(a) and (b)**. (a) gives automated evidence; (b) is needed for the manual checks in any case.

## Tasks

### T1: Spec web rows (implements US-08, US-15)
Covers scenarios: supports "Photo larger than the GPU texture limit", "Something is visible quickly" (CLAUDE.md workflow rule 5)

- [x] `shared/spec/projection.md` §11: tiles uploaded from one decoded `ImageBitmap` with `UNPACK_SKIP_PIXELS` / `UNPACK_SKIP_ROWS` (the wrapped left/right overlap as two copies); the preview from `createImageBitmap` with `resizeWidth` and `resizeQuality: "high"`; texture allocation failure detected with `getError()` after upload, reported as "not enough memory"
- [x] Export (US-15) web note: rendered offscreen at the canvas's device-pixel size, encoded with `OffscreenCanvas.convertToBlob({ type: "image/jpeg", quality: 0.9 })`
- [x] No shared formula or constant changes. If one turns out to be needed, it goes to every core with its fixtures (ViewerCore included), as in phase-03 T1 (none was needed)

### T2: Keyboard and resize in the web core (implements US-04)
Covers scenarios: "Arrow keys turn the view", "Keys zoom the view"

The pure `Camera.keyTurn` / `keyZoom` and the key mapping exist since phase-03.

- [x] `Viewer` intents for key down, key up and tick (held keys time-driven, like inertia; an arrow cancels drag inertia) and `resized`, mirroring ViewerCore's. `resized` only records the size until T3 brings coverage
- [x] Core tests mirror the Swift `Viewer` keyboard tests; every `camera.json` keyboard case already runs

### T3: Detection, projections, flat photos and previews in the web core (implements US-06, US-07, US-08, US-11, US-12)
Covers scenarios: all of US-06; "Cropped panorama is placed by its metadata", "View is limited to the covered area"; core side of "Something is visible quickly", "Show information panel", "Unsupported or corrupt file"

- [ ] `PanoramaDetector` per detection.md; `CropArea` (in degrees, phase-02 deviation) with `CropArea.fromGPano`; `Projection.partial`; `FlatPhoto`; `showing(Panorama | FlatPhoto)` and the Show as Panorama intent
- [ ] Coverage clamp in `Camera` (camera.md §10), including the default yaw at the crop centre (§3) and inertia stopping on a clamped axis (§5)
- [ ] `PhotoInfo`: byte size, capture date, camera model, shown-as kind
- [ ] Preview then full image for the same open, without moving the view; a late full image from an earlier open is ignored
- [ ] `PhotoDecodeError` reasons as in ViewerCore (unsupported format, damaged, too large with size, not enough memory, can't be read)
- [ ] Core tests: `detection.json`, `camera.json` `coverage` (now every `camera.json` group runs), the Viewer tests ViewerCore has for these

### T4: Folder sequence in the web core (implements US-09)
Covers scenarios: "Next and previous", "Ends of the sequence", core side of "Open a folder or several photos"

- [ ] `FolderSequence` (natural sort, wrap) built from the entries the adapter reports (folder.md §1 "Web"); with no "photo that was opened", it starts at the first member; next / previous intents open in the default view
- [ ] Core tests run `folder.json`

### T5: Decoder (implements US-06, US-07, US-08, US-11, US-12)
Covers scenarios: decoder side of US-06, "Cropped panorama is placed by its metadata", both US-08 scenarios, "Show information panel", "Unsupported or corrupt file"

- [ ] GPano `ProjectionType` and the crop fields; EXIF `DateTimeOriginal` and `Model` (extending phase-03's EXIF orientation reader); file size from `File.size`
- [ ] Preview decode (≤ `PREVIEW_MAX_WIDTH`, `resizeWidth`) first, then the full decode, both in the worker
- [ ] Limits from projection.md §8 instead of phase-03's `MAX_TEXTURE_SIZE` rule; a browser that can't decode a photo within them fails with a named reason (Scope notes)
- [ ] Every failure maps to a specific `PhotoDecodeError`
- [ ] Tests in all three engines: every manifest fixture (schema 2: `shownAs`, `crop`, `orientation`, `exif`), 16384 × 8192 and 32768 × 16384 generated at test time, and corrupt, truncated, empty and wrong-extension files. Record what each engine does with the 32768 × 16384 image

### T6: WebGL2 renderer (implements US-06, US-07, US-08, US-15)
Covers scenarios: render side of "Ordinary photo", "Cropped panorama is placed by its metadata", both US-08 scenarios; the pixels of "Export the view to a JPEG file"

- [ ] Flat mode (projection.md §9), letterboxed in the background colour
- [ ] Tiling per projection.md §8 when the photo exceeds `MAX_TEXTURE_SIZE`; mip levels 0–4 for tiled photos; no seams at tile edges
- [ ] Preview → full swap without a visible jump
- [ ] Export path: render the current view offscreen at a given device-pixel size and return the pixels
- [ ] Texture allocation failure reported through the port as "not enough memory", keeping the previous photo
- [ ] Goldens in all three engines: `partial-edges`, `band-bottom`, `flat-fitted`, `tiled-edge`, `tiled-minified` (all twelve now), with the manifest tolerance unchanged. The tiled cases use the manifest's `maxTextureSize` (2048) in place of the engine's `MAX_TEXTURE_SIZE`, as `MetalPanoramaRenderer(maxTextureSize:)` does in the macOS tests

### T7: Folders and several files (implements US-09)
Covers scenarios: "Open a folder or several photos", "A single photo has no sequence", adapter side of "Next and previous", "Ends of the sequence"

- [ ] File › Open Folder… through `<input type="file" webkitdirectory>`; File › Open accepts several files (`multiple`)
- [ ] Drop: a folder (`webkitGetAsEntry`, direct children only) or several files becomes a sequence; a single file has none
- [ ] For a single file, next and previous are disabled and the page says that opening its folder lets the user browse the other photos (wording reviewed in the manual checks)
- [ ] Tests in all three engines: folder input and multi-file input with generated files (order, `.txt` and hidden files skipped, subfolder files ignored), a synthetic folder drop, the single-file message

### T8: Keyboard, browsing and flat-photo input (implements US-04, US-06, US-07, US-09)
Covers scenarios: "Arrow keys turn the view", "Keys zoom the view", "Ordinary photo" (override), "View is limited to the covered area", "Next and previous", "A single photo has no sequence"

- [ ] Arrow keys held → key intents, with `requestAnimationFrame` running only while a key is held or inertia runs; `repeat` ignored for turning; held keys released on `blur` (camera.md §7 "Web")
- [ ] "+" / "−" per camera.md §7
- [ ] A Go menu with Next Photo / Previous Photo; "]" / Page Down and "[" / Page Up
- [ ] View › Show as Panorama, enabled only for a flat photo; flat photos static
- [ ] Tests in all three engines: arrow-key turn and pitch limit, "+" / "−", next / previous and wrap, Show as Panorama, dragging a partial panorama stops at its edge

### T9: Full screen, info panel and errors (implements US-10, US-11, US-12)
Covers scenarios: "Enter and leave full screen", "Show information panel", "Unsupported or corrupt file"

- [ ] View › Full Screen and "F"; Escape leaves (the browser's own); the Viewpoint is unchanged across the resize
- [ ] View › Show Info: a panel with file name, pixel size, file size, capture date and camera model when present, and the shown-as kind; it updates when browsing
- [ ] Error alert naming the file and the reason for each `PhotoDecodeError` (the macOS wording), replacing phase-03's plain alert; the previous photo stays
- [ ] Tests in all three engines; full screen also as a manual check (headless browsers don't show real full screen)

### T10: Several tabs (implements US-14)
Covers scenarios: all of US-14. Blocked by D1.

- [ ] File › New Window opens a tab at the app's address in the empty state
- [ ] File › Open from a tab showing a photo opens it in a new tab (per D1); from an empty tab, in place, as on macOS (phase-02 Scope notes)
- [ ] Tests in all three engines with two pages: open in a new tab keeps the first tab's title and view; New Window is empty; drag, browse and full screen in one leave the other unchanged; closing one leaves the other; a drop lands only on its own tab. Record which browsers block the new tab in D1 (a)

### T11: Export the view (implements US-15)
Covers scenarios: all of US-15

- [ ] File › Export View…, disabled with no photo open
- [ ] `showSaveFilePicker` (suggested name `<name>-view.jpg`, JPEG type) where present; otherwise a download with that name
- [ ] Cancel writes nothing; a write failure shows an alert naming the file and the reason
- [ ] Tests: the exported JPEG's pixel size and content against an offscreen render of the same view; the view unchanged; nothing ever written to the opened photo (the page has no handle to it); download name; cancel and failure through a stubbed picker in Chromium

### T12: Offline and install (implements US-13 *(web)*)
Covers scenarios: "Open and install the web app" (install and offline clauses; HTTPS per D2)

- [ ] `app/manifest.webmanifest` with name, icons (generated, CLAUDE.md "Test fixtures"), `display: "standalone"`, start URL and scope
- [ ] `app/sw.ts`: precaches the app's own built files under a versioned cache; serves them offline; drops old caches on activate. No other fetches
- [ ] The dev server serves the service worker with a correct scope; `npm run build` lists the files to precache, so no file is missed
- [ ] Tests in all three engines (where Playwright supports service workers): after one load, `context.setOffline(true)` and a reload still open and show a fixture; no request ever leaves the app's origin during a session that opens, browses and exports
- [ ] Manual: install from Chrome and Safari (Add to Dock), open the installed app with the network off, and open a photo

### T13: Firefox evidence (implements US-01, US-02, US-03, US-05 in Firefox, and this phase's stories)
Covers scenarios: phase-03's ten, in Firefox. Blocked by D3.

- [ ] Per D3: get Playwright's Firefox to launch, then run the full browser suite with `--project=firefox`
- [ ] Owner: phase-03's W1–W10 in Firefox, recorded in this phase's VERIFICATION.md
- [ ] Any Firefox-specific failure is fixed in the app, or becomes a deviation here with the owner's agreement

### T14: Phase verification
- [ ] Create VERIFICATION.md: for each scenario in the coverage table, the evidence per engine, the result and the date
- [ ] Manual checks for the owner in Chrome, Firefox and Safari: keyboard feel, large-photo smoothness and preview swap, folder open and drop, full screen, info panel, error messages, two tabs, export by eye, install and offline
- [ ] Mirror results into the ROADMAP.md matrix. Stories stay "In progress" until Windows (phase-06) also passes; US-13 until phase-07

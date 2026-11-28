# STATE — phase-01-macos-foundation

> Live progress and resume point. Update before stopping work.

**Status:** All tasks T1–T9 done. VERIFICATION.md: phase result Pass on macOS (2026-11-28).
**Resume at:** Phase complete and archived (2026-11-28). Next work is phase-02-macos-complete.

## Blockers

None.

## Waiting on owner

None. The `shared/spec/camera.md` §2 tuning constants were confirmed by manual checks M1–M5 (2026-11-28).

## Environment (checked 2026-11-25)

- Xcode 27.2, Swift 6.4.2, macOS 27.2.1, Apple Silicon (arm64)
- UI tests need macOS automation mode, approved once by the owner (2026-11-26). Without it they fail with "Timed out while enabling automation mode".
- `xcodebuild` prints a CoreSimulator "out of date" notice. It affects only iOS simulators and is harmless here.
- Metal Toolchain 27B47 installed 2026-11-26 (`xcodebuild -downloadComponent MetalToolchain`). Xcode doesn't include it; without it, `.metal` files fail to build.

## Notes for later tasks

- T7: create the renderer once per window and call `attach(to:)` on the `MTKView`; after `show(_:image:)` returns, drop the `PixelBuffer` (the renderer keeps only the texture). `MetalPanoramaRenderer.init` throws `noDevice` on a Mac without Metal; show a plain error.
- T7: the window stays at the default 640 × 400 minimum; no size or position restoration yet.
- Renderer `show` can't report a texture allocation failure through the port (it draws black and logs). Revisit with US-12 error UX in phase-02.
- T7: File › Open filters on `ImageIODecoder.supportedTypes`.
- Not handled yet: EXIF orientation is ignored (panoramas are normally unrotated) and only the first image in a file is read.

## Known follow-ups (not in this phase)

- App Sandbox is off. Decide with PRODUCT.md open question 4 (distribution): the Mac App Store requires it, and US-09 folder browsing needs a folder-access strategy if it's on.
- Signing is ad hoc ("Sign to Run Locally"). Developer ID signing and notarization belong to phase-05.

## Log

- 2026-11-25  Phase created; PLAN.md written.
- 2026-11-25  D1 resolved: XcodeGen dropped; T1 now creates a committed Xcode project.
- 2026-11-25  D2 resolved: bundle ID io.github.irfina.sphaera.
- 2026-11-25  T1 built: Xcode project, shared scheme, ViewerCore package, two app-config tests; verified from a fresh clone.
- 2026-11-25  T1 closed: owner confirmed the project opens, runs and tests in Xcode with a clean git status.
- 2026-11-25  T2 done: shared/spec/projection.md and camera.md. FOV defined as horizontal; inertia tau 0.15 s so the fastest fling settles within 1 s (US-02).
- 2026-11-25  T3 done: synthetic panoramas (2048, 8192, GPano heading JPEG) with manifest; camera.json (38 cases) and projection.json. Spec worked examples recomputed independently; all matched. Golden renders deferred to T6 as planned.
- 2026-11-25  T4 done: Viewpoint, Camera, DragTracker, Photo/PhotoInfo/GPano/Panorama/Projection, Viewer, ports. Core tests: 38/38 camera.json cases plus Viewpoint and Viewer tests (26 tests); app build and tests pass. Two deviations recorded in PLAN.md (loading holds a URL; two-step open).
- 2026-11-25  Core `View` renamed to `Viewpoint` (owner's decision) to avoid the clash with SwiftUI.View; ARCHITECTURE.md §3/§5 and camera.md §1 updated.
- 2026-11-25  T5 done: ImageIODecoder + PixelBuffer in Viewer/Imaging. App tests 14/14 (12 decoder tests); core tests unchanged, 26/26.
- 2026-11-26  T6 done: MetalPanoramaRenderer + Panorama.metal; projection.json on the GPU, seam, orientation, on-demand redraw and 7 golden renders (recorded, reviewed by eye). App tests 49/49, core 26/26. Closes T3's golden item.
- 2026-11-26  T7 built: ViewerWindow (empty state, ⌘O, drop, title, plain open-failure alert), ViewerModel, PanoramaView; new ViewerUITests target (deviation recorded). Hosted tests pass (incl. 6 ViewerModelTests); UI tests blocked on automation-mode approval.
- 2026-11-26  Automation mode approved. First UI run failed: the app showed its menu bar but no window (cause not found). The next three runs passed; full app suite 29/29 twice. Watch for it recurring.
- 2026-11-26  T8 done: InteractivePanoramaView (drag, double-click, scroll, pinch, inertia display link), InputMapping, View › Reset View ("0"). UI tests: use macOS `click(forDuration:thenDragTo:)`, not the touch-style `press(…)`, which sent the mouse to the window's resize edge. XCUITest scrolls in trackpad points. App tests 38/38 twice, core 26/26. Manual feel checks listed for T9.
- 2026-11-26  T9 started: VERIFICATION.md drafted. Core 26/26, app 38/38 (66 cases). 6 of 10 scenarios pass on automated evidence; 4 wait on manual checks M1–M6.
- 2026-11-28  T9 done: owner ran manual checks M1–M6, all Pass. All 10 scenarios pass on macOS; ROADMAP.md US-01/02/03/05 set to In progress (phase-03 pending).
- 2026-11-28  Archived to docs/phases/archive/ at the owner's request.

# STATE — phase-01-macos-foundation

> Live progress and resume point. Update before stopping work.

**Status:** In progress. T1–T5 done (T3's golden renders come with T6).
**Resume at:** T6 (Metal renderer implementing `PanoramaRenderer` with `Image = PixelBuffer`).

## Blockers

None.

## Waiting on owner

- Review `shared/spec/camera.md` §2: the spec-owned tuning constants (inertia, zoom step, scroll scaling) are first guesses until the T8 manual checks.

## Environment (checked 2026-11-25)

- Xcode 27.2, Swift 6.4.2, macOS 27.2.1, Apple Silicon (arm64)
- `xcodebuild` prints a CoreSimulator "out of date" notice. It affects only iOS simulators and is harmless here.

## Notes for later tasks

- T6: upload `PixelBuffer` as `.rgba8Unorm_srgb` and generate mipmaps on the GPU. A 16384 × 8192 buffer is 512 MB, so release it once the texture exists.
- T7: File › Open filters on `ImageIODecoder.supportedTypes`.
- Not handled yet: EXIF orientation is ignored (panoramas are normally unrotated) and only the first image in a file is read.
- T8: `Viewer.Intent.dragMoved` takes y-down deltas; convert from AppKit's y-up. Wheel input is already in notches, so the precise-scroll division by `CameraConstants.preciseScrollPointsPerNotch` happens in the adapter.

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

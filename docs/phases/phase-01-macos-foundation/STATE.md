# STATE — phase-01-macos-foundation

> Live progress and resume point. Update before stopping work.

**Status:** In progress. T1–T4 done (T3's golden renders come with T6).
**Resume at:** T5 (ImageIO decoder adapter implementing `PhotoDecoder`).

## Blockers

None.

## Waiting on owner

- Review `shared/spec/camera.md` §2: the spec-owned tuning constants (inertia, zoom step, scroll scaling) are first guesses until the T8 manual checks.

## Environment (checked 2026-11-25)

- Xcode 27.2, Swift 6.4.2, macOS 27.2.1, Apple Silicon (arm64)
- `xcodebuild` prints a CoreSimulator "out of date" notice. It affects only iOS simulators and is harmless here.

## Notes for later tasks

- T5: the decoder returns `DecodedPhoto<Image>`; the image type is the adapter's choice (for example `CGImage`). Raise `PhotoDecodeError.tooLarge` above 16384 px wide.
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

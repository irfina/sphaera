# STATE — phase-02-macos-complete

> Live progress and resume point. Update before stopping work.

**Status:** T1 done (spec and fixtures). T2–T12 not started.
**Resume at:** T2 (keyboard in ViewerCore). T2, T3 and T4 are independent of each other.

## Blockers

- **UI tests can't run (2026-11-29, around 00:15).** The app launches under XCUITest but never shows a window, so all 5 UI tests fail at their first `waitForExistence`. It happens on a clean checkout of HEAD too, so T1 didn't cause it. It looks like the phase-01 flake ("menu bar but no window"), now on every run. Suspected cause: the screen was locked or asleep. Next step: rerun with the screen unlocked; if it still fails, investigate (saved window state, automation mode). Hosted tests pass.

## Waiting on owner

Spec choices made in T1 where the stories leave room. Each is reversible before T3–T5 implement it:
- detection.md §2 rule 2: a file whose GPano `ProjectionType` is something else (for example `cylindrical`) is **flat even if it is 2:1**.
- camera.md §3: with no heading, a partial panorama opens facing **the centre of its crop** (the image centre the user sees), not yaw 0.
- camera.md §10: zooming out is not limited on a partial panorama; past the crop's size the view centres it and shows background.
- projection.md §9: flat photos are fitted **up as well as down**, so a small photo fills the window.
- projection.md §10: background colour sRGB (31, 31, 31).
- detection.md §5: EXIF orientation is applied to every photo (resolves the phase-01 note below for flat photos).
- folder.md §2: our own locale-free natural sort, not Finder's; §4: a failed step still moves the position, so the next step goes past the bad file.

## Environment (carried over from phase-01, checked 2026-11-25)

- Xcode 27.2, Swift 6.4.2, macOS 27.2.1, Apple Silicon (arm64)
- UI tests need macOS automation mode (approved 2026-11-26).
- Metal Toolchain 27B47 installed; reinstall after an Xcode update.

## Carried over from phase-01

- Renderer `show` can't report texture allocation failure through the port (now T6).
- EXIF orientation is ignored (now specified in detection.md §5; T5 applies it). Only the first image in a file is read; still out of scope.
- Window size and position are not restored. Not required by any story.
- App Sandbox off (D1: stays off this phase); signing ad hoc (phase-05).
- Watch for the phase-01 UI-test flake where the app showed its menu bar but no window.

## Log

- 2026-11-29  Phase created; PLAN.md written (T1–T12, 24 scenarios across 10 stories). D1–D3 open.
- 2026-11-29  D1–D3 resolved: owner accepted all three recommendations.
- 2026-11-29  T1 done: detection.md and folder.md (new); projection.md §6, §8–§10; camera.md §3, §5, §7, §10. Fixtures: 36 camera cases, 22 detection, 22 folder, 10 partial projection, 7 new photos (manifest schema 2). Independent recheck passed. Core 26/26; hosted app tests pass; UI tests blocked (Blockers).

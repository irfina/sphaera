# STATE — phase-01-macos-foundation

> Live progress and resume point. Update before stopping work.

**Status:** In progress. T1 done except the owner's check in Xcode.
**Resume at:** T2 (shared spec: projection and camera).

## Blockers

None.

## Waiting on owner

- Open `apps/macos/Sphaera.xcodeproj` in Xcode and confirm it loads without an upgrade prompt and without changing `project.pbxproj` (`git status` stays clean). This is the last T1 item.

## Environment (checked 2026-11-25)

- Xcode 27.2, Swift 6.4.2, macOS 27.2.1, Apple Silicon (arm64)
- `xcodebuild` prints a CoreSimulator "out of date" notice. It affects only iOS simulators and is harmless here.

## Known follow-ups (not in this phase)

- App Sandbox is off. Decide with PRODUCT.md open question 4 (distribution): the Mac App Store requires it, and US-09 folder browsing needs a folder-access strategy if it's on.
- Signing is ad hoc ("Sign to Run Locally"). Developer ID signing and notarization belong to phase-05.

## Log

- 2026-11-25  Phase created; PLAN.md written.
- 2026-11-25  D1 resolved: XcodeGen dropped; T1 now creates a committed Xcode project.
- 2026-11-25  D2 resolved: bundle ID io.github.irfina.sphaera.
- 2026-11-25  T1 built: Xcode project, shared scheme, ViewerCore package, two app-config tests; verified from a fresh clone.

# ROADMAP — Sphaera

> Status: **DRAFT** (2026-11-25). Single source of truth for phase order and dependencies.

## Strategy

Build the macOS app first to settle the shared spec (projection, camera, detection) against real use. Then port to Windows against the same spec and fixtures. Because every story applies to both platforms, each story is delivered by one macOS phase and one Windows phase.

## Phases

| Phase | Goal | Depends on |
|---|---|---|
| phase-01-macos-foundation | Repo scaffold, `shared/spec`, ViewerCore, Metal renderer; open a photo and look around | — |
| phase-02-macos-complete | The rest of the v1 stories on macOS | phase-01 |
| phase-03-windows-foundation | Viewer.Core and the D3D11 renderer, passing the shared fixtures; open and look around | phase-01 (spec + fixtures) |
| phase-04-windows-complete | The rest of the v1 stories on Windows | phase-02 (final spec), phase-03 |
| phase-05-release | Signing, notarization, installers | phase-02, phase-04 |

phase-03 may run in parallel with phase-02 once phase-01's spec and fixtures are stable.

## Traceability Matrix

Status is **derived**, mirrored from each phase's VERIFICATION.md. VERIFICATION.md wins on conflict. A story's status is the weakest of its phases.

| Story | Phases | Status (derived) |
|---|---|---|
| US-01 Open a photo | phase-01, phase-03 | In progress |
| US-02 Look around by dragging | phase-01, phase-03 | In progress |
| US-03 Zoom | phase-01, phase-03 | In progress |
| US-04 Keyboard navigation | phase-02, phase-04 | In progress |
| US-05 Reset the view | phase-01, phase-03 | In progress |
| US-06 Detect panoramas | phase-02, phase-04 | In progress |
| US-07 Partial panoramas | phase-02, phase-04 | In progress |
| US-08 Very large photos | phase-02, phase-04 | In progress |
| US-09 Browse folder | phase-02, phase-04 | In progress |
| US-10 Full screen | phase-02, phase-04 | In progress |
| US-11 Photo information | phase-02, phase-04 | In progress |
| US-12 Clear errors | phase-02, phase-04 | In progress |
| US-13 Install without warnings | phase-05 | Pending |
| US-14 Multiple windows | phase-02, phase-04 | In progress |
| US-15 Export the view | phase-02, phase-04 | In progress |

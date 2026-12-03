# ROADMAP — Sphaera

> Status: **DRAFT** (2026-11-25; web phases added 2026-12-01). Single source of truth for phase order and dependencies.

## Strategy

Build the macOS app first to settle the shared spec (projection, camera, detection) against real use. Then port to the web and to Windows against the same spec and fixtures. Every story applies to all three platforms, so each story is delivered by one phase per platform.

The web app comes before Windows because it can be built and tested on the macOS dev machine, so it checks how portable the spec and fixtures are before the port that can't be verified here.

## Phases

| Phase | Goal | Depends on |
|---|---|---|
| phase-01-macos-foundation | Repo scaffold, `shared/spec`, ViewerCore, Metal renderer; open a photo and look around | — |
| phase-02-macos-complete | The rest of the v1 stories on macOS | phase-01 |
| phase-03-web-foundation | Web core and WebGL2 renderer, passing the shared fixtures; open a photo and look around in the browser | phase-02 (final spec + fixtures) |
| phase-04-web-complete | The rest of the v1 stories on the web, including offline and install (US-13 *(web)*) | phase-03 |
| phase-05-windows-foundation | Viewer.Core and the D3D11 renderer, passing the shared fixtures; open and look around | phase-02 (final spec + fixtures) |
| phase-06-windows-complete | The rest of the v1 stories on Windows | phase-05 |
| phase-07-release | Signing, notarization, installers; web hosting | phase-02, phase-04, phase-06 |

phase-05 may run in parallel with phase-03/04: both depend only on phase-02's spec and fixtures.

**Firefox carried into phase-04 (2026-12-03).** phase-03 passed with Firefox as an accepted gap: its Firefox evidence for US-01, 02, 03 and 05 is verified in phase-04 along with phase-04's own stories.

**Renumbered 2026-12-01** when the web phases were added. The archived phase-01 and phase-02 documents use the old numbers: their phase-03, phase-04 and phase-05 are now phase-05 (Windows foundation), phase-06 (Windows complete) and phase-07 (release).

## Traceability Matrix

Status is **derived**, mirrored from each phase's VERIFICATION.md. VERIFICATION.md wins on conflict. A story's status is the weakest of its phases.

| Story | Phases | Status (derived) |
|---|---|---|
| US-01 Open a photo | phase-01, phase-03, phase-05 | In progress |
| US-02 Look around by dragging | phase-01, phase-03, phase-05 | In progress |
| US-03 Zoom | phase-01, phase-03, phase-05 | In progress |
| US-04 Keyboard navigation | phase-02, phase-04, phase-06 | In progress |
| US-05 Reset the view | phase-01, phase-03, phase-05 | In progress |
| US-06 Detect panoramas | phase-02, phase-04, phase-06 | In progress |
| US-07 Partial panoramas | phase-02, phase-04, phase-06 | In progress |
| US-08 Very large photos | phase-02, phase-04, phase-06 | In progress |
| US-09 Browse folder | phase-02, phase-04, phase-06 | In progress |
| US-10 Full screen | phase-02, phase-04, phase-06 | In progress |
| US-11 Photo information | phase-02, phase-04, phase-06 | In progress |
| US-12 Clear errors | phase-02, phase-04, phase-06 | In progress |
| US-13 Install without warnings | phase-04 *(web)*, phase-07 | Pending |
| US-14 Multiple windows | phase-02, phase-04, phase-06 | In progress |
| US-15 Export the view | phase-02, phase-04, phase-06 | In progress |

# STATE — phase-03-web-foundation

> Live progress and resume point. Update before stopping work.

**Status:** Planned. No task started.
**Resume at:** T1 (spec web rows). All tasks are unblocked.

## Blockers

None.

## Waiting on owner

None.

## Environment (checked 2026-12-01)

- macOS 27.2, Apple Silicon; Node 24.14.0, npm 11.13.0
- Playwright browsers not installed yet (T2, after D1)

## Notes for later tasks

- The macOS sources are the reference for the port: `apps/macos/ViewerCore/Sources/ViewerCore/Domain/` for the core and `apps/macos/Viewer/Rendering/Panorama.metal` for the shader, including the pole fix in commit 178ab76.
- Archived phase-01/02 documents use the old phase numbers (ROADMAP.md "Renumbered 2026-12-01").

## Log

- 2026-12-01  Phase created after the owner added the web app to v1: PRODUCT.md, USER-STORIES.md (web mapping and *(web)* scenarios), ARCHITECTURE.md (web stack) and ROADMAP.md (renumbered; web before Windows) updated. PLAN.md written.
- 2026-12-01  D1 resolved: owner approved `typescript` and `@playwright/test` as dev dependencies.
- 2026-12-01  D2 resolved: fading File/View menu bar (option a).

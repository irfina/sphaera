# 360° Photo Viewer — agent instructions

Two native apps, Swift on macOS and C# on Windows, that share specs and test fixtures but no code.

## Read before working
- Why / non-goals ........ docs/PRODUCT.md
- Requirements ........... docs/USER-STORIES.md   (acceptance criteria = Gherkin scenarios; every scenario applies to BOTH apps)
- Stack & conventions .... docs/ARCHITECTURE.md   (conventions are binding)
- Phase order & coverage . docs/ROADMAP.md
- Current work ........... no active phase yet; phase-01 starts after PRODUCT and USER-STORIES are approved

## Workflow
1. Resume from the active phase's STATE.md; update it before stopping.
2. Every change serves a task in PLAN.md tagged with its US-xx scenarios.
3. "Done" is decided only in VERIFICATION.md, against USER-STORIES.md, per platform.
4. Structural exceptions go in PLAN.md as a deviation, never in ARCHITECTURE.md.
5. A viewing-behaviour change updates `shared/spec/` and `shared/fixtures/` first, then both cores.

## Commands
- To be defined in phase-01 (macOS) and phase-03 (Windows).

## Repo-specific gotchas
- The dev machine is macOS. The Windows app (WinUI 3) cannot be built or run here: write it, then say plainly that it is unverified until built on Windows.
- Test fixtures must be synthetic or generated, never third-party photos.

## Never without asking
- Edit PRODUCT.md or USER-STORIES.md; move a phase to archive/
- Add a network call, telemetry or third-party dependency (PRODUCT.md C-3)

## History log
- 2026-11-25  Initialized from SDD template; top-level docs drafted.

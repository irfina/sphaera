# Sphaera — agent instructions

Two native apps, Swift on macOS and C# on Windows, plus a TypeScript web app; they share specs and test fixtures but no code.

## Read before working
- Why / non-goals ........ docs/PRODUCT.md
- Requirements ........... docs/USER-STORIES.md   (acceptance criteria = Gherkin scenarios; every scenario applies to ALL apps unless marked (web)/(desktop))
- Stack & conventions .... docs/ARCHITECTURE.md   (conventions are binding)
- Phase order & coverage . docs/ROADMAP.md
- Current work ........... docs/phases/phase-04-web-complete/ (STATE.md). Finished phases are in docs/phases/archive/

## Workflow
1. Resume from the active phase's STATE.md; update it before stopping.
2. Every change serves a task in PLAN.md tagged with its US-xx scenarios.
3. "Done" is decided only in VERIFICATION.md, against USER-STORIES.md, per platform.
4. Structural exceptions go in PLAN.md as a deviation, never in ARCHITECTURE.md.
5. A viewing-behaviour change updates `shared/spec/` and `shared/fixtures/` first, then every core.

## Commands
macOS (run from the repo root; Xcode 16 or later):
- Core tests: `swift test --package-path apps/macos/ViewerCore`
- App build:  `xcodebuild -project apps/macos/Sphaera.xcodeproj -scheme Sphaera -destination "platform=macOS" build`
- App tests:  `xcodebuild -project apps/macos/Sphaera.xcodeproj -scheme Sphaera -destination "platform=macOS" test`
- Never edit `project.pbxproj` just to add, move or delete source files; synchronized folders handle that.
- Shaders need the Metal Toolchain, which Xcode doesn't install: `xcodebuild -downloadComponent MetalToolchain` (once per Xcode version).
- Re-record golden renders (`shared/fixtures/golden/`) only after an intended rendering change: prefix the app-tests command with `TEST_RUNNER_SPHAERA_RECORD_GOLDEN=1`, review the PNGs by eye, then commit.

Web (run from `apps/web`; Node 24 or later):
- Install:    `npm ci`, then once per Playwright version `npx playwright install chromium firefox webkit` (about 1.2 GB, in `~/Library/Caches/ms-playwright`)
- Build:      `npm run build` (type-checks everything, emits to `dist/`)
- Core tests: `npm run test:core`
- Browser tests: `npm run test:browser` (builds first; Chromium, Firefox and WebKit; add `-- --project=chromium` for one engine)
- Serve:      `npm run build && npm run serve`, then open http://127.0.0.1:4360/
- Only `typescript` and `@playwright/test` are dependencies (phase-03 D1). Core tests declare the Node APIs they use in `core/tests/node-test.d.ts` rather than adding `@types/node`.

Windows: to be defined in phase-05.

## Commit messages
Conventional Commits: `<type>(<optional scope>): <imperative summary>`, at most 72 characters.
- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`
- Scopes: `macos`, `windows`, `web`, `shared`, `docs`. Omit the scope when a change spans several.
- Body says *why*; reference stories as `Implements US-xx` where it applies.
- Breaking change: `!` after the type/scope, plus a `BREAKING CHANGE:` footer.

## Repo-specific gotchas
- The dev machine is macOS. The Windows app (WinUI 3) cannot be built or run here: write it, then say plainly that it is unverified until built on Windows.
- Test fixtures must be synthetic or generated, never third-party photos.

## Never without asking
- Edit PRODUCT.md or USER-STORIES.md; move a phase to archive/
- Add a network call, telemetry or third-party dependency (PRODUCT.md C-3)

## History log
- 2026-11-25  Initialized from SDD template; top-level docs drafted.
- 2026-11-25  Adopted Conventional Commits at owner's request; earlier commits reworded to match.
- 2026-11-28  phase-01 verified on macOS and moved to docs/phases/archive/.
- 2026-11-29  phase-02-macos-complete created.
- 2026-11-29  phase-02 verified on macOS and moved to docs/phases/archive/.
- 2026-12-01  Web app added to v1 (PRODUCT.md amended); phases renumbered, phase-03-web-foundation created.
- 2026-12-03  phase-03 verified on Chromium/Chrome and WebKit/Safari, Firefox an accepted gap carried to phase-04; moved to docs/phases/archive/.
- 2026-12-03  phase-04-web-complete created.

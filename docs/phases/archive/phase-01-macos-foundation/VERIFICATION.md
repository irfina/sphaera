# VERIFICATION — phase-01-macos-foundation

> Decides "done" for this phase on **macOS**, against the Gherkin scenarios in USER-STORIES.md.
> The Windows side of the same stories is verified in phase-03.

**Phase result:** Pass (2026-11-28). All 10 scenarios pass on macOS: automated evidence plus owner manual checks M1–M6.

## Test runs

| Date | Suite | Command | Result |
|---|---|---|---|
| 2026-11-26 | ViewerCore | `swift test --package-path apps/macos/ViewerCore` | 26/26 passed |
| 2026-11-26 | App (hosted + UI) | `xcodebuild … -scheme Sphaera -destination "platform=macOS" test` | 38/38 passed (66 test cases incl. arguments); Mac mini, Apple Silicon, macOS 27.2.1 |

## Scenarios

Result per scenario: **Pass** only when every piece of evidence listed passes.

| Story | Scenario | Evidence | Result | Date |
|---|---|---|---|---|
| US-01 | Open from the File menu | UI: `OpenPhotoUITests.testFileOpenShowsThePhotoInTheDefaultView` (real open panel; title = file name; default view). Model: `ViewerModelTests.openShowsThePhotoInTheDefaultView`. Decoder: `ImageIODecoderTests` (every manifest fixture, HEIC) | Pass | 2026-11-26 |
| US-01 | Open by drag and drop | Model: `ViewerModelTests.openReplacesTheCurrentPhoto` (the drop handler uses the same path). Manual: **M6** (XCUITest can't drive a Finder drop) | Pass | 2026-11-28 |
| US-01 | Empty state | UI: `OpenPhotoUITests.testEmptyStateShowsAPromptToOpenOrDrop`. Model: `ViewerModelTests.startsEmpty` | Pass | 2026-11-26 |
| US-02 | Dragging turns the view | Core: camera.json "Drag a full width to the right", "Diagonal drag at narrow fov, square view". App: `InputMappingTests.dragDeltaFlipsY`, `draggingDownLooksUp`. UI: `LookAroundUITests.testDragMovesTheSceneWithThePointerAndZeroResets`. Renderer: `rightOfScreenIsRightOfImage`. Manual: **M1** | Pass | 2026-11-28 |
| US-02 | Yaw wraps around | Core: camera.json "Yaw wraps past 360", "Yaw wraps below 0", "Inertia wraps yaw below 0". Renderer: `seamLeavesNoLine` (8 cases), golden "seam near the centre", "seam, minified, tilted down" | Pass | 2026-11-26 |
| US-02 | Pitch stops at straight up and straight down | Core: camera.json "Pitch stops at the zenith", "Pitch stops at the nadir", "Inertia at the pitch limit"; `ViewpointTests.rejectsPitchPastThePoles`. Renderer: golden "straight up", "straight down, yaw 45" (no flip) | Pass | 2026-11-26 |
| US-02 | Inertia after release | Core: camera.json inertia and release cases (14); `ViewerTests.fastFlingSettlesWithinOneSecond`, `releaseWithoutMovingStopsAtOnce`. Manual: **M2** | Pass | 2026-11-28 |
| US-03 | Zoom with scroll wheel or trackpad pinch | Core: camera.json "Wheel, one notch in/out", "Pinch", "Pinch out", "Fractional trackpad scroll keeps yaw and pitch". App: `InputMappingTests.scrollUpZoomsIn`, `pinchOutZoomsIn`, `mouseWheelReportsNotches`, `trackpadScrollIsScaledByTheCoreConstant`. UI: `LookAroundUITests.testScrollUpZoomsIn`. Manual: **M3, M4, M5** | Pass | 2026-11-28 |
| US-03 | Zoom stays within limits | Core: camera.json "Zoom-in limit", "Zoom-out limit", "Pinch in/out past the limit"; `ViewpointTests.rejectsFovOutsideLimits`, `acceptsTheLimitsThemselves`. Renderer: golden at FOV 30 and 110 | Pass | 2026-11-26 |
| US-05 | Reset to the default view | Core: `ViewerTests.resetReturnsToTheDefaultViewAndStopsInertia`, camera.json default-view cases (6). UI: `LookAroundUITests.testDragMovesTheSceneWithThePointerAndZeroResets` ("0"), `testDoubleClickAndMenuReset` (double-click, View › Reset View). Decoder: `headingFixtureOpensFacingYaw90` | Pass | 2026-11-26 |

## Manual checks (owner)

Use `shared/fixtures/panoramas/grid-8192x4096.png` unless noted. Record Pass/Fail, the date and any comment. A failed feel check (M1–M5) is fixed by tuning `shared/spec/camera.md` §2 first, then the fixtures and ViewerCore (CLAUDE.md workflow rule 5).

| # | Scenario | Check | Result | Date | Notes |
|---|---|---|---|---|---|
| M1 | Dragging turns the view | Drag with mouse and trackpad. The grid stays under the pointer as if grabbed; no lag or jumps. | Pass | 2026-11-28 | Owner |
| M2 | Inertia after release | Flick hard, then gently: the view glides and stops within about 1 s. Drag, stop, then release: no glide. | Pass | 2026-11-28 | Owner |
| M3 | Zoom (pinch) | Pinch out zooms in, pinch in zooms out, centred on the view; speed feels natural. | Pass | 2026-11-28 | Owner |
| M4 | Zoom (mouse wheel) | With a notched mouse wheel: up zooms in, down zooms out; one notch is a comfortable step. | Pass | 2026-11-28 | Owner |
| M5 | Zoom (trackpad scroll) | Two-finger scroll up zooms in at a comfortable speed (`PRECISE_SCROLL_POINTS_PER_NOTCH` is a first guess). | Pass | 2026-11-28 | Owner |
| M6 | Open by drag and drop | Drop a fixture from Finder onto the empty window, then a different one onto the open photo: it replaces it at the default view, and the title updates. Drop a `.txt`: a plain alert. | Pass | 2026-11-28 | Owner |

## Not verified in this phase

- Multiple windows (US-14), flat-photo detection (US-06), very large images (US-08) and full error UX (US-12): phase-02.
- Windows: phase-03.

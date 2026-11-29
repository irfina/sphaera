# VERIFICATION — phase-02-macos-complete

> Decides "done" for this phase on **macOS**, against the Gherkin scenarios in USER-STORIES.md.
> The Windows side of the same stories is verified in phase-04.

**Phase result:** Not yet passed (2026-11-29). All 24 scenarios pass on the automated evidence and the owner's manual checks M1–M7. T13 (sharp poles) changed the renderer after those checks, so the owner confirms it by eye with M8 before the phase passes.

## Test runs

| Date | Suite | Command | Result |
|---|---|---|---|
| 2026-11-29 | ViewerCore | `swift test --package-path apps/macos/ViewerCore` | 67/67 passed |
| 2026-11-29 | App (hosted + UI) | `xcodebuild … -scheme Sphaera -destination "platform=macOS" test` | Passed: 171 test cases incl. arguments (19 UI tests), 0 failed, 1 skipped (the opt-in large test) |
| 2026-11-29 | App after T13 | same | Hosted 154 passed (incl. 2 `PoleSamplingTests`), 1 skipped; UI 19/19 on a rerun (first run: the UI runner hung before connecting, the known automation-mode issue). Core 67/67 |
| 2026-11-29 | Opt-in large decode | `TEST_RUNNER_SPHAERA_LARGE_TESTS=1 xcodebuild … test-without-building "-only-testing:ViewerTests/RendererContentTests/the32768x16384PhotoDecodesAndDrawsTiled()"` | Passed (T6; on its own, see STATE.md Renderer notes) |

Machine: Apple Silicon, macOS 27.2.1, Xcode 27.2.

## Scenarios

Result per scenario: **Pass** only when every piece of evidence listed passes. "Pending M*n*" means the automated evidence passes and the scenario waits on that manual check.

| Story | Scenario | Evidence | Result | Date |
|---|---|---|---|---|
| US-04 | Arrow keys turn the view | Core: camera.json `keyTurn` (8) via `CameraCaseTests.keyTurn`; `KeyboardTests.holdingRightTurnsAtTheKeyRate`, `keyRepeatDoesNotSpeedUpTurning`, `releasingStopsAtOnce`, `pitchStopsAtTheLimit`, `arrowKeyCancelsDragInertia`. App: `KeyboardInputTests.holdingAnArrowTurnsByTime` (90°/s from the key-down, repeats ignored), `holdingUpStopsAtThePitchLimit`, `losingFocusReleasesHeldArrows`, `arrowAndPageKeysMapByKeyCode`. Manual: **M1** (XCUITest can't hold a key) | Pass | 2026-11-29 |
| US-04 | Keys zoom the view | Core: camera.json `keyZoom` (5); `KeyboardTests.zoomKeysStepTheFOV`, `zoomCharacters`. App: `KeyboardInputTests.zoomKeysMapByCharacter` (+, =, -, −; with Shift; keypad), `plusAndMinusZoom`, `modifiedKeysAndOtherCharactersAreLeftAlone`. UI: `KeyboardAndBrowseUITests.testPlusZoomsWithoutClickingFirst`. Manual: **M1** | Pass | 2026-11-29 |
| US-06 | Photo with GPano metadata | Core: detection.json (22) via `DetectionCaseTests.detect`; `ViewerContentTests.panoramasAreDetected`. Decoder: `ImageIODecoderTests.decodesFixture` (gpano-equirect, gpano-heading), `readsGPanoUnderAnyPrefix` | Pass | 2026-11-29 |
| US-06 | 2:1 photo without metadata | Core: detection.json (2:1 and ±1 % boundary cases). Decoder: `decodesFixture` (aspect-2020x1000, aspect-2021x1000) | Pass | 2026-11-29 |
| US-06 | Ordinary photo | Core: `ViewerContentTests.ordinaryPhotoIsFlatAndStatic`, `showAsPanoramaOverridesUntilReopened`. Renderer: `RendererContentTests.flatPhotoIsFittedAndLetterboxed`, golden "flat-fitted". App: `BrowsingAndOverrideTests.showAsPanoramaOverridesAFlatPhoto`, `KeyboardInputTests.keysDoNothingOnAFlatPhoto`. UI: `KeyboardAndBrowseUITests.testShowAsPanoramaIsEnabledOnlyForAFlatPhoto`. Decoder: `appliesEXIFOrientation` | Pass | 2026-11-29 |
| US-07 | Cropped panorama is placed by its metadata | Core: detection.json crop cases; `ViewerContentTests.partialPanoramaIsPlacedAndLimited`. Renderer: `shaderCropMappingMatchesSpec` (10 projection.json partial cases on the GPU), `outsideTheCropIsTheBackgroundColour`, goldens "partial-edges", "band-bottom" | Pass | 2026-11-29 |
| US-07 | View is limited to the covered area | Core: camera.json `coverage` (23) via `CameraCaseTests.coverage`; `ViewerContentTests.inertiaStopsAtTheCropEdge`, `partialOpenedBeforeTheSizeIsKnownIsConstrainedOnResize`. App: `KeyboardInputTests.holdingAnArrowStopsAtAPartialPanoramasEdge`. UI: `KeyboardAndBrowseUITests.testDraggingAPartialPanoramaStopsAtItsEdges`. Manual: **M6** | Pass | 2026-11-29 |
| US-08 | Photo larger than the GPU texture limit | Decoder: `opensA16384x8192Photo`, `rejectsTooLargeFromTheHeader`, `acceptsTheMaximumSide`. Renderer: `tilesMatchASingleTexture`, `tileOverlapWrapsOnlyWhenThePhotoDoes`, `anImageTheGPUCannotHoldFailsTheUpload`, goldens "tiled-edge", "tiled-minified"; `PoleSamplingTests.thePoleMatchesASupersampledReference` (T13: the poles as sharp as the photo); opt-in `the32768x16384PhotoDecodesAndDrawsTiled`. Manual: **M2** (60 fps working assumption) | Pass | 2026-11-29 |
| US-08 | Something is visible quickly | Decoder: `previewIsAtMost4096WideWithTheFullPhotosInfo`, `previewsA32768x16384Photo`, `noPreviewUpToThePreviewWidth`. Core: `ViewerContentTests.previewThenFullKeepsTheView`, `fullDecodeFailingAfterAPreviewKeepsThePreview`. Renderer: `previewAndFullImageDrawTheSameView`. App: `ViewerModelTests.aWidePhotoEndsOnTheFullImage`. Manual: **M2** | Pass | 2026-11-29 |
| US-09 | Next and previous | Core: folder.json (22) via `FolderCaseTests.sort`, `members`, `step`. Files: `FileManagerFolderReaderTests` (5). App: `BrowsingAndOverrideTests.nextAndPreviousStepInNaturalOrderAndWrap`, `aMissingMemberIsReportedAndPassedNextTime`, `aPhotoAloneInItsFolderCannotStep`. UI: `KeyboardAndBrowseUITests.testBracketsPageKeysAndGoMenuStepThroughTheFolder` (], [, Page Down, Page Up, Go menu) | Pass | 2026-11-29 |
| US-09 | Ends of the sequence | Core: folder.json `step` wrap cases. App: `nextAndPreviousStepInNaturalOrderAndWrap`. UI: `KeyboardAndBrowseUITests.testSteppingWrapsAtBothEnds` | Pass | 2026-11-29 |
| US-10 | Enter and leave full screen | UI: `WindowFeaturesUITests.testFullScreenAndEscapeKeepTheView` (View › Enter Full Screen fills the screen; Escape restores the size; direction kept). App: `InfoTextTests.resizingKeepsAFullPanoramasView` (yaw, pitch and FOV unchanged across the resize). Manual: **M3** (no app chrome; ⌃⌘F) | Pass | 2026-11-29 |
| US-11 | Show information panel | App: `InfoTextTests` (rows, "when present", detection.md §6 labels, capture date as recorded, follows browsing). UI: `WindowFeaturesUITests.testShowInfoListsTheFactsAndFollowsBrowsing`. Decoder: `parsesCaptureDates`, `decodesFixture` (EXIF on the partial fixture) | Pass | 2026-11-29 |
| US-12 | Unsupported or corrupt file | Decoder: `rejectsUnsupportedFormats`, `rejectsAMissingFile`, `rejectsAFileThatIsNotAnImage`, `rejectsAnEmptyFileAsDamaged`, `rejectsATruncatedFileAsDamaged`, `rejectsCorruptPNGDataAsDamaged`, `rejectsAnUnreadableFile`, `rejectsAFolder`, `rejectsTooLargeFromTheHeader`. App: `ViewerModelTests.aFailedOpenKeepsTheCurrentPhotoAndReportsIt`, `aFailedFirstOpenStaysEmpty`. UI: `WindowFeaturesUITests.testADamagedPhotoIsNamedAndThePreviousOneStays`. Manual: **M7** (wording) | Pass | 2026-11-29 |
| US-14 | Open a photo in a new window | UI: `MultipleWindowsUITests.testFileOpenFromAPhotoWindowOpensANewWindow` (first window keeps its title and view; new one in its default view) | Pass | 2026-11-29 |
| US-14 | Open an empty new window | UI: `MultipleWindowsUITests.testNewWindowIsEmpty` (⌘N empty; File › Open there opens in place) | Pass | 2026-11-29 |
| US-14 | Windows are independent | UI: `MultipleWindowsUITests.testDraggingOneWindowLeavesTheOtherAndClosingOneKeepsTheOther`. Each `ViewerWindow` owns its `ViewerModel` (renderer, sequence) | Pass | 2026-11-29 |
| US-14 | Drag and drop targets one window | Model: `ViewerModelTests.openReplacesTheCurrentPhoto` (the drop handler calls the window's own model). Manual: **M4** | Pass | 2026-11-29 |
| US-14 | Close one window | UI: `MultipleWindowsUITests.testDraggingOneWindowLeavesTheOtherAndClosingOneKeepsTheOther` | Pass | 2026-11-29 |
| US-15 | Export the view to a JPEG file | App: `ExportTests.exportWritesTheCurrentViewAtFullPixelDensity` (size = points × scale; pixels against the offscreen render, mean difference < 3/255), `aFlatPhotoExportsTheFittedView`, `noMetadataIsCopiedFromTheOriginal`, `suggestedNameReplacesTheExtension`. Renderer: `renderViewIsTheCurrentView`. UI: `ExportUITests.testExportWritesAJPEGAtTheViewsPixelSize` (suggested name, real save panel, on-screen size × backing scale). Manual: **M5** | Pass | 2026-11-29 |
| US-15 | The original photo is untouched | App: `ExportTests.theOriginalAndTheViewAreUntouched` (SHA-256 and modification date; Viewpoint), `theOpenPhotoIsNeverOverwritten` | Pass | 2026-11-29 |
| US-15 | Cancel the export | UI: `ExportUITests.testCancelWritesNothing` | Pass | 2026-11-29 |
| US-15 | Export cannot be written | App: `ExportTests.aReadOnlyFolderIsReported` (names the file; "You don't have permission…"; no partial file) | Pass | 2026-11-29 |
| US-15 | Nothing to export | UI: `ExportUITests.testExportIsUnavailableWithNoPhoto` | Pass | 2026-11-29 |

## Manual checks (owner)

Record Pass/Fail, the date and any comment. For large photos, make test copies from the grid fixture (the outputs are not committed):

```bash
sips -z 8192 16384 shared/fixtures/panoramas/grid-8192x4096.png --out /tmp/grid-16384x8192.png
```

```bash
sips -z 16384 32768 shared/fixtures/panoramas/grid-8192x4096.png --out /tmp/grid-32768x16384.png
```

| # | Scenario | Check | Result | Date | Notes |
|---|---|---|---|---|---|
| M1 | Arrow keys turn the view; Keys zoom the view | On `grid-8192x4096.png`, hold each arrow: a steady turn (a quarter turn in about 1 s), no stutter at the start, and it stops the moment you let go. Hold Up: it stops at straight up. "+" with and without Shift, "=", "-", and the keypad + and −: one comfortable zoom step each. On `flat-1600x1200.png`, arrows and +/− do nothing. | Pass | 2026-11-29 | |
| M2 | Photo larger than the GPU texture limit; Something is visible quickly | Open both large copies above. A blurry preview shows within about a second, then sharpens with no jump in the view. Dragging and zooming feel smooth (60 fps working assumption), including across tile edges. | Pass | 2026-11-29 | |
| M3 | Enter and leave full screen | With a photo open, View › Enter Full Screen, then ⌃⌘F, then the globe/fn-F key: no menu bar, title bar or other chrome while the pointer is away from the top. Escape returns to the earlier window size. The direction and zoom are the same before, during and after. | Pass | 2026-11-29 | |
| M4 | Drag and drop targets one window | With two photo windows side by side, drop a fixture from Finder onto one: only that window changes, in its default view. Drop a `.txt` onto the other: the alert names it and that window keeps its photo. | Pass | 2026-11-29 | |
| M5 | Export the view to a JPEG file | Turn and zoom somewhere distinctive, then File › Export View…. Open the JPEG in Preview beside the window: same framing, no chrome, no info panel even if it's open. Its size in Preview's Inspector is the view's size × 2 on a Retina display. | Pass | 2026-11-29 | |
| M6 | View is limited to the covered area | On `partial-2400x1000.jpg`, drag, fling and hold the arrows towards each edge: the view stops at the photo's edge with no bounce or jump, and no background shows beyond it at the default zoom. | Pass | 2026-11-29 | |
| M7 | Unsupported or corrupt file | Open a `.txt` renamed to `.jpg`, a half-copied photo and a folder member deleted after opening (then press "]"). Each alert names the file and its reason reads clearly. | Pass | 2026-11-29 | Owner's finding during these checks: a real drone panorama's nadir was smeared. Fixed in T13; see M8. |
| M8 | Photo larger than the GPU texture limit (T13, after M1–M7) | Open a real full panorama with detail at the bottom (the owner's 15520 × 7760 drone photo) and look straight down, then straight up: no radial smear at the pole, as sharp as nearby areas. Drag across the pole and on the large grid copy: still smooth (M2 again, as sampling now costs more). | | | |

## Not verified in this phase

- Windows: phase-04.
- US-13 (signing and notarization): phase-05.

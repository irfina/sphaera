/** The camera.md §2 constant table: the only copy in the web app's code (ARCHITECTURE.md §4).
 * `shared/fixtures/core-cases/camera.json` repeats these values, and a test checks the two agree. */
export const CameraConstants = Object.freeze({
  fovMin: 30,
  fovMax: 110,
  fovDefault: 75,
  pitchMin: -90,
  pitchMax: 90,
  wheelNotchesPerHalving: 6,
  /** macOS trackpad scrolling; unused on the web, kept so every core holds the one table. */
  preciseScrollPointsPerNotch: 40,
  webPixelsPerNotch: 100,
  webLinesPerNotch: 3,
  webPinchPixelsPerE: 100,
  velocityWindow: 0.1,
  stillTime: 0.05,
  inertiaMinStartSpeed: 5,
  inertiaMaxStartSpeed: 720,
  inertiaTau: 0.15,
  inertiaStopSpeed: 1,
  inertiaMaxDuration: 1.0,
  keyTurnRate: 90,
  keyZoomStep: 10,
});

// DOM event values → core inputs, as camera.md §4 and §6 define the conversions (the web rows).
// Unit conversions only: every viewing constant comes from the core (ARCHITECTURE.md §4).
import { CameraConstants, type ViewerIntent } from "../../core/src/index.ts";

/** `WheelEvent.deltaMode` values (DOM_DELTA_PIXEL, _LINE, _PAGE). */
export const DeltaMode = Object.freeze({ pixel: 0, line: 1, page: 2 });

/** The parts of a `WheelEvent` the conversion reads. */
export interface WheelInput {
  readonly deltaY: number;
  readonly deltaMode: number;
  readonly ctrlKey: boolean;
}

export const InputMapping = Object.freeze({
  /** camera.md §4: `clientX`/`clientY` differences are already x right, y down. */
  dragDelta(previous: { x: number; y: number }, current: { x: number; y: number }): { dx: number; dy: number } {
    return { dx: current.x - previous.x, dy: current.y - previous.y };
  },

  /** camera.md §6 web rows. A pixel-mode `wheel` with `ctrlKey` is a trackpad pinch in Chromium
   * and Firefox; every other `wheel` is a wheel or scroll in notches. The DOM's `deltaY` is
   * positive for scrolling down, the opposite of the spec's z, hence the minus signs. Null for an
   * event with no vertical part (a sideways scroll). */
  wheelIntent(event: WheelInput): ViewerIntent | null {
    const deltaY = event.deltaY;
    if (!Number.isFinite(deltaY) || deltaY === 0) return null;
    if (event.ctrlKey && event.deltaMode === DeltaMode.pixel) {
      return { kind: "pinch", scale: Math.exp(-deltaY / CameraConstants.webPinchPixelsPerE) };
    }
    switch (event.deltaMode) {
      case DeltaMode.pixel:
        return { kind: "wheel", notches: -deltaY / CameraConstants.webPixelsPerNotch };
      case DeltaMode.line:
        return { kind: "wheel", notches: -deltaY / CameraConstants.webLinesPerNotch };
      case DeltaMode.page:
        return { kind: "wheel", notches: -deltaY };
      default:
        return null;
    }
  },

  /** camera.md §6, Safari `gesturechange`: the scale since the previous event, where `scale`
   * is cumulative since `gesturestart` (the previous being 1 there). */
  gestureScale(scale: number, previousScale: number): number | null {
    if (!Number.isFinite(scale) || !Number.isFinite(previousScale) || scale <= 0 || previousScale <= 0) return null;
    return scale / previousScale;
  },
});

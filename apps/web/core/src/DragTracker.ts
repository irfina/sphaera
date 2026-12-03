import { AngularVelocity, Camera } from "./Camera.ts";
import { CameraConstants } from "./CameraConstants.ts";
import type { Viewpoint, ViewSize } from "./Viewpoint.ts";

interface Sample {
  readonly time: number;
  readonly yaw: number;
  readonly pitch: number;
}

/** Records a drag's recent angle changes and turns them into a release velocity (camera.md §5).
 * Times are in seconds, from any clock the adapter keeps consistent (e.g. `event.timeStamp / 1000`). */
export class DragTracker {
  #samples: Sample[] = [];

  /** Records the angle change one pointer sample produced, measured before clamping. */
  record(dx: number, dy: number, time: number, view: Viewpoint, viewSize: ViewSize): void {
    if (!Number.isFinite(dx) || !Number.isFinite(dy) || !Number.isFinite(time)) return;
    const delta = Camera.dragDelta(view, dx, dy, viewSize);
    this.#samples.push({ time, yaw: delta.yaw, pitch: delta.pitch });
    // Release is never earlier than the newest sample, so anything older than the window
    // before it can never count again.
    const oldest = time - CameraConstants.velocityWindow;
    this.#samples = this.#samples.filter((s) => s.time >= oldest);
  }

  /** The inertia velocity at release, or null when the drag ends without inertia. */
  releaseVelocity(releaseTime: number): AngularVelocity | null {
    const last = this.#samples.at(-1);
    if (!last || releaseTime - last.time > CameraConstants.stillTime) return null;
    const start = releaseTime - CameraConstants.velocityWindow;
    const window = this.#samples.filter((s) => s.time >= start && s.time <= releaseTime);
    const first = window[0];
    const newest = window.at(-1);
    if (window.length < 2 || !first || !newest) return null;
    const duration = newest.time - first.time;
    if (!(duration > 0)) return null;

    let yaw = window.reduce((sum, s) => sum + s.yaw, 0) / duration;
    let pitch = window.reduce((sum, s) => sum + s.pitch, 0) / duration;
    const speed = Math.hypot(yaw, pitch);
    if (speed < CameraConstants.inertiaMinStartSpeed) return null;
    if (speed > CameraConstants.inertiaMaxStartSpeed) {
      const scale = CameraConstants.inertiaMaxStartSpeed / speed;
      yaw *= scale;
      pitch *= scale;
    }
    return AngularVelocity.create(yaw, pitch);
  }
}

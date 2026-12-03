import { CameraConstants } from "./CameraConstants.ts";
import type { KeyDirection, KeyZoom } from "./Keyboard.ts";
import type { Panorama } from "./Photo.ts";
import { Angle, Viewpoint, type ViewSize } from "./Viewpoint.ts";

/** An angular velocity in degrees per second. */
export interface AngularVelocity {
  readonly yaw: number;
  readonly pitch: number;
}

export const AngularVelocity = Object.freeze({
  zero: Object.freeze({ yaw: 0, pitch: 0 }) as AngularVelocity,
  create(yaw: number, pitch: number): AngularVelocity {
    return Object.freeze({ yaw, pitch });
  },
  speed(v: AngularVelocity): number {
    return Math.hypot(v.yaw, v.pitch);
  },
  isZero(v: AngularVelocity): boolean {
    return v.yaw === 0 && v.pitch === 0;
  },
});

/** Inertia after a drag (camera.md §5). Inactive once the velocity is zero. */
export interface Inertia {
  readonly velocity: AngularVelocity;
  /** Seconds since the inertia started. */
  readonly elapsed: number;
}

export const Inertia = Object.freeze({
  none: Object.freeze({ velocity: AngularVelocity.zero, elapsed: 0 }) as Inertia,
  create(velocity: AngularVelocity, elapsed = 0): Inertia {
    return Object.freeze({ velocity, elapsed });
  },
  isActive(inertia: Inertia): boolean {
    return !AngularVelocity.isZero(inertia.velocity);
  },
});

/** Pure camera functions from camera.md. Time is always passed in; nothing reads a clock.
 * The camera.md §10 coverage constraint for partial panoramas is phase-04 (US-07). */
export const Camera = Object.freeze({
  /** projection.md §4: the vertical FOV for a horizontal `fov` and a view size. */
  verticalFOV(fov: number, viewSize: ViewSize): number {
    const half = (Math.tan(Angle.radians(fov) / 2) * viewSize.height) / viewSize.width;
    return Angle.degrees(2 * Math.atan(half));
  },

  /** The angle change a pointer delta produces, before clamping or normalising (camera.md §4).
   * x is to the right and y is down. */
  dragDelta(view: Viewpoint, dx: number, dy: number, viewSize: ViewSize): { yaw: number; pitch: number } {
    return {
      yaw: -(dx / viewSize.width) * view.fov,
      pitch: (dy / viewSize.height) * Camera.verticalFOV(view.fov, viewSize),
    };
  },

  /** camera.md §4. */
  drag(view: Viewpoint, dx: number, dy: number, viewSize: ViewSize): Viewpoint {
    if (!Number.isFinite(dx) || !Number.isFinite(dy)) return view;
    const delta = Camera.dragDelta(view, dx, dy, viewSize);
    return Viewpoint.clamped(view.yaw + delta.yaw, view.pitch + delta.pitch, view.fov);
  },

  /** camera.md §6, wheel and scroll. `notches` is positive for zooming in. */
  zoomNotches(view: Viewpoint, notches: number): Viewpoint {
    if (!Number.isFinite(notches)) return view;
    const fov = view.fov * Math.pow(2, -notches / CameraConstants.wheelNotchesPerHalving);
    return Viewpoint.clamped(view.yaw, view.pitch, fov);
  },

  /** camera.md §6, pinch. `scale` > 1 means the fingers moved apart, which zooms in. */
  zoomPinch(view: Viewpoint, scale: number): Viewpoint {
    if (!Number.isFinite(scale) || scale <= 0) return view;
    return Viewpoint.clamped(view.yaw, view.pitch, view.fov / scale);
  },

  /** camera.md §5 "Step": exact integration, so results don't depend on frame rate. */
  inertiaStep(view: Viewpoint, inertia: Inertia, dt: number): { view: Viewpoint; inertia: Inertia } {
    if (!Inertia.isActive(inertia) || !Number.isFinite(dt) || dt <= 0) return { view, inertia };
    const tau = CameraConstants.inertiaTau;
    const k = Math.exp(-dt / tau);
    const travel = tau * (1 - k);
    const v = inertia.velocity;

    const rawPitch = view.pitch + v.pitch * travel;
    const next = Viewpoint.clamped(view.yaw + v.yaw * travel, rawPitch, view.fov);
    // Hitting a pole stops the pitch axis, so it doesn't push against the limit for the rest.
    const hitPitchLimit = next.pitch !== rawPitch;

    const velocity = AngularVelocity.create(v.yaw * k, hitPitchLimit ? 0 : v.pitch * k);
    const elapsed = inertia.elapsed + dt;
    const stopped =
      AngularVelocity.speed(velocity) < CameraConstants.inertiaStopSpeed ||
      elapsed >= CameraConstants.inertiaMaxDuration;
    return { view: next, inertia: Inertia.create(stopped ? AngularVelocity.zero : velocity, elapsed) };
  },

  /** camera.md §7: one time step while arrow keys are held. Yaw wraps; pitch is clamped. */
  keyTurn(view: Viewpoint, direction: KeyDirection, dt: number): Viewpoint {
    if (direction.isNone || !Number.isFinite(dt) || dt <= 0) return view;
    const step = CameraConstants.keyTurnRate * dt;
    return Viewpoint.clamped(view.yaw + direction.x * step, view.pitch + direction.y * step, view.fov);
  },

  /** camera.md §7: one "+" or "−" key step; fov is clamped. */
  keyZoom(view: Viewpoint, zoom: KeyZoom): Viewpoint {
    const step = zoom === "zoomIn" ? -CameraConstants.keyZoomStep : CameraConstants.keyZoomStep;
    return Viewpoint.clamped(view.yaw, view.pitch, view.fov + step);
  },

  /** camera.md §3: the default view for a panorama, used on open and on reset (§8).
   * Callers also cancel inertia. */
  defaultView(panorama: Panorama): Viewpoint {
    return Viewpoint.default(panorama.photo.info.gpano);
  },
});

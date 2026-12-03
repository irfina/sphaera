import { CameraConstants } from "./CameraConstants.ts";
import type { GPano } from "./Photo.ts";

/** Why `Viewpoint.create` refused its values. */
export type ViewpointInvalid =
  | { readonly kind: "notFinite" }
  | { readonly kind: "pitchOutOfRange"; readonly pitch: number }
  | { readonly kind: "fovOutOfRange"; readonly fov: number };

export class ViewpointError extends Error {
  readonly reason: ViewpointInvalid;
  constructor(reason: ViewpointInvalid) {
    super(`Invalid viewpoint: ${reason.kind}`);
    this.name = "ViewpointError";
    this.reason = reason;
  }
}

/** Where the camera looks: camera.md §1. Angles in degrees; `fov` is horizontal.
 *
 * Built only through `create`, which validates, or `clamped`, which brings values into range,
 * so an invalid viewpoint cannot exist (ARCHITECTURE.md §4). Yaw is normalised rather than
 * rejected, because every yaw names a valid direction. */
export class Viewpoint {
  readonly yaw: number;
  readonly pitch: number;
  readonly fov: number;

  private constructor(yaw: number, pitch: number, fov: number) {
    this.yaw = Angle.normalise(yaw);
    this.pitch = pitch;
    this.fov = fov;
    Object.freeze(this);
  }

  /** Throws `ViewpointError` for a non-finite value, or a pitch or fov outside its range. */
  static create(yaw: number, pitch: number, fov: number): Viewpoint {
    if (!Number.isFinite(yaw) || !Number.isFinite(pitch) || !Number.isFinite(fov)) {
      throw new ViewpointError({ kind: "notFinite" });
    }
    if (pitch < CameraConstants.pitchMin || pitch > CameraConstants.pitchMax) {
      throw new ViewpointError({ kind: "pitchOutOfRange", pitch });
    }
    if (fov < CameraConstants.fovMin || fov > CameraConstants.fovMax) {
      throw new ViewpointError({ kind: "fovOutOfRange", fov });
    }
    return new Viewpoint(yaw, pitch, fov);
  }

  /** Clamps pitch and fov into range, for Camera. Throws only for a non-finite value, which
   * Camera never passes. (Swift's `init(clamping:)`, which is internal there.) */
  static clamped(yaw: number, pitch: number, fov: number): Viewpoint {
    if (!Number.isFinite(yaw) || !Number.isFinite(pitch) || !Number.isFinite(fov)) {
      throw new ViewpointError({ kind: "notFinite" });
    }
    return new Viewpoint(
      yaw,
      Angle.clamp(pitch, CameraConstants.pitchMin, CameraConstants.pitchMax),
      Angle.clamp(fov, CameraConstants.fovMin, CameraConstants.fovMax),
    );
  }

  /** The default view of camera.md §3 for a full panorama. */
  static default(gpano: GPano | null): Viewpoint {
    const initial = gpano?.initialViewHeadingDegrees ?? null;
    const yaw = initial === null ? 0 : initial - (gpano?.poseHeadingDegrees ?? 0);
    return Viewpoint.clamped(yaw, 0, CameraConstants.fovDefault);
  }

  equals(other: Viewpoint): boolean {
    return this.yaw === other.yaw && this.pitch === other.pitch && this.fov === other.fov;
  }
}

/** The size of the view in CSS pixels (camera.md §4). Both sides are finite and greater than zero. */
export class ViewSize {
  readonly width: number;
  readonly height: number;

  private constructor(width: number, height: number) {
    this.width = width;
    this.height = height;
    Object.freeze(this);
  }

  /** Null for an empty or non-finite size, such as a hidden canvas. */
  static create(width: number, height: number): ViewSize | null {
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) return null;
    return new ViewSize(width, height);
  }

  equals(other: ViewSize): boolean {
    return this.width === other.width && this.height === other.height;
  }
}

export const Angle = Object.freeze({
  /** Maps any finite angle into [0, 360). Never returns 360 or −0. */
  normalise(degrees: number): number {
    let r = degrees % 360;
    if (r < 0) r += 360;
    // A tiny negative remainder plus 360 can round to exactly 360.
    if (r >= 360) r -= 360;
    return r === 0 ? 0 : r;
  },
  clamp(value: number, low: number, high: number): number {
    return Math.min(Math.max(value, low), high);
  },
  radians(degrees: number): number {
    return (degrees * Math.PI) / 180;
  },
  degrees(radians: number): number {
    return (radians * 180) / Math.PI;
  },
});

// Reads shared/fixtures/core-cases/camera.json in place, so every core shares one copy.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import assert from "node:assert/strict";
import { Viewpoint, ViewSize } from "../src/index.ts";

export interface ViewValue { yaw: number; pitch: number; fov: number }
export interface SizeValue { width: number; height: number }
export interface VelocityValue { yaw: number; pitch: number }
export interface InertiaValue { velocity: VelocityValue; elapsed: number; active?: boolean }
export interface GPanoValue { poseHeadingDegrees?: number; initialViewHeadingDegrees?: number }
interface Named { name: string }

export interface CameraFixture {
  tolerance: { degrees: number; degreesPerSecond: number; seconds: number };
  constants: Record<string, number>;
  drag: (Named & { before: ViewValue; dx: number; dy: number; viewSize: SizeValue; after: ViewValue })[];
  wheel: (Named & { before: ViewValue; z: number; after: ViewValue })[];
  pinch: (Named & { before: ViewValue; scale: number; after: ViewValue })[];
  inertiaStep: (Named & {
    before: ViewValue; inertia: InertiaValue; dt: number; after: ViewValue; inertiaAfter: InertiaValue;
  })[];
  release: (Named & {
    view: ViewValue; viewSize: SizeValue; samples: { t: number; dx: number; dy: number }[];
    releaseTime: number; velocity: VelocityValue | null;
  })[];
  defaultView: (Named & { gpano: GPanoValue | null; after: ViewValue })[];
  keyTurn: (Named & { before: ViewValue; direction: { x: number; y: number }; dt: number; after: ViewValue })[];
  keyZoom: (Named & { before: ViewValue; key: string; after: ViewValue })[];
  /** camera.md §10 on partial panoramas: needs CropArea, ported in phase-04 (US-07). */
  coverage: unknown[];
}

const path = resolve(import.meta.dirname, "../../../../shared/fixtures/core-cases/camera.json");
export const fixture = JSON.parse(readFileSync(path, "utf8")) as CameraFixture;

export const view = (v: ViewValue): Viewpoint => Viewpoint.create(v.yaw, v.pitch, v.fov);

export const size = (s: SizeValue): ViewSize => {
  const result = ViewSize.create(s.width, s.height);
  assert.ok(result, `bad view size ${s.width}×${s.height}`);
  return result;
};

/** Yaw is compared on the circle, so 359.99999 matches 0. */
export function assertViewpoint(actual: Viewpoint, expected: ViewValue): void {
  const tol = fixture.tolerance.degrees;
  const yawDiff = Math.abs(actual.yaw - expected.yaw) % 360;
  assert.ok(Math.min(yawDiff, 360 - yawDiff) <= tol, `yaw ${actual.yaw} ≠ ${expected.yaw}`);
  assert.ok(Math.abs(actual.pitch - expected.pitch) <= tol, `pitch ${actual.pitch} ≠ ${expected.pitch}`);
  assert.ok(Math.abs(actual.fov - expected.fov) <= tol, `fov ${actual.fov} ≠ ${expected.fov}`);
}

export function assertClose(actual: number, expected: number, tol: number, what: string): void {
  assert.ok(Math.abs(actual - expected) <= tol, `${what} ${actual} ≠ ${expected}`);
}

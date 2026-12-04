// US-04 in the core: held arrow keys driven by `tick`, "+"/"−" steps and `resized`, mirroring
// the Viewer part of KeyboardTests.swift. The key mapping itself is in values.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { CameraConstants, Inertia, Photo, PhotoInfo, Result, Viewer, ViewSize, type PhotoFile } from "../src/index.ts";

const size = ViewSize.create(1600, 900)!;
const file: PhotoFile = { name: "a.jpg" };

function showing(): Viewer {
  const viewer = new Viewer();
  const photo = Photo.create(file, PhotoInfo.create(file.name, 2048, 1024, null));
  viewer.finishLoading(viewer.open(file), Result.success(photo));
  return viewer;
}

/** Drags left fast enough to leave inertia running. */
function fling(viewer: Viewer): void {
  viewer.apply({ kind: "dragBegan", time: 0 });
  viewer.apply({ kind: "dragMoved", dx: -100, dy: 0, time: 0.0, viewSize: size });
  viewer.apply({ kind: "dragMoved", dx: -100, dy: 0, time: 0.02, viewSize: size });
  viewer.apply({ kind: "dragEnded", time: 0.03 });
}

const near = (actual: number, expected: number): void =>
  assert.ok(Math.abs(actual - expected) < 1e-9, `${actual} ≠ ${expected}`);

test("Arrow keys turn the view: holding Right turns at the key rate, whatever the frame rate", () => {
  const viewer = showing();
  viewer.apply({ kind: "arrowKeyDown", key: "right" });
  assert.equal(viewer.isAnimating, true);
  assert.equal(viewer.isKeyTurning, true);
  for (let i = 0; i < 30; i++) viewer.apply({ kind: "tick", dt: 1 / 60 });
  near(viewer.view!.yaw, 45);

  const fast = showing();
  fast.apply({ kind: "arrowKeyDown", key: "right" });
  for (let i = 0; i < 60; i++) fast.apply({ kind: "tick", dt: 1 / 120 });
  near(fast.view!.yaw, 45);
});

test("key repeat does not speed up turning", () => {
  const viewer = showing();
  for (let i = 0; i < 10; i++) viewer.apply({ kind: "arrowKeyDown", key: "up" });
  viewer.apply({ kind: "tick", dt: 0.1 });
  near(viewer.view!.pitch, 9);
});

test("releasing stops at once", () => {
  const viewer = showing();
  viewer.apply({ kind: "arrowKeyDown", key: "left" });
  viewer.apply({ kind: "tick", dt: 0.1 });
  viewer.apply({ kind: "arrowKeyUp", key: "left" });
  assert.equal(viewer.isAnimating, false);
  const stopped = viewer.view!;
  viewer.apply({ kind: "tick", dt: 0.1 });
  assert.ok(viewer.view!.equals(stopped));
  near(stopped.yaw, 351);
});

test("releasing one of two opposite keys keeps turning the other way", () => {
  const viewer = showing();
  viewer.apply({ kind: "arrowKeyDown", key: "left" });
  viewer.apply({ kind: "arrowKeyDown", key: "right" });
  viewer.apply({ kind: "tick", dt: 0.5 });
  assert.equal(viewer.view!.yaw, 0);
  viewer.apply({ kind: "arrowKeyUp", key: "left" });
  viewer.apply({ kind: "tick", dt: 0.5 });
  near(viewer.view!.yaw, 45);
});

test("pitch stops at the limit", () => {
  const viewer = showing();
  viewer.apply({ kind: "arrowKeyDown", key: "down" });
  viewer.apply({ kind: "tick", dt: 2 });
  assert.equal(viewer.view!.pitch, -90);
});

test("an arrow key cancels drag inertia", () => {
  const viewer = showing();
  fling(viewer);
  assert.equal(Inertia.isActive(viewer.inertia), true);
  viewer.apply({ kind: "arrowKeyDown", key: "up" });
  assert.equal(viewer.isAnimating, true); // still turning, now by key
  viewer.apply({ kind: "arrowKeyUp", key: "up" });
  assert.equal(viewer.isAnimating, false);
});

test("Keys zoom the view: one step per key-down, clamped", () => {
  const viewer = showing();
  viewer.apply({ kind: "keyZoom", zoom: "zoomIn" });
  assert.equal(viewer.view!.fov, 65);
  viewer.apply({ kind: "keyZoom", zoom: "zoomOut" });
  viewer.apply({ kind: "keyZoom", zoom: "zoomOut" });
  assert.equal(viewer.view!.fov, 85);
  for (let i = 0; i < 10; i++) viewer.apply({ kind: "keyZoom", zoom: "zoomIn" });
  assert.equal(viewer.view!.fov, CameraConstants.fovMin);
});

test("a zoom key does not cancel inertia", () => {
  const viewer = showing();
  fling(viewer);
  viewer.apply({ kind: "keyZoom", zoom: "zoomIn" });
  assert.equal(viewer.isAnimating, true);
});

test("keys released while empty are not stuck", () => {
  const viewer = new Viewer();
  viewer.apply({ kind: "arrowKeyDown", key: "right" });
  viewer.apply({ kind: "arrowKeyUp", key: "right" });
  assert.equal(viewer.heldArrowKeys.size, 0);
  viewer.apply({ kind: "keyZoom", zoom: "zoomIn" });
  assert.equal(viewer.view, null);
  assert.equal(viewer.isAnimating, false);
});

test("a key held across an open keeps turning the new photo", () => {
  const viewer = showing();
  viewer.apply({ kind: "arrowKeyDown", key: "right" });
  const request = viewer.open(file);
  viewer.finishLoading(request, Result.success(Photo.create(file, PhotoInfo.create(file.name, 2048, 1024, null))));
  assert.equal(viewer.isKeyTurning, true);
  viewer.apply({ kind: "tick", dt: 0.5 });
  near(viewer.view!.yaw, 45);
});

test("resized records the size even with nothing shown, and leaves a full panorama's view alone", () => {
  const empty = new Viewer();
  empty.apply({ kind: "resized", viewSize: size });
  assert.equal(empty.viewSize, size);

  const viewer = showing();
  const before = viewer.view!;
  const tall = ViewSize.create(900, 1600)!;
  viewer.apply({ kind: "resized", viewSize: tall });
  assert.equal(viewer.viewSize, tall);
  assert.ok(viewer.view!.equals(before));
});

// The Viewer state machine, mirroring ViewerTests.swift (the phase-01 part: no folders,
// previews, flat photos or keys yet).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  CameraConstants,
  GPano,
  Photo,
  PhotoInfo,
  Result,
  Viewer,
  Viewpoint,
  ViewSize,
  type PhotoFile,
  type ViewerState,
} from "../src/index.ts";

const size = ViewSize.create(1600, 900)!;
const fileA: PhotoFile = { name: "a.jpg" };
const fileB: PhotoFile = { name: "b.jpg" };

const photo = (file: PhotoFile, gpano: GPano | null = null): Photo =>
  Photo.create(file, PhotoInfo.create(file.name, 2048, 1024, gpano));

function showing(file: PhotoFile, gpano: GPano | null = null): Viewer {
  const viewer = new Viewer();
  viewer.finishLoading(viewer.open(file), Result.success(photo(file, gpano)));
  return viewer;
}

/** Drags left fast enough to leave inertia running. */
function fling(viewer: Viewer): void {
  viewer.apply({ kind: "dragBegan", time: 0 });
  viewer.apply({ kind: "dragMoved", dx: -100, dy: 0, time: 0.0, viewSize: size });
  viewer.apply({ kind: "dragMoved", dx: -100, dy: 0, time: 0.02, viewSize: size });
  viewer.apply({ kind: "dragEnded", time: 0.03 });
}

/** Reads the state through a call, so an earlier assertion on `viewer.state` doesn't narrow it. */
const stateOf = (viewer: Viewer): ViewerState => viewer.state;

const sameView = (a: Viewpoint | null, b: Viewpoint): boolean => a !== null && a.equals(b);

test("starts empty", () => {
  const viewer = new Viewer();
  assert.deepEqual(viewer.state, { kind: "empty" });
  assert.equal(viewer.view, null);
});

test("opening goes through loading to showing at the default view", () => {
  const viewer = new Viewer();
  const request = viewer.open(fileA);
  assert.deepEqual(viewer.state, { kind: "loading", file: fileA });
  const gpano = GPano.create({ poseHeadingDegrees: 30, initialViewHeadingDegrees: 120 });
  assert.equal(viewer.finishLoading(request, Result.success(photo(fileA, gpano))), true);
  const state = stateOf(viewer);
  assert.ok(state.kind === "showing", state.kind);
  assert.equal(state.content.panorama.photo.file, fileA);
  assert.deepEqual(viewer.panorama?.projection, { kind: "full" });
  assert.ok(sameView(viewer.view, Viewpoint.create(90, 0, 75)));
});

test("a failed load from empty stays empty", () => {
  const viewer = new Viewer();
  viewer.finishLoading(viewer.open(fileA), Result.failure({ kind: "damaged" }));
  assert.deepEqual(viewer.state, { kind: "empty" });
  assert.deepEqual(viewer.lastLoadError, { kind: "damaged" });
});

test("a failed load keeps the previous panorama and view", () => {
  const viewer = showing(fileA);
  viewer.apply({ kind: "wheel", notches: 2 });
  const before = viewer.view!;
  const shown = viewer.panorama;
  const request = viewer.open(fileB);
  // The previous photo stays usable while the next one loads.
  viewer.apply({ kind: "wheel", notches: 1 });
  const zoomed = viewer.view!;
  assert.ok(zoomed.fov < before.fov);
  viewer.finishLoading(request, Result.failure({ kind: "tooLarge", width: 32768, height: 16384 }));
  assert.equal(viewer.state.kind, "showing");
  assert.equal(viewer.panorama, shown);
  assert.ok(sameView(viewer.view, zoomed));
  assert.deepEqual(viewer.lastLoadError, { kind: "tooLarge", width: 32768, height: 16384 });
});

test("the next open clears the last load error", () => {
  const viewer = new Viewer();
  viewer.finishLoading(viewer.open(fileA), Result.failure({ kind: "unsupportedFormat" }));
  viewer.open(fileB);
  assert.equal(viewer.lastLoadError, null);
});

test("a stale load result is ignored", () => {
  const viewer = new Viewer();
  const first = viewer.open(fileA);
  const second = viewer.open(fileB);
  assert.equal(viewer.finishLoading(first, Result.success(photo(fileA))), false);
  assert.deepEqual(viewer.state, { kind: "loading", file: fileB });
  assert.equal(viewer.finishLoading(second, Result.success(photo(fileB))), true);
  assert.equal(viewer.photo?.file, fileB);
  // A result for an already finished request is stale too.
  assert.equal(viewer.finishLoading(second, Result.failure({ kind: "damaged" })), false);
  assert.equal(viewer.lastLoadError, null);
});

test("intents do nothing without a panorama", () => {
  const viewer = new Viewer();
  viewer.apply({ kind: "wheel", notches: 1 });
  viewer.apply({ kind: "reset" });
  viewer.apply({ kind: "tick", dt: 0.1 });
  assert.equal(viewer.view, null);
  assert.equal(viewer.isAnimating, false);
});

test("US-05: reset returns to the default view and stops inertia", () => {
  const viewer = showing(fileA, GPano.create({ initialViewHeadingDegrees: 45 }));
  viewer.apply({ kind: "dragBegan", time: 0 });
  for (let i = 0; i < 4; i++) viewer.apply({ kind: "dragMoved", dx: -40, dy: 20, time: i * 0.02, viewSize: size });
  viewer.apply({ kind: "dragEnded", time: 0.07 });
  viewer.apply({ kind: "pinch", scale: 1.5 });
  assert.ok(viewer.isAnimating);
  assert.ok(!sameView(viewer.view, Viewpoint.create(45, 0, 75)));

  viewer.apply({ kind: "reset" });
  assert.ok(sameView(viewer.view, Viewpoint.create(45, 0, 75)));
  assert.equal(viewer.isAnimating, false);
});

test("US-02: a fast fling keeps turning, then settles within a second", () => {
  const viewer = showing(fileA);
  viewer.apply({ kind: "dragBegan", time: 0 });
  for (let i = 0; i < 5; i++) viewer.apply({ kind: "dragMoved", dx: -400, dy: 0, time: i * 0.01, viewSize: size });
  viewer.apply({ kind: "dragEnded", time: 0.045 });
  assert.ok(viewer.isAnimating);

  let frames = 0;
  while (viewer.isAnimating && frames < 1000) {
    const before = viewer.view!;
    viewer.apply({ kind: "tick", dt: 1 / 60 });
    assert.ok(!sameView(viewer.view, before), `frame ${frames} did not move`);
    frames++;
  }
  assert.ok(frames / 60 <= CameraConstants.inertiaMaxDuration + 1e-9, `${frames} frames`);
});

test("US-02: release without moving stops at once", () => {
  const viewer = showing(fileA);
  viewer.apply({ kind: "dragBegan", time: 0 });
  viewer.apply({ kind: "dragMoved", dx: -100, dy: 0, time: 0.01, viewSize: size });
  viewer.apply({ kind: "dragEnded", time: 0.5 });
  assert.equal(viewer.isAnimating, false);
});

test("a new drag cancels inertia but zoom does not", () => {
  const viewer = showing(fileA);
  fling(viewer);
  assert.ok(viewer.isAnimating);
  viewer.apply({ kind: "wheel", notches: 1 });
  assert.ok(viewer.isAnimating);
  viewer.apply({ kind: "dragBegan", time: 0.1 });
  assert.equal(viewer.isAnimating, false);
});

test("opening another photo cancels inertia", () => {
  const viewer = showing(fileA);
  fling(viewer);
  assert.ok(viewer.isAnimating);
  viewer.open(fileB);
  assert.equal(viewer.isAnimating, false);
});

test("a successful open replaces the photo and resets the view", () => {
  const viewer = showing(fileA);
  viewer.apply({ kind: "wheel", notches: 3 });
  viewer.finishLoading(viewer.open(fileB), Result.success(photo(fileB)));
  assert.equal(viewer.photo?.file, fileB);
  assert.ok(sameView(viewer.view, Viewpoint.create(0, 0, 75)));
});

// Value-object validation and key mapping, mirroring ViewpointTests.swift and KeyboardTests.swift.
import { test } from "node:test";
import assert from "node:assert/strict";
import { KeyDirection, KeyZoom, PhotoInfo, Viewpoint, ViewSize, type ArrowKey } from "../src/index.ts";

test("Viewpoint rejects fov outside the limits", () => {
  assert.throws(() => Viewpoint.create(0, 0, 29.9), { reason: { kind: "fovOutOfRange", fov: 29.9 } });
  assert.throws(() => Viewpoint.create(0, 0, 110.1), { reason: { kind: "fovOutOfRange", fov: 110.1 } });
});

test("Viewpoint rejects pitch past the poles", () => {
  assert.throws(() => Viewpoint.create(0, 90.5, 75), { reason: { kind: "pitchOutOfRange", pitch: 90.5 } });
  assert.throws(() => Viewpoint.create(0, -91, 75), { reason: { kind: "pitchOutOfRange", pitch: -91 } });
});

test("Viewpoint rejects non-finite values", () => {
  assert.throws(() => Viewpoint.create(Number.NaN, 0, 75), { reason: { kind: "notFinite" } });
  assert.throws(() => Viewpoint.create(0, Number.POSITIVE_INFINITY, 75), { reason: { kind: "notFinite" } });
  assert.throws(() => Viewpoint.clamped(0, 0, Number.NaN), { reason: { kind: "notFinite" } });
});

test("Viewpoint accepts the limits themselves", () => {
  Viewpoint.create(0, 90, 30);
  Viewpoint.create(0, -90, 110);
});

test("Viewpoint normalises yaw into [0, 360) without −0", () => {
  for (const [input, expected] of [[360, 0], [-10, 350], [725, 5], [-0, 0], [-1e-15, 0], [-360, 0]] as const) {
    const yaw = Viewpoint.create(input, 0, 75).yaw;
    assert.ok(yaw >= 0 && yaw < 360, `${input} → ${yaw}`);
    assert.ok(Math.abs(yaw - expected) < 1e-9, `${input} → ${yaw}`);
    assert.ok(!Object.is(yaw, -0), `${input} → −0`);
  }
});

test("Viewpoint is immutable", () => {
  const v = Viewpoint.create(10, 0, 75);
  assert.throws(() => {
    (v as { yaw: number }).yaw = 20;
  });
});

test("ViewSize rejects empty sizes", () => {
  assert.equal(ViewSize.create(0, 100), null);
  assert.equal(ViewSize.create(100, -1), null);
  assert.equal(ViewSize.create(Number.NaN, 100), null);
  assert.ok(ViewSize.create(1600, 900));
});

test("PhotoInfo rejects an empty or fractional pixel size", () => {
  assert.throws(() => PhotoInfo.create("a.jpg", 0, 1024), { reason: "emptyPixelSize" });
  assert.throws(() => PhotoInfo.create("a.jpg", 2048.5, 1024), { reason: "emptyPixelSize" });
});

test("zoom characters map to key zooms", () => {
  for (const [character, zoom] of [["+", "zoomIn"], ["=", "zoomIn"], ["-", "zoomOut"], ["−", "zoomOut"]] as const) {
    assert.equal(KeyZoom.fromCharacter(character), zoom);
  }
  for (const character of ["0", "a", "_", "", "++", " "]) {
    assert.equal(KeyZoom.fromCharacter(character), null, JSON.stringify(character));
  }
});

test("held arrow keys make a direction", () => {
  const held = (...keys: ArrowKey[]) => KeyDirection.fromHeld(new Set(keys));
  assert.ok(held().equals(KeyDirection.none));
  assert.ok(held("right").equals(KeyDirection.create(1, 0)));
  assert.ok(held("left", "down").equals(KeyDirection.create(-1, -1)));
  assert.ok(held("left", "right", "up").equals(KeyDirection.create(0, 1)));
  assert.ok(held("left", "right", "up", "down").isNone);
  assert.ok(KeyDirection.create(5, -3).equals(KeyDirection.create(1, -1)));
});

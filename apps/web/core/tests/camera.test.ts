// Every case in shared/fixtures/core-cases/camera.json except `coverage` (ARCHITECTURE.md §2
// parity). `coverage` needs CropArea, which is US-07 (phase-04).
import { describe, test } from "node:test";
import assert from "node:assert/strict";
import {
  AngularVelocity,
  Camera,
  CameraConstants,
  DragTracker,
  GPano,
  Inertia,
  KeyDirection,
  KeyZoom,
  Panorama,
  Photo,
  PhotoInfo,
  Projection,
  Viewpoint,
} from "../src/index.ts";
import { assertClose, assertViewpoint, fixture, size, view } from "./cameraFixture.ts";

const velTol = fixture.tolerance.degreesPerSecond;

test("the fixture has every case group", () => {
  for (const group of ["drag", "wheel", "pinch", "inertiaStep", "release", "defaultView", "keyTurn", "keyZoom"] as const) {
    assert.ok(fixture[group].length > 0, `${group} is empty`);
  }
});

test("constants match the spec table", () => {
  assert.deepEqual({ ...CameraConstants }, fixture.constants);
});

describe("drag", () => {
  for (const c of fixture.drag) {
    test(c.name, () => assertViewpoint(Camera.drag(view(c.before), c.dx, c.dy, size(c.viewSize)), c.after));
  }
});

describe("wheel", () => {
  for (const c of fixture.wheel) {
    test(c.name, () => assertViewpoint(Camera.zoomNotches(view(c.before), c.z), c.after));
  }
});

describe("pinch", () => {
  for (const c of fixture.pinch) {
    test(c.name, () => assertViewpoint(Camera.zoomPinch(view(c.before), c.scale), c.after));
  }
});

describe("inertiaStep", () => {
  for (const c of fixture.inertiaStep) {
    test(c.name, () => {
      const start = Inertia.create(AngularVelocity.create(c.inertia.velocity.yaw, c.inertia.velocity.pitch), c.inertia.elapsed);
      const step = Camera.inertiaStep(view(c.before), start, c.dt);
      assertViewpoint(step.view, c.after);
      assertClose(step.inertia.velocity.yaw, c.inertiaAfter.velocity.yaw, velTol, "velocity yaw");
      assertClose(step.inertia.velocity.pitch, c.inertiaAfter.velocity.pitch, velTol, "velocity pitch");
      assertClose(step.inertia.elapsed, c.inertiaAfter.elapsed, fixture.tolerance.seconds, "elapsed");
      if (c.inertiaAfter.active !== undefined) assert.equal(Inertia.isActive(step.inertia), c.inertiaAfter.active);
    });
  }
});

describe("release", () => {
  for (const c of fixture.release) {
    test(c.name, () => {
      const tracker = new DragTracker();
      for (const s of c.samples) tracker.record(s.dx, s.dy, s.t, view(c.view), size(c.viewSize));
      const velocity = tracker.releaseVelocity(c.releaseTime);
      if (c.velocity) {
        assert.ok(velocity, "expected inertia");
        assertClose(velocity.yaw, c.velocity.yaw, velTol, "velocity yaw");
        assertClose(velocity.pitch, c.velocity.pitch, velTol, "velocity pitch");
      } else {
        assert.equal(velocity, null);
      }
    });
  }
});

describe("defaultView", () => {
  for (const c of fixture.defaultView) {
    test(c.name, () => {
      const gpano = c.gpano ? GPano.create(c.gpano) : null;
      assertViewpoint(Viewpoint.default(gpano), c.after);
      // Reset (US-05) returns the same default view for a photo with this metadata.
      const photo = Photo.create({ name: "fixture.jpg" }, PhotoInfo.create("fixture.jpg", 2048, 1024, gpano));
      assertViewpoint(Camera.defaultView(Panorama.create(photo, Projection.full)), c.after);
    });
  }
});

describe("keyTurn", () => {
  for (const c of fixture.keyTurn) {
    test(c.name, () => {
      const direction = KeyDirection.create(c.direction.x, c.direction.y);
      assertViewpoint(Camera.keyTurn(view(c.before), direction, c.dt), c.after);
    });
  }
});

describe("keyZoom", () => {
  for (const c of fixture.keyZoom) {
    test(c.name, () => {
      const zoom = KeyZoom.fromCharacter(c.key);
      assert.ok(zoom, `unmapped key ${c.key}`);
      assertViewpoint(Camera.keyZoom(view(c.before), zoom), c.after);
    });
  }
});

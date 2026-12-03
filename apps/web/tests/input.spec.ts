// T7: canvas input in each engine (US-02, US-03, US-05). The DOM → core conversions of
// camera.md §4 and §6 run in the page; then real pointer drags, wheel events, pinches and the
// three ways to reset go through the page to the Viewer and the renderer.
import { test, expect, type Page } from "@playwright/test";
import { readFixtureBytes } from "./nodeFiles.ts";

/** Node's Buffer, for setFiles; there are no Node types (phase-03 D1). */
const toBuffer = (bytes: Uint8Array): never =>
  (globalThis as unknown as { Buffer: { from(bytes: Uint8Array): never } }).Buffer.from(bytes);

const heading = "gpano-heading-2048x1024.jpg"; // default view yaw 90
const grid = "grid-2048x1024.png"; // default view yaw 0

interface View {
  yaw: number;
  pitch: number;
  fov: number;
}

const view = (page: Page) =>
  page.evaluate(() => {
    const v = (window as any).sphaera.viewer.view;
    return v ? ({ yaw: v.yaw, pitch: v.pitch, fov: v.fov } as View) : null;
  });

const animation = (page: Page) =>
  page.evaluate(() => {
    const { viewer, page } = (window as any).sphaera;
    return { core: viewer.isAnimating as boolean, frames: page.isAnimationRunning as boolean };
  });

async function openPhoto(page: Page, name: string): Promise<void> {
  const chooser = page.waitForEvent("filechooser");
  await page.getByRole("button", { name: "Open…" }).click();
  await (await chooser).setFiles({
    name,
    mimeType: name.endsWith(".png") ? "image/png" : "image/jpeg",
    buffer: toBuffer(readFixtureBytes(`panoramas/${name}`)),
  });
  await expect(page).toHaveTitle(name);
}

const canvasBox = async (page: Page) => (await page.locator("#view").boundingBox())!;

/** A drag by (dx, dy) CSS pixels from the centre, held still before release so there is no
 * inertia (camera.md §5 STILL_TIME is 50 ms). */
async function stillDrag(page: Page, dx: number, dy: number, from?: { x: number; y: number }): Promise<void> {
  const box = await canvasBox(page);
  const start = from ?? { x: box.x + box.width / 2, y: box.y + box.height / 2 };
  await page.mouse.move(start.x, start.y);
  await page.mouse.down();
  await page.mouse.move(start.x + dx, start.y + dy, { steps: 8 });
  await page.waitForTimeout(150);
  await page.mouse.up();
}

/** Dispatches a synthetic event of `type` on the canvas and says whether it was cancelled. */
const dispatchOnCanvas = (page: Page, type: string, init: Record<string, unknown>) =>
  page.evaluate(
    ({ type, init }) => {
      const canvas = document.getElementById("view")!;
      const event =
        type === "wheel"
          ? new WheelEvent(type, { bubbles: true, cancelable: true, ...init })
          : Object.assign(new UIEvent(type, { bubbles: true, cancelable: true }), init);
      if (type !== "wheel") Object.defineProperty(event, "scale", { value: init["scale"] });
      canvas.dispatchEvent(event);
      return event.defaultPrevented;
    },
    { type, init },
  );

test.beforeEach(async ({ page }) => {
  await page.goto("/app/");
  await expect(page.locator("html")).toHaveAttribute("data-ready", "yes");
});

test.describe("conversions (camera.md §4, §6 web rows)", () => {
  /** Runs `InputMapping` from the built app module in the page. */
  const mapping = <T>(page: Page, body: string): Promise<T> =>
    page.evaluate(async (body) => {
      const { InputMapping, DeltaMode } = await import("/dist/app/UI/InputMapping.js" as string);
      const { CameraConstants } = await import("/dist/core/src/index.js" as string);
      return new Function("InputMapping", "DeltaMode", "CameraConstants", body)(InputMapping, DeltaMode, CameraConstants);
    }, body);

  test("wheel in pixel, line and page mode: z = −deltaY over the mode's notch size", async ({ page }) => {
    const r = await mapping<Record<string, unknown>>(
      page,
      `const w = (deltaY, deltaMode, ctrlKey = false) => InputMapping.wheelIntent({ deltaY, deltaMode, ctrlKey });
       return {
         pixelUp: w(-100, 0), pixelDown: w(250, 0), line: w(-3, 1), page: w(2, 2),
         ctrlLine: w(-3, 1, true), ctrlPage: w(1, 2, true),
         sideways: w(0, 0), unknownMode: w(-1, 7), modes: DeltaMode,
         table: [CameraConstants.webPixelsPerNotch, CameraConstants.webLinesPerNotch],
       };`,
    );
    expect(r["table"]).toEqual([100, 3]);
    expect(r["modes"]).toEqual({ pixel: 0, line: 1, page: 2 });
    expect(r["pixelUp"]).toEqual({ kind: "wheel", notches: 1 });
    expect(r["pixelDown"]).toEqual({ kind: "wheel", notches: -2.5 });
    expect(r["line"]).toEqual({ kind: "wheel", notches: 1 });
    expect(r["page"]).toEqual({ kind: "wheel", notches: -2 });
    // Ctrl + mouse wheel in Firefox comes in line or page mode: still a wheel.
    expect(r["ctrlLine"]).toEqual({ kind: "wheel", notches: 1 });
    expect(r["ctrlPage"]).toEqual({ kind: "wheel", notches: -1 });
    expect(r["sideways"]).toBeNull();
    expect(r["unknownMode"]).toBeNull();
  });

  test("pinch as ctrl-wheel: s = exp(−deltaY / WEB_PINCH_PIXELS_PER_E); Safari: scale ratio", async ({ page }) => {
    const r = await mapping<Record<string, any>>(
      page,
      `return {
         apart: InputMapping.wheelIntent({ deltaY: -100, deltaMode: 0, ctrlKey: true }),
         together: InputMapping.wheelIntent({ deltaY: 50, deltaMode: 0, ctrlKey: true }),
         gesture: InputMapping.gestureScale(1.5, 1.2),
         badGesture: InputMapping.gestureScale(0, 1),
         drag: InputMapping.dragDelta({ x: 10, y: 20 }, { x: 4, y: 35 }),
       };`,
    );
    expect(r["apart"].kind).toBe("pinch");
    expect(r["apart"].scale).toBeCloseTo(Math.E, 12);
    expect(r["together"].scale).toBeCloseTo(Math.exp(-0.5), 12);
    expect(r["gesture"]).toBeCloseTo(1.25, 12);
    expect(r["badGesture"]).toBeNull();
    // x right, y down, as clientX/clientY already are.
    expect(r["drag"]).toEqual({ dx: -6, dy: 15 });
  });
});

test("US-02 Dragging turns the view: right turns left, down turns up, by fov per view width", async ({ page }) => {
  await openPhoto(page, grid);
  const box = await canvasBox(page);
  await stillDrag(page, box.width / 4, 0);
  let v = (await view(page))!;
  expect(v.yaw).toBeCloseTo(360 - 75 / 4, 6);
  expect(v.pitch).toBe(0);
  expect(v.fov).toBe(75);

  await stillDrag(page, 0, box.height / 8);
  v = (await view(page))!;
  expect(v.pitch).toBeGreaterThan(5);
  expect(v.yaw).toBeCloseTo(360 - 75 / 4, 6);
  // A still release starts no inertia (camera.md §5): nothing ticks, nothing redraws.
  expect(await animation(page)).toEqual({ core: false, frames: false });
});

test("US-02 Yaw wraps around: dragging past 360° keeps turning without a stop", async ({ page }) => {
  await openPhoto(page, grid);
  const box = await canvasBox(page);
  // Five drags across most of the width turn the view more than once around.
  const step = box.width * 0.9;
  const left = { x: box.x + box.width * 0.05, y: box.y + box.height / 2 };
  const seen: number[] = [];
  for (let i = 0; i < 6; i++) {
    await stillDrag(page, step, 0, left);
    seen.push((await view(page))!.yaw);
  }
  const turn = 75 * 0.9;
  for (const [i, yaw] of seen.entries()) {
    const expected = (((-turn * (i + 1)) % 360) + 360) % 360;
    expect(yaw).toBeGreaterThanOrEqual(0);
    expect(yaw).toBeLessThan(360);
    expect(yaw).toBeCloseTo(expected, 4);
  }
});

test("US-02 Pitch stops at straight up and straight down", async ({ page }) => {
  await openPhoto(page, grid);
  const box = await canvasBox(page);
  const top = { x: box.x + box.width / 2, y: box.y + 40 };
  const bottom = { x: box.x + box.width / 2, y: box.y + box.height - 40 };
  for (let i = 0; i < 3; i++) await stillDrag(page, 0, box.height - 80, top);
  expect((await view(page))!.pitch).toBe(90);
  for (let i = 0; i < 6; i++) await stillDrag(page, 0, -(box.height - 80), bottom);
  expect((await view(page))!.pitch).toBe(-90);
});

test("US-02 Inertia after release: a flick keeps turning, slows and stops within a second", async ({ page }) => {
  await openPhoto(page, grid);
  const box = await canvasBox(page);
  const y = box.y + box.height / 2;
  await page.mouse.move(box.x + box.width * 0.2, y);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width * 0.6, y, { steps: 6 });
  await page.mouse.up();
  const atRelease = (await page.evaluate(() => (window as any).sphaera.viewer.view.yaw)) as number;
  // Ticking runs only while the core animates, then stops by itself.
  await expect.poll(() => animation(page)).toEqual({ core: true, frames: true });
  await expect.poll(() => animation(page), { timeout: 2000 }).toEqual({ core: false, frames: false });
  const after = (await view(page))!.yaw;
  // Dragging right turns left (lower yaw); inertia carries on the same way.
  const travelled = (((atRelease - after) % 360) + 360) % 360;
  expect(travelled).toBeGreaterThan(1);
  expect(travelled).toBeLessThan(180);

  // A new drag stops inertia at once.
  await page.mouse.move(box.x + box.width * 0.2, y);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width * 0.6, y, { steps: 6 });
  await page.mouse.up();
  await page.mouse.down();
  expect(await animation(page)).toEqual({ core: false, frames: false });
  await page.mouse.up();
});

test("US-03 Zoom with the scroll wheel: one 100 px notch multiplies fov by 2^(−1/6), and the page never scrolls", async ({ page }) => {
  await openPhoto(page, grid);
  expect(await dispatchOnCanvas(page, "wheel", { deltaY: -100, deltaMode: 0 })).toBe(true);
  let v = (await view(page))!;
  expect(v.fov).toBeCloseTo(75 * Math.pow(2, -1 / 6), 10);
  expect([v.yaw, v.pitch]).toEqual([0, 0]); // centred on the view direction
  expect(await dispatchOnCanvas(page, "wheel", { deltaY: 3, deltaMode: 1 })).toBe(true);
  expect((await view(page))!.fov).toBeCloseTo(75, 10);

  // A real wheel from the browser's own input path zooms in for "up" too.
  const box = await canvasBox(page);
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.wheel(0, -100);
  await expect.poll(async () => (await view(page))!.fov).toBeLessThan(75);
  expect(await page.evaluate(() => [window.scrollX, window.scrollY])).toEqual([0, 0]);
});

test("US-03 Zoom with a trackpad pinch: ctrl-wheel and Safari gesture events", async ({ page }) => {
  await openPhoto(page, grid);
  expect(await dispatchOnCanvas(page, "wheel", { deltaY: -20, deltaMode: 0, ctrlKey: true })).toBe(true);
  expect((await view(page))!.fov).toBeCloseTo(75 / Math.exp(0.2), 10);

  await page.evaluate(() => (window as any).sphaera.page.apply({ kind: "reset" }));
  expect(await dispatchOnCanvas(page, "gesturestart", { scale: 1 })).toBe(true);
  expect(await dispatchOnCanvas(page, "gesturechange", { scale: 1.25 })).toBe(true);
  expect((await view(page))!.fov).toBeCloseTo(60, 10);
  // scale is cumulative since gesturestart: 1.5 after 1.25 is a further 1.2.
  await dispatchOnCanvas(page, "gesturechange", { scale: 1.5 });
  expect((await view(page))!.fov).toBeCloseTo(50, 10);
  // A ctrl-wheel that arrives during the gesture would zoom twice: it is ignored.
  await dispatchOnCanvas(page, "wheel", { deltaY: -20, deltaMode: 0, ctrlKey: true });
  expect((await view(page))!.fov).toBeCloseTo(50, 10);
  await dispatchOnCanvas(page, "gestureend", { scale: 1.5 });
  await dispatchOnCanvas(page, "gesturechange", { scale: 3 });
  expect((await view(page))!.fov).toBeCloseTo(50, 10);
});

test("US-03 Zoom stays within limits: 30° in, 110° out", async ({ page }) => {
  await openPhoto(page, grid);
  for (let i = 0; i < 20; i++) await dispatchOnCanvas(page, "wheel", { deltaY: -100, deltaMode: 0 });
  expect((await view(page))!.fov).toBe(30);
  for (let i = 0; i < 30; i++) await dispatchOnCanvas(page, "wheel", { deltaY: 100, deltaMode: 0 });
  expect((await view(page))!.fov).toBe(110);
  await dispatchOnCanvas(page, "wheel", { deltaY: 2000, deltaMode: 0, ctrlKey: true });
  expect((await view(page))!.fov).toBe(110);
});

test("US-05 Reset to the default view: double-click, View › Reset View and 0, each cancelling inertia", async ({ page }) => {
  await openPhoto(page, heading);
  const box = await canvasBox(page);
  const centre = { x: box.x + box.width / 2, y: box.y + box.height / 2 };
  const turnAndZoom = async () => {
    await stillDrag(page, box.width / 5, box.height / 6);
    await dispatchOnCanvas(page, "wheel", { deltaY: -200, deltaMode: 0 });
    expect(await view(page)).not.toEqual({ yaw: 90, pitch: 0, fov: 75 });
  };

  await turnAndZoom();
  await page.mouse.dblclick(centre.x, centre.y);
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });

  await turnAndZoom();
  await page.mouse.move(centre.x, box.y + 5); // brings the faded menu bar back
  await page.getByRole("menuitem", { name: "View" }).click();
  await page.getByRole("menuitem", { name: /^Reset View/ }).click();
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });

  // A flick, then "0" while inertia runs: the view goes home and stays there.
  await page.mouse.move(box.x + box.width * 0.2, centre.y);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width * 0.6, centre.y, { steps: 6 });
  await page.mouse.up();
  await page.keyboard.press("0");
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });
  expect(await animation(page)).toEqual({ core: false, frames: false });
  await page.waitForTimeout(100);
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });
});

test("with no photo open, drag, wheel and double-click change nothing", async ({ page }) => {
  // The canvas is hidden in the empty state; events reach it only when dispatched.
  expect(await dispatchOnCanvas(page, "wheel", { deltaY: -100, deltaMode: 0 })).toBe(true);
  await page.evaluate(() => {
    const canvas = document.getElementById("view")!;
    canvas.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true, isPrimary: true, button: 0, pointerId: 1 }));
    canvas.dispatchEvent(new MouseEvent("dblclick", { bubbles: true, button: 0 }));
  });
  expect(await view(page)).toBeNull();
  expect(await page.evaluate(() => (window as any).sphaera.input.isDragging)).toBe(false);
});

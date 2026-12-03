// T6: the page in each engine (US-01, and the menu side of US-05). The empty state, File › Open
// through the menu, the shortcut and the empty state's button, drop, failures that keep the
// current photo, the menu bar's fade (phase-03 D2) and a stale open losing to a newer one.
import { test, expect, type Page } from "@playwright/test";
import { readFixtureBytes } from "./nodeFiles.ts";

/** Node's Buffer, for setFiles; there are no Node types (phase-03 D1). */
const toBuffer = (bytes: Uint8Array): never =>
  (globalThis as unknown as { Buffer: { from(bytes: Uint8Array): never } }).Buffer.from(bytes);

const fixture = (name: string) => ({
  name,
  mimeType: name.endsWith(".png") ? "image/png" : "image/jpeg",
  buffer: toBuffer(readFixtureBytes(`panoramas/${name}`)),
});

const heading = "gpano-heading-2048x1024.jpg"; // opens at yaw 90, facing the green marker
const grid = "grid-2048x1024.png"; // opens at yaw 0, facing the red marker

test.beforeEach(async ({ page }) => {
  await page.goto("/app/");
  await expect(page.locator("html")).toHaveAttribute("data-ready", "yes");
});

const view = (page: Page) =>
  page.evaluate(() => {
    const v = (window as any).sphaera.viewer.view;
    return v ? { yaw: v.yaw as number, pitch: v.pitch as number, fov: v.fov as number } : null;
  });

/** The colour at the centre of what the renderer shows now (rendered offscreen at the current view). */
const centreColour = (page: Page) =>
  page.evaluate(() => {
    const { renderer, viewer } = (window as any).sphaera;
    // 5° right of and above the centre at FOV 75: inside the marker disc, clear of the grid lines.
    const pixels = renderer.renderPixels(viewer.view, 160, 90) as Uint8Array;
    const offset = 80 * (Math.tan((5 * Math.PI) / 180) / Math.tan((37.5 * Math.PI) / 180));
    const x = Math.round(80 + offset);
    const y = Math.round(45 - offset);
    const i = (y * 160 + x) * 4;
    return [pixels[i]!, pixels[i + 1]!, pixels[i + 2]!];
  });

const isGreen = ([r, g, b]: number[]) => g! > 150 && r! < 80 && b! < 100;
const isRed = ([r, g, b]: number[]) => r! > 180 && g! < 80 && b! < 80;

/** Drops `bytes` as a file named `name` onto the page, as Finder or Explorer would. */
async function drop(page: Page, name: string, bytes: Uint8Array, type = ""): Promise<void> {
  const dataTransfer = await page.evaluateHandle(
    ({ name, bytes, type }) => {
      const transfer = new DataTransfer();
      transfer.items.add(new File([new Uint8Array(bytes)], name, { type }));
      return transfer;
    },
    { name, bytes: Array.from(bytes), type },
  );
  for (const event of ["dragenter", "dragover", "drop"]) {
    await page.locator("#view").dispatchEvent(event, { dataTransfer });
  }
}

async function openThroughMenu(page: Page, name: string): Promise<void> {
  const chooser = page.waitForEvent("filechooser");
  await page.getByRole("menuitem", { name: "File" }).click();
  await page.getByRole("menuitem", { name: /^Open…/ }).click();
  await (await chooser).setFiles(fixture(name));
  await expect(page).toHaveTitle(name);
}

test("US-01 Empty state: the page prompts to open or drop a photo", async ({ page }) => {
  await expect(page).toHaveTitle("Sphaera");
  await expect(page.locator("html")).toHaveAttribute("data-state", "empty");
  await expect(page.getByRole("heading", { name: "Open a 360° photo" })).toBeVisible();
  await expect(page.getByText("Choose File › Open, or drop a photo here.")).toBeVisible();
  await expect(page.locator("#empty-open")).toBeVisible();
  // With nothing open there is no view to reset, and the menu bar stays so File is in sight.
  await page.getByRole("menuitem", { name: "View" }).click();
  await expect(page.getByRole("menuitem", { name: /^Reset View/ })).toBeDisabled();
  await page.keyboard.press("Escape");
  await page.waitForTimeout(2500);
  await expect(page.locator("#menubar")).not.toHaveClass(/faded/);
});

test("US-01 Open from the File menu: the photo shows in its default view, titled by its name", async ({ page }) => {
  await openThroughMenu(page, heading);
  await expect(page.locator("html")).toHaveAttribute("data-state", "showing");
  await expect(page.locator("#empty-state")).toBeHidden();
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });
  expect(isGreen(await centreColour(page)), "facing the green marker").toBe(true);
});

test("File › Open's shortcut and the empty state's button both open the chooser", async ({ page }) => {
  const mac = await page.evaluate(() => /Mac|iPhone|iPad/.test(navigator.platform) || /Mac OS X/.test(navigator.userAgent));
  let chooser = page.waitForEvent("filechooser");
  await page.keyboard.press(mac ? "Meta+o" : "Control+o");
  await (await chooser).setFiles(fixture(grid));
  await expect(page).toHaveTitle(grid);

  await page.goto("/app/");
  chooser = page.waitForEvent("filechooser");
  await page.getByRole("button", { name: "Open…" }).click();
  await (await chooser).setFiles(fixture(heading));
  await expect(page).toHaveTitle(heading);
});

test("US-01 Open by drag and drop: the dropped photo replaces the open one, in its default view", async ({ page }) => {
  await openThroughMenu(page, heading);
  await drop(page, grid, readFixtureBytes(`panoramas/${grid}`), "image/png");
  await expect(page).toHaveTitle(grid);
  expect(await view(page)).toEqual({ yaw: 0, pitch: 0, fov: 75 });
  expect(isRed(await centreColour(page)), "facing the red marker").toBe(true);
  await expect(page.locator("#drop-target")).toBeHidden();
});

test("a dropped photo opens on an empty page too", async ({ page }) => {
  await drop(page, heading, readFixtureBytes(`panoramas/${heading}`));
  await expect(page).toHaveTitle(heading);
  await expect(page.locator("html")).toHaveAttribute("data-state", "showing");
});

test("dragging files over the page shows the drop target", async ({ page }) => {
  const dataTransfer = await page.evaluateHandle(() => {
    const transfer = new DataTransfer();
    transfer.items.add(new File(["x"], "a.jpg"));
    return transfer;
  });
  await page.locator("#view").dispatchEvent("dragenter", { dataTransfer });
  await expect(page.locator("#drop-target")).toBeVisible();
  await page.locator("#view").dispatchEvent("dragleave", { dataTransfer });
  await expect(page.locator("#drop-target")).toBeHidden();
});

test("an unsupported file says why, and the open photo stays", async ({ page }) => {
  await openThroughMenu(page, heading);
  await drop(page, "notes.jpg", new TextEncoder().encode("not a photo\n".repeat(10)));
  const alert = page.getByRole("dialog");
  await expect(alert).toBeVisible();
  await expect(alert.getByRole("heading")).toHaveText("“notes.jpg” can't be opened");
  await expect(alert).toContainText("Sphaera opens JPEG and PNG photos");
  // The previous photo is still shown, in the view it had.
  await expect(page).toHaveTitle(heading);
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });

  await page.getByRole("button", { name: "OK" }).click();
  await expect(alert).toBeHidden();
});

test("a damaged file on an empty page leaves the empty state", async ({ page }) => {
  const bytes = readFixtureBytes(`panoramas/${heading}`).slice(0, 150_000);
  await drop(page, "cut.jpg", bytes);
  await expect(page.getByRole("dialog")).toContainText("The file is damaged or incomplete.");
  await page.getByRole("button", { name: "OK" }).click();
  await expect(page).toHaveTitle("Sphaera");
  await expect(page.locator("html")).toHaveAttribute("data-state", "empty");
  await expect(page.getByRole("heading", { name: "Open a 360° photo" })).toBeVisible();
});

test("US-05 View › Reset View and \"0\" return to the default view", async ({ page }) => {
  await openThroughMenu(page, heading);
  const zoom = () =>
    // Wheel input on the canvas is T7; the Viewer takes the intent directly here.
    page.evaluate(() => (window as any).sphaera.viewer.apply({ kind: "wheel", notches: 3 }));
  await zoom();
  expect((await view(page))!.fov).toBeLessThan(75);
  await page.mouse.move(200, 5); // the menu bar comes back near the top
  await page.getByRole("menuitem", { name: "View" }).click();
  await page.getByRole("menuitem", { name: /^Reset View/ }).click();
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });

  await zoom();
  await page.keyboard.press("0");
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });
});

test("the menu bar fades over a photo and comes back near the top or on Alt", async ({ page }) => {
  await openThroughMenu(page, heading);
  await page.mouse.move(300, 300);
  const bar = page.locator("#menubar");
  await expect(bar).toHaveClass(/faded/, { timeout: 5000 });
  await page.mouse.move(300, 10);
  await expect(bar).not.toHaveClass(/faded/);
  await page.mouse.move(300, 300);
  await expect(bar).toHaveClass(/faded/, { timeout: 5000 });
  await page.keyboard.press("Alt");
  await expect(bar).not.toHaveClass(/faded/);
});

test("a newer open wins over an older one still decoding", async ({ page }) => {
  const result = await page.evaluate(async (names) => {
    const { page: viewerPage, renderer } = (window as any).sphaera;
    const load = async (name: string) =>
      new File([await (await fetch(`/shared/fixtures/panoramas/${name}`)).blob()], name);
    const [big, small] = await Promise.all(names.map(load));
    // Every image the renderer is asked to show: the older photo must never reach it, not
    // even briefly (decodes finish in order, so its result arrives first and is dropped).
    const shown: number[] = [];
    const show = renderer.show.bind(renderer);
    renderer.show = (content: unknown, upload: { width: number }) => {
      shown.push(upload.width);
      show(content, upload);
    };
    // Both start before either finishes; the second is the one the user asked for last.
    await Promise.all([viewerPage.open(big), viewerPage.open(small)]);
    return { title: document.title, shown };
  }, ["grid-8192x4096.png", heading]);
  expect(result).toEqual({ title: heading, shown: [2048] });
  expect(await view(page)).toEqual({ yaw: 90, pitch: 0, fov: 75 });
  await expect(page.getByRole("dialog")).toBeHidden();
});

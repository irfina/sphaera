// T5: the WebGL2 renderer in each engine. projection.json runs through the shader's own
// projection code; the full-panorama golden renders match within the manifest tolerance;
// drawing is on demand; the canvas follows device pixels; a lost context comes back.
import { test, expect, type Page } from "@playwright/test";
import { readFixtureJSON } from "./nodeFiles.ts";

interface ViewJSON {
  yaw: number;
  pitch: number;
  fov: number;
}

interface ProjectionCase {
  name: string;
  view: ViewJSON;
  viewSize: { width: number; height: number };
  ndc: { x: number; y: number };
  longitude: number | null;
  latitude: number;
  u: number | null;
  v: number | null;
  crop?: { lonMin: number; lonSpan: number; latMax: number; latSpan: number };
  inside?: boolean;
}

interface GoldenCase {
  name: string;
  file: string;
  panorama: string;
  view: ViewJSON;
  maxTextureSize?: number;
}

const projection = readFixtureJSON<{
  tolerance: { degrees: number; uv: number };
  cases: ProjectionCase[];
  partialCases: ProjectionCase[];
}>("core-cases/projection.json");

const golden = readFixtureJSON<{
  size: { width: number; height: number };
  tolerance: { channel: number; maxFailingFraction: number };
  cases: GoldenCase[];
}>("golden/manifest.json");

/** In this phase every photo is a full panorama and nothing is tiled (PLAN.md scope): the
 * partial, band, flat and tiled cases are phase-04 (US-06, US-07, US-08). */
const phaseCases = golden.cases.filter((c) => c.panorama.startsWith("grid-") && c.maxTextureSize === undefined);

/** Sets up a renderer on a 640 × 360 CSS-pixel canvas, as `window.sphaera`, showing `panorama`
 * decoded by the T4 decoder (the real path). */
async function setUp(page: Page, panorama: string | null, options: { maxTextureSize?: number } = {}): Promise<void> {
  await page.goto("/app/");
  await expect(page.locator("html")).toHaveAttribute("data-ready", "yes");
  const error = await page.evaluate(
    async ({ panorama, options }) => {
      const { WebGLPanoramaRenderer } = await import("/dist/app/Rendering/WebGLPanoramaRenderer.js" as string);
      const { WorkerPhotoDecoder } = await import("/dist/app/Imaging/WorkerPhotoDecoder.js" as string);
      const core = await import("/dist/core/src/index.js" as string);
      const canvas = document.createElement("canvas");
      canvas.style.cssText = "display:block;width:640px;height:360px";
      document.body.style.margin = "0";
      document.body.append(canvas);
      const renderer = WebGLPanoramaRenderer.create(canvas, options);
      if (!renderer) return "no renderer";
      (window as any).sphaera = { renderer, core };
      if (!panorama) return null;
      const decoder = new WorkerPhotoDecoder({ maxTextureSize: renderer.maxTextureSize });
      const blob = await (await fetch(`/shared/fixtures/panoramas/${panorama}`)).blob();
      const decoded = await decoder.decode(new File([blob], panorama));
      decoder.dispose();
      if (!decoded.ok) return `decode: ${JSON.stringify(decoded.error)}`;
      const uploaded = await renderer.upload(decoded.value.image);
      if (!uploaded.ok) return `upload: ${JSON.stringify(uploaded.error)}`;
      const content = { kind: "panorama", panorama: core.Panorama.create(decoded.value.photo, core.Projection.full) };
      renderer.show(content, uploaded.value);
      (window as any).sphaera.content = content;
      return null;
    },
    { panorama, options },
  );
  expect(error).toBeNull();
}

/** Node's Buffer, for test attachments; there are no Node types (phase-03 D1). */
const fromBase64 = (text: string): never =>
  (globalThis as unknown as { Buffer: { from(text: string, encoding: "base64"): never } }).Buffer.from(text, "base64");

/** Waits for `count` animation frames, so any frame the renderer scheduled has run. */
async function frames(page: Page, count = 3): Promise<void> {
  await page.evaluate(async (n) => {
    for (let i = 0; i < n; i++) await new Promise((r) => requestAnimationFrame(r));
  }, count);
}

test.describe("projection.json on the GPU", () => {
  for (const [group, cases] of [["cases", projection.cases], ["partialCases", projection.partialCases]] as const) {
    test(group, async ({ page }) => {
      await setUp(page, null);
      const results = await page.evaluate((cases) => {
        const { renderer, core } = (window as any).sphaera;
        return cases.map((c) => {
          const view = core.Viewpoint.create(c.view.yaw, c.view.pitch, c.view.fov);
          const out = renderer.project([c.ndc], view, c.viewSize.width, c.viewSize.height, c.crop);
          return out ? Array.from(out as Float32Array) : null;
        });
      }, cases);

      const { degrees, uv } = projection.tolerance;
      cases.forEach((c, i) => {
        const r = results[i];
        expect(r, c.name).not.toBeNull();
        const [lon, lat, u, v, uc, vc, inside] = r!;
        if (c.longitude !== null) {
          const d = Math.abs(((lon! - c.longitude + 540) % 360) - 180);
          expect(d, `${c.name}: λ ${lon}`).toBeLessThanOrEqual(degrees);
        }
        expect(Math.abs(lat! - c.latitude), `${c.name}: φ ${lat}`).toBeLessThanOrEqual(degrees);
        if (c.crop) {
          expect(inside === 1, `${c.name}: inside`).toBe(c.inside);
          if (c.inside) {
            expect(Math.abs(uc! - c.u!), `${c.name}: u_c ${uc}`).toBeLessThanOrEqual(uv);
            expect(Math.abs(vc! - c.v!), `${c.name}: v_c ${vc}`).toBeLessThanOrEqual(uv);
          }
        } else {
          // Compare u modulo 1 (projection.md §7 notes); u is undefined where λ is.
          if (c.u !== null && c.longitude !== null) {
            const du = Math.abs(u! - c.u - Math.round(u! - c.u));
            expect(du, `${c.name}: u ${u}`).toBeLessThanOrEqual(uv);
          }
          expect(Math.abs(v! - c.v!), `${c.name}: v ${v}`).toBeLessThanOrEqual(uv);
        }
      });
    });
  }
});

test.describe("golden renders", () => {
  for (const c of phaseCases) {
    test(`${c.name} (${c.file})`, async ({ page }, testInfo) => {
      await setUp(page, c.panorama);
      const { width, height } = golden.size;
      const out = await page.evaluate(
        async ({ c, width, height, channel }) => {
          const { renderer, core } = (window as any).sphaera;
          const view = core.Viewpoint.create(c.view.yaw, c.view.pitch, c.view.fov);
          const pixels: Uint8Array | null = renderer.renderPixels(view, width, height);
          if (!pixels) return null;

          const blob = await (await fetch(`/shared/fixtures/golden/${c.file}`)).blob();
          const bitmap = await createImageBitmap(blob, { colorSpaceConversion: "none", premultiplyAlpha: "none" });
          const reference = new OffscreenCanvas(width, height).getContext("2d")!;
          reference.drawImage(bitmap, 0, 0);
          const expected = reference.getImageData(0, 0, width, height).data;

          let failing = 0;
          let worst = 0;
          for (let i = 0; i < pixels.length; i += 4) {
            const d = Math.max(
              Math.abs(pixels[i]! - expected[i]!),
              Math.abs(pixels[i + 1]! - expected[i + 1]!),
              Math.abs(pixels[i + 2]! - expected[i + 2]!),
            );
            worst = Math.max(worst, d);
            if (d > channel) failing += 1;
          }
          // The render as a PNG, attached to the report when the case fails.
          const rendered = new OffscreenCanvas(width, height);
          rendered.getContext("2d")!.putImageData(new ImageData(new Uint8ClampedArray(pixels), width, height), 0, 0);
          const png = new Uint8Array(await (await rendered.convertToBlob({ type: "image/png" })).arrayBuffer());
          let binary = "";
          for (const byte of png) binary += String.fromCharCode(byte);
          return { fraction: failing / (width * height), failing, worst, png: btoa(binary) };
        },
        { c, width, height, channel: golden.tolerance.channel },
      );
      expect(out).not.toBeNull();
      const { fraction, failing, worst, png } = out!;
      if (fraction > golden.tolerance.maxFailingFraction) {
        await testInfo.attach(`render-${c.file}`, { body: fromBase64(png), contentType: "image/png" });
      }
      expect(
        fraction,
        `${failing} pixels differ by more than ${golden.tolerance.channel} (worst ${worst})`,
      ).toBeLessThanOrEqual(golden.tolerance.maxFailingFraction);
    });
  }
});

test("anisotropic filtering is on at MAX_ANISOTROPY", async ({ page }) => {
  await setUp(page, null);
  // projection.md §11: 16, or the extension's lower maximum. An engine without the extension
  // reports 0 and must be recorded as a deviation (PLAN.md T5).
  expect(await page.evaluate(() => (window as any).sphaera.renderer.anisotropy)).toBe(16);
});

test("draws on demand: once per change, nothing while still", async ({ page }) => {
  await setUp(page, "grid-2048x1024.png");
  const count = () => page.evaluate(() => (window as any).sphaera.renderer.framesDrawn as number);
  const draw = (yaw: number) =>
    page.evaluate((y) => {
      const { renderer, core } = (window as any).sphaera;
      renderer.draw(core.Viewpoint.create(y, 0, 75));
    }, yaw);

  await draw(0);
  await frames(page);
  const settled = await count();
  await frames(page, 10);
  expect(await count(), "idle frames").toBe(settled);

  await draw(0);
  await frames(page);
  expect(await count(), "same view again").toBe(settled);

  // Several changes within one frame draw once.
  await page.evaluate(() => {
    const { renderer, core } = (window as any).sphaera;
    for (const y of [10, 20, 30]) renderer.draw(core.Viewpoint.create(y, 0, 75));
  });
  await frames(page);
  expect(await count(), "three changes, one frame").toBe(settled + 1);
});

test("the canvas shows the panorama: the default view's centre is the red marker", async ({ page }) => {
  await setUp(page, "grid-2048x1024.png");
  await frames(page);
  // The drawing buffer is cleared once composited, so read it in the same frame, from an
  // animation-frame callback queued after the renderer's own.
  const rgb = await page.evaluate(async () => {
    const { renderer, core } = (window as any).sphaera;
    renderer.draw(core.Viewpoint.create(0, 0, 75));
    return new Promise<number[]>((resolve) =>
      requestAnimationFrame(() => {
        const canvas = renderer.canvas as HTMLCanvasElement;
        const gl = canvas.getContext("webgl2")!;
        // About 5° right of and above the centre: inside the red disc, clear of the grid lines.
        const offset = (canvas.width / 2) * (Math.tan((5 * Math.PI) / 180) / Math.tan((37.5 * Math.PI) / 180));
        const x = Math.round(canvas.width / 2 + offset);
        const y = Math.round(canvas.height / 2 + offset); // readPixels counts from the bottom
        const pixel = new Uint8Array(4);
        gl.readPixels(x, y, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
        resolve(Array.from(pixel.slice(0, 3)));
      }),
    );
  });
  expect(rgb[0]).toBeGreaterThan(180);
  expect(rgb[1]).toBeLessThan(80);
  expect(rgb[2]).toBeLessThan(80);
});

test.describe("device pixels", () => {
  test.use({ deviceScaleFactor: 2 });

  // The size the engine itself reports in device pixels: `devicePixelContentBoxSize` where it
  // exists, CSS size × devicePixelRatio otherwise (WebKit). Headless Chromium's scale emulation
  // doesn't reach devicePixelContentBoxSize, so there it stays at CSS size; desktop Chrome's
  // real high-DPI size is a manual check (T8).
  const deviceSize = (page: Page) =>
    page.evaluate(
      () =>
        new Promise<number[]>((resolve) => {
          const canvas = (window as any).sphaera.renderer.canvas as HTMLCanvasElement;
          const observer = new ResizeObserver(([entry]) => {
            observer.disconnect();
            const device = entry!.devicePixelContentBoxSize?.[0];
            resolve(
              device
                ? [device.inlineSize, device.blockSize]
                : [Math.round(entry!.contentRect.width * devicePixelRatio), Math.round(entry!.contentRect.height * devicePixelRatio)],
            );
          });
          try {
            observer.observe(canvas, { box: "device-pixel-content-box" });
          } catch {
            observer.observe(canvas);
          }
        }),
    );
  const bufferSize = (page: Page) =>
    page.evaluate(() => {
      const c = (window as any).sphaera.renderer.canvas as HTMLCanvasElement;
      return [c.width, c.height];
    });

  test("the drawing buffer is the canvas's size in device pixels, and follows resizes", async ({ page }) => {
    await setUp(page, "grid-2048x1024.png");
    const ratio = await page.evaluate(() => devicePixelRatio);
    expect(ratio).toBe(2);
    const first = await deviceSize(page);
    await expect.poll(() => bufferSize(page)).toEqual(first);
    expect(first[0]! / first[1]!).toBeCloseTo(640 / 360, 2);

    await page.evaluate(() => {
      ((window as any).sphaera.renderer.canvas as HTMLCanvasElement).style.width = "400px";
    });
    const resized = await deviceSize(page);
    expect(resized[0]).toBeLessThan(first[0]!);
    await expect.poll(() => bufferSize(page)).toEqual(resized);
  });
});

test("a photo larger than MAX_TEXTURE_SIZE fails to upload as too large", async ({ page }) => {
  await setUp(page, null, { maxTextureSize: 1024 });
  const result = await page.evaluate(async () => {
    const { renderer } = (window as any).sphaera;
    const bitmap = await createImageBitmap(new ImageData(2048, 1024));
    return renderer.upload(bitmap);
  });
  expect(result).toEqual({ ok: false, error: { kind: "tooLarge", width: 2048, height: 1024 } });
});

test("after a context loss the photo comes back, unchanged", async ({ page }) => {
  await setUp(page, "grid-2048x1024.png");
  const render = () =>
    page.evaluate(() => {
      const { renderer, core } = (window as any).sphaera;
      const pixels = renderer.renderPixels(core.Viewpoint.create(0, 0, 75), 64, 36) as Uint8Array | null;
      return pixels ? Array.from(pixels) : null;
    });
  const before = await render();
  expect(before).not.toBeNull();

  await page.evaluate(() => {
    const { renderer } = (window as any).sphaera;
    const gl = (renderer.canvas as HTMLCanvasElement).getContext("webgl2")!;
    const ext = gl.getExtension("WEBGL_lose_context")!;
    (window as any).sphaera.loseContext = ext;
    ext.loseContext();
  });
  await expect.poll(() => page.evaluate(() => (window as any).sphaera.renderer.isContextLost)).toBe(true);
  expect(await render(), "nothing renders while lost").toBeNull();

  await page.evaluate(() => (window as any).sphaera.loseContext.restoreContext());
  await expect.poll(() => page.evaluate(() => (window as any).sphaera.renderer.isContextLost)).toBe(false);
  expect(await render()).toEqual(before);
});

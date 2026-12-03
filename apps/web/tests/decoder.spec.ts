// T4: the decoder adapter in each engine. Every manifest fixture decodes to its size and GPano;
// the full panoramas open at their default view; marker colours read back where the manifest
// says, which checks orientation and the seam edges; bad files fail with the right error.
import { test, expect, type Page } from "@playwright/test";
import { readFixtureJSON } from "./nodeFiles.ts";

const fixtures = "/shared/fixtures/panoramas/";

interface ManifestFile {
  file: string;
  width: number;
  height: number;
  gpano: Record<string, string | number> | null;
  defaultView: { yaw: number; pitch: number; fov: number } | null;
  shownAs: string;
  markers: boolean;
}

/** A point to sample in displayed pixels, and the sRGB colour (0–1) expected there. */
interface Probe {
  what: string;
  x: number;
  y: number;
  rgb: [number, number, number];
}

interface DecodeOutcome {
  ok: boolean;
  error?: { kind: string; width?: number; height?: number };
  fileName?: string;
  width?: number;
  height?: number;
  gpano?: Record<string, string | number | null> | null;
  defaultView?: { yaw: number; pitch: number; fov: number };
  samples?: { what: string; rgb: [number, number, number] }[];
}

interface DecodeArgs {
  url?: string;
  bytes?: number[];
  name: string;
  truncateTo?: number;
  maxTextureSize?: number;
  probes?: Probe[];
}

// Colours from shared/fixtures/tools/make-fixtures.swift.
const red: Probe["rgb"] = [0.9, 0.1, 0.1];
const green: Probe["rgb"] = [0.1, 0.75, 0.2];
const blue: Probe["rgb"] = [0.15, 0.35, 0.95];
const yellow: Probe["rgb"] = [0.95, 0.8, 0.1];
const magenta: Probe["rgb"] = [0.85, 0.15, 0.85];
const cyan: Probe["rgb"] = [0.1, 0.8, 0.85];

/** Points 5° off each marker's centre: inside the 10° disc, clear of grid lines and labels. */
function panoramaProbes(width: number, height: number): Probe[] {
  const at = (what: string, lon: number, lat: number, rgb: Probe["rgb"]): Probe => ({
    what,
    x: Math.floor((0.5 + lon / 360) * width),
    y: Math.floor((0.5 - lat / 180) * height),
    rgb,
  });
  return [
    at("red, yaw 0", 5, 5, red),
    at("green, yaw 90", 95, 5, green),
    at("yellow, yaw 270", -85, 5, yellow),
    at("blue, seam left edge", -175, 5, blue),
    at("blue, seam right edge", 175, 5, blue),
    at("magenta zenith cap (top row side)", 15, 85, magenta),
    at("cyan nadir cap (bottom row side)", 15, -85, cyan),
  ];
}

/** flat-1600x1200: a 300 px square of colour in each corner. */
const flatProbes: Probe[] = [
  { what: "red top-left", x: 150, y: 150, rgb: red },
  { what: "green top-right", x: 1450, y: 150, rgb: green },
  { what: "blue bottom-left", x: 150, y: 1050, rgb: blue },
  { what: "yellow bottom-right", x: 1450, y: 1050, rgb: yellow },
];

async function decodeIn(page: Page, args: DecodeArgs): Promise<DecodeOutcome> {
  return page.evaluate(async (a) => {
    const decoderModule = "/dist/app/Imaging/WorkerPhotoDecoder.js";
    const coreModule = "/dist/core/src/index.js";
    const { WorkerPhotoDecoder } = await import(decoderModule);
    const { Camera, Panorama, Projection } = await import(coreModule);

    let bytes: Uint8Array<ArrayBuffer>;
    if (a.url) bytes = new Uint8Array(await (await fetch(a.url)).arrayBuffer());
    else bytes = new Uint8Array(a.bytes ?? []);
    if (a.truncateTo !== undefined) bytes = bytes.slice(0, a.truncateTo);
    const file = new File([bytes], a.name);

    const maxTextureSize =
      a.maxTextureSize ?? (document.createElement("canvas").getContext("webgl2")!.getParameter(0x0d33) as number);
    const decoder = new WorkerPhotoDecoder({ maxTextureSize });
    const result = await decoder.decode(file);
    decoder.dispose();
    if (!result.ok) return { ok: false, error: result.error };

    const { photo, image } = result.value as { photo: any; image: ImageBitmap };
    // One pixel per probe, read through a 1×1 canvas.
    const canvas = new OffscreenCanvas(1, 1);
    const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
    const samples = (a.probes ?? []).map((p) => {
      ctx.clearRect(0, 0, 1, 1);
      ctx.drawImage(image, p.x, p.y, 1, 1, 0, 0, 1, 1);
      const d = ctx.getImageData(0, 0, 1, 1).data;
      return { what: p.what, rgb: [d[0]! / 255, d[1]! / 255, d[2]! / 255] as [number, number, number] };
    });
    const view = Camera.defaultView(Panorama.create(photo, Projection.full));
    const outcome = {
      ok: true,
      fileName: photo.info.fileName as string,
      width: photo.info.pixelWidth as number,
      height: photo.info.pixelHeight as number,
      gpano: photo.info.gpano,
      defaultView: { yaw: view.yaw, pitch: view.pitch, fov: view.fov },
      samples,
      sameFile: photo.file === file,
      imageSize: [image.width, image.height],
    };
    image.close();
    return outcome;
  }, args);
}

/** JPEG and colour conversion move colours a little; the markers are far apart. */
function expectColour(sample: { what: string; rgb: number[] }, expected: Probe["rgb"]): void {
  const off = sample.rgb.map((v, i) => Math.abs(v - expected[i]!));
  expect(Math.max(...off), `${sample.what}: got ${sample.rgb.map((v) => v.toFixed(2))}`).toBeLessThan(0.12);
}

test.beforeEach(async ({ page }) => {
  await page.goto("/app/");
  await expect(page.locator("html")).toHaveAttribute("data-ready", "yes");
});

test.describe("every manifest fixture decodes", () => {
  // Read here, at collection time, so each fixture is its own test.
  const manifest = readFixtureJSON<{ files: ManifestFile[] }>("panoramas/manifest.json");

  for (const f of manifest.files) {
    test(f.file, async ({ page }) => {
      const probes = f.markers
        ? panoramaProbes(f.width, f.height)
        : f.file.startsWith("flat-") ? flatProbes : [];
      const out = await decodeIn(page, { url: fixtures + f.file, name: f.file, probes });
      expect(out.error).toBeUndefined();
      expect(out.fileName).toBe(f.file);
      expect([out.width, out.height]).toEqual([f.width, f.height]);
      expect((out as any).imageSize).toEqual([f.width, f.height]);
      expect((out as any).sameFile).toBe(true);

      // GPano: every field the manifest lists, and none it doesn't.
      if (f.gpano === null) {
        expect(out.gpano).toBeNull();
      } else {
        const read = Object.fromEntries(Object.entries(out.gpano ?? {}).filter(([, v]) => v !== null));
        expect(read).toEqual(f.gpano);
      }

      // In this phase every photo opens as a full panorama (PLAN.md scope), so only the
      // manifest's full panoramas have a default view to compare.
      if (f.shownAs === "panorama" && f.defaultView) {
        expect(out.defaultView!.yaw).toBeCloseTo(f.defaultView.yaw, 6);
        expect(out.defaultView!.pitch).toBeCloseTo(f.defaultView.pitch, 6);
        expect(out.defaultView!.fov).toBeCloseTo(f.defaultView.fov, 6);
      }

      for (const [i, sample] of (out.samples ?? []).entries()) expectColour(sample, probes[i]!.rgb);
    });
  }
});

test("US-05: the heading fixture opens facing the green marker at yaw 90°", async ({ page }) => {
  const out = await decodeIn(page, { url: fixtures + "gpano-heading-2048x1024.jpg", name: "heading.jpg" });
  expect(out.defaultView!.yaw).toBeCloseTo(90, 6);
});

test("a truncated JPEG is damaged", async ({ page }) => {
  const out = await decodeIn(page, { url: fixtures + "gpano-heading-2048x1024.jpg", name: "cut.jpg", truncateTo: 150_000 });
  expect(out.error).toEqual({ kind: "damaged" });
});

test("a truncated PNG is damaged", async ({ page }) => {
  const out = await decodeIn(page, { url: fixtures + "grid-2048x1024.png", name: "cut.png", truncateTo: 50_000 });
  expect(out.error).toEqual({ kind: "damaged" });
});

test("a JPEG cut inside its header is damaged", async ({ page }) => {
  const out = await decodeIn(page, { url: fixtures + "gpano-heading-2048x1024.jpg", name: "head.jpg", truncateTo: 40 });
  expect(out.error).toEqual({ kind: "damaged" });
});

test("an empty file is damaged", async ({ page }) => {
  const out = await decodeIn(page, { bytes: [], name: "empty.jpg" });
  expect(out.error).toEqual({ kind: "damaged" });
});

test("a text file is an unsupported format, whatever its name", async ({ page }) => {
  const bytes = Array.from(new TextEncoder().encode("not a photo\n".repeat(20)));
  const out = await decodeIn(page, { bytes, name: "photo.jpg" });
  expect(out.error).toEqual({ kind: "unsupportedFormat" });
});

test("a photo larger than MAX_TEXTURE_SIZE is too large, before decoding", async ({ page }) => {
  const out = await decodeIn(page, { url: fixtures + "grid-2048x1024.png", name: "grid.png", maxTextureSize: 1024 });
  expect(out.error).toEqual({ kind: "tooLarge", width: 2048, height: 1024 });
});

test("a header past the projection.md §8 limits is too large, without decoding", async ({ page }) => {
  // A PNG whose IHDR claims 40000 × 20000 and nothing else: rejected from the header alone.
  const ihdr = [0x49, 0x48, 0x44, 0x52, 0, 0, 0x9c, 0x40, 0, 0, 0x4e, 0x20, 8, 2, 0, 0, 0];
  const bytes = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, ...ihdr, 0, 0, 0, 0];
  const out = await decodeIn(page, { bytes, name: "huge.png", maxTextureSize: 65536 });
  expect(out.error).toEqual({ kind: "tooLarge", width: 40000, height: 20000 });
});

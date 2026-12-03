// T4: the decoder's byte readers, run in Node (no browser): headers, EXIF orientation, XMP GPano
// by namespace URI, and the integrity checks. The browser flow is in decoder.spec.ts.
import { test, expect } from "@playwright/test";
import {
  crc32,
  isIntactJPEG,
  isIntactPNG,
  readHeader,
  sniffFormat,
  tiffOrientation,
} from "../app/Imaging/ImageHeader.ts";
import { readGPano } from "../app/Imaging/XmpGPano.ts";
import { readFixtureBytes } from "./nodeFiles.ts";

const fixture = (name: string): Uint8Array => readFixtureBytes(`panoramas/${name}`);

test("formats are sniffed from bytes, not names", () => {
  expect(sniffFormat(fixture("grid-2048x1024.png"))).toBe("png");
  expect(sniffFormat(fixture("partial-2400x1000.jpg"))).toBe("jpeg");
  const ftyp = (major: string, ...compatible: string[]) =>
    new TextEncoder().encode(`\0\0\0\x18ftyp${major}\0\0\0\0${compatible.join("")}`);
  expect(sniffFormat(ftyp("heic"))).toBe("heic");
  expect(sniffFormat(ftyp("mif1", "heic"))).toBe("heic");
  expect(sniffFormat(ftyp("avif", "mif1"))).toBeNull();
  expect(sniffFormat(new TextEncoder().encode("GIF89a……"))).toBeNull();
});

test("the orientation-6 JPEG reports its stored size and orientation", () => {
  const header = readHeader(fixture("flat-orientation6-1600x1200.jpg"));
  expect(header).toMatchObject({ format: "jpeg", storedWidth: 1200, storedHeight: 1600, orientation: 6 });
});

test("TIFF orientation reads both byte orders", () => {
  const ifd = (little: boolean, value: number) => {
    const u16 = (v: number) => (little ? [v & 0xff, v >> 8] : [v >> 8, v & 0xff]);
    const u32 = (v: number) => (little ? [v & 0xff, 0, 0, 0] : [0, 0, 0, v & 0xff]);
    return new Uint8Array([
      ...(little ? [0x49, 0x49] : [0x4d, 0x4d]), ...u16(42), ...u32(8),
      ...u16(1), ...u16(0x0112), ...u16(3), ...u32(1), ...u16(value), 0, 0,
    ]);
  };
  expect(tiffOrientation(ifd(true, 6))).toBe(6);
  expect(tiffOrientation(ifd(false, 8))).toBe(8);
  expect(tiffOrientation(ifd(true, 9))).toBe(1);
  expect(tiffOrientation(new Uint8Array(3))).toBe(1);
});

test("GPano is matched by namespace URI, not prefix", () => {
  const ns = "http://ns.google.com/photos/1.0/panorama/";
  const attr = `<rdf:Description xmlns:pano="${ns}" pano:PoseHeadingDegrees="30.0" pano:ProjectionType="equirectangular"/>`;
  expect(readGPano(attr)).toMatchObject({ poseHeadingDegrees: 30, projectionType: "equirectangular" });

  const element = `<rdf:Description xmlns:GPano='${ns}'><GPano:InitialViewHeadingDegrees> 120 </GPano:InitialViewHeadingDegrees></rdf:Description>`;
  expect(readGPano(element)).toMatchObject({ initialViewHeadingDegrees: 120, poseHeadingDegrees: null });

  // The usual prefix bound to another namespace is not GPano.
  expect(readGPano(`<x xmlns:GPano="http://example.com/" GPano:PoseHeadingDegrees="30"/>`)).toBeNull();
  // Empty and non-numeric values count as absent.
  expect(readGPano(`<x xmlns:G="${ns}" G:PoseHeadingDegrees="" G:InitialViewHeadingDegrees="abc"/>`)).toBeNull();
});

test("the heading fixture's XMP gives its headings", () => {
  const header = readHeader(fixture("gpano-heading-2048x1024.jpg"));
  expect(typeof header).toBe("object");
  const xmp = typeof header === "object" ? header.xmp : null;
  expect(readGPano(xmp ?? "")).toMatchObject({ poseHeadingDegrees: 30, initialViewHeadingDegrees: 120 });
});

test("headers cut short are incomplete; broken ones are damaged", () => {
  expect(readHeader(fixture("partial-2400x1000.jpg").slice(0, 30))).toBe("incomplete");
  expect(readHeader(fixture("grid-2048x1024.png").slice(0, 20))).toBe("incomplete");
  const brokenPNG = fixture("grid-2048x1024.png").slice();
  brokenPNG[12] = 0x58; // "IHDR" → "XHDR"
  expect(readHeader(brokenPNG)).toBe("damaged");
});

test("integrity: whole files pass; truncated or corrupted ones fail", () => {
  for (const name of ["grid-2048x1024.png", "flat-1600x1200.png"]) {
    const png = fixture(name);
    expect(isIntactPNG(png), name).toBe(true);
    expect(isIntactPNG(png.slice(0, png.length - 1)), `${name} cut`).toBe(false);
    const flipped = png.slice();
    flipped[png.length >> 1] = flipped[png.length >> 1]! ^ 0xff;
    expect(isIntactPNG(flipped), `${name} flipped byte`).toBe(false);
  }
  for (const name of ["partial-2400x1000.jpg", "flat-orientation6-1600x1200.jpg"]) {
    const jpeg = fixture(name);
    expect(isIntactJPEG(jpeg), name).toBe(true);
    expect(isIntactJPEG(jpeg.slice(0, jpeg.length - 2)), `${name} without EOI`).toBe(false);
    // Trailing bytes after EOI (camera padding) are fine.
    expect(isIntactJPEG(new Uint8Array([...jpeg, 0, 0, 0])), `${name} padded`).toBe(true);
  }
});

test("crc32 matches the standard check value", () => {
  expect(crc32(new TextEncoder().encode("123456789"))).toBe(0xcbf43926);
});

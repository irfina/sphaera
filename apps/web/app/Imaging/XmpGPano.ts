// Reads the GPano fields (detection.md §3, camera.md §3) from an XMP packet, matched by
// namespace URI rather than prefix, as the macOS decoder does. Workers have no DOMParser, and
// only a few simple properties are needed, so this scans the RDF text: a property may be an
// attribute (`GPano:PoseHeadingDegrees="30"`) or an element (`<GPano:PoseHeadingDegrees>30</…>`).
import { GPano } from "../../core/src/index.ts";

export const gpanoNamespace = "http://ns.google.com/photos/1.0/panorama/";

const numberFields = [
  "PoseHeadingDegrees",
  "InitialViewHeadingDegrees",
  "FullPanoWidthPixels",
  "FullPanoHeightPixels",
  "CroppedAreaImageWidthPixels",
  "CroppedAreaImageHeightPixels",
  "CroppedAreaLeftPixels",
  "CroppedAreaTopPixels",
] as const;

type NumberField = (typeof numberFields)[number];
const toKey = (field: NumberField) => (field[0]!.toLowerCase() + field.slice(1)) as keyof GPano;

/** The GPano fields of `xmp`, or null when it has none of them. */
export function readGPano(xmp: string): GPano | null {
  const prefixes = new Set<string>();
  for (const m of xmp.matchAll(/xmlns:([A-Za-z_][\w.-]*)\s*=\s*(["'])(.*?)\2/g)) {
    if (m[3] === gpanoNamespace) prefixes.add(m[1]!);
  }
  if (prefixes.size === 0) return null;

  const values = new Map<string, string>();
  for (const prefix of prefixes) {
    const p = escapeRegExp(prefix);
    // Attribute form. The lookbehind keeps "xGPano:Foo" from matching.
    for (const m of xmp.matchAll(new RegExp(`(?<![\\w.:-])${p}:(\\w+)\\s*=\\s*(["'])(.*?)\\2`, "g"))) {
      if (!values.has(m[1]!)) values.set(m[1]!, m[3]!);
    }
    // Element form, simple text content only.
    for (const m of xmp.matchAll(new RegExp(`<${p}:(\\w+)(?:\\s[^>]*)?>([^<]*)</${p}:\\1\\s*>`, "g"))) {
      if (!values.has(m[1]!)) values.set(m[1]!, m[2]!);
    }
  }

  const fields: { -readonly [K in keyof GPano]?: GPano[K] } = {};
  const projectionType = values.get("ProjectionType");
  if (projectionType !== undefined) fields.projectionType = decodeEntities(projectionType).trim();
  for (const field of numberFields) {
    const text = values.get(field);
    if (text === undefined) continue;
    const trimmed = decodeEntities(text).trim();
    // Number("") is 0; an empty value is absent, not zero.
    const value = trimmed === "" ? Number.NaN : Number(trimmed);
    if (Number.isFinite(value)) (fields as Record<string, number>)[toKey(field)] = value;
  }
  const gpano = GPano.create(fields);
  const empty = Object.values(gpano).every((v) => v === null);
  return empty ? null : gpano;
}

function escapeRegExp(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\-]/g, "\\$&");
}

function decodeEntities(s: string): string {
  return s.replace(/&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);/g, (_, e: string) => {
    switch (e) {
      case "amp": return "&";
      case "lt": return "<";
      case "gt": return ">";
      case "quot": return '"';
      case "apos": return "'";
      default: {
        const code = e[1] === "x" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
        return Number.isFinite(code) && code <= 0x10ffff ? String.fromCodePoint(code) : "";
      }
    }
  });
}

// What a photo file says about itself before its pixels are decoded: format, stored size,
// EXIF orientation and the XMP packet, plus the structural checks browsers don't make.
// Pure functions on bytes, so they run in the decode worker and in Node tests alike.
// Ported from the macOS ImageIODecoder's DeclaredSize and FileIntegrity.

export type ImageFormat = "jpeg" | "png" | "heic";

export interface ImageHeader {
  readonly format: ImageFormat;
  /** Stored size, before orientation. Null for HEIC, whose size is known only after decoding. */
  readonly storedWidth: number | null;
  readonly storedHeight: number | null;
  /** EXIF/TIFF Orientation 1–8; 1 when absent or invalid (detection.md §5). */
  readonly orientation: number;
  /** The XMP packet as text, or null. JPEG APP1 and PNG iTXt only; HEIC XMP isn't read yet. */
  readonly xmp: string | null;
}

/** Why the header couldn't be read: `incomplete` means the bytes ended before the size did,
 * so a longer read may succeed; `damaged` means the structure itself is broken. */
export type HeaderProblem = "unsupportedFormat" | "incomplete" | "damaged";

const pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
/** HEIF major or compatible brands for HEIC images (ISO/IEC 23008-12). AVIF is not HEIC. */
const heicBrands = new Set(["heic", "heix", "heim", "heis", "hevc", "hevx", "mif1", "msf1"]);

/** The format from the file's magic bytes, whatever its name says. */
export function sniffFormat(b: Uint8Array): ImageFormat | null {
  if (b.length >= 2 && b[0] === 0xff && b[1] === 0xd8) return "jpeg";
  if (b.length >= 8 && pngSignature.every((v, i) => b[i] === v)) return "png";
  if (b.length >= 12 && ascii(b, 4, 4) === "ftyp") {
    const boxSize = be32(b, 0);
    const end = Math.min(b.length, boxSize >= 16 ? boxSize : 16);
    // Major brand at 8; compatible brands from 16, every 4 bytes. "mif1" alone could be AVIF,
    // so it counts only if the major brand isn't "avif"/"avis".
    const major = ascii(b, 8, 4);
    if (major === "avif" || major === "avis") return null;
    if (heicBrands.has(major)) return "heic";
    for (let i = 16; i + 4 <= end; i += 4) if (heicBrands.has(ascii(b, i, 4))) return "heic";
  }
  return null;
}

export function readHeader(b: Uint8Array): ImageHeader | HeaderProblem {
  switch (sniffFormat(b)) {
    case "jpeg":
      return readJPEG(b);
    case "png":
      return readPNG(b);
    case "heic":
      return { format: "heic", storedWidth: null, storedHeight: null, orientation: 1, xmp: null };
    case null:
      return "unsupportedFormat";
  }
}

function readPNG(b: Uint8Array): ImageHeader | HeaderProblem {
  // Signature, then IHDR first: length(4) "IHDR"(4) width(4) height(4).
  if (b.length < 24) return "incomplete";
  if (ascii(b, 12, 4) !== "IHDR") return "damaged";
  const width = be32(b, 16);
  const height = be32(b, 20);
  if (width === 0 || height === 0) return "damaged";
  let orientation = 1;
  let xmp: string | null = null;
  // Metadata chunks sit before IDAT in practice; stop there.
  for (let i = 8; i + 8 <= b.length; ) {
    const length = be32(b, i);
    const type = ascii(b, i + 4, 4);
    const body = i + 8;
    if (type === "IDAT" || type === "IEND" || body + length > b.length) break;
    if (type === "eXIf") orientation = tiffOrientation(b.subarray(body, body + length));
    if (type === "iTXt" && xmp === null) xmp = pngXMP(b.subarray(body, body + length));
    i = body + length + 4;
  }
  return { format: "png", storedWidth: width, storedHeight: height, orientation, xmp };
}

/** An uncompressed iTXt chunk with the keyword "XML:com.adobe.xmp". */
function pngXMP(chunk: Uint8Array): string | null {
  const keywordEnd = chunk.indexOf(0);
  if (keywordEnd < 0 || ascii(chunk, 0, keywordEnd) !== "XML:com.adobe.xmp") return null;
  const compressed = chunk[keywordEnd + 1];
  if (compressed !== 0) return null;
  // Then compression method, language tag\0, translated keyword\0, text.
  const languageEnd = chunk.indexOf(0, keywordEnd + 3);
  const translatedEnd = languageEnd < 0 ? -1 : chunk.indexOf(0, languageEnd + 1);
  if (translatedEnd < 0) return null;
  return utf8(chunk.subarray(translatedEnd + 1));
}

const exifHeader = "Exif\0\0";
const xmpHeader = "http://ns.adobe.com/xap/1.0/\0";

function readJPEG(b: Uint8Array): ImageHeader | HeaderProblem {
  let orientation = 1;
  let xmp: string | null = null;
  let i = 2;
  while (true) {
    if (i + 4 > b.length) return "incomplete";
    if (b[i] !== 0xff) return "damaged";
    const marker = b[i + 1]!;
    if (marker === 0xff) {
      i += 1; // fill byte
      continue;
    }
    if (marker === 0xd8 || (marker >= 0xd0 && marker <= 0xd7) || marker === 0x01) {
      i += 2;
      continue;
    }
    const length = (b[i + 2]! << 8) | b[i + 3]!;
    if (length < 2) return "damaged";
    const body = i + 4;
    const end = i + 2 + length;
    // SOF0–SOF15, except DHT (C4), JPG (C8) and DAC (CC).
    if (marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc) {
      if (body + 5 > b.length) return "incomplete";
      const height = (b[body + 1]! << 8) | b[body + 2]!;
      const width = (b[body + 3]! << 8) | b[body + 4]!;
      // Height 0 (defined later by DNL) is legal JPEG but no browser or ImageIO opens it.
      if (width === 0 || height === 0) return "damaged";
      return { format: "jpeg", storedWidth: width, storedHeight: height, orientation, xmp };
    }
    if (marker === 0xda || marker === 0xd9) return "damaged"; // scan data or end before any SOF
    if (end > b.length) return "incomplete";
    if (marker === 0xe1) {
      const segment = b.subarray(body, end);
      if (startsWith(segment, exifHeader)) orientation = tiffOrientation(segment.subarray(exifHeader.length));
      else if (xmp === null && startsWith(segment, xmpHeader)) xmp = utf8(segment.subarray(xmpHeader.length));
    }
    i = end;
  }
}

/** Orientation (tag 0x0112) from IFD0 of a TIFF structure; 1 when absent or out of range. */
export function tiffOrientation(t: Uint8Array): number {
  if (t.length < 8) return 1;
  const little = t[0] === 0x49 && t[1] === 0x49;
  if (!little && !(t[0] === 0x4d && t[1] === 0x4d)) return 1;
  const u16 = (i: number): number => (little ? t[i]! | (t[i + 1]! << 8) : (t[i]! << 8) | t[i + 1]!);
  const u32 = (i: number): number =>
    little ? (u16(i) + u16(i + 2) * 0x10000) : (u16(i) * 0x10000 + u16(i + 2));
  if (u16(2) !== 42) return 1;
  const ifd = u32(4);
  if (ifd + 2 > t.length) return 1;
  const count = u16(ifd);
  for (let n = 0; n < count; n++) {
    const entry = ifd + 2 + n * 12;
    if (entry + 12 > t.length) return 1;
    // A SHORT, stored in the first two bytes of the value field.
    if (u16(entry) === 0x0112 && u16(entry + 2) === 3) {
      const value = u16(entry + 8);
      return value >= 1 && value <= 8 ? value : 1;
    }
  }
  return 1;
}

/** Orientations 5–8 turn the photo a quarter, so the displayed sides swap (detection.md §5). */
export function displayedSize(width: number, height: number, orientation: number): { width: number; height: number } {
  return orientation >= 5 && orientation <= 8 ? { width: height, height: width } : { width, height };
}

/** True when the file is structurally whole for its format: browsers decode truncated and
 * corrupt files without an error, filling what they can't read with grey (US-12). HEIC is
 * left to the browser. */
export function isIntact(b: Uint8Array, format: ImageFormat): boolean {
  if (format === "png") return isIntactPNG(b);
  if (format === "jpeg") return isIntactJPEG(b);
  return true;
}

/** Every chunk's CRC matches and the file reaches IEND. */
export function isIntactPNG(b: Uint8Array): boolean {
  if (b.length < 8 || !pngSignature.every((v, i) => b[i] === v)) return false;
  let i = 8;
  while (i + 12 <= b.length) {
    const length = be32(b, i);
    const end = i + 12 + length;
    if (end > b.length) return false;
    // The CRC covers the type and the body.
    if (crc32(b.subarray(i + 4, i + 8 + length)) !== be32(b, i + 8 + length)) return false;
    if (ascii(b, i + 4, 4) === "IEND") return true;
    i = end;
  }
  return false;
}

/** Starts with SOI and the main image's scan data reaches an EOI. Bytes after that EOI are
 * ignored: cameras append padding, and some drones append a second JPEG. The segment walk skips
 * APPn segments, so an EXIF thumbnail's EOI doesn't count. */
export function isIntactJPEG(b: Uint8Array): boolean {
  if (b.length < 4 || b[0] !== 0xff || b[1] !== 0xd8) return false;
  let i = 2;
  while (true) {
    if (i + 4 > b.length || b[i] !== 0xff) return false;
    const marker = b[i + 1]!;
    if (marker === 0xff) {
      i += 1;
      continue;
    }
    if ((marker >= 0xd0 && marker <= 0xd7) || marker === 0x01) {
      i += 2;
      continue;
    }
    if (marker === 0xd8 || marker === 0xd9) return false; // no image before
    const length = (b[i + 2]! << 8) | b[i + 3]!;
    if (length < 2) return false;
    i += 2 + length;
    if (marker === 0xda) break;
  }
  // Scan data stuffs every 0xFF data byte as FF 00, so the first FF D9 ends the image;
  // progressive scans' own markers (DHT, SOS, RSTn) are never D9. An SOI first means the main
  // image was cut short.
  while (i + 1 < b.length) {
    const hit = b.indexOf(0xff, i);
    if (hit < 0 || hit + 1 >= b.length) return false;
    if (b[hit + 1] === 0xd9) return true;
    if (b[hit + 1] === 0xd8) return false;
    i = hit + 1;
  }
  return false;
}

let crcTable: Uint32Array | null = null;

/** CRC-32 (ISO-HDLC), as PNG uses. */
export function crc32(bytes: Uint8Array): number {
  if (!crcTable) {
    crcTable = new Uint32Array(256);
    for (let n = 0; n < 256; n++) {
      let c = n;
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      crcTable[n] = c >>> 0;
    }
  }
  let crc = 0xffffffff;
  for (let i = 0; i < bytes.length; i++) crc = crcTable[(crc ^ bytes[i]!) & 0xff]! ^ (crc >>> 8);
  return (crc ^ 0xffffffff) >>> 0;
}

function be32(b: Uint8Array, i: number): number {
  return ((b[i]! << 24) >>> 0) + (b[i + 1]! << 16) + (b[i + 2]! << 8) + b[i + 3]!;
}

function ascii(b: Uint8Array, start: number, length: number): string {
  let s = "";
  for (let i = start; i < start + length && i < b.length; i++) s += String.fromCharCode(b[i]!);
  return s;
}

function startsWith(b: Uint8Array, prefix: string): boolean {
  return b.length >= prefix.length && ascii(b, 0, prefix.length) === prefix;
}

function utf8(b: Uint8Array): string {
  return new TextDecoder("utf-8", { fatal: false }).decode(b);
}

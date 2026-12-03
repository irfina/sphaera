// The decode worker (ARCHITECTURE.md §4: decoding runs off the main thread). Reads a File's
// header, rejects what can't open, then decodes it upright with createImageBitmap and transfers
// the ImageBitmap back. Messages: DecodeRequest in, DecodeReply out.
import type { GPano, PhotoDecodeError } from "../../core/src/index.ts";
import { sizeError } from "./DecodeLimits.ts";
import { displayedSize, isIntact, readHeader, type ImageHeader } from "./ImageHeader.ts";
import { readGPano } from "./XmpGPano.ts";

export interface DecodeRequest {
  readonly id: number;
  readonly file: File;
  readonly maxTextureSize: number;
}

/** What the worker learned; the main thread builds the core's Photo around its own File. */
export interface DecodedInfo {
  readonly width: number;
  readonly height: number;
  readonly gpano: GPano | null;
}

export type DecodeReply =
  | { readonly id: number; readonly ok: true; readonly info: DecodedInfo; readonly bitmap: ImageBitmap }
  | { readonly id: number; readonly ok: false; readonly error: PhotoDecodeError };

/** The header normally sits in the first few kB; 1 MB covers large EXIF and XMP blocks. */
const headBytes = 1 << 20;

class Failure {
  readonly error: PhotoDecodeError;
  constructor(error: PhotoDecodeError) {
    this.error = error;
  }
}

/** File reads fail when the file was removed or can't be read since it was chosen (US-12). */
async function read(blob: Blob): Promise<Uint8Array> {
  try {
    return new Uint8Array(await blob.arrayBuffer());
  } catch (e) {
    const name = e instanceof DOMException ? e.name : "";
    throw new Failure(name === "NotFoundError" ? { kind: "missing" } : { kind: "noPermission" });
  }
}

async function decode(request: DecodeRequest): Promise<{ info: DecodedInfo; bitmap: ImageBitmap }> {
  const { file, maxTextureSize } = request;
  if (file.size === 0) throw new Failure({ kind: "damaged" });

  const head = await read(file.slice(0, headBytes));
  let whole: Uint8Array | null = head.length === file.size ? head : null;
  let header = readHeader(head);
  if (header === "incomplete" && !whole) {
    whole = await read(file);
    header = readHeader(whole);
  }
  if (header === "unsupportedFormat") throw new Failure({ kind: "unsupportedFormat" });
  if (header === "incomplete" || header === "damaged") throw new Failure({ kind: "damaged" });

  const expected = expectedSize(header);
  if (expected) {
    const tooLarge = sizeError(expected.width, expected.height, maxTextureSize);
    if (tooLarge) throw new Failure(tooLarge);
  }
  const gpano = header.xmp === null ? null : readGPano(header.xmp);
  if (!isIntact(whole ?? (await read(file)), header.format)) throw new Failure({ kind: "damaged" });

  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file, {
      imageOrientation: "from-image",
      premultiplyAlpha: "none",
      colorSpaceConversion: "default",
    });
  } catch {
    // HEIC passes the header check in every browser but only some decode it
    // (PRODUCT.md open question 6). Anything else that fails here is damaged.
    throw new Failure({ kind: header.format === "heic" ? "unsupportedFormat" : "damaged" });
  }

  const { width, height } = bitmap;
  // The decoded size must be the one the header promised, upright. A browser that ignores the
  // orientation (PNG eXIf support varies) gives the stored size, which is still a whole photo.
  const matches =
    !expected ||
    (width === expected.width && height === expected.height) ||
    (width === header.storedWidth && height === header.storedHeight);
  const tooLarge = sizeError(width, height, maxTextureSize);
  if (!matches || tooLarge || width === 0 || height === 0) {
    bitmap.close();
    throw new Failure(tooLarge ?? { kind: "damaged" });
  }
  return { info: { width, height, gpano }, bitmap };
}

function expectedSize(header: ImageHeader): { width: number; height: number } | null {
  if (header.storedWidth === null || header.storedHeight === null) return null;
  return displayedSize(header.storedWidth, header.storedHeight, header.orientation);
}

// With the DOM lib, `self` is typed as a Window; in a worker it is the worker scope, and these
// are the members both share.
const scope = self as unknown as {
  onmessage: ((event: MessageEvent<DecodeRequest>) => void) | null;
  postMessage(message: DecodeReply, options?: { transfer?: Transferable[] }): void;
};

scope.onmessage = (event) => {
  const request = event.data;
  decode(request).then(
    ({ info, bitmap }) => scope.postMessage({ id: request.id, ok: true, info, bitmap }, { transfer: [bitmap] }),
    (e: unknown) => {
      const error: PhotoDecodeError = e instanceof Failure ? e.error : { kind: "damaged" };
      scope.postMessage({ id: request.id, ok: false, error });
    },
  );
};

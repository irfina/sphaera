import type { Photo } from "./Photo.ts";
import type { ViewerContent } from "./Viewer.ts";
import type { Viewpoint } from "./Viewpoint.ts";

/** A success or failure value: errors are values (ARCHITECTURE.md §4). */
export type Result<T, E> = { readonly ok: true; readonly value: T } | { readonly ok: false; readonly error: E };

export const Result = Object.freeze({
  success<T>(value: T): Result<T, never> {
    return { ok: true, value };
  },
  failure<E>(error: E): Result<never, E> {
    return { ok: false, error };
  },
});

/** Why a photo could not be opened (US-12). Each kind is one reason the message gives. */
export type PhotoDecodeError =
  /** Not a format the app opens (JPEG, PNG, HEIC where the browser decodes it), whatever its name says. */
  | { readonly kind: "unsupportedFormat" }
  /** A supported format, but the data is truncated or corrupt. */
  | { readonly kind: "damaged" }
  /** Larger than the renderer or projection.md §8 allows; sizes as displayed. */
  | { readonly kind: "tooLarge"; readonly width: number; readonly height: number }
  /** The file no longer exists (a folder neighbour removed since, US-09). */
  | { readonly kind: "missing" }
  /** The file exists but can't be read. */
  | { readonly kind: "noPermission" }
  /** Decoded, but the graphics memory for its pixels couldn't be allocated (projection.md §8). */
  | { readonly kind: "notEnoughMemory" };

/** A decoded photo: its metadata, plus pixels in whatever form the renderer uploads. */
export interface DecodedPhoto<Image> {
  readonly photo: Photo;
  readonly image: Image;
}

/** Port: decodes a photo file, off the main thread (ARCHITECTURE.md §4). `File` is the adapter's
 * file type (the DOM `File`); the core sees it only as a `PhotoFile`. The quick preview decode
 * (projection.md §8) is US-08, phase-04. */
export interface PhotoDecoder<File, Image> {
  /** The full decode, upright, at the photo's displayed size. Never rejects. */
  decode(file: File): Promise<Result<DecodedPhoto<Image>, PhotoDecodeError>>;
}

/** Port: draws what a Viewer shows (projection.md). The core never touches pixels or the GPU. */
export interface PanoramaRenderer<Image, Upload> {
  /** Copies `image` to the GPU. Fails with `notEnoughMemory` or `tooLarge` when it can't, so the
   * open fails like any other (US-12) instead of drawing nothing. Never rejects. */
  upload(image: Image): Promise<Result<Upload, PhotoDecodeError>>;
  /** Replaces what is shown, and its pixels. */
  show(content: ViewerContent, upload: Upload): void;
  /** Draws the current panorama at `view`. */
  draw(view: Viewpoint): void;
}

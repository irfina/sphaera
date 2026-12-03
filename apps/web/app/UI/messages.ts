// User-facing words for why a photo didn't open (US-12), matching the macOS app's
// PhotoDecodeError.message where the platforms agree.
import type { PhotoDecodeError } from "../../core/src/index.ts";
import { maxSide, sizeError } from "../Imaging/DecodeLimits.ts";

/** The alert's title, which names the file. */
export function cantOpenTitle(fileName: string): string {
  return `“${fileName}” can't be opened`;
}

/** Why, in words that say what the user can do about it. `maxTextureSize` is the browser's
 * limit, which is usually what a "too large" photo ran into (phase-03: no tiling yet). */
export function decodeErrorMessage(error: PhotoDecodeError, maxTextureSize: number): string {
  switch (error.kind) {
    case "damaged":
      return "The file is damaged or incomplete.";
    case "missing":
      return "The file is no longer there. It may have been moved or deleted.";
    case "noPermission":
      return "The browser couldn't read this file.";
    case "notEnoughMemory":
      return "There isn't enough graphics memory to show this photo.";
    case "unsupportedFormat":
      return "Sphaera opens JPEG and PNG photos, and HEIC photos in browsers that can decode them.";
    case "tooLarge": {
      const size = `This photo is ${error.width} × ${error.height} pixels.`;
      // Within projection.md §8's limits, it was the browser's texture size that stopped it.
      if (sizeError(error.width, error.height, Infinity) === null) {
        return `${size} This browser shows photos up to ${maxTextureSize} pixels on a side.`;
      }
      return `${size} Sphaera opens photos up to ${maxSide} pixels on a side and ${maxSide} × ${maxSide / 2} pixels in all.`;
    }
  }
}

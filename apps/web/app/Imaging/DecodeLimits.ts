// The sizes a photo may have to open (projection.md §8), checked from the header before decoding.
import type { PhotoDecodeError } from "../../core/src/index.ts";

/** projection.md §8 `MAX_SIDE` and `MAX_PIXELS`, on the displayed size. */
export const maxSide = 32768;
export const maxPixels = 536_870_912;

/** The `tooLarge` error for a displayed size, or null when it opens. `maxTextureSize` is the
 * WebGL2 `MAX_TEXTURE_SIZE`: until tiling (US-08, phase-04) a photo must fit one texture.
 * Every limit is symmetric, so orientation doesn't change the answer. */
export function sizeError(width: number, height: number, maxTextureSize: number): PhotoDecodeError | null {
  const fits =
    width <= maxSide && height <= maxSide && width * height <= maxPixels &&
    width <= maxTextureSize && height <= maxTextureSize;
  return fits ? null : { kind: "tooLarge", width, height };
}

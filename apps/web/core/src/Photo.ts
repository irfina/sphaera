/** The GPano XMP fields the core uses (detection.md §3, camera.md §3). Each is null when absent.
 *
 * Crop fields are kept as the file states them: detection (phase-04) decides whether they form a
 * valid crop, so a damaged crop never stops a photo opening. Non-finite values count as absent. */
export interface GPano {
  readonly projectionType: string | null;
  readonly poseHeadingDegrees: number | null;
  readonly initialViewHeadingDegrees: number | null;
  readonly fullPanoWidthPixels: number | null;
  readonly fullPanoHeightPixels: number | null;
  readonly croppedAreaImageWidthPixels: number | null;
  readonly croppedAreaImageHeightPixels: number | null;
  readonly croppedAreaLeftPixels: number | null;
  readonly croppedAreaTopPixels: number | null;
}

export const GPano = Object.freeze({
  /** Fields left out are null; non-finite numbers become null. */
  create(fields: { readonly [K in keyof GPano]?: GPano[K] | undefined } = {}): GPano {
    const finite = (value: number | null | undefined): number | null =>
      value !== null && value !== undefined && Number.isFinite(value) ? value : null;
    return Object.freeze({
      projectionType: fields.projectionType ?? null,
      poseHeadingDegrees: finite(fields.poseHeadingDegrees),
      initialViewHeadingDegrees: finite(fields.initialViewHeadingDegrees),
      fullPanoWidthPixels: finite(fields.fullPanoWidthPixels),
      fullPanoHeightPixels: finite(fields.fullPanoHeightPixels),
      croppedAreaImageWidthPixels: finite(fields.croppedAreaImageWidthPixels),
      croppedAreaImageHeightPixels: finite(fields.croppedAreaImageHeightPixels),
      croppedAreaLeftPixels: finite(fields.croppedAreaLeftPixels),
      croppedAreaTopPixels: finite(fields.croppedAreaTopPixels),
    });
  },
});

export class PhotoInfoError extends Error {
  readonly reason: "emptyPixelSize";
  constructor(reason: "emptyPixelSize") {
    super(`Invalid photo info: ${reason}`);
    this.name = "PhotoInfoError";
    this.reason = reason;
  }
}

/** What the app knows about a photo file. Pixel sizes are as displayed, after the EXIF
 * orientation is applied (detection.md §5). Byte size, capture date and camera model are
 * US-11 (phase-04). */
export interface PhotoInfo {
  readonly fileName: string;
  readonly pixelWidth: number;
  readonly pixelHeight: number;
  readonly gpano: GPano | null;
}

export const PhotoInfo = Object.freeze({
  /** Throws `PhotoInfoError` unless both pixel sides are whole numbers greater than zero. */
  create(fileName: string, pixelWidth: number, pixelHeight: number, gpano: GPano | null = null): PhotoInfo {
    if (!Number.isInteger(pixelWidth) || !Number.isInteger(pixelHeight) || pixelWidth <= 0 || pixelHeight <= 0) {
      throw new PhotoInfoError("emptyPixelSize");
    }
    return Object.freeze({ fileName, pixelWidth, pixelHeight, gpano });
  },
});

/** The core's handle on a photo file. The core can't name the DOM's `File` (ARCHITECTURE.md §2),
 * so it needs only a name; a `File` satisfies this, and adapters pass the `File` itself. */
export interface PhotoFile {
  readonly name: string;
}

/** A file reference plus its decoded size and metadata. Immutable. */
export interface Photo {
  readonly file: PhotoFile;
  readonly info: PhotoInfo;
}

export const Photo = Object.freeze({
  create(file: PhotoFile, info: PhotoInfo): Photo {
    return Object.freeze({ file, info });
  },
});

/** How a panorama's pixels map onto the sphere (projection.md §1). Partial panoramas, with
 * their crop area, are US-07 (phase-04). */
export type Projection = { readonly kind: "full" };

export const Projection = Object.freeze({
  full: Object.freeze({ kind: "full" }) as Projection,
});

/** A Photo shown as a panorama. In this phase every opened photo is one, with a full projection;
 * detection (US-06) is phase-04. */
export interface Panorama {
  readonly photo: Photo;
  readonly projection: Projection;
}

export const Panorama = Object.freeze({
  create(photo: Photo, projection: Projection): Panorama {
    return Object.freeze({ photo, projection });
  },
});

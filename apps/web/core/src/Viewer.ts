import { Camera, Inertia } from "./Camera.ts";
import { DragTracker } from "./DragTracker.ts";
import { Panorama, Projection, type Photo, type PhotoFile } from "./Photo.ts";
import type { PhotoDecodeError, Result } from "./Ports.ts";
import type { Viewpoint, ViewSize } from "./Viewpoint.ts";

/** What a viewer shows once a photo has opened. Flat photos (detection.md §2) join in phase-04. */
export type ViewerContent = { readonly kind: "panorama"; readonly panorama: Panorama };

export type ViewerState =
  | { readonly kind: "empty" }
  /** Holds the file being opened (phase-01 deviation: the file reference, not a Photo). */
  | { readonly kind: "loading"; readonly file: PhotoFile }
  | { readonly kind: "showing"; readonly content: ViewerContent };

/** Identifies one `open` call, so a late result from an earlier open is ignored. */
export interface LoadRequest {
  readonly id: number;
  readonly file: PhotoFile;
}

/** Input the adapter turns platform events into. Times are in seconds on one consistent clock;
 * sizes are CSS pixels. Arrow and "+"/"−" keys (US-04) join in phase-04. */
export type ViewerIntent =
  | { readonly kind: "dragBegan"; readonly time: number }
  | { readonly kind: "dragMoved"; readonly dx: number; readonly dy: number; readonly time: number; readonly viewSize: ViewSize }
  | { readonly kind: "dragEnded"; readonly time: number }
  /** Wheel or scroll zoom in notches; positive zooms in (camera.md §6). */
  | { readonly kind: "wheel"; readonly notches: number }
  | { readonly kind: "pinch"; readonly scale: number }
  | { readonly kind: "reset" }
  /** One animation frame of `dt` seconds; advances inertia. */
  | { readonly kind: "tick"; readonly dt: number };

/** The one open-photo session in a tab (ARCHITECTURE.md §3). All view changes go through it.
 *
 * Transitions are synchronous: the adapter decodes between `open` and `finishLoading`, so no
 * transition spans an `await`. */
export class Viewer {
  /** The newest open, until its result arrives. */
  #pending: LoadRequest | null = null;
  #nextRequestId = 0;
  #content: ViewerContent | null = null;
  #view: Viewpoint | null = null;
  #viewSize: ViewSize | null = null;
  #inertia: Inertia = Inertia.none;
  #drag: DragTracker | null = null;
  #lastLoadError: PhotoDecodeError | null = null;

  get state(): ViewerState {
    if (this.#pending) return { kind: "loading", file: this.#pending.file };
    if (this.#content) return { kind: "showing", content: this.#content };
    return { kind: "empty" };
  }

  get content(): ViewerContent | null {
    return this.#content;
  }

  get panorama(): Panorama | null {
    return this.#content?.panorama ?? null;
  }

  get photo(): Photo | null {
    return this.#content?.panorama.photo ?? null;
  }

  /** The current view. Null with no photo. */
  get view(): Viewpoint | null {
    return this.#view;
  }

  /** The latest view size, from a drag. Null until the adapter reports one. */
  get viewSize(): ViewSize | null {
    return this.#viewSize;
  }

  get inertia(): Inertia {
    return this.#inertia;
  }

  /** The error from the most recent failed load, cleared by the next `open`. */
  get lastLoadError(): PhotoDecodeError | null {
    return this.#lastLoadError;
  }

  /** True while the view changes without input, so the adapter keeps sending `tick`. */
  get isAnimating(): boolean {
    return this.#view !== null && Inertia.isActive(this.#inertia);
  }

  /** File › Open or drop (US-01): starts loading a photo. The previous photo, if any, stays
   * visible and usable until the result arrives. */
  open(file: PhotoFile): LoadRequest {
    this.#nextRequestId += 1;
    const request: LoadRequest = Object.freeze({ id: this.#nextRequestId, file });
    this.#pending = request;
    this.#lastLoadError = null;
    this.#inertia = Inertia.none;
    this.#drag = null;
    return request;
  }

  /** Completes `request`. A failure keeps what was shown before (US-12). Returns false for a
   * stale request, which is ignored. */
  finishLoading(request: LoadRequest, result: Result<Photo, PhotoDecodeError>): boolean {
    if (this.#pending === null || request.id !== this.#pending.id) return false;
    this.#pending = null;
    if (result.ok) {
      // Detection (US-06) is phase-04: every photo opens as a full panorama.
      const panorama = Panorama.create(result.value, Projection.full);
      this.#content = { kind: "panorama", panorama };
      this.#resetView(panorama);
    } else {
      this.#lastLoadError = result.error;
    }
    return true;
  }

  #resetView(panorama: Panorama): void {
    this.#view = Camera.defaultView(panorama);
    this.#inertia = Inertia.none;
    this.#drag = null;
  }

  apply(intent: ViewerIntent): void {
    // The size is tracked even with nothing shown, like the macOS core.
    if (intent.kind === "dragMoved") this.#viewSize = intent.viewSize;
    const panorama = this.panorama;
    const current = this.#view;
    if (!panorama || !current) return;

    switch (intent.kind) {
      case "dragBegan":
        this.#inertia = Inertia.none;
        this.#drag = new DragTracker();
        break;
      case "dragMoved":
        // A move without a begin (a missed pointerdown) still starts a drag.
        if (!this.#drag) {
          this.#inertia = Inertia.none;
          this.#drag = new DragTracker();
        }
        this.#drag.record(intent.dx, intent.dy, intent.time, current, intent.viewSize);
        this.#view = Camera.drag(current, intent.dx, intent.dy, intent.viewSize);
        break;
      case "dragEnded": {
        const velocity = this.#drag?.releaseVelocity(intent.time) ?? null;
        if (velocity) this.#inertia = Inertia.create(velocity);
        this.#drag = null;
        break;
      }
      case "wheel":
        // Zooming does not cancel inertia (camera.md §5).
        this.#view = Camera.zoomNotches(current, intent.notches);
        break;
      case "pinch":
        this.#view = Camera.zoomPinch(current, intent.scale);
        break;
      case "reset":
        this.#resetView(panorama);
        break;
      case "tick": {
        const step = Camera.inertiaStep(current, this.#inertia, intent.dt);
        this.#view = step.view;
        this.#inertia = step.inertia;
        break;
      }
    }
  }
}

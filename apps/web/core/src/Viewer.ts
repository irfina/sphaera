import { Camera, Inertia } from "./Camera.ts";
import { DragTracker } from "./DragTracker.ts";
import { KeyDirection, type ArrowKey, type KeyZoom } from "./Keyboard.ts";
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
 * sizes are CSS pixels. */
export type ViewerIntent =
  | { readonly kind: "dragBegan"; readonly time: number }
  | { readonly kind: "dragMoved"; readonly dx: number; readonly dy: number; readonly time: number; readonly viewSize: ViewSize }
  | { readonly kind: "dragEnded"; readonly time: number }
  /** Wheel or scroll zoom in notches; positive zooms in (camera.md §6). */
  | { readonly kind: "wheel"; readonly notches: number }
  | { readonly kind: "pinch"; readonly scale: number }
  | { readonly kind: "reset" }
  /** An arrow key went down (camera.md §7). Key repeats are ignored; turning happens on `tick`. */
  | { readonly kind: "arrowKeyDown"; readonly key: ArrowKey }
  | { readonly kind: "arrowKeyUp"; readonly key: ArrowKey }
  /** One "+" or "−" key-down event, including key repeats (camera.md §7). */
  | { readonly kind: "keyZoom"; readonly zoom: KeyZoom }
  /** The view's size in CSS pixels changed. A partial panorama is constrained again (camera.md
   * §10) once coverage arrives (phase-04 T3). */
  | { readonly kind: "resized"; readonly viewSize: ViewSize }
  /** One animation frame of `dt` seconds; advances inertia and held arrow keys. The first `dt`
   * after a key-down is measured from the key-down event. */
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
  /** Arrow keys held now. Kept across opens, since the keys are still physically down. */
  readonly #heldArrowKeys = new Set<ArrowKey>();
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

  /** The latest view size, from `resized` or a drag. Null until the adapter reports one. */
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

  /** Arrow keys held now, as a copy. */
  get heldArrowKeys(): ReadonlySet<ArrowKey> {
    return new Set(this.#heldArrowKeys);
  }

  /** True while the view changes without input, so the adapter keeps sending `tick`. */
  get isAnimating(): boolean {
    return this.#view !== null && (Inertia.isActive(this.#inertia) || this.isKeyTurning);
  }

  /** True while arrow keys turn the view. */
  get isKeyTurning(): boolean {
    return this.#view !== null && !KeyDirection.fromHeld(this.#heldArrowKeys).isNone;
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
    // Key state and size are tracked even with nothing shown, so a key released while loading
    // isn't stuck and the first photo opens with the right size, like the macOS core.
    switch (intent.kind) {
      case "arrowKeyDown":
        this.#heldArrowKeys.add(intent.key);
        break;
      case "arrowKeyUp":
        this.#heldArrowKeys.delete(intent.key);
        break;
      case "resized":
      case "dragMoved":
        this.#viewSize = intent.viewSize;
        break;
    }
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
      case "arrowKeyDown":
        // Pressing an arrow key cancels drag inertia (camera.md §7).
        this.#inertia = Inertia.none;
        break;
      case "arrowKeyUp":
        // Releasing stops at once: there is no keyboard inertia.
        break;
      case "keyZoom":
        // Zooming does not cancel inertia (camera.md §5).
        this.#view = Camera.keyZoom(current, intent.zoom);
        break;
      case "resized":
        // Only a partial panorama is constrained by size (camera.md §10, phase-04 T3).
        break;
      case "tick": {
        const turned = Camera.keyTurn(current, KeyDirection.fromHeld(this.#heldArrowKeys), intent.dt);
        const step = Camera.inertiaStep(turned, this.#inertia, intent.dt);
        this.#view = step.view;
        this.#inertia = step.inertia;
        break;
      }
    }
  }
}

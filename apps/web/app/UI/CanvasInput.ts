// Turns pointer, wheel, pinch and double-click events on the canvas into Viewer intents
// (US-02, US-03, US-05), the web counterpart of the macOS InteractivePanoramaView. Every
// intent goes through the page, which applies it and mirrors the Viewer; the page also runs
// inertia while the core says it is animating.
import { ViewSize, type ViewerIntent } from "../../core/src/index.ts";
import { InputMapping } from "./InputMapping.ts";

/** What the canvas input needs from the page. */
export interface InputTarget {
  /** True when there is a view to turn: drag, zoom and reset do nothing otherwise. */
  readonly hasView: boolean;
  apply(intent: ViewerIntent): void;
  /** Starts ticking inertia, if the core is animating, with the first tick timed from `time`
   * (milliseconds, the clock of `event.timeStamp` and `requestAnimationFrame`). */
  animateFrom(time: number): void;
}

/** Safari's trackpad pinch events (not in the DOM typings). */
interface GestureEvent extends UIEvent {
  readonly scale: number;
}

/** Event times are milliseconds; the core's are seconds on the same clock (STATE.md). */
const seconds = (event: Event): number => event.timeStamp / 1000;

export class CanvasInput {
  readonly #canvas: HTMLCanvasElement;
  readonly #target: InputTarget;
  #drag: { pointerId: number; x: number; y: number } | null = null;
  /** Safari's cumulative gesture scale at the previous event, while a pinch is under way. */
  #gestureScale: number | null = null;

  constructor(canvas: HTMLCanvasElement, target: InputTarget) {
    this.#canvas = canvas;
    this.#target = target;
    canvas.addEventListener("pointerdown", (event) => this.#pointerDown(event));
    canvas.addEventListener("pointermove", (event) => this.#pointerMove(event));
    canvas.addEventListener("pointerup", (event) => this.#pointerUp(event));
    // The browser took the pointer (a system gesture): end the drag as a release would.
    canvas.addEventListener("pointercancel", (event) => this.#pointerUp(event));
    canvas.addEventListener("dblclick", (event) => this.#doubleClick(event));

    // camera.md §6 "one event, one step": every wheel and gesture event is the page's, so the
    // page itself never scrolls or zooms. Listening on the window catches them over the menu
    // bar and the empty state too; only those over the canvas zoom.
    window.addEventListener("wheel", (event) => this.#wheel(event), { passive: false });
    window.addEventListener("gesturestart", (event) => this.#gestureStart(event as GestureEvent));
    window.addEventListener("gesturechange", (event) => this.#gestureChange(event as GestureEvent));
    window.addEventListener("gestureend", (event) => this.#gestureEnd(event));
  }

  get isDragging(): boolean {
    return this.#drag !== null;
  }

  // MARK: Drag

  #pointerDown(event: PointerEvent): void {
    if (event.button !== 0 || !event.isPrimary || this.#drag || !this.#target.hasView) return;
    event.preventDefault();
    this.#canvas.setPointerCapture(event.pointerId);
    this.#drag = { pointerId: event.pointerId, x: event.clientX, y: event.clientY };
    this.#canvas.classList.add("dragging");
    this.#target.apply({ kind: "dragBegan", time: seconds(event) });
  }

  #pointerMove(event: PointerEvent): void {
    const drag = this.#drag;
    if (!drag || event.pointerId !== drag.pointerId) return;
    const { dx, dy } = InputMapping.dragDelta(drag, { x: event.clientX, y: event.clientY });
    drag.x = event.clientX;
    drag.y = event.clientY;
    if (dx === 0 && dy === 0) return;
    // camera.md §4: the canvas's size in CSS pixels, not its backing size.
    const rect = this.#canvas.getBoundingClientRect();
    const viewSize = ViewSize.create(rect.width, rect.height);
    if (!viewSize) return;
    this.#target.apply({ kind: "dragMoved", dx, dy, time: seconds(event), viewSize });
  }

  #pointerUp(event: PointerEvent): void {
    const drag = this.#drag;
    if (!drag || event.pointerId !== drag.pointerId) return;
    this.#drag = null;
    this.#canvas.classList.remove("dragging");
    if (this.#canvas.hasPointerCapture(event.pointerId)) this.#canvas.releasePointerCapture(event.pointerId);
    this.#target.apply({ kind: "dragEnded", time: seconds(event) });
    this.#target.animateFrom(event.timeStamp);
  }

  // MARK: Reset

  /** US-05: double-click resets, like View › Reset View and "0". */
  #doubleClick(event: MouseEvent): void {
    if (event.button !== 0 || !this.#target.hasView) return;
    event.preventDefault();
    this.#target.apply({ kind: "reset" });
  }

  // MARK: Zoom

  #wheel(event: WheelEvent): void {
    event.preventDefault();
    if (event.target !== this.#canvas || !this.#target.hasView) return;
    // Safari sends a pinch as gesture events; a ctrl-wheel during one must not zoom twice.
    if (event.ctrlKey && this.#gestureScale !== null) return;
    const intent = InputMapping.wheelIntent(event);
    if (intent) this.#target.apply(intent);
  }

  #gestureStart(event: GestureEvent): void {
    event.preventDefault();
    this.#gestureScale = event.target === this.#canvas ? 1 : null;
  }

  #gestureChange(event: GestureEvent): void {
    event.preventDefault();
    const previous = this.#gestureScale;
    if (previous === null || !this.#target.hasView) return;
    const scale = InputMapping.gestureScale(event.scale, previous);
    if (scale === null) return;
    this.#gestureScale = event.scale;
    this.#target.apply({ kind: "pinch", scale });
  }

  #gestureEnd(event: Event): void {
    event.preventDefault();
    this.#gestureScale = null;
  }
}

// The page around one Viewer (the web counterpart of the macOS ViewerModel): File › Open and
// drop end in `open`, which decodes, uploads and completes the core's load; the page then
// mirrors the Viewer's state in the title, the empty state and the menus. No viewing logic
// here: views come from the core and go to the renderer as they are.
import { Result, type PhotoDecodeError, type Viewer } from "../../core/src/index.ts";
import type { WorkerPhotoDecoder } from "../Imaging/WorkerPhotoDecoder.ts";
import type { WebGLPanoramaRenderer } from "../Rendering/WebGLPanoramaRenderer.ts";
import type { FileOpening } from "../Files/FileOpening.ts";
import type { MenuBar, MenuCommand } from "./MenuBar.ts";
import { cantOpenTitle, decodeErrorMessage } from "./messages.ts";

export interface PageElements {
  readonly root: HTMLElement;
  readonly emptyTitle: HTMLElement;
  readonly emptyHint: HTMLElement;
  readonly alert: HTMLDialogElement;
  readonly alertTitle: HTMLElement;
  readonly alertMessage: HTMLElement;
}

export class ViewerPage {
  readonly viewer: Viewer;
  readonly renderer: WebGLPanoramaRenderer | null;
  readonly #decoder: WorkerPhotoDecoder | null;
  readonly #elements: PageElements;
  #menu: MenuBar | null = null;
  #files: FileOpening | null = null;
  #fadeAllowed: boolean | null = null;

  constructor(
    viewer: Viewer,
    renderer: WebGLPanoramaRenderer | null,
    decoder: WorkerPhotoDecoder | null,
    elements: PageElements,
  ) {
    this.viewer = viewer;
    this.renderer = renderer;
    this.#decoder = decoder;
    this.#elements = elements;
  }

  /** The menu and file input are made after the page, since their callbacks lead back here. */
  connect(menu: MenuBar, files: FileOpening): void {
    this.#menu = menu;
    this.#files = files;
    if (!this.renderer) {
      // Without WebGL2 nothing can be shown, so say so instead of offering to open.
      this.#elements.emptyTitle.textContent = "Sphaera can't show photos in this browser";
      this.#elements.emptyHint.textContent = "It needs WebGL2, which this browser doesn't have or has turned off.";
    }
    this.#sync();
  }

  get isAlertOpen(): boolean {
    return this.#elements.alert.open;
  }

  command(command: MenuCommand): void {
    switch (command) {
      case "open":
        this.#files?.choose();
        break;
      case "reset":
        this.viewer.apply({ kind: "reset" });
        this.#sync();
        break;
    }
  }

  /** File › Open and drop both end here (US-01). The new photo replaces the current one in its
   * default view; a failure keeps the current one and says why (US-12). Pixels go to the GPU
   * before the core switches, so a photo the GPU can't hold fails like any other open. */
  async open(file: File): Promise<void> {
    const decoder = this.#decoder;
    const renderer = this.renderer;
    if (!decoder || !renderer) return;
    const request = this.viewer.open(file);
    this.#sync();

    const decoded = await decoder.decode(file);
    let failure: PhotoDecodeError | null = decoded.ok ? null : decoded.error;
    if (decoded.ok) {
      const uploaded = await renderer.upload(decoded.value.image);
      if (!uploaded.ok) {
        decoded.value.image.close();
        failure = uploaded.error;
      } else if (this.viewer.finishLoading(request, Result.success(decoded.value.photo))) {
        renderer.show(this.viewer.content!, uploaded.value);
      } else {
        renderer.release(uploaded.value); // a later open has taken over
      }
    }
    if (failure && this.viewer.finishLoading(request, Result.failure(failure))) {
      this.#showAlert(cantOpenTitle(file.name), decodeErrorMessage(failure, renderer.maxTextureSize));
    }
    this.#sync();
  }

  #showAlert(title: string, message: string): void {
    const { alert, alertTitle, alertMessage } = this.#elements;
    alertTitle.textContent = title;
    alertMessage.textContent = message;
    if (!alert.open) alert.showModal();
  }

  /** Mirrors the Viewer: title, empty state, menus, and the view the renderer draws. */
  #sync(): void {
    const { viewer } = this;
    const state = viewer.state;
    const photo = viewer.photo;
    const { root, emptyTitle, emptyHint } = this.#elements;

    root.dataset["state"] = photo ? "showing" : "empty";
    root.dataset["loading"] = state.kind === "loading" ? "yes" : "no";
    document.title = photo ? photo.info.fileName : "Sphaera";

    if (this.renderer) {
      // Opening the first photo: the prompt says what is happening instead.
      if (state.kind === "loading" && !photo) {
        emptyTitle.textContent = `Opening “${state.file.name}”…`;
        emptyHint.textContent = "";
      } else {
        emptyTitle.textContent = "Open a 360° photo";
        emptyHint.textContent = "Choose File › Open, or drop a photo here.";
      }
    }

    this.#menu?.setEnabled("open", this.renderer !== null);
    this.#menu?.setEnabled("reset", viewer.view !== null);
    const fadeAllowed = photo !== null;
    if (fadeAllowed !== this.#fadeAllowed) {
      this.#fadeAllowed = fadeAllowed;
      this.#menu?.setFadeAllowed(fadeAllowed);
    }

    if (viewer.view) this.renderer?.draw(viewer.view);
  }
}

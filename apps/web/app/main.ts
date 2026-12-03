// Entry point of the web app: builds the Viewer, the renderer, the decoder and the page, and
// connects them. Input on the canvas (drag, wheel, pinch, double-click) is phase-03 T7.
import { Viewer } from "../core/src/index.ts";
import { FileOpening } from "./Files/FileOpening.ts";
import { WorkerPhotoDecoder } from "./Imaging/WorkerPhotoDecoder.ts";
import { WebGLPanoramaRenderer } from "./Rendering/WebGLPanoramaRenderer.ts";
import { MenuBar } from "./UI/MenuBar.ts";
import { ViewerPage } from "./UI/ViewerPage.ts";

const byId = <T extends HTMLElement>(id: string): T => document.getElementById(id) as T;

const renderer = WebGLPanoramaRenderer.create(byId<HTMLCanvasElement>("view"));
const decoder = renderer ? new WorkerPhotoDecoder({ maxTextureSize: renderer.maxTextureSize }) : null;

const page = new ViewerPage(new Viewer(), renderer, decoder, {
  root: document.documentElement,
  emptyTitle: byId("empty-title"),
  emptyHint: byId("empty-hint"),
  alert: byId<HTMLDialogElement>("alert"),
  alertTitle: byId("alert-title"),
  alertMessage: byId("alert-message"),
});
const menu = new MenuBar(byId("menubar"), (command) => page.command(command), () => !page.isAlertOpen);
const files = new FileOpening(byId<HTMLInputElement>("open-input"), byId("drop-target"), (file) => void page.open(file));
page.connect(menu, files);

// The empty state's own Open… button.
byId("empty-open").addEventListener("click", () => page.command("open"));

// For tests and debugging: the page's objects. Nothing reads them in the app itself.
(window as unknown as { sphaera: unknown }).sphaera = { page, viewer: page.viewer, renderer, menu };

document.documentElement.dataset["webgl2"] = renderer ? "yes" : "no";
document.documentElement.dataset["ready"] = "yes";

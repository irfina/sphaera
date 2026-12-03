// How a photo reaches the app (US-01): File › Open through a hidden file input, or a file
// dropped anywhere on the page. Both hand one File to the same callback. Folders and several
// files (US-09 web scenarios) are phase-04; for now the first file is the one that opens.

export class FileOpening {
  readonly #input: HTMLInputElement;
  readonly #onFile: (file: File) => void;

  /** `dropTarget` is shown while files are dragged over the page. */
  constructor(input: HTMLInputElement, dropTarget: HTMLElement, onFile: (file: File) => void) {
    this.#input = input;
    this.#onFile = onFile;

    input.addEventListener("change", () => {
      const file = input.files?.[0];
      // Cleared, so choosing the same file again still fires "change".
      input.value = "";
      if (file) onFile(file);
    });

    // dragenter and dragleave fire for every child crossed; counting them tells when the drag
    // really leaves the page.
    let depth = 0;
    const carriesFiles = (event: DragEvent) => event.dataTransfer?.types.includes("Files") ?? false;
    window.addEventListener("dragenter", (event) => {
      if (!carriesFiles(event)) return;
      event.preventDefault();
      depth += 1;
      dropTarget.hidden = false;
    });
    window.addEventListener("dragover", (event) => {
      if (!carriesFiles(event)) return;
      // Without this the browser would open the dropped file itself, replacing the app.
      event.preventDefault();
      event.dataTransfer!.dropEffect = "copy";
    });
    window.addEventListener("dragleave", (event) => {
      if (!carriesFiles(event)) return;
      depth = Math.max(0, depth - 1);
      if (depth === 0) dropTarget.hidden = true;
    });
    window.addEventListener("drop", (event) => {
      depth = 0;
      dropTarget.hidden = true;
      const file = event.dataTransfer?.files[0];
      if (!file) return;
      event.preventDefault();
      // Any file is accepted, so an unsupported one gets a message instead of nothing (US-12).
      onFile(file);
    });
  }

  /** Shows the browser's file chooser. Must run from a user gesture (a click or a key). */
  choose(): void {
    this.#input.click();
  }
}

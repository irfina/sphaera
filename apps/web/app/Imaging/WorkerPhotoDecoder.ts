// The browser adapter for the core's PhotoDecoder port (ARCHITECTURE.md §1 "Web app"): decodes
// in a module worker and builds the core's Photo around the caller's own File.
import {
  Photo,
  PhotoInfo,
  Result,
  type DecodedPhoto,
  type PhotoDecodeError,
  type PhotoDecoder,
} from "../../core/src/index.ts";
import type { DecodeReply, DecodeRequest } from "./decodeWorker.ts";

type Outcome = Result<DecodedPhoto<ImageBitmap>, PhotoDecodeError>;

export class WorkerPhotoDecoder implements PhotoDecoder<File, ImageBitmap> {
  readonly #maxTextureSize: number;
  #worker: Worker | null = null;
  #nextId = 0;
  readonly #pending = new Map<number, { file: File; resolve: (outcome: Outcome) => void }>();

  /** `maxTextureSize` is the renderer's WebGL2 `MAX_TEXTURE_SIZE` (projection.md §11). */
  constructor(options: { maxTextureSize: number }) {
    this.#maxTextureSize = options.maxTextureSize;
  }

  /** Never rejects. The caller owns the returned ImageBitmap and closes it when done, including
   * when the Viewer ignores the result as stale. */
  decode(file: File): Promise<Outcome> {
    const id = ++this.#nextId;
    return new Promise((resolve) => {
      this.#pending.set(id, { file, resolve });
      const request: DecodeRequest = { id, file, maxTextureSize: this.#maxTextureSize };
      this.#ensureWorker().postMessage(request);
    });
  }

  /** Stops the worker; decodes still running finish as `damaged`. */
  dispose(): void {
    this.#failAll();
  }

  #ensureWorker(): Worker {
    if (this.#worker) return this.#worker;
    const worker = new Worker(new URL("./decodeWorker.js", import.meta.url), { type: "module" });
    worker.onmessage = (event: MessageEvent<DecodeReply>) => this.#receive(event.data);
    // A worker that fails to load or crashes would leave every pending decode waiting forever.
    worker.onerror = (event) => {
      event.preventDefault();
      this.#failAll();
    };
    worker.onmessageerror = () => this.#failAll();
    this.#worker = worker;
    return worker;
  }

  #receive(reply: DecodeReply): void {
    const pending = this.#pending.get(reply.id);
    if (!pending) {
      if (reply.ok) reply.bitmap.close();
      return;
    }
    this.#pending.delete(reply.id);
    if (!reply.ok) {
      pending.resolve(Result.failure(reply.error));
      return;
    }
    let info: PhotoInfo;
    try {
      info = PhotoInfo.create(pending.file.name, reply.info.width, reply.info.height, reply.info.gpano);
    } catch {
      reply.bitmap.close();
      pending.resolve(Result.failure({ kind: "damaged" }));
      return;
    }
    pending.resolve(Result.success({ photo: Photo.create(pending.file, info), image: reply.bitmap }));
  }

  #failAll(): void {
    this.#worker?.terminate();
    this.#worker = null;
    for (const { resolve } of this.#pending.values()) resolve(Result.failure({ kind: "damaged" }));
    this.#pending.clear();
  }
}

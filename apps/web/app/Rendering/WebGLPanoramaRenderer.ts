// The WebGL2 adapter for the core's PanoramaRenderer port (ARCHITECTURE.md §1 "Web app"): one
// full-screen triangle whose fragment shader follows shared/spec/projection.md, ported from the
// macOS Panorama.metal (projection.md §11 lists the WebGL2 differences).
//
// Drawing is on demand: `show`, a changed Viewpoint or a resize schedules one animation frame,
// and nothing runs while the view is still. While inertia runs, the caller's per-frame `draw`
// calls carry a new Viewpoint each time.
import {
  Result,
  type PanoramaRenderer,
  type PhotoDecodeError,
  type ViewerContent,
  type Viewpoint,
} from "../../core/src/index.ts";
import { fullScreenVertex, maxProjectedPoints, panoramaFragment, projectPointsFragment } from "./panoramaShaders.ts";

/** projection.md §5 `MAX_ANISOTROPY`. */
const maxAnisotropy = 16;
/** projection.md §10 `BACKGROUND`, sRGB (31, 31, 31), written as is (§11). */
const backgroundSRGB = 31 / 255;
/** The whole sphere as a §6 crop area, in radians: lonMin, lonSpan, latMax, latSpan. */
const fullSphere: CropRadians = [-Math.PI, 2 * Math.PI, Math.PI / 2, Math.PI];

type CropRadians = readonly [number, number, number, number];

/** A §6 crop area in degrees, for the projection test hook. */
export interface CropDegrees {
  readonly lonMin: number;
  readonly lonSpan: number;
  readonly latMax: number;
  readonly latSpan: number;
}

/** A photo copied to the GPU. It keeps the decoded image: the browser can drop the WebGL
 * context at any time, and the photo is then uploaded again from it (projection.md §11). */
export class PanoramaUpload {
  readonly image: ImageBitmap;
  readonly width: number;
  readonly height: number;

  constructor(image: ImageBitmap) {
    this.image = image;
    this.width = image.width;
    this.height = image.height;
  }
}

/** The texture behind an upload, and the context it was made in; replaced after a context loss. */
const textures = new WeakMap<PanoramaUpload, { texture: WebGLTexture; context: number }>();

interface PanoramaProgram {
  program: WebGLProgram;
  yaw: WebGLUniformLocation | null;
  pitch: WebGLUniformLocation | null;
  tanH: WebGLUniformLocation | null;
  tanV: WebGLUniformLocation | null;
  viewSize: WebGLUniformLocation | null;
  crop: WebGLUniformLocation | null;
}

interface Resources {
  panorama: PanoramaProgram & {
    image: WebGLUniformLocation | null;
    imageSize: WebGLUniformLocation | null;
    background: WebGLUniformLocation | null;
  };
  /** Built on first use: only tests need it. */
  projectPoints: (PanoramaProgram & { points: WebGLUniformLocation | null }) | null;
  vertexArray: WebGLVertexArrayObject;
  anisotropy: { ext: EXT_texture_filter_anisotropic; level: number } | null;
}

export interface RendererOptions {
  /** Lowers the GPU's `MAX_TEXTURE_SIZE`, so tests can exercise the "too large" path. */
  readonly maxTextureSize?: number;
}

export class WebGLPanoramaRenderer implements PanoramaRenderer<ImageBitmap, PanoramaUpload> {
  readonly canvas: HTMLCanvasElement;
  readonly #gl: WebGL2RenderingContext;
  readonly #maxTextureSize: number;
  #resources: Resources | null;
  /** Counts contexts: a texture made in an earlier one is gone. */
  #context = 0;
  #lost = false;

  #shown: PanoramaUpload | null = null;
  #content: ViewerContent | null = null;
  #view: Viewpoint | null = null;

  #frameRequest: number | null = null;
  #framesDrawn = 0;
  readonly #resizeObserver: ResizeObserver;
  readonly #listeners: [string, (event: Event) => void][];

  /** Null when the browser has no WebGL2, or the shaders don't compile there. */
  static create(canvas: HTMLCanvasElement, options: RendererOptions = {}): WebGLPanoramaRenderer | null {
    const gl = canvas.getContext("webgl2", {
      alpha: false,
      antialias: false,
      depth: false,
      stencil: false,
      premultipliedAlpha: false,
      preserveDrawingBuffer: false,
    });
    if (!gl) return null;
    const resources = createResources(gl);
    if (!resources) return null;
    return new WebGLPanoramaRenderer(canvas, gl, resources, options);
  }

  private constructor(canvas: HTMLCanvasElement, gl: WebGL2RenderingContext, resources: Resources, options: RendererOptions) {
    this.canvas = canvas;
    this.#gl = gl;
    this.#resources = resources;
    const limit = gl.getParameter(gl.MAX_TEXTURE_SIZE) as number;
    this.#maxTextureSize = Math.min(limit, options.maxTextureSize ?? limit);

    // projection.md §11 "Context loss": preventDefault lets the browser restore the context.
    this.#listeners = [
      ["webglcontextlost", (event) => this.#contextLost(event)],
      ["webglcontextrestored", () => this.#contextRestored()],
    ];
    for (const [type, listener] of this.#listeners) canvas.addEventListener(type, listener);

    // The drawing buffer follows the canvas's size in device pixels.
    this.#resizeObserver = new ResizeObserver((entries) => {
      for (const entry of entries) this.#resize(entry);
    });
    try {
      this.#resizeObserver.observe(canvas, { box: "device-pixel-content-box" });
    } catch {
      this.#resizeObserver.observe(canvas); // WebKit has no device-pixel-content-box
    }
  }

  /** T of projection.md §8: the decoder rejects photos larger than this (phase-03: no tiling). */
  get maxTextureSize(): number {
    return this.#maxTextureSize;
  }

  /** The anisotropy level in use, or 0 without `EXT_texture_filter_anisotropic`. */
  get anisotropy(): number {
    return this.#resources?.anisotropy?.level ?? 0;
  }

  /** Frames drawn since creation; tests check that nothing draws while the view is still. */
  get framesDrawn(): number {
    return this.#framesDrawn;
  }

  get isContextLost(): boolean {
    return this.#lost;
  }

  // MARK: PanoramaRenderer

  /** Copies the image into a mipmapped sRGB texture. Never rejects. While the context is lost,
   * the copy waits for its return. */
  upload(image: ImageBitmap): Promise<Result<PanoramaUpload, PhotoDecodeError>> {
    const { width, height } = image;
    if (width > this.#maxTextureSize || height > this.#maxTextureSize) {
      return Promise.resolve(Result.failure({ kind: "tooLarge", width, height }));
    }
    const upload = new PanoramaUpload(image);
    if (!this.#lost) {
      const error = this.#makeTexture(upload);
      if (error) return Promise.resolve(Result.failure(error));
    }
    return Promise.resolve(Result.success(upload));
  }

  /** Replaces what is shown. The renderer then owns `upload`: it frees the previous one, its
   * texture and its ImageBitmap. */
  show(content: ViewerContent, upload: PanoramaUpload): void {
    if (this.#shown && this.#shown !== upload) this.release(this.#shown);
    this.#shown = upload;
    this.#content = content;
    this.#requestFrame();
  }

  draw(view: Viewpoint): void {
    if (this.#view && this.#view.equals(view)) return;
    this.#view = view;
    this.#requestFrame();
  }

  /** Frees an upload that won't be shown, such as a stale load's (Viewer.finishLoading false). */
  release(upload: PanoramaUpload): void {
    const entry = textures.get(upload);
    if (entry && entry.context === this.#context && !this.#lost) this.#gl.deleteTexture(entry.texture);
    textures.delete(upload);
    upload.image.close();
    if (this.#shown === upload) {
      this.#shown = null;
      this.#content = null;
      this.#requestFrame();
    }
  }

  dispose(): void {
    if (this.#frameRequest !== null) cancelAnimationFrame(this.#frameRequest);
    this.#frameRequest = null;
    this.#resizeObserver.disconnect();
    for (const [type, listener] of this.#listeners) this.canvas.removeEventListener(type, listener);
    if (this.#shown) this.release(this.#shown);
  }

  // MARK: Drawing

  #requestFrame(): void {
    if (this.#frameRequest !== null) return;
    this.#frameRequest = requestAnimationFrame(() => {
      this.#frameRequest = null;
      this.#drawFrame();
    });
  }

  #drawFrame(): void {
    if (this.#lost) return;
    const gl = this.#gl;
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    this.#render(this.#view, gl.drawingBufferWidth, gl.drawingBufferHeight);
    this.#framesDrawn += 1;
  }

  /** Draws the shown panorama at `view` into the bound framebuffer; black with nothing to show. */
  #render(view: Viewpoint | null, width: number, height: number): void {
    const gl = this.#gl;
    const resources = this.#resources;
    gl.viewport(0, 0, width, height);
    gl.clearColor(0, 0, 0, 1);
    gl.clear(gl.COLOR_BUFFER_BIT);
    const upload = this.#shown;
    if (!resources || !upload || !this.#content || !view || width <= 0 || height <= 0) return;
    const texture = this.#textureFor(upload);
    if (!texture) return;

    const p = resources.panorama;
    gl.useProgram(p.program);
    setView(gl, p, view, width, height, fullSphere);
    gl.uniform2f(p.imageSize, upload.width, upload.height);
    gl.uniform3f(p.background, backgroundSRGB, backgroundSRGB, backgroundSRGB);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.uniform1i(p.image, 0);
    gl.bindVertexArray(resources.vertexArray);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.bindVertexArray(null);
  }

  #resize(entry: ResizeObserverEntry): void {
    const device = entry.devicePixelContentBoxSize?.[0];
    const width = device ? device.inlineSize : Math.round(entry.contentRect.width * devicePixelRatio);
    const height = device ? device.blockSize : Math.round(entry.contentRect.height * devicePixelRatio);
    if (width === this.canvas.width && height === this.canvas.height) return;
    this.canvas.width = Math.max(1, width);
    this.canvas.height = Math.max(1, height);
    // Changing the size clears the drawing buffer, so draw now rather than show a black frame.
    if (this.#frameRequest !== null) {
      cancelAnimationFrame(this.#frameRequest);
      this.#frameRequest = null;
    }
    this.#drawFrame();
  }

  // MARK: Textures

  #textureFor(upload: PanoramaUpload): WebGLTexture | null {
    const entry = textures.get(upload);
    if (entry && entry.context === this.#context) return entry.texture;
    return this.#makeTexture(upload) ? null : textures.get(upload)!.texture;
  }

  /** SRGB8_ALPHA8 with a full mip chain, so filtering happens in linear light (§11). Repeat on
   * u wraps the seam; clamp on v (§5). Returns the error when the GPU can't hold it. */
  #makeTexture(upload: PanoramaUpload): PhotoDecodeError | null {
    const gl = this.#gl;
    const resources = this.#resources;
    if (!resources) return { kind: "notEnoughMemory" };
    while (gl.getError() !== gl.NO_ERROR) {
      // Clear earlier errors, so the checks below see only this upload's.
    }
    const texture = gl.createTexture();
    const levels = Math.floor(Math.log2(Math.max(upload.width, upload.height))) + 1;
    gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.texStorage2D(gl.TEXTURE_2D, levels, gl.SRGB8_ALPHA8, upload.width, upload.height);
    // §11: no flip, so the image's first row is at t = 0, as §1's v expects.
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, gl.RGBA, gl.UNSIGNED_BYTE, upload.image);
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.REPEAT);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    const aniso = resources.anisotropy;
    if (aniso) gl.texParameterf(gl.TEXTURE_2D, aniso.ext.TEXTURE_MAX_ANISOTROPY_EXT, aniso.level);
    gl.bindTexture(gl.TEXTURE_2D, null);

    const error = gl.getError();
    if (error !== gl.NO_ERROR) {
      gl.deleteTexture(texture);
      // OUT_OF_MEMORY, or the context went away mid-upload: either way the photo can't show.
      return { kind: "notEnoughMemory" };
    }
    textures.set(upload, { texture, context: this.#context });
    return null;
  }

  // MARK: Context loss (projection.md §11)

  #contextLost(event: Event): void {
    event.preventDefault();
    this.#lost = true;
    this.#resources = null;
    if (this.#frameRequest !== null) cancelAnimationFrame(this.#frameRequest);
    this.#frameRequest = null;
  }

  #contextRestored(): void {
    this.#context += 1;
    this.#resources = createResources(this.#gl);
    this.#lost = false;
    // The shown photo's texture is made again from its kept image on the next frame.
    this.#requestFrame();
  }

  // MARK: Test hooks and export

  /** Renders the shown panorama at `view` offscreen and returns RGBA8 sRGB pixels, top row
   * first (readPixels starts at the bottom, §11). Null with nothing to show or a lost context. */
  renderPixels(view: Viewpoint, width: number, height: number): Uint8Array | null {
    if (this.#lost || !this.#shown || !this.#content) return null;
    const gl = this.#gl;
    const target = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, target);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, width, height);
    gl.bindTexture(gl.TEXTURE_2D, null);
    const framebuffer = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, target, 0);
    try {
      if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) return null;
      this.#render(view, width, height);
      const bottomUp = new Uint8Array(width * height * 4);
      gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, bottomUp);
      const rowBytes = width * 4;
      const topDown = new Uint8Array(bottomUp.length);
      for (let y = 0; y < height; y++) {
        topDown.set(bottomUp.subarray((height - 1 - y) * rowBytes, (height - y) * rowBytes), y * rowBytes);
      }
      return topDown;
    } finally {
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.deleteFramebuffer(framebuffer);
      gl.deleteTexture(target);
    }
  }

  /** Runs the shader's projection (projection.md §2–§4, §6) at NDC points: for each, (λ°, φ°,
   * u, v) with §1's u and v, then (u_c, v_c, inside, 0) for `crop` (default: the whole sphere).
   * The counterpart of the macOS `projectPoints` kernel. Null without float render targets. */
  project(
    points: readonly { x: number; y: number }[],
    view: Viewpoint,
    width: number,
    height: number,
    crop?: CropDegrees,
  ): Float32Array | null {
    const gl = this.#gl;
    const resources = this.#resources;
    if (!resources || points.length === 0 || points.length > maxProjectedPoints) return null;
    if (!gl.getExtension("EXT_color_buffer_float")) return null;
    resources.projectPoints ??= createProjectPoints(gl);
    const p = resources.projectPoints;
    if (!p) return null;

    const columns = 2 * points.length;
    const target = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, target);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA32F, columns, 1);
    gl.bindTexture(gl.TEXTURE_2D, null);
    const framebuffer = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, target, 0);
    try {
      if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) return null;
      gl.viewport(0, 0, columns, 1);
      gl.useProgram(p.program);
      const radians = (d: number): number => (d * Math.PI) / 180;
      const cropRadians: CropRadians = crop
        ? [radians(crop.lonMin), radians(crop.lonSpan), radians(crop.latMax), radians(crop.latSpan)]
        : fullSphere;
      setView(gl, p, view, width, height, cropRadians);
      const packed = new Float32Array(2 * maxProjectedPoints);
      points.forEach((point, i) => packed.set([point.x, point.y], 2 * i));
      gl.uniform2fv(p.points, packed);
      gl.bindVertexArray(resources.vertexArray);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      gl.bindVertexArray(null);
      const out = new Float32Array(columns * 4);
      gl.readPixels(0, 0, columns, 1, gl.RGBA, gl.FLOAT, out);
      return out;
    } finally {
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      gl.deleteFramebuffer(framebuffer);
      gl.deleteTexture(target);
    }
  }
}

/** projection.md §3–§4 uniforms: yaw and pitch in radians, tanH from the horizontal FOV, tanV
 * derived from the aspect ratio. */
function setView(
  gl: WebGL2RenderingContext,
  p: PanoramaProgram,
  view: Viewpoint,
  width: number,
  height: number,
  crop: CropRadians,
): void {
  const tanH = Math.tan((view.fov * Math.PI) / 360);
  gl.uniform1f(p.yaw, (view.yaw * Math.PI) / 180);
  gl.uniform1f(p.pitch, (view.pitch * Math.PI) / 180);
  gl.uniform1f(p.tanH, tanH);
  gl.uniform1f(p.tanV, (tanH * height) / width);
  gl.uniform2f(p.viewSize, width, height);
  gl.uniform4f(p.crop, crop[0], crop[1], crop[2], crop[3]);
}

function createResources(gl: WebGL2RenderingContext): Resources | null {
  const program = link(gl, fullScreenVertex, panoramaFragment);
  const vertexArray = gl.createVertexArray();
  if (!program || !vertexArray) return null;
  const ext = gl.getExtension("EXT_texture_filter_anisotropic");
  const anisotropy = ext
    ? { ext, level: Math.min(maxAnisotropy, gl.getParameter(ext.MAX_TEXTURE_MAX_ANISOTROPY_EXT) as number) }
    : null;
  return {
    panorama: {
      ...viewUniforms(gl, program),
      image: gl.getUniformLocation(program, "u_image"),
      imageSize: gl.getUniformLocation(program, "u_imageSize"),
      background: gl.getUniformLocation(program, "u_background"),
    },
    projectPoints: null,
    vertexArray,
    anisotropy,
  };
}

function createProjectPoints(gl: WebGL2RenderingContext): Resources["projectPoints"] {
  const program = link(gl, fullScreenVertex, projectPointsFragment);
  if (!program) return null;
  return { ...viewUniforms(gl, program), points: gl.getUniformLocation(program, "u_points") };
}

function viewUniforms(gl: WebGL2RenderingContext, program: WebGLProgram): PanoramaProgram {
  const at = (name: string) => gl.getUniformLocation(program, name);
  return {
    program,
    yaw: at("u_yaw"),
    pitch: at("u_pitch"),
    tanH: at("u_tanH"),
    tanV: at("u_tanV"),
    viewSize: at("u_viewSize"),
    crop: at("u_crop"),
  };
}

function link(gl: WebGL2RenderingContext, vertexSource: string, fragmentSource: string): WebGLProgram | null {
  const compile = (type: GLenum, source: string): WebGLShader | null => {
    const shader = gl.createShader(type);
    if (!shader) return null;
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS) && !gl.isContextLost()) {
      console.error("Sphaera: shader compile failed:", gl.getShaderInfoLog(shader));
      gl.deleteShader(shader);
      return null;
    }
    return shader;
  };
  const vertex = compile(gl.VERTEX_SHADER, vertexSource);
  const fragment = compile(gl.FRAGMENT_SHADER, fragmentSource);
  const program = gl.createProgram();
  if (!vertex || !fragment || !program) return null;
  gl.attachShader(program, vertex);
  gl.attachShader(program, fragment);
  gl.linkProgram(program);
  gl.deleteShader(vertex);
  gl.deleteShader(fragment);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS) && !gl.isContextLost()) {
    console.error("Sphaera: shader link failed:", gl.getProgramInfoLog(program));
    gl.deleteProgram(program);
    return null;
  }
  return program;
}

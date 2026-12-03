# Projection spec

> Shared by all apps. The macOS shader (MSL), the Windows shader (HLSL) and the web shader (GLSL ES 3.00, WebGL2) implement exactly this math. A change here is made **before** any implementation and is reflected in `shared/fixtures/` (ARCHITECTURE.md §4). §11 lists what the WebGL2 port must do differently to get the same result.
> Requirements come from USER-STORIES.md (US-02, US-03, US-06, US-07, US-08). The view's parameters and their limits are defined in [camera.md](camera.md).

## 1. Image coordinates (equirectangular)

A full panorama is a W × H image with W = 2H. It covers longitude λ ∈ [−180°, 180°) and latitude φ ∈ [−90°, +90°].

| Image position | Longitude λ | Latitude φ |
|---|---|---|
| Horizontal centre | 0° | — |
| Right edge | approaching +180° | — |
| Left edge | −180° | — |
| Top row | — | +90° (zenith) |
| Bottom row | — | −90° (nadir) |

Texture coordinates use a **top-left origin**, which is the native convention of both Metal and Direct3D (for WebGL2, see §11):

```
u = fract(0.5 + λ / 360°)          u ∈ [0, 1), left → right
v = 0.5 − φ / 180°                 v ∈ [0, 1], top → bottom
```

Images are never flipped or mirrored: seen from inside the sphere, looking at λ = 0°, the right side of the screen shows the right side of the image.

## 2. World frame

- Right-handed, **+Y up**, the viewer at the origin.
- λ = 0°, φ = 0° looks along **−Z**. λ = +90° looks along **+X** (turning right).

Direction for a longitude and latitude:

```
dir(λ, φ) = ( cos φ · sin λ,   sin φ,   −cos φ · cos λ )
```

Inverse, for a unit vector d:

```
λ = atan2(d.x, −d.z)
φ = asin(clamp(d.y, −1, 1))
```

## 3. Camera basis

The view has **yaw** ψ and **pitch** θ: the longitude and latitude at the centre of the screen. It also has **fov**, the **horizontal** field of view (see camera.md §1).

```
forward f = ( cos θ · sin ψ,   sin θ,   −cos θ · cos ψ )
right   r = ( cos ψ,           0,       sin ψ          )
up      u = ( −sin θ · sin ψ,  cos θ,   sin θ · cos ψ  )
```

`r` depends only on yaw, so the basis stays well defined at θ = ±90°. Combined with the pitch limit, this is what keeps the view from ever flipping (US-02).

## 4. Ray for a pixel

Screen position in normalised device coordinates:

- x_ndc ∈ [−1, 1], left to right
- y_ndc ∈ [−1, 1], **bottom to top**

The view is w × h pixels (any aspect ratio).

```
tanH = tan(fov / 2)
tanV = tanH · h / w
ray  = normalize( f + x_ndc · tanH · r + y_ndc · tanV · u )
```

Then (λ, φ) = inverse(ray) (§2), and (u, v) follows from §1.

The vertical field of view is derived, never stored:

```
vfov = 2 · atan( tan(fov / 2) · h / w )
```

## 5. Rendering

- Draw a single full-screen triangle. The fragment shader evaluates §4 for each pixel. There is no sphere mesh.
- Pass yaw, pitch, `tanH` and `tanV` as uniforms. Compute the basis in the shader or on the CPU, but always with the formulas in §3.
- Sampling: linear filtering with mipmaps, **repeat** address mode on u and **clamp** on v.
- **Sampling gradients (US-02 "Yaw wraps around", US-08 "look sharp"):** never let the sampler take screen-space derivatives of u and v. u jumps by a whole span at the seam (λ = ±180°), which picks the smallest mip level and draws a line. Near the zenith and nadir u changes far faster than the scene does: a sampler fed that footprint smears the cap radially, and one fed a shortened footprint aliases thin lines. Instead, take the screen-space derivatives of the unit ray **d** from §4 and measure them in the east/north frame at (λ, φ), then average N samples spread along u:

  ```
  east  = ( cos λ, 0, sin λ )
  north = ( −sin φ · sin λ, cos φ, sin φ · cos λ )

  ρ_u = W / lonSpan                                   texels per radian along u at the equator
  ρ_v = H / latSpan                                   texels per radian along v
  ρ_t = ρ_u / max(cos φ, 10⁻⁵)                        texels per radian eastwards
  ρ_e = ρ_u / max(cos φ, ρ_u / max(ρ_u, ρ_v))         ρ_t, stopped at max(ρ_u, ρ_v)

  N   = min( ceil(ρ_t / ρ_e − 0.01), POLE_SAMPLES )   POLE_SAMPLES = 16
  ρ_s = min( ρ_t / N, ρ_e )                           eastward density of one sample

  ∂u/∂x =  (∂d/∂x · east)  · ρ_s / W
  ∂v/∂x = −(∂d/∂x · north) · ρ_v / H                  and the same for y

  s   = (|∂d/∂x · east| + |∂d/∂y · east|) · ρ_t / W   the pixel's extent along u
  u_i = u + s · ((i + 0.5) / N − 0.5)                 i = 0 … N − 1
  ```

  W × H is the photo's size in pixels and lonSpan, latSpan the crop area of §6 in radians (2π and π for a full panorama). The colour is the mean of the N samples at (u_i, v), each with the gradients above (`sample(…, gradient2d(…))` in MSL, `SampleGrad` in HLSL, `textureGrad` in GLSL) and **anisotropic filtering**, maximum anisotropy `MAX_ANISOTROPY = 16`.
  - The ray moves smoothly across the seam and the poles, so neither needs a special case.
  - Each sample covers its 1/N share of the pixel eastwards, so together they filter the whole pixel: detail thinner than a pixel along u (a meridian line drawn in the photo) is averaged, not aliased. No sample filters at more than ρ_e, so none picks a blurrier mip level than the photo's resolution calls for, and the cap stays as sharp as the rest of the photo.
  - N = 1 within about 8° of the equator, 2 up to about 60° of latitude, and 16 within about 4° of a pole. Within those last degrees the 16 samples no longer cover the whole pixel; the gaps hold only a sliver of the scene.
  - The pinching of the photo's own content at the poles remains: that is inherent to equirectangular images and is not a defect.

## 6. Partial panoramas (US-07)

A partial panorama covers only its **crop area** (lonMin, lonSpan, latMax, latSpan), derived from its GPano fields in [detection.md](detection.md) §3. The photo's pixels are stretched over that area. A full panorama is the special case lonMin = −180°, lonSpan = 360°, latMax = 90°, latSpan = 180°, for which these formulas reduce to §1.

For each pixel, take (λ, φ) from §4, then:

```
offset = (λ − lonMin) mod 360        in [0, 360)
u_c    = offset / lonSpan
v_c    = (latMax − φ) / latSpan
inside = u_c ≤ 1  and  0 ≤ v_c ≤ 1
```

- **Inside:** sample the photo at (u_c, v_c) (top-left origin, as in §1).
- **Outside:** draw `BACKGROUND` (§10), with no blending against the photo.
- When lonSpan = 360° the photo wraps: use repeat on u (the §5 gradients need no fix at the seam). Otherwise use clamp on u; there is no seam.
- The view is kept inside the crop area by camera.md §10, so outside pixels appear only when the crop area is smaller than the view.

## 7. Worked examples

These are normative: both implementations must reproduce them to within 1e-4° and 1e-6 in u and v. `shared/fixtures/core-cases/` will carry the machine-readable copies (phase-01 T3).

| Case | yaw | pitch | fov | view w×h | (x_ndc, y_ndc) | λ | φ | u | v |
|---|---|---|---|---|---|---|---|---|---|
| centre, default | 0 | 0 | 75 | 1600×900 | (0, 0) | 0.0000 | 0.0000 | 0.500000 | 0.500000 |
| centre, yaw 90 | 90 | 0 | 75 | 1600×900 | (0, 0) | 90.0000 | 0.0000 | 0.750000 | 0.500000 |
| centre, yaw 180 | 180 | 0 | 75 | 1600×900 | (0, 0) | 180.0000 | 0.0000 | 0.000000 | 0.500000 |
| centre, pitch 90 | 0 | 90 | 75 | 1600×900 | (0, 0) | 0.0000 | 90.0000 | 0.500000 | 0.000000 |
| top-right corner | 0 | 0 | 90 | 2000×1000 | (1, 1) | 45.0000 | 19.4712 | 0.625000 | 0.391827 |
| right edge, middle | 0 | 0 | 90 | 2000×1000 | (1, 0) | 45.0000 | 0.0000 | 0.625000 | 0.500000 |
| left edge, middle | 10 | 0 | 90 | 2000×1000 | (−1, 0) | −35.0000 | 0.0000 | 0.402778 | 0.500000 |
| top edge, middle | 0 | 30 | 90 | 2000×1000 | (0, 1) | 0.0000 | 56.5651 | 0.500000 | 0.185750 |
| right edge, looking straight up | 0 | 90 | 90 | 1000×1000 | (1, 0) | 90.0000 | 45.0000 | 0.750000 | 0.250000 |

Partial panoramas (§6). Crop **P** = lonMin −140°, lonSpan 240°, latMax 60°, latSpan 100°; crop **B** = lonMin −180°, lonSpan 360°, latMax 45°, latSpan 90° (detection.md §7). u and v are in the cropped photo; — means the pixel is outside and drawn as `BACKGROUND`. `projection.json` carries these as `partialCases`.

| Case | Crop | yaw | pitch | fov | view w×h | (x_ndc, y_ndc) | λ | φ | inside | u | v |
|---|---|---|---|---|---|---|---|---|---|---|---|
| partial: centre of the crop | P | 340 | 0 | 75 | 1600×900 | (0, 0) | -20.0000 | 0.0000 | yes | 0.500000 | 0.600000 |
| partial: view centre | P | 0 | 0 | 75 | 1600×900 | (0, 0) | 0.0000 | 0.0000 | yes | 0.583333 | 0.600000 |
| partial: just inside the top-left corner | P | 221 | 59 | 75 | 1600×900 | (0, 0) | -139.0000 | 59.0000 | yes | 0.004167 | 0.010000 |
| partial: just inside the right edge | P | 99 | 0 | 90 | 2000×1000 | (0, 0) | 99.0000 | 0.0000 | yes | 0.995833 | 0.600000 |
| partial: past the right edge | P | 100 | 0 | 90 | 2000×1000 | (0.2, 0) | 111.3099 | 0.0000 | no | — | — |
| partial: in the uncovered gap | P | 160 | 0 | 75 | 1600×900 | (0, 0) | 160.0000 | 0.0000 | no | — | — |
| partial: above the crop | P | 0 | 50 | 90 | 2000×1000 | (0, 1) | 0.0000 | 76.5651 | no | — | — |
| partial: off-axis pixel inside | P | 10 | 20 | 90 | 2000×1000 | (-0.5, 0.5) | -20.3426 | 30.2383 | yes | 0.498572 | 0.297617 |
| band: wraps across the seam | B | 180 | 0 | 75 | 1600×900 | (0, 0) | 180.0000 | 0.0000 | yes | 0.000000 | 0.500000 |
| band: below the band | B | 0 | -30 | 90 | 2000×1000 | (0, -1) | 0.0000 | -56.5651 | no | — | — |

Notes:
- At yaw 180°, λ = +180° and −180° are the same meridian, and u = 0 is equivalent to u = 1. Compare u modulo 1.
- When looking straight up (pitch 90°), λ at the exact centre is undefined. Implementations may return any value; the case above is checked only for φ, v and the off-centre pixel.

## 8. Large images and previews (US-08)

| Name | Value | Meaning |
|---|---|---|
| `MAX_SIDE` | 32768 px | Largest width or height that opens |
| `MAX_PIXELS` | 536 870 912 (= 32768 × 16384) | Largest width × height that opens |
| `TILE_OVERLAP` | 16 px | Pixels each tile repeats from its neighbours |
| `PREVIEW_MAX_WIDTH` | 4096 px | Width of the first, quick decode |

**Limits.** A photo larger than `MAX_SIDE` on either side, or than `MAX_PIXELS` in total, is rejected from its header, before decoding, with the US-12 reason "too large" (both sizes as displayed, detection.md §5). PRODUCT.md C-5's 16384 × 8192 is well inside these limits.

**Tiles.** Let T be the GPU's maximum 2D texture size (16384 on current Metal and D3D11 hardware; in WebGL2, `MAX_TEXTURE_SIZE`, see §11). If width ≤ T and height ≤ T, the photo is one texture. Otherwise:

```
S    = T − 2 · TILE_OVERLAP                  interior size of a tile
cols = ceil(width / S),  rows = ceil(height / S)
tile (c, r) interior: x ∈ [c·S, min((c+1)·S, width)),  y ∈ [r·S, min((r+1)·S, height))
```

- Each tile's texture holds its interior plus `TILE_OVERLAP` pixels on every side, copied from the neighbouring pixels of the photo. At the photo's left and right edges the overlap **wraps** to the opposite edge when lonSpan = 360°; otherwise, and at the top and bottom, the edge pixels are repeated.
- To sample (u_c, v_c): `p = (u_c · width, v_c · height)`; `c = min(floor(p.x / S), cols − 1)`, `r = min(floor(p.y / S), rows − 1)`; the tile-local texel position is `p − (c·S, r·S) + TILE_OVERLAP`. Gradients are computed as in §5 and then scaled to the tile's texture size.
- Mipmaps are built per tile, and sampling a tiled photo is limited to mip levels 0–4. Because S and `TILE_OVERLAP` are multiples of 2⁴, levels 0–4 line up across tiles and filtering never reads past the overlap, so tile edges are invisible. A finer level than 4 is never needed at the minimum window size.
- How tiles are stored (separate textures, an array texture) is up to each renderer; only the sampled result is specified, and it is checked against the golden renders.

**Previews.** If the photo is wider than `PREVIEW_MAX_WIDTH`, it is first decoded downscaled to that width (aspect ratio kept) and shown, then replaced by the full decode. The view never depends on the decoded pixel size (camera.md §3 and §10 use only metadata and the view size), so the swap cannot move it.

## 9. Flat photos (US-06)

A photo detected as flat (detection.md §2) is drawn without any projection:

```
s     = min( w / width,  h / height )         w × h = view size in pixels; scales up or down
rect  = width·s × height·s, centred in the view
```

Pixels inside `rect` sample the photo linearly with mipmaps (clamp on both axes); pixels outside are `BACKGROUND`. The view's yaw, pitch and FOV play no part, and input does not change them (phase-02 decision D2: flat photos are static).

## 10. Background

`BACKGROUND` is sRGB (31, 31, 31) in 8-bit, opaque: a neutral dark grey that is distinct from every fixture colour. It is used outside a partial panorama's crop area (§6) and around a flat photo (§9).

## 11. WebGL2 port

The math above is the same in every renderer. WebGL2 differs from Metal and Direct3D in a few conventions, and the web renderer compensates as follows so its output matches the golden renders.

- **Texture origin (§1).** Upload with `UNPACK_FLIP_Y_WEBGL` false (the default). The first row of the image is then at t = 0, so (u, v) of §1 are used as `(s, t)` unchanged: no flip in the shader.
- **Screen y (§4).** `gl_FragCoord` has its origin at the **bottom-left**, unlike Metal's top-left `position`. So y_ndc = 2 · `gl_FragCoord.y` / h − 1 with no flip, while a Metal-style top-left formula would turn the picture upside down. The same applies to a readback with `readPixels`, whose first row is the bottom of the view: test code flips it before comparing with the golden PNGs.
- **Derivatives (§5).** `dFdx` and `dFdy` take the place of `dfdx` and `dfdy`. Because screen y runs upwards, `dFdy` has the opposite sign to Metal's; §5 uses the gradients only through dot products whose sign doesn't change the sampled footprint, and through absolute values, so the result is the same.
- **sRGB.** Photo textures use the `SRGB8_ALPHA8` internal format, so filtering and mipmapping happen in linear light as with Metal's `rgba8Unorm_srgb`. The canvas's default framebuffer does **not** encode to sRGB, unlike the macOS `bgra8Unorm_srgb` target, so the fragment shader applies the exact sRGB transfer function (IEC 61966-2-1, with the linear segment below 0.0031308) to its colour before writing it. `BACKGROUND` (§10) is then written directly as sRGB 31 / 255.
- **Anisotropy (§5).** `MAX_ANISOTROPY` is set through `EXT_texture_filter_anisotropic`, clamped to the extension's `MAX_TEXTURE_MAX_ANISOTROPY_EXT`. If a browser lacks the extension, sampling is mipmapped without anisotropy; whether that still passes the golden tolerance is recorded in the web phase's VERIFICATION.md.
- **Texture size (§8).** T = `gl.getParameter(gl.MAX_TEXTURE_SIZE)`, which browsers often report as 8192 or 16384 and may set below the GPU's own limit. Tiling therefore triggers more often in the web app; the result must still match the untiled golden renders.
- **Tile upload (§8).** The photo is decoded once into one upright `ImageBitmap`; tiles are never decoded separately. Each tile texture is allocated with `texStorage2D` (`SRGB8_ALPHA8`, its mip levels) and filled with `texSubImage2D(…, xoffset, yoffset, width, height, RGBA, UNSIGNED_BYTE, bitmap)`, choosing the source rectangle with `UNPACK_SKIP_PIXELS` and `UNPACK_SKIP_ROWS`. WebGL2 applies those two to an `ImageBitmap` source but ignores `UNPACK_ROW_LENGTH`, so the width and height arguments set the rectangle's size. Both are reset to 0 after the photo, as an earlier upload would otherwise shift the next one.
  - The interior and the overlap that lies inside the photo are one copy.
  - A wrapped left or right overlap (lonSpan = 360°) is a second copy, from the opposite edge of the photo.
  - A repeated edge (top and bottom, and left and right when the photo doesn't wrap) has no source rectangle in the bitmap. Read the edge row or column once with an `OffscreenCanvas` 2D context (colour space `"srgb"`, `drawImage` then `getImageData`). Repeat it `TILE_OVERLAP` times in a typed array, with the corner pixels over the corners and a wrapped corner taken from the opposite edge. Upload that array with `texSubImage2D` from an `ArrayBufferView`.
  - Mipmaps are then made with `generateMipmap` per tile; `TEXTURE_MAX_LEVEL` = 4 limits sampling to levels 0–4 (§8).
- **Preview (§8).** The preview is a second `createImageBitmap` from the same `File`, with `resizeWidth` = `PREVIEW_MAX_WIDTH` (no `resizeHeight`, so the aspect ratio is kept), `resizeQuality: "high"` and the same orientation and colour options as the full decode. The resize applies to the upright image, so `PREVIEW_MAX_WIDTH` is the width as shown. A browser may ignore `resizeQuality`; the preview is replaced moments later, so that is acceptable. The preview is never tiled: it is at most 4096 px wide, inside every browser's `MAX_TEXTURE_SIZE`.
- **Allocation failure (§8, US-12).** WebGL reports a texture it couldn't allocate through `getError()`, not an exception. The renderer clears pending errors before uploading a photo and calls `getError()` once after the last tile and its mipmaps. Any error (`OUT_OF_MEMORY`, or `CONTEXT_LOST_WEBGL` mid-upload) deletes every texture made for that photo and is reported as the US-12 reason "not enough memory"; the previous photo stays shown.
- **Export (US-15).** The view is rendered offscreen into a framebuffer with an `RGBA8` colour texture, at the canvas's backing size in device pixels (its CSS size × `devicePixelRatio`, as the page sizes the canvas). The shader writes sRGB values (sRGB bullet above), so the texture holds the final 8-bit colours. Read back with `readPixels`, reverse the row order (screen y bullet above), put the rows into an `OffscreenCanvas` 2D context (colour space `"srgb"`) with `putImageData`, and encode with `convertToBlob({ type: "image/jpeg", quality: 0.9 })`. This matches the macOS export: quality 0.9, sRGB, no metadata, as the encoder adds no EXIF. The on-screen canvas is not read, so no overlay or `preserveDrawingBuffer` is involved. A framebuffer that isn't complete, or a size above `MAX_TEXTURE_SIZE` or `MAX_VIEWPORT_DIMS`, fails the export with the macOS reason "The view couldn't be rendered."
- **Context loss.** A browser can drop the WebGL context (GPU reset, too many contexts). On `webglcontextrestored` the renderer recreates its resources and uploads the photo again from the decoded image; the view is unchanged.

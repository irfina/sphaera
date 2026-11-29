# Projection spec

> Shared by both apps. The macOS shader (MSL) and the Windows shader (HLSL) implement exactly this math. A change here is made **before** either implementation and is reflected in `shared/fixtures/` (ARCHITECTURE.md §4).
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

Texture coordinates use a **top-left origin**, which is the native convention of both Metal and Direct3D:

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
- **Seam at λ = ±180° (US-02 "Yaw wraps around"):** u jumps from ~1 to ~0 between neighbouring pixels. Mipmapped sampling then picks the smallest mip level and draws a visible line. Required fix: compute screen-space derivatives for both `u` and `u' = fract(u + 0.5) − 0.5`, keep the pair with the smaller magnitude, and sample with **explicit gradients** (`sample(…, gradient2d(…))` in MSL, `SampleGrad` in HLSL).
- **Poles (US-08 "look sharp"):** near the zenith and nadir one screen pixel spans many texels along u but few along v. A sampler that picks one mip level from the longer axis blurs the whole cap into a radial smear. Required fix, after the seam fix:
  - Sample with **anisotropic filtering**, maximum anisotropy `POLE_ANISOTROPY = 16`.
  - Shorten the u gradient so its footprint is at most `POLE_ANISOTROPY` times the v footprint. With `s_u = |(∂u/∂x, ∂u/∂y)| · W` and `s_v = |(∂v/∂x, ∂v/∂y)| · H` (texels; W × H the photo's pixel size), when `s_u > POLE_ANISOTROPY · s_v` multiply ∂u/∂x and ∂u/∂y by `POLE_ANISOTROPY · s_v / s_u`.
  - The shortening only acts within a few dozen pixels of a pole. There, neighbouring texels along u show almost the same point of the scene, so filtering fewer of them doesn't alias. The mip level then follows v, as it does everywhere else.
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
- When lonSpan = 360° the photo wraps: use repeat on u and the seam fix from §5. Otherwise use clamp on u; there is no seam.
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

**Tiles.** Let T be the GPU's maximum 2D texture size (16384 on current Metal and D3D11 hardware). If width ≤ T and height ≤ T, the photo is one texture. Otherwise:

```
S    = T − 2 · TILE_OVERLAP                  interior size of a tile
cols = ceil(width / S),  rows = ceil(height / S)
tile (c, r) interior: x ∈ [c·S, min((c+1)·S, width)),  y ∈ [r·S, min((r+1)·S, height))
```

- Each tile's texture holds its interior plus `TILE_OVERLAP` pixels on every side, copied from the neighbouring pixels of the photo. At the photo's left and right edges the overlap **wraps** to the opposite edge when lonSpan = 360°; otherwise, and at the top and bottom, the edge pixels are repeated.
- To sample (u_c, v_c): `p = (u_c · width, v_c · height)`; `c = min(floor(p.x / S), cols − 1)`, `r = min(floor(p.y / S), rows − 1)`; the tile-local texel position is `p − (c·S, r·S) + TILE_OVERLAP`. Gradients are computed in photo pixels (with the §5 seam fix) and then scaled to the tile's texture size.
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

# Projection spec

> Shared by both apps. The macOS shader (MSL) and the Windows shader (HLSL) implement exactly this math. A change here is made **before** either implementation and is reflected in `shared/fixtures/` (ARCHITECTURE.md §4).
> Requirements come from USER-STORIES.md (US-02, US-03, US-07). The view's parameters and their limits are defined in [camera.md](camera.md).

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
- Poles: no special case is needed. Some pinching at the zenith and nadir is inherent to equirectangular images and is not a defect.

## 6. Partial panoramas

Not yet specified. Owned by phase-02 (US-07).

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

Notes:
- At yaw 180°, λ = +180° and −180° are the same meridian, and u = 0 is equivalent to u = 1. Compare u modulo 1.
- When looking straight up (pitch 90°), λ at the exact centre is undefined. Implementations may return any value; the case above is checked only for φ, v and the off-centre pixel.

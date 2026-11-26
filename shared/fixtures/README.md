# Shared fixtures

Test data that both apps run against, so the macOS and Windows cores and renderers can be checked for parity (ARCHITECTURE.md §2). Everything here is synthetic: no third-party photos, ever.

| Path | What | Used by |
|---|---|---|
| `core-cases/camera.json` | Camera cases: drag, wheel, pinch, inertia step, release velocity, default view. Also the constants table from camera.md §2, so each core can assert its own copy matches. | Core tests (macOS T4, Windows phase-03) |
| `core-cases/projection.json` | Pixel → (λ, φ) → (u, v) cases from projection.md §7 | Renderer checks (macOS T6, Windows phase-03) |
| `panoramas/` | Generated 2:1 equirectangular panoramas, listed with their expected facts in `panoramas/manifest.json` | Decoder tests (T5), golden renders (T6), manual checks |
| `golden/` | Reference renders at fixed views, listed in `golden/manifest.json` with the per-pixel tolerance. Recorded by the macOS renderer (T6) and reviewed by eye. | Renderer tests (macOS T6, Windows phase-03) |
| `tools/make-fixtures.swift` | Generator for `panoramas/` | — |

## Rules

- **The specs win.** Every case cites its section in `shared/spec/`. A case that disagrees with the spec is a fixture bug. A behaviour change edits the spec first, then these files, then both cores (CLAUDE.md workflow rule 5).
- **Tolerances** are in each JSON file's `tolerance` block: 1e-4° for angles (and °/s for velocities), 1e-6 for texture coordinates.
- Expected values were computed from the spec formulas and rounded to 6 decimal places, well inside the tolerances. The cases marked `camera.md §9` / `projection.md §7` reproduce the normative worked examples exactly.

## Conventions in `camera.json`

- Views are `{ yaw, pitch, fov }` in degrees, `fov` horizontal. View sizes are in points with **y down** (camera.md §4).
- `inertiaStep`: `inertiaAfter.active` is false once inertia has stopped, and its velocity is then zero.
- `release`: `samples` are pointer deltas with timestamps in seconds, `view` is the view during the drag, and `velocity` is the expected start velocity in °/s, or `null` for no inertia.
- `defaultView`: `gpano` holds only the heading fields; `null` means the photo has no GPano metadata. A missing field means the file doesn't contain it.

## The panoramas

Markers sit on the equator at each cardinal yaw, with pole caps above 80° and below −80°:

| Where | Colour |
|---|---|
| yaw 0° (λ 0°, image centre) | red |
| yaw 90° (λ +90°) | green |
| yaw 180° (λ ±180°, the seam) | blue |
| yaw 270° (λ −90°) | yellow |
| zenith cap | magenta |
| nadir cap | cyan |

Grid lines are every 10° (major every 30°), and every 30° intersection carries a `λ… φ…` label. Labels make mirroring or flipping obvious. The labels and the blue marker on the ±180° meridian are split across the two image edges, so they only read whole when the renderer wraps the seam correctly.

`gpano-heading-2048x1024.jpg` carries GPano XMP with `PoseHeadingDegrees` 30 and `InitialViewHeadingDegrees` 120, so its default view is yaw 90°: the green marker should be centred when it opens.

To regenerate, from the repo root:

```bash
swift shared/fixtures/tools/make-fixtures.swift
```

Font rendering can change between macOS releases, so regenerated files may differ by a few bytes. Commit new output only on purpose, and regenerate the golden renders after you do.

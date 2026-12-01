# Detection spec

> Shared by all apps. ViewerCore (Swift), Viewer.Core (C#) and the web core (TypeScript) implement exactly this behaviour. A change here is made **before** any implementation and is reflected in `shared/fixtures/core-cases/detection.json` (ARCHITECTURE.md §4).
> Requirements come from USER-STORIES.md US-06 (detection) and US-07 (partial panoramas). The crop geometry is used by [projection.md](projection.md) §6 and [camera.md](camera.md) §10.

## 1. Inputs

Detection is a pure function of what the decoder reports. It never looks at pixel content.

| Input | Meaning |
|---|---|
| `width`, `height` | The photo's size in pixels **as displayed**, after its EXIF/TIFF orientation is applied (§5) |
| `gpano` | The GPano XMP fields that are present, or none. Only `ProjectionType` and the six crop fields in §3 matter here. |

## 2. Rules

Applied in order; the first that matches decides.

1. **GPano says equirectangular.** `ProjectionType`, trimmed of whitespace and compared case-insensitively, equals `equirectangular` → **panorama**. Its projection is decided by §3.
2. **GPano says something else.** `ProjectionType` is present with any other value (for example `cylindrical`) → **flat**. The aspect ratio is not consulted: the file says it is not equirectangular, and other projections are non-goals (PRODUCT.md).
3. **2:1 without a ProjectionType.** `100 · |width − 2 · height| ≤ 2 · height` → **panorama** with projection **full**. This is US-06's "2:1 (±1%)": the ratio `width / height` is within 1% of 2, inclusive. It is written in integers so every core agrees exactly at the boundary.
4. Otherwise → **flat**.

Rule 3 also covers files that carry other GPano fields but no `ProjectionType`: the crop fields are then ignored and the projection is full.

## 3. Projection of a GPano panorama

The crop fields, all in pixels of the full panorama:

| Field | Symbol |
|---|---|
| `FullPanoWidthPixels` | FW |
| `FullPanoHeightPixels` | FH |
| `CroppedAreaImageWidthPixels` | CW |
| `CroppedAreaImageHeightPixels` | CH |
| `CroppedAreaLeftPixels` | L |
| `CroppedAreaTopPixels` | T |

- If any of the six is missing, not a whole number, or the set breaks the **validity** rule below → projection **full**. A damaged crop never stops a photo from opening.
- Validity: FW, FH, CW, CH > 0; L, T ≥ 0; L + CW ≤ FW; T + CH ≤ FH.
- If CW = FW and CH = FH → projection **full** (the crop is the whole sphere).
- Otherwise → projection **partial**, with this **crop area** in degrees:

```
lonMin  = −180 + 360 · L / FW
lonSpan =        360 · CW / FW          (0, 360]
latMax  =   90 − 180 · T / FH
latSpan =        180 · CH / FH          (0, 180]
lonMax  = lonMin + lonSpan
latMin  = latMax − latSpan
```

The photo's pixels are stretched over exactly this area whatever its decoded size: a resized partial panorama keeps the area its metadata describes. Only the ratios matter, so CW and CH need not equal `width` and `height`.

Longitudes follow projection.md §1: 0° is the centre of the **full** panorama, so `PoseHeadingDegrees` keeps its meaning for partial panoramas.

## 4. Override: View › Show as Panorama

Available only for a photo detected as **flat** (US-06 "Ordinary photo"). It shows that photo as a panorama with projection **full**, in its default view (camera.md §3), for as long as it stays open. Opening it again, or reaching it by browsing (US-09), runs detection afresh.

## 5. Orientation

The decoder applies the EXIF/TIFF `Orientation` tag before anything else, so detection, the default view, rendering and the info panel (US-11) all see the photo upright. A 1024 × 2048 file with orientation 6 (rotate 90° clockwise) is a 2048 × 1024 photo and is detected as a panorama.

## 6. What the user sees (US-11)

| Result | Info panel says |
|---|---|
| panorama, projection full | Panorama |
| panorama, projection partial | Partial panorama |
| flat | Flat photo |
| flat, overridden by §4 | Panorama (shown as panorama by choice) |

## 7. Worked examples

Normative. `shared/fixtures/core-cases/detection.json` carries these and more.

| Case | width × height | ProjectionType | Crop (FW, FH, CW, CH, L, T) | Result |
|---|---|---|---|---|
| 2:1, no XMP | 2048 × 1024 | — | — | panorama, full |
| +1% boundary | 2020 × 1000 | — | — | panorama, full |
| just past +1% | 2021 × 1000 | — | — | flat |
| −1% boundary | 1980 × 1000 | — | — | panorama, full |
| just past −1% | 1979 × 1000 | — | — | flat |
| 4:3 | 1600 × 1200 | — | — | flat |
| marked, not 2:1 | 3000 × 1000 | `equirectangular` | — | panorama, full |
| marked, odd case and spaces | 3000 × 1000 | ` Equirectangular ` | — | panorama, full |
| other projection, 2:1 | 2048 × 1024 | `cylindrical` | — | flat |
| partial | 2400 × 1000 | `equirectangular` | 3600, 1800, 2400, 1000, 400, 300 | partial: lonMin −140, lonSpan 240, latMax 60, latSpan 100 |
| horizontal band | 4096 × 1024 | `equirectangular` | 4096, 2048, 4096, 1024, 0, 512 | partial: lonMin −180, lonSpan 360, latMax 45, latSpan 90 |
| crop is the whole sphere | 2048 × 1024 | `equirectangular` | 2048, 1024, 2048, 1024, 0, 0 | panorama, full |
| crop past the right edge | 2400 × 1000 | `equirectangular` | 3600, 1800, 2400, 1000, 1300, 300 | panorama, full (invalid crop) |
| crop field missing | 2400 × 1000 | `equirectangular` | 3600, 1800, 2400, 1000, —, 300 | panorama, full |

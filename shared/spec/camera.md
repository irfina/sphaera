# Camera spec

> Shared by all apps. ViewerCore (Swift), Viewer.Core (C#) and the web core (TypeScript, `apps/web/core`) implement exactly this behaviour, and they are the only places these constants appear in code (ARCHITECTURE.md §4). A change here is made **before** any implementation and is reflected in `shared/fixtures/`.
> Requirements come from USER-STORIES.md. Where a value comes from a story, the story owns it and this spec only cites it. Geometry is in [projection.md](projection.md).

## 1. The view

| Field | Meaning | Range |
|---|---|---|
| `yaw` | Longitude at the screen centre, in degrees. 0 = centre of the full panorama (the image centre, unless the panorama is partial); increases to the right. | [0, 360), normalised after every change |
| `pitch` | Latitude at the screen centre, in degrees. + is up. | [−90, +90], clamped |
| `fov` | **Horizontal** field of view, in degrees | [30, 110], clamped |

Every core calls this value object `Viewpoint` (ARCHITECTURE.md §3); this spec and USER-STORIES.md call it "the view".

"FOV" in USER-STORIES.md means this horizontal FOV. The vertical FOV is derived from it and the view's aspect ratio (projection.md §4).

All camera operations are **pure functions**. They take the current view, the input, the view size and, where relevant, the elapsed time, and return a new view. No implementation reads a clock or keeps hidden state.

## 2. Constants

| Name | Value | Owner |
|---|---|---|
| `FOV_MIN` | 30° | US-03 |
| `FOV_MAX` | 110° | US-03 |
| `FOV_DEFAULT` | 75° | USER-STORIES.md "default view" |
| `PITCH_MIN` / `PITCH_MAX` | −90° / +90° | US-02 |
| `WHEEL_NOTCHES_PER_HALVING` | 6: one wheel notch multiplies fov by 2^(−1/6) ≈ 0.8909 | this spec |
| `PRECISE_SCROLL_POINTS_PER_NOTCH` | 40 pt (macOS trackpad two-finger scroll) | this spec, to be tuned in T8 |
| `WEB_PIXELS_PER_NOTCH` | 100 px (web `wheel` event in pixel mode; one mouse-wheel notch in Chromium on Windows at 100 % scaling) | this spec, to be tuned in web phase-03 manual checks |
| `WEB_LINES_PER_NOTCH` | 3 lines (web `wheel` event in line mode; one notch in Firefox at the Windows default of 3 lines) | this spec, to be tuned in web phase-03 manual checks |
| `WEB_PINCH_PIXELS_PER_E` | 100 px (web trackpad pinch sent as a `wheel` event with `ctrlKey`) | this spec, to be tuned in web phase-03 manual checks |
| `VELOCITY_WINDOW` | 0.10 s | this spec |
| `STILL_TIME` | 0.05 s | this spec |
| `INERTIA_MIN_START_SPEED` | 5 °/s | this spec |
| `INERTIA_MAX_START_SPEED` | 720 °/s | this spec |
| `INERTIA_TAU` | 0.15 s | this spec |
| `INERTIA_STOP_SPEED` | 1 °/s | this spec |
| `INERTIA_MAX_DURATION` | 1.0 s | US-02 |
| `KEY_TURN_RATE` | 90 °/s | US-04 |
| `KEY_ZOOM_STEP` | 10° | US-04 |

## 3. Default view (US-05, and every newly opened photo)

```
yaw   = normalise( InitialViewHeadingDegrees − PoseHeadingDegrees )   if InitialViewHeadingDegrees is present
      = normalise( lonMin + lonSpan / 2 )                             otherwise: the image centre
pitch = 0
fov   = FOV_DEFAULT
then, for a partial panorama, constrain the result to the crop area (§10)
```

- For a full panorama lonMin = −180° and lonSpan = 360°, so "the image centre" is yaw 0°. For a partial panorama it is the centre of its crop area (detection.md §3), which is the centre of the image the user sees.

- GPano `PoseHeadingDegrees` is the compass heading of the image centre. If it's missing, take it as 0.
- GPano's `InitialViewPitchDegrees` and `InitialHorizontalFOVDegrees` are deliberately **ignored**. USER-STORIES.md fixes the default pitch at 0° and the default FOV at 75°.

## 4. Drag (US-02)

Input: the pointer delta (dx, dy) in view points, with **x to the right and y down**, and the view size w × h in points. Adapters convert from platform coordinates; for example, AppKit's y axis points up. In the web app, points are CSS pixels: dx and dy are differences of the `PointerEvent`'s `clientX` and `clientY` (already y down), and w × h is the canvas element's size in CSS pixels, not its backing size in device pixels.

```
yaw'   = normalise( yaw − (dx / w) · fov )
pitch' = clamp( pitch + (dy / h) · vfov,  PITCH_MIN, PITCH_MAX )
```

- A drag across the full width changes yaw by exactly `fov` ("Dragging turns the view").
- The scene follows the pointer like a grabbed object. Dragging right turns the view left, and dragging down turns the view up.
- This mapping is linear in points by design. It approximates the perspective projection, which is close enough at these FOVs and keeps the motion predictable.

## 5. Inertia (US-02)

### Release velocity

During a drag, the adapter passes each pointer sample to the core with its timestamp. The core keeps the angle change each sample produced (Δyaw, Δpitch from §4, measured before clamping and normalisation) and its time.

When the pointer is released at time `t_release`:

1. If the latest sample is older than `STILL_TIME`, the pointer had stopped, so **there is no inertia** ("But if I release without moving, the view stops at once").
2. Otherwise, velocity = (sum of Δyaw, sum of Δpitch) over samples in [`t_release − VELOCITY_WINDOW`, `t_release`], divided by the time from the first to the last of those samples. If there are fewer than two samples in the window, there is no inertia.
3. If speed = √(v_yaw² + v_pitch²) < `INERTIA_MIN_START_SPEED`, there is no inertia.
4. If speed > `INERTIA_MAX_START_SPEED`, scale the velocity down so its speed equals the maximum.

### Step

Each frame, the adapter calls `inertiaStep(view, inertia, dt)`. The integration is exact, so results don't depend on frame rate and match across platforms:

```
k        = exp(−dt / INERTIA_TAU)
yaw'     = normalise( yaw + v_yaw · INERTIA_TAU · (1 − k) )
pitch'   = clamp( pitch + v_pitch · INERTIA_TAU · (1 − k) )
v'       = v · k
elapsed' = elapsed + dt
```

- If pitch hit a limit, set `v_pitch` to 0. Yaw inertia continues. For a partial panorama, the coverage clamp (§10) counts as a limit too: if it changed yaw, set `v_yaw` to 0; if it changed pitch, set `v_pitch` to 0.
- Stop (velocity = 0) when speed' < `INERTIA_STOP_SPEED` **or** elapsed' ≥ `INERTIA_MAX_DURATION`. With τ = 0.15 s, even the maximum starting speed falls below 1 °/s after 0.99 s, so the duration limit is only a safety net.
- Starting a new drag, resetting the view or opening a photo cancels inertia. Zooming does not.

## 6. Zoom (US-03)

The zoom amount `z` is positive for zooming in. Zooming changes only `fov`; yaw and pitch stay the same ("centred on the view direction").

```
wheel / scroll:  fov' = clamp( fov · 2^(−z / WHEEL_NOTCHES_PER_HALVING),  FOV_MIN, FOV_MAX )
pinch:           fov' = clamp( fov / s,                                  FOV_MIN, FOV_MAX )
```

`s` is the pinch scale factor since the last event. s > 1 means fingers moving apart, which zooms in.

Adapter conversions:

| Platform | Input | Conversion |
|---|---|---|
| macOS | Mouse wheel (`hasPreciseScrollingDeltas == false`) | z = `scrollingDeltaY` (lines) |
| macOS | Trackpad two-finger scroll (`hasPreciseScrollingDeltas == true`) | z = `scrollingDeltaY` / `PRECISE_SCROLL_POINTS_PER_NOTCH` |
| macOS | Trackpad pinch (`magnify`) | s = 1 + `magnification` |
| Windows | Mouse wheel or precision touchpad scroll | z = `MouseWheelDelta` / 120 |
| Windows | Touchpad or touch pinch | s = manipulation `Scale` delta |
| Web | `wheel`, `deltaMode` PIXEL (0), no `ctrlKey` | z = −`deltaY` / `WEB_PIXELS_PER_NOTCH` |
| Web | `wheel`, `deltaMode` LINE (1), no `ctrlKey` | z = −`deltaY` / `WEB_LINES_PER_NOTCH` |
| Web | `wheel`, `deltaMode` PAGE (2), no `ctrlKey` | z = −`deltaY` (one page counts as one notch) |
| Web | Trackpad pinch in Chromium and Firefox: `wheel` with `ctrlKey`, `deltaMode` PIXEL | s = exp( −`deltaY` / `WEB_PINCH_PIXELS_PER_E` ) |
| Web | `wheel` with `ctrlKey`, `deltaMode` LINE or PAGE (Ctrl + mouse wheel in Firefox) | treated as a wheel: z as in the rows above |
| Web | Trackpad pinch in Safari: `gesturestart` / `gesturechange` | s = `scale` / previous `scale`, the previous being 1 at `gesturestart` |

Use the scroll sign **as the OS reports it**; adapters never invert it. A positive value means "scroll up", which zooms in (US-03). That way the user's system scroll-direction setting, including macOS natural scrolling, is respected the same way as in every other app.

- **Web sign.** The DOM reports scrolling down as a positive `deltaY`, the opposite of the convention above, hence the minus signs in the web rows. The browser has already applied the system's scroll-direction setting, so this negation is the only one.
- **Web: one event, one step.** The adapter calls `preventDefault()` on every `wheel` event over the view (and on Safari's gesture events), so the page never scrolls or zooms itself. Each event is one zoom step; deltas are not accumulated or smoothed.
- **Web limitation.** Chromium also sends Ctrl + mouse wheel as `wheel` with `ctrlKey` in pixel mode, the same form as a pinch, so a page can't tell them apart: there, Ctrl + wheel zooms by the pinch rule, so one 100 px notch divides or multiplies fov by e ≈ 2.7 before the FOV clamp. Plain wheel scrolling, which US-03 asks for, is unaffected.

## 7. Keyboard (US-04)

```
yaw'   = normalise( yaw + dir_x · KEY_TURN_RATE · dt )        dir_x = (Right held) − (Left held)
pitch' = clamp( pitch + dir_y · KEY_TURN_RATE · dt )          dir_y = (Up held) − (Down held)
"+":  fov' = clamp( fov − KEY_ZOOM_STEP )
"−":  fov' = clamp( fov + KEY_ZOOM_STEP )
```

- Held keys count as 1, released keys as 0, so opposite keys cancel and two keys turn diagonally (each axis at `KEY_TURN_RATE`).
- Turning is **time-driven**, like inertia: while any arrow key is held the adapter calls the turn step once per frame with the elapsed `dt`, the first `dt` measured from the key-down event. The OS's key-repeat events are ignored for turning, so the rate doesn't depend on the user's key-repeat setting.
- Releasing all arrow keys stops at once; there is no keyboard inertia. Pressing an arrow key cancels drag inertia.
- Each "+" or "−" key-down event, including the OS's key repeat while held, is one step. Zooming does not cancel inertia (§5).
- Keys arrive as **characters**, not key positions: "+" (with or without Shift, as the layout requires) and "=" zoom in; "−", "-" and the keypad minus zoom out; the keypad plus zooms in.
- Like drag, a turn on a partial panorama is constrained by §10, and a zoom step is followed by §10.
- **Web:** keys are read from `KeyboardEvent.key` (characters, as above), and the first `dt` is measured from the key-down event's `timeStamp`. `repeat` events are ignored for turning. Held arrows are released on the window's `blur`, so none stays held after the tab loses focus.

## 8. Reset (US-05)

`reset(photo)` returns the default view for that photo (§3) and cancels inertia.

## 9. Worked examples

These are normative. Results must match to within 1e-4°. `shared/fixtures/core-cases/camera.json` will carry the machine-readable copies (phase-01 T3).

| Case | Before (yaw, pitch, fov) | Input | View | After (yaw, pitch, fov) |
|---|---|---|---|---|
| Drag a full width to the right | (0, 0, 75) | dx = +1600, dy = 0 | 1600×900 | (285, 0, 75) |
| Drag half the height down | (0, 0, 75) | dx = 0, dy = +450 | 1600×900 | (0, 23.3461, 75) |
| Pitch stops at the zenith | (0, 80, 75) | dx = 0, dy = +900 | 1600×900 | (0, 90, 75) |
| Yaw wraps past 360 | (350, 0, 75) | dx = −320, dy = 0 | 1600×900 | (5, 0, 75) |
| Wheel, one notch in | (0, 0, 75) | z = +1 | — | (0, 0, 66.8174) |
| Wheel, one notch out | (0, 0, 75) | z = −1 | — | (0, 0, 84.1847) |
| Zoom-in limit | (0, 0, 32) | z = +3 | — | (0, 0, 30) |
| Zoom-out limit | (0, 0, 100) | z = −3 | — | (0, 0, 110) |
| Pinch | (0, 0, 75) | s = 1.5 | — | (0, 0, 50) |
| Inertia step | (0, 0, 75), v = (100, 0) °/s | dt = 0.1 s | — | (7.2987, 0, 75), v = (51.3417, 0) |
| Inertia at the pitch limit | (0, 85, 75), v = (0, 100) °/s | dt = 0.1 s | — | (0, 90, 75), v = (0, 0) |
| Release after stopping | last sample 0.06 s before release | release | — | no inertia |
| Default view with heading | GPano Pose 30, InitialView 120 | open / reset | — | (90, 0, 75) |
| Default view without GPano | — | open / reset | — | (0, 0, 75) |
| Right arrow for half a second | (0, 0, 75) | direction (1, 0), dt = 0.5 s | — | (45, 0, 75) |
| Left arrow wraps below 0 | (10, 0, 75) | direction (−1, 0), dt = 1.0 s | — | (280, 0, 75) |
| Up arrow stops at the zenith | (0, 80, 75) | direction (0, 1), dt = 0.5 s | — | (0, 90, 75) |
| "+" zooms in one step | (0, 0, 75) | "+" | — | (0, 0, 65) |
| "−" zooms out one step | (0, 0, 75) | "−" | — | (0, 0, 85) |
| "+" stops at the zoom-in limit | (0, 0, 35) | "+" | — | (0, 0, 30) |

## 10. Coverage clamp for partial panoramas (US-07)

A partial panorama's crop area (lonMin, lonSpan, latMax, latSpan; detection.md §3) is smaller than the sphere. The view is kept so that **every pixel on the screen's border** falls inside it ("the view stops at the edge of the covered area instead of showing empty background"). Full panoramas skip this section.

It is applied after **every** camera operation on a partial panorama (drag, inertia step, key turn, wheel, pinch, key zoom, default view, reset) and whenever the view size changes, using the view size in points. With

```
tanH  = tan(fov / 2)
tanV  = tanH · h / w
halfV = atan(tanV)                              half the vertical FOV
```

**Step 1, pitch.** The top and bottom edges of the screen reach exactly pitch ± halfV at their midpoints.

```
lo = −90             if latMin = −90,  else latMin + halfV
hi = +90             if latMax = +90,  else latMax − halfV
pitch' = clamp(pitch, lo, hi)           if lo ≤ hi
       = (latMin + latMax) / 2          otherwise (the crop is shorter than the view)
```

An edge at a pole sets no limit beyond PITCH_MIN / PITCH_MAX.

**Step 2, yaw** (only when lonSpan < 360°). With θ = pitch' from step 1, the screen's farthest longitude from yaw is at its two corners nearest the pole:

```
E = atan2( tanH,  cos|θ| − tanV · sin|θ| )      in degrees; E ≥ 90 once a pole is in view
```

If 2E ≥ lonSpan, the crop is narrower than the view: `yaw' = normalise(lonMin + lonSpan / 2)`.

Otherwise yaw is kept in `[lonMin + E, lonMax − E]`. Work in the offset from the crop's left edge, `o = (yaw − lonMin) mod 360`:

- **Turning** (drag, inertia, key turn): the previous view was already inside, so take its offset o₀ ∈ [0, lonSpan] and add the turn **without** wrapping: `o = o₀ + Δyaw`, where Δyaw is the change §4, §5 or §7 produced before normalisation. Then `o' = clamp(o, E, lonSpan − E)`. A fast turn can therefore never jump across the uncovered gap.
- **Anything else** (zoom, resize, default view, reset): if o is outside `[E, lonSpan − E]`, move it to the nearer end, measuring around the circle; in the uncovered gap that means `E` if `o ≥ lonSpan + (360 − lonSpan) / 2`, else `lonSpan − E`.

`yaw' = normalise(lonMin + o')`.

Notes:
- Steps 1 and 2 give an exact result when the crop area contains the horizon (latMin ≤ 0 ≤ latMax), which is the normal case for cameras and phones. If it lies wholly above or below the horizon, the bottom (or top) corners can dip slightly past the crop edge; a thin sliver of background there is accepted.
- Zoom is not limited: zooming out past the crop's size centres the crop on that axis and shows background around it.
- For inertia, a clamp that changes yaw or pitch stops that axis (§5).

### Worked examples

Normative, to within 1e-4°. `camera.json` carries these and more in its `coverage` group. Crop **P** = lonMin −140°, lonSpan 240°, latMax 60°, latSpan 100° (detection.md §7 "partial"). Crop **B** = lonMin −180°, lonSpan 360°, latMax 45°, latSpan 90° ("horizontal band"). View 1600 × 900.

| Case | Crop | Before (yaw, pitch, fov) | Input | After (yaw, pitch, fov) |
|---|---|---|---|---|
| Inside the crop, nothing is clamped | P | (0, 0, 75) | drag dx = +160, dy = -90 | (352.5, -4.6692, 75) |
| Drag stops at the right edge | P | (60, 0, 75) | drag dx = -1200, dy = +0 | (62.5, 0, 75) |
| Drag stops at the left edge | P | (300, 0, 75) | drag dx = +1600, dy = +0 | (257.5, 0, 75) |
| Drag stops at the top edge | P | (0, 30, 75) | drag dx = +0, dy = +450 | (0, 36.6539, 75) |
| Looking up narrows the yaw range | P | (62.5, 0, 75) | drag dx = +0, dy = +900 | (45.364, 36.6539, 75) |
| A fast drag never jumps the gap | P | (62.5, 0, 75) | drag dx = -2400, dy = +0 | (62.5, 0, 75) |
| Band: pitch stops at the band top | B | (0, 0, 75) | drag dx = +0, dy = +900 | (0, 21.6539, 75) |
| Zooming out at the edge moves the view inward | P | (62.5, 0, 75) | z = -3 | (46.967, 0, 106.066) |
| Zooming out past a narrow crop centres it | N | (0, 0, 75) | z = -3 | (0, 0, 106.066) |
| A tall window centres a short crop vertically | P | (0, 0, 110) | resize to 900×1600 | (0, 10, 110) |
| Inertia stops at the right edge | P | (60, 0, 75) | inertia v = (100, 0) °/s, dt = 0.5 s | (62.5, 0, 75), v = (0, 0) |
| Partial default view faces the crop centre | P | — | default view, no heading | (340, 0, 75) |
| Partial default view with a heading outside the crop | P | — | default view, GPano Pose 0, InitialView 90 | (62.5, 0, 75) |

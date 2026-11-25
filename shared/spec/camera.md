# Camera spec

> Shared by both apps. ViewerCore (Swift) and Viewer.Core (C#) implement exactly this behaviour, and they are the only places these constants appear in code (ARCHITECTURE.md §4). A change here is made **before** either implementation and is reflected in `shared/fixtures/`.
> Requirements come from USER-STORIES.md. Where a value comes from a story, the story owns it and this spec only cites it. Geometry is in [projection.md](projection.md).

## 1. The view

| Field | Meaning | Range |
|---|---|---|
| `yaw` | Longitude at the screen centre, in degrees. 0 = image centre; increases to the right. | [0, 360), normalised after every change |
| `pitch` | Latitude at the screen centre, in degrees. + is up. | [−90, +90], clamped |
| `fov` | **Horizontal** field of view, in degrees | [30, 110], clamped |

Both cores call this value object `Viewpoint` (ARCHITECTURE.md §3); this spec and USER-STORIES.md call it "the view".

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
| `VELOCITY_WINDOW` | 0.10 s | this spec |
| `STILL_TIME` | 0.05 s | this spec |
| `INERTIA_MIN_START_SPEED` | 5 °/s | this spec |
| `INERTIA_MAX_START_SPEED` | 720 °/s | this spec |
| `INERTIA_TAU` | 0.15 s | this spec |
| `INERTIA_STOP_SPEED` | 1 °/s | this spec |
| `INERTIA_MAX_DURATION` | 1.0 s | US-02 |
| `KEY_TURN_RATE` | 90 °/s | US-04 (implemented in phase-02) |
| `KEY_ZOOM_STEP` | 10° | US-04 (implemented in phase-02) |

## 3. Default view (US-05, and every newly opened photo)

```
yaw   = normalise( InitialViewHeadingDegrees − PoseHeadingDegrees )   if InitialViewHeadingDegrees is present
      = 0                                                             otherwise
pitch = 0
fov   = FOV_DEFAULT
```

- GPano `PoseHeadingDegrees` is the compass heading of the image centre. If it's missing, take it as 0.
- GPano's `InitialViewPitchDegrees` and `InitialHorizontalFOVDegrees` are deliberately **ignored**. USER-STORIES.md fixes the default pitch at 0° and the default FOV at 75°.

## 4. Drag (US-02)

Input: the pointer delta (dx, dy) in view points, with **x to the right and y down**, and the view size w × h in points. Adapters convert from platform coordinates; for example, AppKit's y axis points up.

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

- If pitch hit a limit, set `v_pitch` to 0. Yaw inertia continues.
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

Use the scroll sign **as the OS reports it**; adapters never invert it. A positive value means "scroll up", which zooms in (US-03). That way the user's system scroll-direction setting, including macOS natural scrolling, is respected the same way as in every other app.

## 7. Keyboard (US-04, implemented in phase-02)

```
yaw'   = normalise( yaw + dir_x · KEY_TURN_RATE · dt )        dir_x = −1 (Left) / +1 (Right)
pitch' = clamp( pitch + dir_y · KEY_TURN_RATE · dt )          dir_y = +1 (Up) / −1 (Down)
"+":  fov' = clamp( fov − KEY_ZOOM_STEP )
"−":  fov' = clamp( fov + KEY_ZOOM_STEP )
```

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

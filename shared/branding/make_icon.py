#!/usr/bin/env python3
"""Generate the Sphaera app icon.

The artwork is a synthetic 360° "photo" (sky, sun, horizon, ground) wrapped
onto a glossy sphere with a faint latitude/longitude graticule, sitting on a
night-blue rounded square in the macOS icon grid (824 pt body on a 1024 canvas).

Everything is computed here; no third-party imagery is used.

Usage (from the repo root):
    python3 shared/branding/make_icon.py
Needs numpy and Pillow. Writes:
    shared/branding/icon-1024.png                                 master artwork
    apps/macos/Viewer/Assets.xcassets/AppIcon.appiconset/*.png    macOS sizes
"""

from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
MASTER = ROOT / "shared/branding/icon-1024.png"
APPICON = ROOT / "apps/macos/Viewer/Assets.xcassets/AppIcon.appiconset"

SS = 3                 # supersampling factor
N = 1024 * SS          # working canvas size
BODY = 824 * SS        # rounded-square body (macOS icon grid)
RADIUS = 185 * SS      # body corner radius
BODY_Y_OFFSET = -6 * SS  # optical centring: body sits slightly high, shadow below


def lerp(a, b, t):
    t = np.clip(t, 0.0, 1.0)[..., None]
    return np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def hexrgb(h: str):
    h = h.lstrip("#")
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]


def rounded_rect_sdf(px, py, cx, cy, half, r):
    qx = np.abs(px - cx) - (half - r)
    qy = np.abs(py - cy) - (half - r)
    outside = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0))
    inside = np.minimum(np.maximum(qx, qy), 0)
    return outside + inside - r


def panorama(lat, lon):
    """Colour of a synthetic equirectangular scene at (lat, lon) in radians."""

    # Sky: deep blue at the zenith, through azure, to a warm glow at the horizon.
    s = np.clip(lat / (math.pi / 2), 0, 1)
    sky = lerp(hexrgb("#ffc58a"), hexrgb("#6ec3ff"), smoothstep(0.0, 0.35, s))
    sky = lerp(sky, hexrgb("#1f5fd6"), smoothstep(0.3, 1.0, s))
    # Sun low in the sky, glowing.
    sun_lat, sun_lon = math.radians(14), math.radians(-35)
    cosd = (np.sin(lat) * math.sin(sun_lat)
            + np.cos(lat) * math.cos(sun_lat) * np.cos(lon - sun_lon))
    d = np.arccos(np.clip(cosd, -1, 1))
    glow = np.exp(-(d / 0.35) ** 2) * 0.55
    sky = lerp(sky, hexrgb("#fff1c9"), glow)
    sky = lerp(sky, hexrgb("#fffbea"), smoothstep(0.105, 0.085, d))
    # Ground: sunlit teal-green near the horizon fading to a dark nadir,
    # with gentle rolling hills breaking the horizon line.
    hills = 0.045 * (np.sin(lon * 3 + 0.7) * 0.6 + np.sin(lon * 7 + 2.1) * 0.4)
    hills = np.maximum(hills, 0)
    g = np.clip(-(lat - hills) / (math.pi / 2), 0, 1)
    ground = lerp(hexrgb("#3fae8a"), hexrgb("#13584f"), smoothstep(0.0, 0.45, g))
    ground = lerp(ground, hexrgb("#0b2d33"), smoothstep(0.4, 1.0, g))
    is_ground = (lat < hills)
    col = np.where(is_ground[..., None], ground, sky)
    # Soften the horizon edge.
    edge = smoothstep(0.0, 0.012, np.abs(lat - hills))
    hz = lerp(hexrgb("#ffd9a8"), hexrgb("#ffd9a8"), edge)
    col = lerp(hz, col, 0.35 + 0.65 * edge)

    return col


def graticule(lat, lon, width_px, ang_per_px):
    """Antialiased line mask every 30° of latitude and longitude."""
    step = math.radians(30)
    dlat = np.abs(((lat + step / 2) % step) - step / 2)
    dlon = np.abs(((lon + step / 2) % step) - step / 2) * np.cos(lat)
    w = width_px * ang_per_px
    m_lat = 1 - smoothstep(w * 0.5, w * 1.5, dlat)
    m_lon = 1 - smoothstep(w * 0.5, w * 1.5, dlon)
    m_lon *= smoothstep(math.radians(84), math.radians(70), np.abs(lat))  # no pile-up at poles
    return np.maximum(m_lat, m_lon)


def render() -> Image.Image:
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32) + 0.5
    cx, cy = N / 2, N / 2 + BODY_Y_OFFSET

    rgba = np.zeros((N, N, 4), np.float32)

    # --- Body: night gradient with a subtle top sheen --------------------------
    sdf = rounded_rect_sdf(xx, yy, cx, cy, BODY / 2, RADIUS)
    body_a = np.clip(0.5 - sdf / SS, 0, 1)
    t = (yy - (cy - BODY / 2)) / BODY
    body = lerp(hexrgb("#2a3a8c"), hexrgb("#0a1033"), t)
    vign = np.hypot((xx - cx) / BODY, (yy - cy + BODY * 0.15) / BODY)
    body = lerp(body, hexrgb("#3d55b8"), np.clip(0.45 - vign, 0, 1) * 0.9)
    # Faint stars in the body background (deterministic).
    rng = np.random.default_rng(7)
    for _ in range(26):
        sx = cx + (rng.random() - 0.5) * BODY * 0.86
        sy = cy + (rng.random() - 0.5) * BODY * 0.86
        if math.hypot(sx - cx, sy - cy) < BODY * 0.36:
            continue
        sr = (rng.random() * 2.2 + 1.2) * SS
        star = np.exp(-(((xx - sx) ** 2 + (yy - sy) ** 2) / (sr ** 2)))
        body = lerp(body, [1, 1, 1], star * (0.35 + rng.random() * 0.4))

    # --- Drop shadow under the body --------------------------------------------
    sh_sdf = rounded_rect_sdf(xx, yy, cx, cy + 10 * SS, BODY / 2, RADIUS)
    shadow_a = np.clip(1 - (sh_sdf + 6 * SS) / (28 * SS), 0, 1) ** 2 * 0.45

    rgba[..., :3] = 0
    rgba[..., 3] = shadow_a
    a = body_a[..., None]
    rgba[..., :3] = body * a + rgba[..., :3] * (1 - a)
    rgba[..., 3] = body_a + shadow_a * (1 - body_a)

    # --- Sphere -----------------------------------------------------------------
    R = BODY * 0.335
    scx, scy = cx, cy - BODY * 0.015
    nx = (xx - scx) / R
    ny = (yy - scy) / R
    rr = nx ** 2 + ny ** 2
    inside = rr < 1.0
    nz = np.sqrt(np.clip(1 - rr, 0, 1))

    # Contact shadow on the body beneath the sphere.
    shx = (xx - scx) / (R * 0.95)
    shy = (yy - (scy + R * 1.04)) / (R * 0.16)
    cshadow = np.exp(-(shx ** 2 + shy ** 2) * 1.6) * 0.55
    rgba[..., :3] *= (1 - cshadow[..., None] * body_a[..., None])

    # Outer glow (atmosphere) around the sphere.
    dist = np.sqrt(rr)
    halo = np.exp(-((dist - 1.0) / 0.07) ** 2) * (dist > 1.0) * 0.55
    rgba[..., :3] = lerp(rgba[..., :3], hexrgb("#8fd3ff"), halo * body_a)

    # View direction -> world direction. Camera tilted down ~18° so we see the
    # horizon curving and some of the sky dome, and rotated so the sun shows.
    tilt = math.radians(-18)
    X, Y, Z = nx, -ny, nz
    Y2 = Y * math.cos(tilt) - Z * math.sin(tilt)
    Z2 = Y * math.sin(tilt) + Z * math.cos(tilt)
    lat = np.arcsin(np.clip(Y2, -1, 1))
    lon = np.arctan2(X, Z2)

    col = panorama(lat, lon)

    ang_per_px = (math.pi / 2) / (R)  # rough angular size of a pixel at centre
    grid = graticule(lat, lon, 2.2 * SS / np.maximum(nz, 0.25), ang_per_px)
    col = lerp(col, [1, 1, 1], grid * 0.28 * smoothstep(0.0, 0.35, nz))

    # Lighting: soft key from upper-left, rim darkening, specular highlight.
    L = np.array([-0.45, 0.6, 0.66]); L /= np.linalg.norm(L)
    lam = np.clip(nx * L[0] + (-ny) * L[1] + nz * L[2], 0, 1)
    col = col * (0.62 + 0.45 * lam[..., None])
    rim = smoothstep(0.55, 1.0, np.sqrt(rr))
    col = lerp(col, hexrgb("#0b1a4a"), rim * 0.45)
    fres = smoothstep(0.82, 1.0, np.sqrt(rr)) * smoothstep(1.0, 0.96, np.sqrt(rr))
    col = lerp(col, hexrgb("#bfe8ff"), fres * 0.35)
    # Glossy highlight: a soft elliptical window reflection.
    hx = (nx + 0.36) / 0.36
    hy = (ny + 0.48) / 0.22
    hl = np.exp(-(hx ** 2 + hy ** 2) ** 1.4 * 1.2)
    col = lerp(col, [1, 1, 1], hl * 0.55)

    sphere_a = np.clip((1 - np.sqrt(rr)) * R / SS + 0.5, 0, 1)
    sa = (sphere_a * inside)[..., None]
    rgba[..., :3] = np.clip(col, 0, 1) * sa + rgba[..., :3] * (1 - sa)

    # --- Orbit ring: the "360°" arrow sweeping around the sphere ----------------
    ring_rx, ring_ry = R * 1.32, R * 0.34
    ex = (xx - scx) / ring_rx
    ey = (yy - (scy + R * 0.06)) / ring_ry
    e = np.sqrt(ex ** 2 + ey ** 2)
    # Approximate pixel distance to the ellipse.
    grad = np.sqrt((ex / ring_rx) ** 2 + (ey / ring_ry) ** 2) / np.maximum(e, 1e-6)
    pd = np.abs(e - 1) / np.maximum(grad, 1e-9)
    th = 10 * SS
    ring = np.clip(th / 2 - pd + 0.5 * SS, 0, SS) / SS
    ang = np.arctan2(ey, ex)                       # 0 at right, +pi/2 at bottom
    front = ang > 0                                # lower half passes in front
    # The arc runs clockwise on screen from the arrow head (a0) round the back
    # and stops short of it again; it fades towards the tail.
    a0 = 0.48
    u = np.mod(ang - a0, 2 * math.pi)              # 0 at the head
    arc_len = 2 * math.pi - 0.95
    ring = ring * smoothstep(arc_len, arc_len - 0.15, u)
    ring = ring * (0.3 + 0.7 * smoothstep(arc_len, math.pi * 0.6, u))
    ring = np.where(inside & ~front, 0.0, ring)    # back half hidden by sphere
    ring_col = lerp(hexrgb("#ffffff"), hexrgb("#ffe2b0"), smoothstep(-1, 1, ex))
    ra = ring[..., None]
    rgba[..., :3] = ring_col * ra + rgba[..., :3] * (1 - ra)

    # Arrow head at the gap, pointing along the direction of travel (clockwise
    # on screen: from the bottom-right going up the right side).
    hxp = scx + ring_rx * math.cos(a0)
    hyp = scy + R * 0.06 + ring_ry * math.sin(a0)
    tx, ty = -ring_rx * math.sin(a0), ring_ry * math.cos(a0)   # d/dθ
    tl = math.hypot(tx, ty); tx, ty = -tx / tl, -ty / tl         # travel: decreasing θ
    px_, py_ = -ty, tx
    size = 34 * SS
    tip =(hxp + tx * size, hyp + ty * size)
    b1 = (hxp + px_ * size * 0.62, hyp + py_ * size * 0.62)
    b2 = (hxp - px_ * size * 0.62, hyp - py_ * size * 0.62)

    def edge_fn(p0, p1):
        return (xx - p0[0]) * (p1[1] - p0[1]) - (yy - p0[1]) * (p1[0] - p0[0])

    e1, e2, e3 = edge_fn(tip, b1), edge_fn(b1, b2), edge_fn(b2, tip)
    inside_tri = ((e1 >= 0) & (e2 >= 0) & (e3 >= 0)) | ((e1 <= 0) & (e2 <= 0) & (e3 <= 0))
    tri = inside_tri.astype(np.float32)[..., None]
    rgba[..., :3] = np.asarray(hexrgb("#ffe2b0")) * tri + rgba[..., :3] * (1 - tri)

    # Clip everything except the drop shadow to the body.
    rgba[..., 3] = np.maximum(rgba[..., 3], 0)
    img = Image.fromarray((np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")
    return img.resize((1024, 1024), Image.LANCZOS)


def write_appiconset(master: Image.Image) -> None:
    APPICON.mkdir(parents=True, exist_ok=True)
    images = []
    for pt in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = pt * scale
            name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
            im = master.resize((px, px), Image.LANCZOS)
            if px <= 64:
                im = im.filter(ImageFilter.UnsharpMask(radius=0.6, percent=60, threshold=0))
            im.save(APPICON / name, optimize=True)
            images.append({"filename": name, "idiom": "mac",
                           "scale": f"{scale}x", "size": f"{pt}x{pt}"})
    (APPICON / "Contents.json").write_text(json.dumps(
        {"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    (APPICON.parent / "Contents.json").write_text(json.dumps(
        {"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")


def main() -> None:
    master = render()
    MASTER.parent.mkdir(parents=True, exist_ok=True)
    master.save(MASTER, optimize=True)
    write_appiconset(master)
    print(f"wrote {MASTER.relative_to(ROOT)} and {APPICON.relative_to(ROOT)}")


if __name__ == "__main__":
    main()

# PRODUCT — Sphaera

> Status: **APPROVED** (2026-11-25). Items under "Open questions" remain working assumptions until confirmed.

## Name

**Sphaera** (Latin for "sphere"). Chosen 2026-11-25 after "Panoscope" was ruled out, because Panoscope 360® is an existing immersive panoramic display in the same field.

## Vision

A fast, lightweight desktop app that opens a 360° photo and lets you look around it as if you were standing where it was taken. It should feel like a first-party app on each platform: instant to open, smooth to navigate, and with nothing in the way between the user and the photo.

## Who it is for

People who have 360° photos on their computer (from consumer 360° cameras, phone panorama modes, or stitching software) and want to view them locally, without uploading them to a website or opening a heavy editing suite.

## Principles

1. **Native on each platform.** Each OS gets its own app built with that platform's UI toolkit and GPU API, so it looks and behaves the way users of that OS expect.
2. **Same viewing experience everywhere.** Platform chrome may differ, but the way a photo looks and responds to input (drag, zoom, limits, inertia) is the same on both apps.
3. **The photo is the interface.** The view fills the window, and controls stay out of the way until they're needed.
4. **Local and private.** Works fully offline. Photos never leave the machine, and the app collects no telemetry.
5. **Large photos are normal.** 8K–16K images, and larger, are the common case, not an edge case.

## Constraints (non-negotiable)

| ID | Constraint |
|---|---|
| C-1 | Two separate native apps: **Swift** on macOS, **C#** on Windows. No cross-platform UI framework or embedded webview. |
| C-2 | Supported platforms: macOS and Windows desktop only. |
| C-3 | Offline-only. No network calls, accounts or telemetry. |
| C-4 | Viewing behaviour (projection, input response, limits) must match across both apps, as defined in USER-STORIES.md. |
| C-5 | Must open equirectangular photos up to at least 16384 × 8192 without failing or degrading to an unusable state. |
| C-6 | Read-only. The app never modifies or re-saves a user's photo. |
| C-7 | Open source under the Apache License 2.0 (see /LICENSE), developed in a public GitHub repository. |

## Non-goals (v1)

- Editing, retouching, stitching or re-projecting photos
- 360° **video**
- Virtual tours, hotspots or linking between photos
- VR headset output
- Library or catalogue management (albums, tags, ratings, import)
- Sharing, cloud sync, or converting a photo to another format (saving a JPEG snapshot of the current view, US-15, is in scope)
- Linux, iOS, Android or web versions
- Cubemap, fisheye or other non-equirectangular input formats

## Open questions (to confirm)

1. **Minimum OS versions.** Assumed: macOS 14 Sonoma or later, and Windows 10 version 1809 (build 17763) or later, which is the WinUI 3 minimum.
2. **File formats.** Assumed: JPEG, PNG and HEIC. HEIC on Windows depends on the HEIF/HEVC extensions being installed.
3. **Performance targets.** Assumed: 60 fps while navigating, and a first view of an 8K photo within 1 second on a mid-range 2023 machine.
4. **Distribution.** Direct download (signed and notarized) or the Mac App Store / Microsoft Store?

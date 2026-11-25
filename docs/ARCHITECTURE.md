# ARCHITECTURE — Sphaera

> Status: **DRAFT** (2026-11-25). Single source of truth for stack, structure, domain model and conventions. Conventions here are binding. A phase that needs an exception records it as a deviation in its own PLAN.md.

## 1. Tech stack and rationale

### macOS app

| Layer | Choice | Rejected | Why | Constraint |
|---|---|---|---|---|
| Language | Swift 6 (strict concurrency) | Objective-C, C++ | Current platform language; data-race checking at compile time | PRODUCT.md C-1 |
| UI | SwiftUI, with AppKit where SwiftUI lacks an API | AppKit-only | Less code for windows, menus and panels; AppKit stays available for gaps | C-1 |
| Rendering | Metal (`MTKView`) | SceneKit, RealityKit, OpenGL | Full control of the shader; SceneKit is soft-deprecated; OpenGL is deprecated on macOS | C-5 |
| Decoding & metadata | ImageIO (`CGImageSource`) | Third-party decoders | Built in; handles JPEG, PNG and HEIC; supports subsampled decoding and XMP | C-3, US-06, US-08 |
| Project | Committed `Sphaera.xcodeproj` using folder-synchronized groups | XcodeGen, Tuist | Since Xcode 16, synchronized folders pick up added or moved files without rewriting `project.pbxproj`, which removes most of the diff noise generators existed to avoid. Contributors clone and open; no extra tool. *Preference.* | — |
| Tests | Swift Testing; XCTest for UI tests | — | Current Apple test framework | — |

### Windows app

| Layer | Choice | Rejected | Why | Constraint |
|---|---|---|---|---|
| Language | C# 14 on .NET 10 (LTS) | C++/WinRT | Requested language; LTS runtime | C-1 |
| UI | WinUI 3 (Windows App SDK) | WPF, WinForms, MAUI | Current native Windows UI; MAUI is cross-platform UI, which C-1 rules out | C-1 |
| Rendering | Direct3D 11 via Vortice.Windows, in a `SwapChainPanel` | D3D12, Win2D, OpenGL | D3D11 is enough for one textured pass and much simpler than D3D12; Win2D has no 3D | C-5 |
| Decoding & metadata | WIC (Windows Imaging Component) via Vortice | ImageSharp, SkiaSharp | Built in; supports scaled decoding and XMP metadata queries | C-3, US-06, US-08 |
| Tests | xUnit; NetArchTest for boundary rules | MSTest | Common in .NET; NetArchTest enforces §2 | — |

**Revisit trigger:** if 360° video is ever accepted into scope (it is a non-goal today), revisit D3D11 and the single-texture-per-tile approach.

### Rendering approach (both apps)

- Draw **one full-screen triangle**. The fragment shader builds the view ray for each pixel from yaw, pitch and FOV, converts it to longitude and latitude, and samples the panorama. No sphere mesh, so there are no tessellation seams or pinching at the poles.
- **Tiling:** if the image exceeds the device's maximum texture size (16384 on current Metal and D3D11 hardware), split it into a grid of tiles at load time. The shader picks the tile from longitude and latitude.
- **Progressive load (US-08):** decode a subsampled preview (≤ 4096 px wide) first, then the full image in the background.
- **Partial panoramas (US-07):** the shader maps longitude and latitude through the GPano crop rectangle; samples outside it return the background colour.
- The shader math is specified once in `shared/spec/projection.md` and implemented twice (MSL and HLSL). Both are tested against the same golden images (§2).

## 2. Structural pattern

**Pattern:** ports and adapters (hexagonal), one **pure core** per app plus platform adapters.

**Boundary rule:** the core imports only the language's standard library (`Foundation` and `simd` in Swift; the BCL in C#). No UI, GPU or imaging framework. Adapters depend on core types and interfaces, never the reverse.

```
<repo-root>/
├── CLAUDE.md
├── docs/                          # SDD artifacts
├── shared/
│   ├── spec/                      # projection.md, camera.md: math both cores implement
│   └── fixtures/                  # synthetic test panoramas + golden renders (generated, no third-party photos)
├── apps/
│   ├── macos/
│   │   ├── Sphaera.xcodeproj      # committed; folder-synchronized groups
│   │   ├── ViewerCore/            # Swift package: pure core (domain + use cases + ports)
│   │   ├── Viewer/                # app target
│   │   │   ├── Rendering/         # Metal adapter (MetalPanoramaRenderer, shaders .metal)
│   │   │   ├── Imaging/           # ImageIO adapter (decoder, XMP reader)
│   │   │   ├── Files/             # folder enumeration adapter
│   │   │   └── UI/                # SwiftUI views, menus, input → core intents
│   │   └── ViewerTests/           # app-hosted tests (renderer, decoder, UI)
│   └── windows/
│       ├── Viewer.sln
│       ├── Viewer.Core/           # class library: pure core
│       ├── Viewer.Core.Tests/
│       ├── Viewer.App/            # WinUI 3 app
│       │   ├── Rendering/         # D3D11 adapter (shaders .hlsl)
│       │   ├── Imaging/           # WIC adapter
│       │   ├── Files/
│       │   └── UI/
│       └── Viewer.ArchTests/      # NetArchTest boundary checks
```

**Enforcement:**

- macOS: `ViewerCore` is a Swift package with no dependencies. Importing AppKit, SwiftUI, Metal or ImageIO in it fails to build on purpose, because it only links Foundation.
- Windows: `Viewer.Core` targets plain `net10.0` (not `-windows`), so WinUI and WIC types don't exist for it. `Viewer.ArchTests` also asserts it references no `Vortice.*`, `Microsoft.UI.*` or `Windows.*` namespaces.
- **Parity:** both cores run the same table-driven test cases, stored as JSON in `shared/fixtures/core-cases/`, for camera math, detection and folder ordering. Renderers are checked against the same golden images with a per-pixel tolerance.

## 3. Domain objects

The names come from USER-STORIES.md. The same model exists in both cores, with the same names. Angles are degrees in the API and radians only inside the math.

### Viewer  (entity, aggregate root)
The one open-photo session in a window. All view changes go through it.
State: `empty` → `loading(Photo)` → `showing(Panorama | FlatPhoto)`; `showing` → `loading` when the user opens another photo or moves through the folder sequence.
Invariants:
  - A failed load leaves the previous `showing` state unchanged (US-12)
  - The view is always valid for the current panorama's coverage (see Viewpoint)

### Photo  (value object)
A file reference plus decoded size and parsed metadata (`PhotoInfo`). Immutable.

### Panorama  (value object)
A Photo plus its `Projection`. Created only by `PanoramaDetector` (US-06), or by an explicit user override.

### Projection  (value object)
`full` or `partial(CropArea)`. `CropArea` holds the GPano full width and height, cropped size and left/top offsets.
Invariants: the crop lies within the full panorama; all values are greater than zero.

### Viewpoint  (value object)
The stories' "view": `yaw`, `pitch`, `fov` (horizontal field of view). Immutable; every change returns a new Viewpoint. Not named `View`, which clashes with `SwiftUI.View` (see §5). Semantics and constants: shared/spec/camera.md.
Invariants:
  - `fov` ∈ [30°, 110°] (US-03)
  - `pitch` ∈ [−90°, +90°] (US-02)
  - `yaw` is normalised to [0°, 360°) for full panoramas. For partial panoramas, yaw and pitch are clamped so the view stays within the covered area (US-07).

### Camera  (domain service)
Pure functions: drag delta → new Viewpoint (US-02), zoom step → new Viewpoint (US-03), key rate × time → new Viewpoint (US-04), and inertia decay (US-02).

### FolderSequence  (value object)
An ordered list of supported photo URLs and the current index. Natural-sort order; wraps at both ends (US-09).

### PhotoInfo  (value object)
File name, pixel size, byte size, capture date?, camera model?, GPano fields? (US-11).

### Ports  (interfaces the core requires)
`PhotoDecoder` (preview + full decode, metadata) · `PanoramaRenderer` (draw a Panorama from a Viewpoint) · `FolderReader` (list sibling files).

## 4. Paradigm and conventions

**Core:** functional core. Value objects and pure functions, with state transitions on `Viewer` only. Tested without a GPU, a window or the file system.
**Adapters:** imperative shell. They turn platform events into core calls and core state into pixels. Each adapter is a thin translation layer with no viewing logic.

Enforced:

- Constructors and factories validate invariants; no partially valid domain value exists.
- Viewing behaviour (limits, rates, inertia constants) is defined only in the core, never in UI or renderer code.
- Errors are values (`throws` with typed errors in Swift, result types or exceptions only at adapter boundaries in C#). No crash on bad input files.
- Decoding and tiling run off the main or UI thread; the UI thread never blocks on I/O.
- Every behaviour change that affects both apps updates `shared/spec/` and `shared/fixtures/core-cases/` first, then both cores.
- Comments explain *why*; the code already says what.

Explicitly NOT enforced:

- Function-length limits
- One-assertion-per-test
- Sharing code between the two apps (C-1 is deliberate; parity comes from shared specs and fixtures, not shared code)

## 5. Decision log

```
2026-11-25  Chose two native apps (Swift/macOS, C#/Windows) over Tauri, Electron, Qt and wgpu.
            Reason: first-class platform feel valued over a single codebase. Parity is
            handled through shared/spec + shared fixtures.
2026-11-25  Chose ray-cast full-screen pass over a sphere mesh for rendering.
2026-11-25  Chose a single monorepo (docs/, shared/, apps/macos, apps/windows) over separate
            app repos plus a docs-only repo. Reason: spec, fixtures and both apps change in
            one commit; PLAN/VERIFICATION links stay valid; CLAUDE.md loads alongside the code.
            Team and release separation via CODEOWNERS, path-filtered CI and prefixed tags
            (macos-vX.Y.Z, windows-vX.Y.Z). Revisit trigger: the apps get different owners or
            access rules.
2026-11-25  Replaced XcodeGen (never adopted in code) with a committed Xcode project
            using folder-synchronized groups. Reason: no extra tool for contributors;
            synchronized folders already avoid project-file churn. Revisit trigger:
            frequent merge conflicts in project.pbxproj.
2026-11-25  Named the view value object Viewpoint instead of View, in both cores.
            Reason: ViewerCore's View made every SwiftUI file that imports the core
            ambiguous (`struct X: View` would not compile). The stories keep saying
            "view"; only the type name differs.
```

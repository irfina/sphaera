# Sphaera

A fast, lightweight viewer for 360° photos. Open an equirectangular panorama and look around it as if you were standing where it was taken.

Sphaera is three apps, each native to its platform:

- **macOS**: Swift, SwiftUI and Metal
- **Windows**: C#, WinUI 3 and Direct3D 11
- **Web**: TypeScript, plain DOM and WebGL2, running entirely in the browser

The three apps share a written spec and test fixtures, but no code. A photo looks and responds the same way in all of them.

## Principles

- **Local and private.** Works offline, with no accounts and no telemetry. Photos never leave your machine, not even in the web app.
- **Read-only.** Sphaera never modifies or re-saves your photos.
- **Large photos are normal.** Panoramas of 16384 × 8192 and larger are expected, not an edge case.
- **The photo is the interface.** The view fills the window, and controls stay out of the way.

Sphaera views still, equirectangular photos. It does not edit or stitch photos, play 360° video, build virtual tours or output to VR headsets.

## Status

Work in progress, not yet released.

| App | Status |
|---|---|
| macOS | All v1 features built and verified |
| Web | Open a photo and look around; the remaining features come next |
| Windows | Not started |

See [docs/ROADMAP.md](docs/ROADMAP.md) for the phase plan.

## Repository layout

```
apps/
  macos/     Xcode project, ViewerCore Swift package, Metal renderer
  web/       TypeScript core, WebGL2 renderer, Playwright tests
  windows/   WinUI 3 app (planned, not created yet)
shared/
  branding/  app icon and the script that generates it
  spec/      projection and camera math that every app implements
  fixtures/  synthetic test panoramas and golden renders
docs/        product, user stories, architecture, roadmap, phase notes
```

## Building

### macOS

Needs Xcode 16 or later. Shaders also need the Metal Toolchain, which Xcode doesn't install by default (run once per Xcode version):

```bash
xcodebuild -downloadComponent MetalToolchain
```

From the repo root:

```bash
swift test --package-path apps/macos/ViewerCore
```

```bash
xcodebuild -project apps/macos/Sphaera.xcodeproj -scheme Sphaera -destination "platform=macOS" build
```

```bash
xcodebuild -project apps/macos/Sphaera.xcodeproj -scheme Sphaera -destination "platform=macOS" test
```

Or open `apps/macos/Sphaera.xcodeproj` in Xcode and run the `Sphaera` scheme.

### Web

Needs Node 24 or later. From `apps/web`:

```bash
npm ci
```

```bash
npm run build && npm run serve
```

Then open http://127.0.0.1:4360/.

Tests:

```bash
npm run test:core
```

```bash
npx playwright install chromium firefox webkit
```

```bash
npm run test:browser
```

The browser tests run in Chromium, Firefox and WebKit. Add `-- --project=chromium` to run one engine. Browser installation is needed once per Playwright version and takes about 1.2 GB.

### Windows

Build instructions will be added when work on the Windows app starts.

## Documentation

- [Product](docs/PRODUCT.md): goals, principles, constraints and non-goals
- [User stories](docs/USER-STORIES.md): requirements and acceptance scenarios
- [Architecture](docs/ARCHITECTURE.md): stack, structure and conventions
- [Roadmap](docs/ROADMAP.md): phase order and story coverage

## Contributing

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/). Test fixtures must be synthetic or generated, never third-party photos.

## License

[Apache License 2.0](LICENSE)

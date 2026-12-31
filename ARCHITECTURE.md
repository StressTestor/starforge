# starforge architecture

## project overview

Starforge is a local editor and renderer for stills and short loops. The Mac app draws its live Cinema canvas with Metal. A Python worker renders files from an immutable copy of the selected composition. It calls the same Metal implementation for Cinema and the original NumPy and Pillow implementation for Classic. The CLI can run independently.

## stack and dependencies

| part | implementation |
| --- | --- |
| desktop | macOS 14+, Swift 6, SwiftPM, SwiftUI, Observation, AppKit and ImageIO |
| preview and Cinema export | MetalKit, QuartzCore, Core Graphics, an embedded Metal shader and a small C interface consumed via `ctypes` |
| Python package | Python 3.12+, NumPy 2.4.2, Pillow 12.1.0, setuptools. `pyproject.toml` explicitly packages only `starforge`. |
| optional runtime | BeeWare Python-Apple-support 3.12-b9 and matching CPython 3.12 wheels for the build architecture |
| motion | Pillow GIF writer, AVFoundation and Accelerate for native H.264, optional FFmpeg with libx264 and libvpx-vp9, optional ffprobe for inspection |
| checks | pytest, Swift Testing, SwiftPM checks and parity executables |

## directory structure

```text
Package.swift                         target graph and macOS minimum
StarforgeLab/
  App/Sources/
    StarforgeLabApp.swift             window, toolbar, commands, jobs and quit handling
    Studio.swift                      main-actor editor, history, comparison and exports
    CanvasView.swift, MetalCanvas.swift
                                      stage, clock, gestures, transport and MTKView
    Inspector.swift, Shelf.swift      adjustments, seeds and subject previews
    LibraryView.swift, PicksSheet.swift
                                      saved shots, history, imports and ranked review
    ExportSheet.swift, SizeSheet.swift, Theme.swift
                                      export, search, dimensions, shortcuts and styles
  Packages/
    StarforgeCore/Sources/            SceneRecipe, Composition, undo, requests and manifests
    StarforgeMetal/Sources/           CanvasRenderer.swift and Light.swift
    StarforgeEngine/Sources/          engine discovery, argv, child process and events
    StarforgePersistence/Sources/     LibraryStore, HistoryStore and OutputLayout
  Movie/Sources/MovieWriter.swift     StarforgeMovie, a child process for native MP4
  Checks/                             StarforgeLabChecks and original v7 JSON fixtures
  Tests/                              Swift Testing editor and packaged workflow tests
  Parity/                             bundled service versus bundled CLI
  Support/                            C launcher for the private interpreter
  Resources/                          instructions and ignored runtime payload
starforge/
  config.py, genome.py, presets.py    bounds, Classic geometry and available palettes
  renderer.py, lensing.py, palette.py Classic pixels and renderer dispatch
  cinema.py                           shared Metal frame and layout bindings
  scoring.py, curation.py             metrics, heuristic and Studio curators
  selection.py, collection.py         normalization, frontier and batch order
  gallery.py, studio.py               seed sheet, local proof and portable review
  recipes.py, cli.py, video.py        imports, staging, manifests and encoders
script/                               build_and_run.sh, bundle.py and draw_icon.swift
scripts/                              optional runtime preparation and parity runner
tests/                                Python regression suites and reference data
tools/                                output inspection and golden pixel maintenance
docs/                                 verification, editor captures, demo excerpt and still cover
.github/workflows/ci.yml              Linux packaging and macOS checks
.codex/environments/                  local Run action
.build/, dist/                        ignored SwiftPM products, local app and renders
```

## key patterns

### the editor

- `Studio` owns one editable B, a reference A, a bounded undo stack, transport state and a single active job. A drag records one edit. Swap saves both shots. A shared phase offset keeps playback, pause, scrub and frame steps aligned without changing saved pins.
- `SceneRecipe` holds the subject, seed, palette and art direction. `Composition` adds the canvas, duration and optional source frame rate. Frame counts derive from duration and the chosen time base. Opening a 42-frame, 24 fps recipe retains 1.75 seconds.
- A scene switch recalls the last seed, light and camera for that subject, retaining the current size and time. Variations preview deterministic offsets from the seed. New Seed explicitly rerolls. Export/search controls never generate a new canvas.
- `CanvasRenderer` compiles the Metal source on startup outside the main actor. One pipeline, a seeded mipmapped noise texture and per-draw command buffers serve the window and thumbnails. Two scissor rectangles in one pass draw a comparison at the same framing. The divider and badges belong to the UI and never enter an export.
- A click in Compare animates `Stage.animatableData`. The live Metal pass draws the line and handle at the same rounded column it uses to split the images. Offscreen renders omit both. SwiftUI handles input, accessibility and the two labels. Dragging and Reduce Motion skip interpolation. Moving the divider leaves both compositions intact.
- The export sheet reserves the same space for all four formats so switching formats keeps the preview and actions in place. PNG shows the frame time and aspect ratio.
- `MTKView` draws on demand while paused. During playback it targets 60 Hz and evaluates phase from elapsed time. The playhead updates independently. Above 2560 × 1440 pixels of area, motion and live adjustments reduce drawable resolution proportionally. The paused view returns to its native backing resolution. Exports always use the requested dimensions.
- Focus collapses the controls, keeps the inspector and thumbnails alive and suspends the playhead display. The frontmost layer owns Escape. Sheets and alerts take priority over Focus, which takes priority over returning to Canvas.
- Lazy grids render thumbnails off the main actor. An in-memory `NSCache` uses recipe and preview dimensions as its key. Its limits are 128 previews and 48 MiB. Exported posters use ImageIO downsampling so opening a library does not decode every full-size image.
- The CLI and app share the `starforge_render_bgra` and `starforge_layout` code paths through `libStarforgeMetal.dylib`. Palette parameters are separate from the seeded layout stream. The shader uses periodic motion. The first loop frame samples the poster phase. Supersampling applies only to the PNG.

### Classic compatibility

- `Genome.from_seed` fixes the Classic draw sequence. Append new draws after the locked sequence. Each secondary subject has an independent salted RNG. `test_rng_order_lock_v5`, `test_rng_isolation_v5` and `test_golden_pixels_v5` cover distinct invariants. Pixel references are keyed by OS, architecture, Python, NumPy and Pillow versions. Do not regenerate them to hide a rendering regression.
- The black hole uses a strong-deflection lookup, an inclined disk, a gravitational fold and a photon ring. The lookup returns zero inside the photon sphere. The fold samples an ellipse with the disk thickness as the vertical scale. Image y increases downward. A smooth disk source feeds the invariant secondary arc. Strips bound transient RGB and interpolation arrays.
- The lensed galaxy uses a singular isothermal sphere and seeded sources. The pulsar and wormhole have their own surface and motion paths. Sparse stars still consume the original random stream. The Classic palette participates in structure. Its original poster phase, frame sampling and typography remain separate from Cinema.

### selection and replay

1. Search uses clean candidates in the requested aspect ratio. Analysis uses up to a 1920-pixel long edge in Cinema or 960 in Classic, preserving the minimum short edge. Classic scores up to three candidates at once in input order. Display tile size is independent. Scoring retains aspect and normalizes distance in short-edge units.
2. A seed sweep stays on the requested scene and palette. A batch steps the seed by 7919 modulo 2⁵³ and cycles palettes. Cross-subject visits all four subjects before advancing the palette. When both sweeps run the batch selects the poster.
3. `--curator` chooses the metrics. `--studio` orders by within-subject normalized total, then raw total and a deterministic identity tie break. A regular batch uses raw score. Frontier flags use the common metric keys. Inputs, selected identity, complete Studio order and the top-k collection are distinct in the manifest.
4. The poster, loop, collection, Studio badge and direct replay share that identity. The full Studio survives top-k truncation. The proof contains separate commands for a direct render and a repeat search. CLI `--pick` is one-based. The importer accepts whitelisted values only. Embedded commands and output paths have no authority.
5. Version 1 recipes include art direction, dimensions, fps, frames, format and sampling options. `starforge-pins` carries shared settings plus selected identities. Pre-version v7 manifests retain their historical ordering. Original three-field pins use Classic defaults on the CLI. The Mac canvas opens Cinema documents.

### jobs and file ownership

- `RenderService` validates the request and launches argv directly. It drains merged stdout/stderr on a worker queue, reports structured progress, and waits for the child on cancellation. `Studio` keeps an export snapshot while subsequent canvas edits remain available.
- A render needs a new or empty destination. The CLI writes a unique private sibling directory. It publishes by rename only after media, HTML and JSON succeed. A competing completed export blocks publication. No ordinary render copies source, deletes the destination or recursively cleans user paths.
- SIGTERM unwinds the Python job. FFmpeg receives RGB frames through stdin, and its errors are captured separately. GIF palette creation overlaps the next frame with at most one pending write. Per-frame delays use rounded cumulative centiseconds. MP4 and WebM use the same time base and pad odd edges for 4:2:0 video.
- In the portable app, an MP4 request without FFmpeg streams RGB24 to `StarforgeMovie`. It converts to BGRA and passes frame timestamps to AVAssetWriter. A separate scratch directory inside the job contains any temporary fast-start files. Only the finished movie moves to the export.
- Defaults are 24 fps and 42 frames for the CLI. The app starts with a four-second canvas and offers 60 fps MP4. Side lengths are 64–5000 inclusive, including the 5000-pixel limit on the supersampled long edge. GIF allows up to 50 fps and 240 million total preview pixels. Maximum frame counts are 180 Classic and 360 Cinema.

## database schema

There is no database. The private library defaults to `~/Library/Application Support/StarforgeLab`.

| relative path | contents |
| --- | --- |
| `Canvas/studio-v1.json` | active composition, last composition by subject, saved pins, reference and destination |
| `Canvas/exports.json` | versioned render records with request, manifest, output directory and timestamp |
| `history.json` and `Renders/` | previous app data, read-only to this editor |

The persistence actor uses atomic file writes. A failed load disables writes to protect unreadable state. Each new export gets a separate human-readable directory under `~/Pictures/Starforge` or the chosen parent. Moving that folder can break a Finder shortcut. Its recipe remains portable.

## environment variables

| variable | use |
| --- | --- |
| `STARFORGE_DATA_HOME` | isolated state root for tests. If set, the default export parent is its `Starforge` child. |
| `STARFORGE_ENGINE_ROOT` | development checkout override |
| `STARFORGE_BUNDLE_RESOURCES` | explicit app resources for packaged tests and parity |
| `STARFORGE_METAL_LIBRARY` | absolute path to the matching dynamic library for Cinema |
| `STARFORGE_MOVIE_WRITER` | path to `Resources/bin/StarforgeMovie`. The app clears inherited values and sets it only for a bundled executable. |
| `STARFORGE_TEST_METAL=1` | opt into hardware and real editor workflow tests |
| `STARFORGE_FRAME_METRICS=1` | first drawable and presentation diagnostics on stdout. Only 121 distinct positive presentation times qualify for a frame rate. Incomplete samples report callback rate and the available interval count. |
| `BUILD_CONFIGURATION` | build script mode, `release` by default or `debug` |
| `PYTHONHOME`, `PYTHONPATH` | private interpreter home and current engine plus pinned dependencies |
| `PYTHONDONTWRITEBYTECODE`, `PYTHONHASHSEED`, `PYTHONNOUSERSITE` | worker isolation and repeatability |
| `PATH` | dev Python and FFmpeg discovery. The native worker also checks common Homebrew paths. |

## deployment and infrastructure

Local SwiftPM builds stage `dist/StarforgeLab.app`. The builder copies the current Python package and Metal library together, uses existing runtime resources when available, and creates the icon locally. It refuses unknown or active builds and restores the previous local bundle on verification failure. The builder compiles the Python launcher for the app’s minimum macOS version. It does not install the app.

GitHub Releases hosts the Apple silicon ZIP, SHA-256 checksums, demo and walkthrough. The app includes its Python runtime. Xcode signs it with a Developer ID and submits it to Apple for notarization. The ticket is stapled to the app before creating the ZIP and its checksum. The source tree contains only a short animated excerpt, a static cover and sample stills. Signing and publication happen separately from CI.

GitHub Actions defines an Ubuntu job for the editable install, tests, FFmpeg, smoke render and wheel run outside the checkout. Its macOS job runs the Python suite plus Swift build, tests and manifest checks. Device-dependent Metal tests require a local Mac with a GPU.

## external services and integrations

Rendering, scoring, storage and the HTML review are offline. The optional runtime preparation script downloads the BeeWare archive and pinned wheels. The build machine supplies Xcode tooling. FFmpeg and ffprobe are external executables. No authentication, remote event collection, hosted API or cloud store is used.

## gotchas

- The binary payload uses wheels for the build architecture. A universal launcher alone does not make the app universal.
- A standalone Python wheel supports Classic by itself. Cinema also requires the corresponding Mac library. A development bundle without a private runtime relies on the checkout and Python environment.
- The status of every optional output is in `manifest.json`. `--video` can finish a GIF without FFmpeg and reports both movie skips. `--movie` uses FFmpeg or the bundled Mac writer. All formats requires FFmpeg for WebM. The native sheet disables unsupported choices.
- Pillow font availability can change typeset artwork across machines. Exact pixel tests are scoped to a matching environment. MP4 and WebM are lossy. No exact match is promised across GPU or compiler versions.

## commands

```sh
python -m pytest -q -rs -p no:cacheprovider
swift build -c release
swift test
swift run StarforgeLabChecks
./script/build_and_run.sh --verify
export STARFORGE_BUNDLE_RESOURCES="$PWD/dist/StarforgeLab.app/Contents/Resources"
STARFORGE_TEST_METAL=1 swift test
STARFORGE_TEST_METAL=1 .build/release/StarforgeLabChecks
STARFORGE_TEST_METAL=1 python -m pytest -q -rs -p no:cacheprovider
.build/release/StarforgeLabChecks --benchmark
.build/release/StarforgeLabChecks --pace 1810 1018
.build/release/StarforgeLabParity
python tools/inspect_outputs.py path/to/export
```

Last updated 2026-12-31.

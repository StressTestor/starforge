# starforge

Found a black hole you like? Try it in blue. The disk, the stars and the camera stay put.

[**Download Starforge 7.1.0 for Mac**](https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-7.1.0-macOS-arm64.zip) · [60-second demo](https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-Demo-Compact.mp4) · [Two-minute walkthrough](https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-Walkthrough.mp4)

<a href="https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-Demo-Compact.mp4">
  <picture>
    <source media="(prefers-reduced-motion: no-preference)" srcset="docs/samples/starforge-demo.webp">
    <img src="docs/samples/starforge-cover.jpg" width="100%" alt="Starforge demo. A black hole opens in the Mac editor, changes from gold to blue and appears in a split comparison.">
  </picture>
</a>

Starforge draws black holes, [neutron stars](docs/samples/starforge-mac.png), lensed galaxies and wormholes on your Mac. Metal computes the image in real time using lensing math and a repeatable seed. Save the recipe and you can come back to the same frame. Everything runs locally.

## get the Mac app

The [Mac ZIP](https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-7.1.0-macOS-arm64.zip) runs on **Apple silicon (M1 or later) with macOS 14 or newer**. Unzip it, drag `Starforge.app` into Applications and open it. You can export PNG, GIF and MP4 without installing anything else.

This build is signed with a Developer ID. Apple hasn’t notarized it, so macOS may block the first launch. If you trust the download, follow [Apple’s instructions for opening the app](https://support.apple.com/en-us/102445). The [release](https://github.com/StressTestor/starforge/releases/tag/v7.1.0) includes checksums and the [full-quality demo](https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-Demo.mp4).

## the first minute

1. Pick a scene from the strip. Drag the image to move it. The five swatches change the light while the seed and camera stay put.
2. Press **Space** to play. Scrub to a frame or step with **,** and **.**. Press **F** for a [larger view](docs/samples/focus.png) and **Esc** to bring the controls back.
3. Save a composition with **⌘S**. Set it as reference A with **⇧⌘A**, try a new palette, then press **⌘2**. Click anywhere on the image to move the divider there, or drag it yourself. **Swap** makes A editable. **⌘Z** puts both sides back.
4. Try **Variations** for four more seeds. **⌘B** runs a wider search. Review the shortlist or every pick. Your canvas stays put until you open one.
5. Press **⌘E** to export the current frame or start a loop there. You can keep editing while it renders. The export uses the settings you started it with.

![One black hole with a warm and a cold palette in Compare](docs/samples/compare.png)

**⌘1** returns to Canvas, **⌘3** opens Library, and **⌘/** lists shortcuts. Click a slider’s value to reset just that control. The dice button deliberately rolls a new seed. Each scene remembers its own seed, palette and camera.

## where the files go

The Mac app creates a fresh folder per export under `~/Pictures/Starforge` unless you choose another location. **Show in Finder** takes you to the result. Each folder includes `manifest.json`, `index.html` and a PNG. Open the HTML directly to see the proof and rerun commands. It needs no server.

| choice | additional files | useful for |
| --- | --- | --- |
| PNG | none | the displayed still, optionally supersampled |
| MP4 | H.264 movie | full-color motion at 24, 30 or 60 fps |
| GIF | looping GIF and frame sheet | a small preview |
| All formats | GIF, frame sheet, MP4 and VP9 WebM | a matched set with one duration |

GIF and All formats can make smaller loops while keeping the full PNG. The Mac download uses the built-in H.264 encoder for MP4 when FFmpeg is absent. **All formats** adds WebM and requires FFmpeg with libx264 and libvpx-vp9.

**⌘O** opens a Cinema manifest or `starforge_pins.json` from the offline Studio page. Pins retain camera, light, canvas shape and loop timing. Library keeps saved compositions, completed exports and a read-only view of the previous app’s export index. When moving work between Macs, keep the export folder.

## cinema and classic

**Cinema** is the live Mac canvas. The window and exported frames use the same Metal shader. A seed controls structure separately from the palette. The starting seed is `260613`.

| scene | starting palette | subject |
| --- | --- | --- |
| Last Light | Event Horizon | `black-hole` |
| Blue Hour | Cold Singularity | `neutron-star` |
| Afterglow | Cold Singularity | `lensed-galaxy` |
| Elsewhere | Deep Field | `wormhole` |

**Classic** is the original NumPy and Pillow renderer. It remains the default for the Python CLI. Choose **File → Classic Render** on Mac for its typeset posters, clean stills, loops and batch searches. Its palette participates in geometry and it has its own camera. Use the CLI for Classic recipe replay.

<details>
<summary>Classic samples</summary>

| black hole | lensed galaxy |
| --- | --- |
| ![Classic event horizon](docs/samples/black-hole-event-horizon.png) | ![Classic lensed galaxy](docs/samples/lensed-galaxy-deep-field.png) |
| ![Classic pulsar](docs/samples/neutron-star-neon-collapse.png) | ![Classic wormhole](docs/samples/wormhole-solar-wound.png) |

</details>

## building the Mac app

The project targets macOS 14 or later with a Metal-capable GPU and Swift 6. From the repository root, with the toolchain and Python dependencies available, run

```sh
./script/build_and_run.sh --verify
open dist/StarforgeLab.app
```

The default build is release. `--build-only` skips launch. `--verify` launches a temporary profile and waits for a drawable callback. The builder refuses to replace an unrecognized or running app. It does not install anything.

A checkout build without the private runtime needs `python3` with the pinned dependencies available to the app. For a portable build, [prepare the optional runtime](StarforgeLab/Resources/README.md) before building. The runtime and wheels are local build artifacts. The local build script leaves Developer ID signing and notarization to the distributor.

## command line

Use Python 3.12 or newer. The standalone CLI needs FFmpeg for movies. In a development environment, `python -m pip install -e ".[test]"` installs the CLI and test dependencies. Every command needs a fresh or empty output folder. The CLI refuses to replace files, populated directories or symlinks.

```sh
# Original engine, clean PNG
starforge --output classic-print --subject black-hole --preset event-horizon --clean --still

# Live Mac look, four seconds at 60 fps. Requires the Metal build and FFmpeg.
swift build -c release --product StarforgeMetal
starforge --output blue-hour --look cinema --subject neutron-star \
  --preset cold-singularity --seed 260613 --width 1920 --height 1080 \
  --frames 240 --fps 60 --movie

# Review 20 candidates and keep the top six on the contact sheet.
starforge --output choices --look cinema --width 1920 --height 1080 \
  --frames 96 --batch 20 --top-k 6 --cross-subject --studio --curator studio --still

# Reproduce the poster or choose any Studio rank, including one outside the six.
starforge --output reprise --recipe choices/manifest.json
starforge --output ninth --recipe choices/manifest.json --pick 9
starforge --output favorite --recipe starforge_pins.json --pick 1 --still
python tools/inspect_outputs.py ninth
```

A standalone Python wheel contains the Classic engine. For Cinema outside a checkout, set `STARFORGE_METAL_LIBRARY` to the absolute path to the matching `libStarforgeMetal.dylib`. The app sets this for its own exports.

| controls | behavior |
| --- | --- |
| `--seed`, `--subject`, `--preset` | choose the structure, scene and palette. The other palette names are `neon-collapse` and `solar-wound`. |
| `--width`, `--height`, `--supersample` | 64–5000 pixels per side, with a maximum internal side of 5000. The still can sample at 1×, 2× or 3×. |
| `--look cinema` | enables `--zoom`, `--angle`, `--pan-x`, `--pan-y`, `--phase`, `--exposure` and `--glow`. Phase runs from 0 to 1. |
| `--still`, `--movie`, `--gif`, `--video` | choose one. GIF is the CLI default. `--video` adds both movies when FFmpeg is present and records any skip. |
| `--frames`, `--fps` | duration is frames divided by fps. Classic accepts 2–180 frames, Cinema 2–360. GIF accepts up to 50 fps and MP4 alone up to 60. |
| `--scale-preview` | keeps the PNG full-size. Loops fit a 960-pixel long edge in Cinema or 900 in Classic, subject to the minimum short edge. |
| `--seed-gallery` | compare seeds for the requested subject and preset. A simultaneous batch picks the final poster. |
| `--batch`, `--top-k`, `--cross-subject` | sample seeds and palettes. Cross-subject cycles four subjects per palette. |
| `--curator studio` | scores a clear subject and visible detail. `heuristic` favors tonal contrast. |
| `--studio` | ranks within subjects and exports the full interactive review. Without it, batch order follows the raw score. |
| `--recipe`, `--pick` | start from one frame. Pick numbers start at 1. Additional CLI options override the saved defaults. |
| `--clean`, `--progress` | omit Classic type and print progress respectively. Cinema artwork is always clean. |

The Studio page marks the exported poster. Changing its filters or sort order leaves the export alone. **Export pins** saves selected recipes in Studio order. A score is a way to shorten a search. Pick the one you like.

[Architecture and test commands](ARCHITECTURE.md) · [Mac verification](docs/verification.md) · [Remaining work](ROADMAP.md) · [Changelog](CHANGELOG.md)

# starforge

Keep the planet. Try a different sky.

[**Download Starforge 7.2.0 for Mac**](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2.0-macOS-arm64.zip) · [Watch the 48-second trailer](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2-More.mp4) · [4K](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2-More-4K.mp4) · [Vertical](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2-More-Vertical.mp4)

<a href="https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2-More.mp4">
  <picture>
    <source media="(prefers-reduced-motion: no-preference)" srcset="docs/samples/more.webp">
    <img src="docs/samples/more.jpg" width="100%" alt="Watch More, the Starforge 7.2 trailer. Five new space scenes, from the rings of a planet to a solar eclipse.">
  </picture>
</a>

Starforge is a space art studio for Mac. Metal computes every Cinema frame locally from a recipe. The black holes use lensing math. All six black holes at 0:32 in the trailer use seed `260613`. Change the shape of the disk, keep the stars in place and save the recipe to get back to that frame.

**Try a shot from the trailer.** [Download the 59 recipes](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2-Recipes.zip), unzip them and press **⌘O** in Starforge. Open `Editor/00-Cassini.json`. Lock **Camera**, **Subject** and **Motion**, leave **Sky** and **Colors** open, then press **⌘G** and choose **Wild**. Pick **Take 2** for the shot at 0:28. The widescreen and portrait folders contain the clean scenes before the titles and camera moves.

## get the Mac app

The [Mac ZIP](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2.0-macOS-arm64.zip) runs on **Apple silicon (M1 or later) with macOS 14 or newer**. Unzip it, drag `Starforge.app` into Applications and open it. You can export PNG, GIF and MP4 without installing anything else.

The app is signed with a Developer ID and notarized by Apple. The ticket is stapled to the app. Upgrading from 7.1? Your saved work opens in 7.2, which writes to separate library files.

[Release notes](https://github.com/StressTestor/starforge/releases/tag/v7.2.0) · [SHA-256 checksums](https://github.com/StressTestor/starforge/releases/download/v7.2.0/SHA256SUMS.txt) · [Trailer captions](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2-More.en.srt)

## the first minute

1. Pick a scene from the strip. Drag the image to move it. The five swatches change the light while the seed and camera stay put.
2. Press **Space** to play. Scrub to a frame or step with **,** and **.**. Press **F** for a [larger view](docs/samples/focus.png) and **Esc** to bring the controls back.
3. Save a composition with **⌘S**. Set it as reference A with **⇧⌘A**, try a new palette, then press **⌘2**. Click anywhere on the image to move the divider there, or drag it yourself. **Swap** makes A editable. **⌘Z** puts both sides back.
4. Use **More like this** (**⌘G**) for eight new takes. **⌘B** runs a wider search. Review the shortlist or every pick. Your canvas stays put until you open one.
5. Press **⌘E** to export the current frame or start a loop there. You can keep editing while it renders. The export uses the settings you started it with.

![One black hole with a warm and a cold palette in Compare](docs/samples/compare.png)

**⌘1** returns to Canvas, **⌘3** opens Library, and **⌘/** lists shortcuts. Click a slider’s value to reset just that control. The dice button deliberately rolls a new seed. Each scene remembers its own seed, palette and camera.

## what’s new in 7.2

Five new scenes bring the total to nine. In **Featured**, start with a ringed planet, a pair of stars trading matter, the remains of a supernova, a comet or an eclipse.

![Nine editable Starforge frames including a ringed planet, a binary system, a supernova remnant, a comet and an eclipse](docs/samples/featured.jpg)

Try **Featured → Cassini**. Say you like the rings, but want a different sky. Open **Locks**, keep **Camera**, **Subject**, **Colors** and **Motion** locked, and leave **Sky** open. Press **⌘G** to see the original alongside eight takes. **⇧⌘G** opens the bigger grid.

For a phone wallpaper, set the canvas to **9:16** before picking a Featured shot. Each has a second composition for portrait. Resizing an existing shot keeps the camera where you put it.

- Pick **Subtle**, **Explore** or **Wild**. Choose a take and press **⌘G** again to branch from it. The back arrow revisits a batch without changing the canvas. **⌘2** compares a take with its parent unless you set a reference.
- Camera and Motion start locked. The dice and typed seeds change unlocked camera, subject and sky seeds. The shuffle button beside Meteors changes only the sky. Direct controls still work on locked layers.
- **⇧⌘C** copies the full recipe. **⇧⌘V** opens it. A seed alone can’t tell you which camera or sky you kept. **⌘O** opens a saved recipe or lets you browse a file with multiple picks.
- In **Last Light**, change **Form** and drag **Disk opening**. The [six black hole forms](docs/samples/black-hole-forms.jpg) use the same seed, palette and framing in this comparison. The reverse button changes direction at the current frame.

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

There are 22 forms across nine scenes. Each has an `original` form plus the alternatives below.

| scene | starting palette | subject | other forms |
| --- | --- | --- | --- |
| Last Light | Event Horizon | `black-hole` | `edge-on`, `open-disk`, `cinders`, `warped`, `jets` |
| Blue Hour | Cold Singularity | `neutron-star` | `magnetar` |
| Afterglow | Cold Singularity | `lensed-galaxy` | `arcs` |
| Elsewhere | Deep Field | `wormhole` | `twin` |
| Rings | Event Horizon | `ringed-planet` | `steep` |
| Siphon | Event Horizon | `binary-stars` | `surge` |
| Veil | Event Horizon | `supernova-remnant` | `torn` |
| Perihelion | Event Horizon | `comet` | `split` |
| Totality | Event Horizon | `eclipse` | `annular` |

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

The default build is release. `--build-only` skips launch. `--verify` uses a temporary profile and checks the first presented frame. When the display is asleep or the window is completely covered, it reports GPU completion separately. The builder refuses to replace an unrecognized or running app. It does not install anything.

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

# Keep the camera, change the sky and turn the rings toward us.
starforge --output rings --look cinema --subject ringed-planet --form steep \
  --preset event-horizon --camera-seed 260613 --sky-seed 98144 --sky nebula \
  --meteors --amount -0.1 --width 1920 --height 1080 --still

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
| `--form`, `--amount` | choose a form from the Cinema table and adjust the scene’s main control from −1 to 1. |
| `--sky`, `--meteors`, `--reverse` | choose `original`, `nebula`, `aurora` or `star-river`. Add meteors or reverse the loop. `--no-meteors` and `--no-reverse` turn them off during replay. |
| `--camera-seed`, `--subject-seed`, `--sky-seed` | override individual Cinema layers. Each follows `--seed` unless you supply an override. |
| `--still`, `--movie`, `--gif`, `--video` | choose one. GIF is the CLI default. `--video` adds both movies when FFmpeg is present and records any skip. |
| `--frames`, `--fps` | duration is frames divided by fps. Classic accepts 2–180 frames, Cinema 2–360. GIF accepts up to 50 fps and MP4 alone up to 60. |
| `--scale-preview` | keeps the PNG full-size. Loops fit a 960-pixel long edge in Cinema or 900 in Classic, subject to the minimum short edge. |
| `--seed-gallery` | compare seeds for the requested subject and preset. A simultaneous batch picks the final poster. |
| `--batch`, `--top-k`, `--cross-subject` | sample seeds and palettes. Cross-subject cycles nine Cinema scenes or four Classic subjects per palette, using each scene’s original form. |
| `--curator studio` | scores a clear subject and visible detail. `heuristic` favors tonal contrast. |
| `--studio` | ranks within subjects and exports the full interactive review. Without it, batch order follows the raw score. |
| `--recipe`, `--pick` | start from one frame. Pick numbers start at 1. Additional CLI options override the saved defaults. |
| `--clean`, `--progress` | omit Classic type and print progress respectively. Cinema artwork is always clean. |

The Studio page marks the exported poster. Changing its filters or sort order leaves the export alone. **Export pins** saves selected recipes in Studio order. A score is a way to shorten a search. Pick the one you like.

[Architecture and test commands](ARCHITECTURE.md) · [Mac verification](docs/verification.md) · [Remaining work](ROADMAP.md) · [Changelog](CHANGELOG.md)

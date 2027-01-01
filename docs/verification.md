# starforge on the Mac

## 7.2.0 download checks

[Mac ZIP and checksums](https://github.com/StressTestor/starforge/releases/tag/v7.2.0) · [Trailer recipes](https://github.com/StressTestor/starforge/releases/download/v7.2.0/Starforge-7.2-Recipes.zip)

Tested the release ZIP on one Apple M5 Mac running macOS 27.0.1. The deployment target is macOS 14. Testing on the oldest supported hardware and OS is still open.

- Unzipped the archive into a clean folder. Its files and symlinks matched Xcode’s notarized export. All 138 arm64 binaries passed Developer ID, hardened runtime and timestamp checks. The stapled ticket validated. Gatekeeper reported `Notarized Developer ID`.
- Ran the 29 Swift tests with the packaged worker. The opening canvas presented a drawable, with a callback 29.79 ms after submission. That measures a frame, excluding startup. The separate renderer checks matched preview and PNG pixels, checked both sides of the comparison divider and all nine loops and cancelled an active render in 786 ms.
- With only system commands on the worker’s search path, exported a four-second 1920 × 1080 H.264 movie (240 frames at 60 fps) and a two-second 640 × 360 GIF (48 frames). Opening the movie manifest produced a byte-identical PNG poster.
- Decoded, re-encoded and rendered all 59 trailer recipes at their saved sizes. The app’s variation code reproduced the eight Cassini takes with Camera, Subject and Motion locked and **Wild** selected. The three 48-second trailer cuts each decoded to 2,880 frames with no timestamp gaps. AVPlayer reported no playback stalls on this machine.

## 7.2 development checks

The expansion starts at `5bff5db` (7.1.0). These are local checks on one M5 Mac with 16 GiB and macOS 27.0.1. The new frames in [Featured](samples/featured.jpg) and the [six black holes](samples/black-hole-forms.jpg) came from the Cinema renderer.

The local build passed 195 Python tests and 29 Swift tests. `StarforgeLabChecks` checked the preview against the exported pixels, the comparison divider and all nine loops. Its mid-frame cancellation check took 784 ms in one run and 2,057 ms during trailer encoding. `StarforgeLabParity` matched the selected genome and poster.

With the window visible, `./script/build_and_run.sh --verify` reported a first drawable callback 30.50 ms after submission. This excludes launch and shader compilation. The later check with the display asleep reported GPU completion only.

The executable initially had a linker signature with no resource seal. The staged app failed `codesign --verify --deep --strict`. Signing the assembled local bundle ad hoc made that check pass. A test alters one resource in a temporary build and checks that validation fails. That signature is for local builds. The release uses Developer ID signing and Apple notarization.

### how much work each frame takes

Release build, `StarforgeLabChecks --benchmark`, 1920 × 1080. Each cell is the median of 120 offscreen frames in milliseconds after six warmups. The measurement includes CPU readback. The first nine-scene version used one fragment program for every subject. The optimized version specializes the program for each scene and creates its pipelines concurrently.

| subject | 7.1.0 | first nine-scene build | specialized pipelines |
| --- | ---: | ---: | ---: |
| black hole | 6.08 | 10.12 | 5.82 |
| lensed galaxy | 10.25 | 13.01 | 9.32 |
| neutron star | 8.62 | 9.04 | 7.95 |
| wormhole | 8.71 | 9.54 | 8.63 |
| Rings | n/a | 17.19 | 11.11 |
| Siphon | n/a | 23.52 | 14.12 |
| Veil | n/a | 26.10 | 15.96 |
| Perihelion | n/a | 18.80 | 11.66 |
| Totality | n/a | 11.23 | 8.79 |

For the moving Galaxy and Last Light comparison, `--pace 1810 1018` measured 6.29 ms median and 9.91 ms p95 from submission to completion, with a maximum of 12.50 ms. All 240 submissions finished within 16.67 ms. The test uses a private texture. Only the window measurements below include the display.

### in the window

The desktop app ran in an isolated profile. Selecting Featured on a 9:16 canvas applied Cassini’s −53° portrait camera. Changing the aspect ratio first kept the original −6° composition. Also exercised the nine-shot grid, switching scenes during playback, adjusting a locked seed, branching and returning to a batch, reversing without pausing, comparing Cinders to Polar jets, cancelling MP4, and reopening a saved render.

Reproduced an Escape key conflict while recording the new controls. With Locks open, Escape could switch the strip away from Featured and leave the popover open. Checked the fix in both the strip and the larger grid, including entering Focus with the popover open. Checked keyboard navigation in Focus to keep hidden controls out of the tab order.

During a long Rings run at 1537 × 864, the mean of 154 complete samples was 59.93 fps. On the optimized build, the short samples with all timestamps present ranged from 58.54 to 60 fps while switching subjects and entering Focus. Three samples lacked all 120 intervals, including the short comet run. These are observations on this display, with the app’s motion resolution limits. Pausing restores the full canvas.

### playing while exporting

The demanding case was **Featured → Sea Glass** at 9:16. Export 2160 × 3840 H.264 with FFmpeg at 60 fps for four seconds, press Space, enter and leave Focus and switch the live palette to Cold Singularity. All exports retained the initial Event Horizon palette.

The original 4K worker submitted a whole frame at once. The new worker draws in horizontal bands using full-frame coordinates and reads the image back once. This gives the display a chance to draw between passes. For a 2160-pixel width the bands are 256 rows high.

| GPU scheduling | elapsed export | complete samples | median displayed fps | intervals over 25 ms |
| --- | ---: | ---: | ---: | ---: |
| full frame | 26.48 s | 8 | 48.98 | 178 / 960 |
| bands, first comparison | 28.42 s | 11 | 58.54 | 29 / 1,320 |
| bands, separate progress observations | 27.96 s | 11 | 58.54 | 32 / 1,320 |
| bands, hidden controls still tabbable (rejected) | 29.57 s | 11 | 59.02 | 20 / 1,320 |
| bands, layout pass, window initially covered | 30.24 s | 10 | 47.70 | 254 / 1,200 |
| bands, same layout, fresh foreground launch | 31.36 s | 13 | 56.69 | 63 / 1,560 |

Each row is a separate run on the same Mac. Timings span creation of the private staging folder to the completed manifest. Only samples fully inside the job with 120 distinct display intervals count, including window resizes. The editor rendered at 580 × 1030 normally and 720 × 1280 in Focus. All six MP4s matched byte for byte. Every poster matched the original portrait PNG.

The median of the samples’ p95 frame intervals went from 33.33 to 16.67 ms in the first comparison. Allow two to five extra seconds for this export. Playback can still hitch during a window transition. One repeat after bringing a covered window forward ran slower than the baseline. That run alone does not establish the cause. The preview layout keeps hidden controls disabled for keyboard access.

### saving and reopening

- Checked 15 native H.264 files at 1920 × 1080, 240 frames and 60 fps. Each ran four seconds. The original Featured and black hole posters matched all 15 renders after shader specialization.
- A separate Nightfall export made a 640 × 360 GIF, H.264 MP4 and VP9 WebM. Each decoded to 48 frames and 2.000 seconds. Replaying its manifest reproduced the PNG byte for byte.
- Rendered all nine Featured recipes in landscape and portrait at a 3840-pixel long edge. Checked the 18 PNGs against their saved dimensions and compared every RGB channel of the full-frame and banded versions. All matched. Each recipe opened in the native decoder.
- Across 40 older Cinema frames from 7.1.0, 1,214 of 15,552,000 RGB channels differed by one level out of 255. No channel differed by more. Old art is visually stable on this machine. Use the original build for byte-exact archival work.

## earlier 7.1 work

Local check on 2026-12-31. Apple M5, 16 GiB, arm64, macOS 27.0.1, Swift 6.4.4, NumPy 2.4.2, Pillow 12.1.0 and FFmpeg 9.0.2. The baseline was a clean checkout of `84d208327fc8`. Tests used disposable output folders and isolated editor profiles.

[7.1 demo](https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-Demo-Compact.mp4) · [7.1 walkthrough](https://github.com/StressTestor/starforge/releases/download/v7.1.0/Starforge-Walkthrough.mp4) · [Editor capture](samples/starforge-mac.png) · [Compare](samples/compare.png) · [Focus](samples/focus.png) · [Build and test commands](../ARCHITECTURE.md#commands)

## what broke

| check | reproduced on the baseline | result in this build |
| --- | --- | --- |
| Output ownership | The CLI replaced source-like subdirectories in a supplied output folder. A separate Swift service call deleted a sentinel in an occupied folder. The old app normally allocated a fresh UUID. | Both entry points refuse occupied targets. A job writes a private sibling and publishes only on success. Racing two CLI processes produced one valid export and one refusal, with no staging folder left. |
| Studio selection | In the mixed job below, the poster was wormhole `284370`, the highest normalized score was neutron star `371479` and the generated rerun selected black hole `323965`. | The corrected search picks black hole `355641`, Solar Wound. The poster, first Studio rank, collection and direct replay agree. The proof offers separate commands to reproduce a frame and rerun the search. |
| Timing | At 42 frames, the GIF lasted 2.94 s and both movies lasted 1.75 s. | ffprobe measured 1.750 s for all three at 24 fps. A 96-frame export measured 4.000 s for each. GIF delays accumulate in centiseconds, so other durations can differ by up to 5 ms. |
| Framing | The CLI forced a 320 × 440 search even for landscape requests. Some lower-level helpers already accepted a custom size. The scorer also distorted the aspect ratio. | Candidates follow the requested shape. Distance uses the short edge. A card's display size cannot change its rank. The bright-spill penalty now has a reachable threshold. |
| Packaging | The editable build failed during setuptools discovery with `script`, `starforge` and `StarforgeLab` identified as Python packages. | Explicitly package `starforge`. A source-only copy passed editable metadata preparation, editable wheel generation and regular wheel build. The wheel's declared entry point rendered and passed inspection outside the checkout. |

The [workflow suite](../tests/test_workflow.py) covers lost data, cancellation, conflicting outputs, deterministic order, replay, invalid input, optional encoders and timing. [Builder tests](../tests/test_bundle.py) check unrecognized destinations, an app opened mid-build and rollback after failed launch verification.

## export time and memory

Wall time and maximum resident set size from `/usr/bin/time -l`, using the same Python 3.14.7 interpreter and fresh destinations. MB are decimal. The first two rows are individual runs. The mixed row compares one baseline with the median of three new runs (4.44, 4.46 and 4.82 s). Its new peak memory ranged from 252 to 273 MB.

| Classic job | before | after | peak MB before → after |
| --- | ---: | ---: | ---: |
| Default 1600 × 2200 poster, 42-frame full loop, sheet and proof | 106.00 s | 45.64 s | 1669 → 1212 |
| Same poster, 900 px long-edge loop | 22.21 s | 10.06 s | 1442 → 1046 |
| 640 × 360, 20 candidates, Studio, GIF, MP4 and WebM | 5.98 s | 4.46 s | 195 → 252 |

The full job was 2.32× faster and used 27% less peak memory. Bounded strips and streaming avoid keeping a whole animation in RAM. Parallel Classic search uses more memory on small jobs. The search and timing fixes also change the mixed job's winning subject and media. Treat that row as a workflow comparison.

```sh
out=$(mktemp -d)
export PYTHONDONTWRITEBYTECODE=1
/usr/bin/time -l python -m starforge.cli --output "$out/full"
/usr/bin/time -l python -m starforge.cli --output "$out/scaled" --scale-preview
/usr/bin/time -l python -m starforge.cli --output "$out/mixed" \
  --width 640 --height 360 --frames 42 --seed 260613 --batch 20 \
  --cross-subject --top-k 6 --studio --curator studio --video
```

All four default and scaled poster PNGs across the two versions had SHA-256 `3113c258e90af1e79102cd1fbf34d55c341c41e0d7d3b1f6b216b9154d069112`. The bundled service and bundled CLI independently reproduced the same hash and selected genome with Python 3.12.

For a smaller CPU comparison, 20 fresh Classic renderers per subject rendered clean 320 × 440 posters after two warmups. Median milliseconds fell from 85.54 to 74.32 for black hole, 40.64 to 36.25 for lensed galaxy, 41.08 to 36.91 for neutron star and 39.11 to 35.00 for wormhole. The per-subject pixel hashes matched.

## live canvas

The old app had no live Cinema canvas. Measurements here are for the release Metal renderer. An early development launch took 0.332 s from the launch command to the first drawable callback. The window delivered 59.0–59.2 callbacks/s at 1810 × 1018 and 59.5–60.0 in Focus at 2440 × 1372. Presentation timestamps were zero in that run. See the installed app check below for measurements with display timestamps.

`StarforgeLabChecks --benchmark` took 35.44 ms for the first offscreen 1080p frame including setup. Each following row uses 120 samples after six warmups, with CPU image readback.

| 1920 × 1080 offscreen | median ms | p95 ms |
| --- | ---: | ---: |
| Last Light | 4.73 | 6.32 |
| Blue Hour | 5.25 | 5.43 |
| Afterglow | 5.97 | 6.13 |
| Elsewhere | 5.69 | 5.86 |
| Two full images for A/B, measured separately | 9.98 | 10.18 |
| One-pass A/B wipe | 5.00 | 5.26 |

At 3840 × 2160 the one-pass wipe took 19.26 ms median including readback. The live view caps work during motion at the area of 2560 × 1440 and restores native backing resolution when still. Export resolution is independent.

`StarforgeLabChecks --pace WIDTH HEIGHT` moves the wipe and changes exposure on a 60 Hz schedule. This times submission to command completion on a private GPU target without CPU image readback. Each row covers 240 frames after 12 warmups.

| render target | concurrent work | median ms | p95 ms | max ms | over 16.67 ms |
| --- | --- | ---: | ---: | ---: | ---: |
| 1810 × 1018 | none | 6.42 | 8.65 | 10.40 | 0 |
| 2440 × 1372 | none | 12.26 | 14.81 | 15.53 | 0 |
| 1810 × 1018 | 1080p60 export | 6.32 | 10.05 | 12.65 | 0 |
| 2440 × 1372 | 1080p60 export | 6.37 | 10.27 | 13.66 | 0 |

The overlap samples varied with system load. A lower value during export gives no evidence that exporting speeds up playback. The editor test sampled the main actor on a 10 ms timer during cancellation, search and export. The largest gaps were 21–31 ms across two runs. The timer checks for long stalls. It measures neither input latency nor display refresh.

Worker startup can vary. In an earlier run, starting a GIF job, reaching 20% and cancelling took 6.57 s, with a maximum main-actor sample gap of 25 ms. The same exercise in the final run took 0.67 s. Those times include work before the cancel request. The editor shows an indeterminate progress bar while waiting for the first worker event.

## installed app check

Used the locally ad hoc signed release in `/Applications/Starforge.app` on this Mac, with an isolated library for edits and export tests. The first installed run took 1.123 s from launch to the first drawable callback. Two later launches took 0.300 s and 0.330 s. These are individual launches with different cache conditions.

### final pass

I played Last Light, dragged and reset exposure, compared two frames, moved the divider and switched into and out of Focus. I then exported all formats at 1920 × 1080, switched to Blue Hour and swept the live comparison while encoding. The finished black hole matched the original palette and seed. GIF, H.264 and VP9 all contained 96 frames and ran for 4.000 s.

| installed build | complete samples | fps range | median fps | p95 frame interval | longest gap |
| --- | ---: | ---: | ---: | ---: | ---: |
| Entire interaction sequence | 14 | 57.60–60.00 | 59.75 | 16.67 ms | 66.67 ms |
| Compare during export, samples entirely inside the render | 4 | 59.02–60.00 | 60.00 | 16.67 ms | 33.33 ms |

The export row is a subset of the first row. Each complete sample uses 121 unique positive Metal presentation timestamps. Four incomplete samples had 117–119 intervals and were excluded. Eleven of the 1,680 measured intervals exceeded 25 ms. The longest occurred while changing from Canvas to Compare. Timing comes from `STARFORGE_FRAME_METRICS=1`. The export overlap uses the creation of the staging folder and the manifest modification time.

The installed bundle passed the packaged engine checks and strict code signature verification. On a normal launch, all three indexed Classic exports appeared in Library. SHA-256 checks of the existing 139 library files, including the index, matched their values before installation.

### recording pass

Two issues showed up in the window capture. Changing PNG to MP4 grew the sheet from 415 to 479 points and clipped the header. All four formats now fit at 486 × 482 points, or 486 × 517 with the missing-encoder warning. I checked both formats again in the installed release.

During a fast wipe, the white handle and the blue image edge separated by 108 pixels near the center of a 2440 × 1604 capture. Drawing the handle in the same Metal pass as the split brought the measured gap down to 2 pixels at the same column in the next take. The line itself covers part of the edge. The test for a clean offscreen comparison still passes.

In six complete 120-interval samples of steady Focus playback during that take, all six measured 60.00 fps. Entering Focus had one 50 ms interval. A separate 240-frame pace check at 2440 × 1372 took 11.29 ms median and 13.26 ms p95 from submission through completion, with a 15.87 ms maximum. Repeating the 240-frame Afterglow export at seed `387317` produced a byte-identical MP4.

### iterations

In the pass before the portrait label correction, I played Last Light, dragged exposure and framing, stored A, changed the palette, swept the divider, entered and left Focus, then played through a full-size export. The export retained the prior black hole at seed `260613` while I switched to a wormhole and moved the camera.

- Across 14 complete samples of 120 display intervals, the median rate was 60.00 fps. Individual samples ranged from 58.54 to 60.00 fps. All had a 16.67 ms p95. Two of the 1,680 measured intervals exceeded 25 ms, including one 66.67 ms gap when resizing into Focus during export. Seven other samples had only 117–119 distinct intervals. I excluded these from the fps figures.
- A fixed-size playback surface at either window or HD size gave no consistent improvement during repeated Focus switches. This build keeps the native 1810 × 1018 canvas and 2440 × 1372 Focus view on this display. It preserves the inspector and scene strip across switches.
- The installed app exported a 1920 × 1080 H.264 movie with 240 frames at 60 fps. A second job produced 96-frame GIF, H.264 and VP9 loops at 1920 × 1080. All four measured 4.000 s. The vertical PNG measured 1080 × 1920 with 2× supersampling. Every job used its own folder.
- Escape originally failed to leave Focus. Tested the fix with a partially edited seed in Compare, an export sheet on top of Focus and a return from Library. The draft reverted, the underlying composition survived and each press closed one layer.
- In portrait Compare, the divider cut through “Event Horizon” when the left side was 72 points wide. Each side now fits its own label, falls back to A or B, then hides the badge if necessary. A SwiftUI image test checks the divider clearance and badge visibility at seven positions across a 264-point canvas. I repeated the drag on the same portrait in the release build. The labels stayed clear. Three complete samples at 528 × 938 measured 60 fps. Two incomplete samples each had 118 intervals.

## how close was the shortlist?

For each starting seed, search 20 cross-subject candidates with the Studio curator. Render every candidate again at full output resolution without titles and independently rank the scores. Compare the winning identity and the set of six picks. This measures consistency with full-resolution scoring. Taste still belongs to the person picking a frame.

| renderer and shapes | matching winners | shared top-six slots |
| --- | ---: | ---: |
| Cinema, 1920 × 1080, 1080 × 1920 and 1440 × 1440 | 30/30 | 180/180 |
| Cinema, 3840 × 2160 and 2160 × 3840 | 6/6 | 36/36 |
| Classic, 960 × 960, 1920 × 1080 and 1080 × 1920 | 12/12 | 70/72 |

Starting seeds were `260613, 12345, 909, 42, 300208, 100, 883, 77, 124, 63545`. The 4K check used the first three and Classic used the first four. Cinema analyzes up to a 1920 px long edge. A trial 640 px Classic limit missed two winners. Raising it to 960 recovered both. Larger compositions still use an approximation. Studio keeps all candidates available.

## real files and native workflows

- **Native app.** Exercised playback, frame stepping, Focus, dragging, color and camera adjustments, undo, redo, variations, Compare, Swap, save and reopen in the window. In the installed editor, a search from seed `284370` left the canvas intact through review. Saved the last of 20 picks, lensed galaxy `355641`, and reopened it in Library. Cancelling a full-size export during playback left no output, staging folder or history entry.
- **Composition.** [Swift tests](../StarforgeLab/Tests/StudioTests.swift) ran a 20-candidate search, opened the last pick, pinned it, changed the live camera during export and reopened the original snapshot. A cancelled job left no export or history entry. An unreadable library stayed intact. Eleven sheet configurations fit the small editor.
- **Pixels.** [Renderer checks](../StarforgeLab/Checks/Sources/CanvasChecks.swift) matched the 640 × 360 preview and PNG pixel for pixel. A 413 × 231 wipe matched the corresponding columns of both originals at 0%, 35%, 50% and 100%. All four subjects moved and closed their loops. [Cinema tests](../tests/test_cinema.py) checked all five palettes per subject.
- **Replay.** The 1920 × 1080 Cinema search selected lensed galaxy `363560`. Packaged replay reproduced the PNG byte for byte. Rank nine, neutron star `371479`, produced the same PNG via a Studio pick and a portable pin. A separate search with tiny negative pan, angle and exposure values reproduced the poster and the identities at ranks 1, 9 and 20. Generated commands now bind values such as `--exposure=-1e-05` directly to their flags.
- **Media.** Four 240-frame 1080p60 MP4s rendered in 4.83, 3.67, 4.24 and 4.09 s in scene order. The local silent reel decodes to 960 frames over 16 s. Sampled first-frame mean absolute RGB error against the clean stills ranged from 1.38 to 1.87 on a 0–255 scale. Also rendered 3840 × 2160 and 2160 × 3840 PNGs and a 1920 × 1080 still with three 960 × 540 loops. On the standalone CLI with no encoder, the optional movies reported skips and the GIF survived. A required MP4 failed without publishing an output.
- **Regression runs.** 154 Python tests passed on each of 3.12.12 and 3.14.7 with Metal enabled. A source-only run without FFmpeg or Metal tests passed 136 and skipped 18. After the recording fixes, all 15 Swift tests passed with the packaged engine and all 66 Cinema and workflow tests passed again. The development checks, packaged checks and full service/CLI parity test passed.

## 7.1.0 download checks

The installed editor measurements above predate the portable release. These tests used the Developer ID signed Apple silicon build on the same M5.

- Unpacked the ZIP in a new folder. The app drew its first frame with a disposable library and an empty working directory. Strict recursive signature verification passed. All 138 Mach-O files target macOS 14 or earlier. The Python launcher previously inherited the build machine’s macOS 27 minimum.
- Ran the bundled Python 3.12.10 worker with only system commands on its search path. It found no FFmpeg. The built-in H.264 writer produced 240 frames at 1920 × 1080, 60 fps, exactly 4.000 seconds. The Afterglow poster (Solar Wound, seed `387317`) matched the shot in the demo pixel for pixel. Replay produced the same PNG bytes. A 42-frame GIF and a 20-candidate Studio search also passed inspection.
- A first run left a duplicate fast-start file beside the MP4. The writer now stages it privately. The repeat run left only the expected files.
- 158 Python tests passed on each of Python 3.12 and 3.14 with Metal enabled. All 16 Swift tests, the packaged checks and Classic service/CLI parity passed.

### notarized release

Apple notarized 7.1.0. The updated ZIP carries the ticket. I downloaded it from the public release, checked the SHA-256 digest, then ran `xcrun stapler validate`, `codesign --verify --deep --strict` and `syspolicy_check distribution` on the extracted app. All passed. Gatekeeper reported `Notarized Developer ID`.

The locally packaged ZIP and the public download matched byte for byte. I launched the local copy with a fresh library. Its Afterglow PNG and 42-frame GIF matched the original release byte for byte. The 240 decoded frames of the 1080p60 H.264 export also matched.

These checks used an isolated environment on one Mac. They do not cover a browser download on a second Mac, older OS releases or Intel hardware.

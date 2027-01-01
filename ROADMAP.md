# starforge roadmap

The first test for this build is simple. Pick a frame the scorer dislikes, change its light, export it, quit, and get the same frame back. That path now has a [packaged editor test](StarforgeLab/Tests/StudioTests.swift).

## in the 7.2 source build

**Keep one part, try the rest.** Lock a camera, find a better sky, branch from a take and return to its siblings. [Variation tests](StarforgeLab/Tests/VariationTests.swift) cover each combination of locks, undo, branching and opening old work. [Cinema tests](tests/test_cinema.py) exercise forms, layer seeds, motion and file replay across nine scenes.

## in 7.1.0

| priority | what changed | how to check |
| --- | --- | --- |
| 1. protect existing work | A fresh folder per job, private staging, cancellation, checks before publication, explicit Python package discovery and a guarded local builder. | [workflow tests](tests/test_workflow.py), [builder tests](tests/test_bundle.py) and the wheel smoke job |
| 2. keep one selection | Studio, collection, poster and direct replay share a selection. The full ranking survives the shortlist. Manifests and pins carry settings. | Open a poster and a pick outside the top six. Compare their direct replay to the selected recipe. |
| 3. see the right frame | Scoring follows the actual canvas shape. The Mac app starts with real artwork. Seed variations, per-scene settings and palette changes are independent. | [Cinema tests](tests/test_cinema.py) and the shape checks in [verification](docs/verification.md) |
| 4. make editing reversible | A live canvas, one-pass A/B wipe, grouped undo, full-window focus, frame scrubbing, saved shots and an export library. | Move the camera, change colors, scrub, swap and undo. Reopen the saved shot. |
| 5. keep rendering responsive | Shared Metal rendering, cached thumbnails, bounded motion resolution and a cancellable background process. GIF and video share a time base. | [Mac checks](StarforgeLab/Checks/Sources/CanvasChecks.swift) and [media inspection](tools/inspect_outputs.py) |

## next evidence to gather

1. **Fresh Macs.** Verify the local build on a second Apple silicon generation, an older supported OS and a large external display. Check frame pacing with a visible, unobscured window and repeat during a movie export. Test an Intel build only with matching wheels.
2. **Actual choices.** Ask first-time users to pick a favorite from the complete search before revealing the shortlist. Record time to first saved frame, missed favorites and near-duplicates. Agreement with the scoring function only measures consistency.
3. **Distribution.** Test the notarized download through a browser on a second Mac with no development tools, then repeat with FFmpeg for WebM.
4. **Print quality.** Compare smooth dark gradients and fine rings at print size before changing the pixel format. Keep new spectral color, high-bit-depth processing and dither opt-in until they justify a new rendering version.

## boundaries worth keeping

- Keep saved recipes reproducible. Preserve the Classic RNG sequence and keep references from previous versions for comparison.
- Keep the original CPU path usable on non-Mac systems. Keep render and curation independent.
- A new subject needs an independent seed stream, finite output, motion and loop closure checks.
- A flythrough or merger needs a real beginning and end. Treat that as a separate film mode if it ever earns its place. Two-center lensing is a research project of its own.
- Consider a learned curator only after it demonstrably helps people find a keeper. Local deterministic ranking stays available.

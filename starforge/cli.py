from __future__ import annotations

import argparse
import json
import platform
import shutil
import signal
import tempfile
from dataclasses import asdict, replace
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageOps

from starforge import __version__
from starforge.collection import CollectionEntry, build_collection
from starforge.config import ArtDirection, CINEMA_SUBJECTS, RenderConfig, SceneLayers, SKIES
from starforge.curation import get_curator
from starforge.gallery import build_seed_gallery, fit_font, rerun_command, write_lab_page
from starforge.genome import SUBJECT_NAMES
from starforge.presets import PRESET_NAMES
from starforge.recipes import pin_settings, read_recipe
from starforge.renderer import renderer_for
from starforge.selection import Ranked
from starforge.studio import StudioCandidate, build_studio_page
from starforge.video import export_videos, movie_writer, stream_movie, write_gif


def _run(argv: list[str] | None) -> int:
    parser = argparse.ArgumentParser(description="Render a Starforge composition into a fresh directory.")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--recipe", type=Path, help="Start with an exported manifest or Studio pins.")
    parser.add_argument("--pick", type=int, help="Use this 1-based Studio rank or pin from --recipe.")
    parser.add_argument("--width", type=int, default=1600)
    parser.add_argument("--height", type=int, default=2200)
    parser.add_argument("--frames", type=int, default=42)
    parser.add_argument("--fps", type=int, default=24)
    parser.add_argument("--seed", type=int, default=260613)
    parser.add_argument("--preset", choices=PRESET_NAMES, default="neon-collapse")
    parser.add_argument("--subject", choices=CINEMA_SUBJECTS, default="black-hole")
    parser.add_argument("--curator", choices=("heuristic", "studio"), default="heuristic")
    parser.add_argument("--supersample", type=int, default=1)
    parser.add_argument("--seed-gallery", type=int, default=0)
    parser.add_argument("--batch", type=int, default=0)
    parser.add_argument("--top-k", type=int, default=0)
    parser.add_argument("--cross-subject", action="store_true")
    parser.add_argument("--studio", action="store_true", help="Rank the full sweep by within-subject quality.")
    parser.add_argument("--scale-preview", action="store_true",
                        help="Fit loops to 960 px in Cinema or 900 px in Classic. Preserve the full poster.")
    parser.add_argument("--clean", action="store_true", help="Leave typography off the artwork.")
    parser.add_argument("--progress", action="store_true", help="Print machine-readable render stages.")
    formats = parser.add_mutually_exclusive_group()
    formats.add_argument("--gif", action="store_const", dest="format", const="gif", help="Poster and GIF (default).")
    formats.add_argument("--video", action="store_const", dest="format", const="video",
                         help="Also write MP4 and WebM when FFmpeg is available.")
    formats.add_argument("--still", action="store_const", dest="format", const="still",
                         help="Render just the poster and its recipe.")
    formats.add_argument("--movie", action="store_const", dest="format", const="movie",
                         help="Poster and MP4 only. Uses FFmpeg or the bundled Mac encoder.")
    parser.set_defaults(format="gif")
    parser.add_argument("--look", choices=("classic", "cinema"), default="classic")
    parser.add_argument("--form", default="original", help="Cinema subject form, for example jets or steep.")
    parser.add_argument("--sky", choices=SKIES, default="original")
    parser.add_argument("--amount", type=float, default=0, help="Subject adjustment from -1 to 1.")
    parser.add_argument("--meteors", action=argparse.BooleanOptionalAction, default=False)
    parser.add_argument("--reverse", action=argparse.BooleanOptionalAction, default=False)
    for part in ("camera", "subject", "sky"):
        parser.add_argument(f"--{part}-seed", type=int)
    for key in ART_FIELDS:
        parser.add_argument("--" + key.replace("_", "-"), type=float, default=getattr(ArtDirection(), key))
    args = parser.parse_args(argv)

    try:
        if args.recipe:
            parser.set_defaults(**read_recipe(args.recipe, args.pick))
            args = parser.parse_args(argv)
        elif args.pick is not None:
            raise ValueError("--pick requires --recipe")
        art = ArtDirection(look=args.look, **{key: getattr(args, key) for key in ART_FIELDS})
        if args.look == "classic" and art != ArtDirection():
            raise ValueError("camera and lighting adjustments require --look cinema")
        if args.look == "cinema":
            args.clean = True
        layers = SceneLayers(**{key: getattr(args, key) for key in asdict(SceneLayers())})
        # A mixed search keeps shared atmosphere and motion. Every subject
        # starts from its own compatible base geometry.
        if args.cross_subject and args.look == "cinema":
            layers.validate(args.subject)
            layers = replace(layers, form="original")
        config = RenderConfig(width=args.width, height=args.height, frames=args.frames, seed=args.seed,
                              preset=args.preset, subject=args.subject, supersample=args.supersample,
                              art=art, layers=layers)
        max_fps = 60 if args.format in ("movie", "still") else 50
        if not 1 <= args.fps <= max_fps:
            raise ValueError(f"fps must be 1...{max_fps} for this format")
        if not 0 <= args.batch <= 512 or not 0 <= args.seed_gallery <= 128:
            raise ValueError("batch must be 0...512 and seed gallery 0...128")
        if not args.batch and (args.studio or args.cross_subject or args.top_k):
            raise ValueError("--studio, --cross-subject and --top-k require a positive --batch")
        if not 0 <= args.top_k <= args.batch:
            raise ValueError("top-k must be between zero and batch size")
        if args.format == "movie" and not (shutil.which("ffmpeg") or movie_writer()):
            raise ValueError("MP4 needs FFmpeg. Choose a PNG or GIF export instead.")
        width, height = preview_dimensions(args.width, args.height, args.scale_preview, args.look)
        if args.format in ("gif", "video") and width * height * args.frames > 240_000_000:
            raise ValueError("GIF frame budget exceeded. Use --scale-preview, --movie or --still.")
        if args.output.is_symlink() or (args.output.exists() and
                (not args.output.is_dir() or any(args.output.iterdir()))):
            raise ValueError(f"Output is in use. Choose a new or empty folder: {args.output}")
        output = args.output.resolve()
        output.parent.mkdir(parents=True, exist_ok=True)
        # Write nothing into an existing project. Same-volume rename cannot replace
        # a non-empty directory, including one published by a racing export.
        with tempfile.TemporaryDirectory(prefix=".starforge-", dir=output.parent) as stage:
            work = Path(stage)
            generate(args, config, work)
            work.rename(output)
    except (ValueError, OSError, RuntimeError) as error:
        parser.error(str(error))
    print(f"wrote Starforge release to {output}", flush=True)
    return 0


ART_FIELDS = ("exposure", "glow", "zoom", "angle", "phase", "pan_x", "pan_y")


def generate(args, config: RenderConfig, output: Path) -> None:
    def progress(value: int, message: str) -> None:
        if args.progress:
            print(f"progress {value} {message}", flush=True)

    count = args.batch + args.seed_gallery

    def candidate_progress(done: int) -> None:
        progress(2 + 36 * done // count, f"Scoring {done} of {count}")

    progress(1, "Preparing canvas")
    curator = get_curator(args.curator)
    assets = ["starforge_poster.png"]
    seed_gallery = collection = None
    selected = config
    top_k = args.top_k or min(9, args.batch)
    if args.seed_gallery:
        progress(2, "Exploring seeds")
        seed_gallery = build_seed_gallery(config, count=args.seed_gallery, curator=curator,
                                          progress=candidate_progress)
        selected = replace(config, seed=seed_gallery.selected_seed)
        seed_gallery.image.save(output / "seed_gallery.png")
        assets.append("seed_gallery.png")
    if args.batch:
        subjects = CINEMA_SUBJECTS if args.look == "cinema" else SUBJECT_NAMES
        collection = build_collection(config, batch_count=args.batch, top_k=top_k, curator=curator,
                                      subjects=list(subjects) if args.cross_subject else None,
                                      studio=args.studio, progress=lambda n: candidate_progress(n + args.seed_gallery))
        collection.image.save(output / "collection_gallery.png")
        assets.append("collection_gallery.png")
        winner = collection.entries[0]
        selected = replace(config, seed=winner.seed, preset=winner.preset, subject=winner.genome.subject)
        if args.studio:
            assets.append("studio.html")
    progress(40 if count else 10, "Rendering poster")
    renderer = renderer_for(selected)
    genome = renderer.genome
    poster = renderer.render_poster(include_title=not args.clean)
    if args.look == "classic":
        poster.save(output / "starforge_poster.png", optimize=True)
    else:
        poster.save(output / "starforge_poster.png", compress_level=3)
    del poster
    reuse = args.format != "still" and not args.scale_preview and selected.supersample == 1
    if not reuse:
        del renderer
    width, height = preview_dimensions(args.width, args.height, args.scale_preview, args.look)
    video_status = {"mp4": "not requested", "webm": "not requested"}
    if args.format != "still":
        anim = renderer if reuse else renderer_for(replace(selected, width=width, height=height, supersample=1))

        if reuse:
            del renderer

        samples = []
        sample_indices = set(np.linspace(0, args.frames - 1, num=min(8, args.frames), dtype=int))

        def frames():
            for i, frame in enumerate(anim.iter_frames()):
                if i in sample_indices and args.format != "movie":
                    samples.append(ImageOps.contain(frame, (220, 480), Image.Resampling.LANCZOS))
                start = 45 if count else 15
                progress(start + (91-start) * i // args.frames, f"Frame {i + 1} of {args.frames}")
                yield frame
            progress(92, "Finishing encoders")

        if args.format == "movie":
            stream_movie(frames(), output / "starforge.mp4", width, height, fps=args.fps)
            assets.append("starforge.mp4")
            video_status["mp4"] = "written"
        else:
            stream = write_gif(frames(), output / "starforge.gif", count=args.frames, fps=args.fps)
            if args.format == "video":
                video_status = export_videos(stream, output, fps=args.fps)
                for kind, status in video_status.items():
                    if status == "written":
                        assets.append("starforge." + kind)
            else:
                for _ in stream:
                    pass
            make_contact_sheet(samples, seed=selected.seed, preset=selected.preset).save(
                output / "starforge_contact_sheet.png")
            assets += ["starforge.gif", "starforge_contact_sheet.png"]

    progress(98, "Saving recipe")
    assets.append("index.html")
    manifest = {
        "project": "starforge-lab", "version": __version__, "recipe_version": 1,
        "subject": args.subject, "selected_subject": selected.subject,
        "seed": args.seed, "selected_seed": selected.seed,
        "preset": args.preset, "selected_preset": selected.preset,
        "selected_genome": genome.to_manifest(),
        "width": config.width, "height": config.height, "frames": config.frames, "fps": args.fps,
        "supersample": config.supersample, "preview_width": width, "preview_height": height,
        "art": asdict(config.art), "clean": args.clean, "scale_preview": args.scale_preview,
        "format": args.format,
        "seed_gallery": args.seed_gallery,
        "seed_candidates": ([candidate.to_manifest() for candidate in seed_gallery.candidates]
                            if seed_gallery else [{"seed": selected.seed, "score": None}]),
        "collection": [entry.to_manifest() for entry in collection.entries] if collection else [],
        "studio": [], "batch": args.batch, "top_k": top_k,
        "cross_subject": args.cross_subject, "curator": args.curator,
        "video": video_status, "assets": assets,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "python": platform.python_version(),
        "dependencies": {"numpy": np.__version__, "pillow": Image.__version__,
                         "ffmpeg": shutil.which("ffmpeg") or "not found"},
    }
    if config.art.look == "cinema" and (config.layers != SceneLayers() or args.cross_subject
                                        or selected.subject not in SUBJECT_NAMES):
        manifest.update(recipe_version=2, layers=asdict(config.layers))
    if args.studio:
        manifest["studio"] = write_studio_page(output, collection.all_entries, collection.ranking, manifest)
    write_lab_page(output, manifest)
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")


def preview_dimensions(width: int, height: int, scale_preview: bool, look: str = "classic") -> tuple[int, int]:
    if not scale_preview:
        return width, height

    max_side = 960 if look == "cinema" else 900
    longest = max(width, height)
    if longest <= max_side:
        return width, height

    # Respect the engine's minimum short edge even for panorama canvases.
    scale = max(max_side / longest, 64 / min(width, height))
    return round(width * scale), round(height * scale)


def make_contact_sheet(frames: list[Image.Image], seed: int, preset: str) -> Image.Image:
    if not frames:
        raise ValueError("make_contact_sheet requires at least one frame")
    samples = [frames[index] for index in np.linspace(0, len(frames) - 1, num=min(8, len(frames)), dtype=int)]
    thumb_width = 220
    thumb_height = max(64, min(480, round(thumb_width * samples[0].height / samples[0].width)))
    gutter = 16
    columns = min(4, len(samples))
    rows = int(np.ceil(len(samples) / columns))
    label_height = 50

    sheet = Image.new(
        "RGB",
        (columns * thumb_width + (columns + 1) * gutter, rows * thumb_height + (rows + 1) * gutter + label_height),
        (14, 14, 17),
    )
    draw = ImageDraw.Draw(sheet)

    label = f"Loop frames     /     {preset.replace('-', ' ').title()}   ·   {seed}"
    draw.text((gutter, 18), label, font=fit_font(label, sheet.width - 2 * gutter, 18), fill=(242, 242, 245))
    for index, frame in enumerate(samples):
        row, col = divmod(index, columns)
        x = gutter + col * (thumb_width + gutter)
        y = label_height + gutter + row * (thumb_height + gutter)
        thumb = ImageOps.contain(frame, (thumb_width, thumb_height), Image.Resampling.LANCZOS)
        sheet.paste(thumb, (x + (thumb_width - thumb.width) // 2, y + (thumb_height - thumb.height) // 2))
        draw.rectangle((x, y, x + thumb_width - 1, y + thumb_height - 1), outline=(58, 58, 64))

    return sheet


def write_studio_page(output: Path, entries: list[CollectionEntry], ranked: list[Ranked],
                      manifest: dict) -> list[dict[str, object]]:
    """Write studio.html from a full collection sweep and return the de-biased
    ranking (frontier + per-subject) for the manifest."""
    candidates = [
        StudioCandidate(
            subject=entry.genome.subject,
            preset=entry.preset,
            seed=entry.seed,
            raw_total=entry.score.total,
            reasons=entry.score.reasons,
            image=entry.image,
        )
        for entry in entries
    ]
    # Direct render commands deliberately bypass the search, including for picks
    # outside the top K. Keep the camera, timing, format and exact palette.
    commands = {
        pick.key: rerun_command(dict(manifest, selected_subject=pick.subject,
                                      selected_seed=pick.seed, selected_preset=pick.preset), sweep=False)
        for pick in candidates
    }
    html = build_studio_page(candidates, ranked=ranked, commands=commands, settings=pin_settings(manifest))
    (output / "studio.html").write_text(html, encoding="utf-8")

    return [
        {
            "subject": r.subject,
            "preset": entries[r.index].preset,
            "seed": entries[r.index].seed,
            "raw_total": round(r.raw_total, 4),
            "norm_total": round(r.norm_total, 4),
            "frontier": r.frontier,
            "subject_rank": r.subject_rank,
            "why": list(r.why),
        }
        for r in ranked
    ]


def copy_project_files(output: Path, root: Path | None = None) -> None:
    root = Path(__file__).resolve().parents[1] if root is None else root.resolve()
    out = output.resolve()
    if out == root or any(
        (root / name).resolve() == (out / name).resolve()
        for name in ("starforge", "tests", "tools", ".github")
    ):
        raise ValueError(
            f"refusing to write release into the source tree: --output {output} "
            f"resolves onto the running starforge source at {root}; "
            "point --output at a separate directory"
        )
    if output.is_symlink() or any(output.iterdir()):
        raise ValueError("source snapshot needs a new empty directory")
    for name in ("README.md", "ARCHITECTURE.md", "pyproject.toml"):
        shutil.copy2(root / name, output / name)
    for name in ("starforge", "tests", "tools", ".github"):
        if (root / name).is_dir():
            shutil.copytree(root / name, output / name)


def main(argv: list[str] | None = None) -> int:
    if argv is not None:
        return _run(argv)

    def cancel(_signal, _frame):
        raise KeyboardInterrupt

    previous = signal.signal(signal.SIGTERM, cancel)
    try:
        return _run(None)
    except KeyboardInterrupt:
        return 130
    finally:
        signal.signal(signal.SIGTERM, previous)


if __name__ == "__main__":
    raise SystemExit(main())

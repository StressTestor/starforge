from __future__ import annotations

from collections.abc import Callable, Iterator
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict, dataclass, field
from functools import lru_cache
from html import escape
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from starforge.cinema import CinemaGenome
from starforge.config import RenderConfig
from starforge.curation import Curator, get_curator
from starforge.genome import Genome
from starforge.scoring import ScoreResult


@dataclass(frozen=True)
class SeedCandidate:
    seed: int
    score: float
    reasons: dict[str, float] = field(default_factory=dict)

    def to_manifest(self) -> dict[str, object]:
        data = asdict(self)
        data["score"] = round(float(self.score), 4)
        data["reasons"] = {key: round(value, 4) for key, value in self.reasons.items()}
        return data


@dataclass(frozen=True)
class SeedGalleryResult:
    selected_seed: int
    candidates: list[SeedCandidate]
    image: Image.Image


def candidate_seeds(base_seed: int, count: int) -> list[int]:
    if count < 1:
        raise ValueError("seed gallery count must be at least 1")
    return [(base_seed + index * 7919) % (2**53) for index in range(count)]


def score_previews(
    configs: list[RenderConfig], curator: Curator, size: tuple[int, int],
) -> Iterator[tuple[Genome | CinemaGenome, ScoreResult, Image.Image]]:
    """Keep input order and only retain small cards after scoring. The GPU already runs in parallel."""
    from starforge.renderer import renderer_for

    def render(config: RenderConfig):
        renderer = renderer_for(config)
        image = renderer.render_poster(include_title=False)
        genome = renderer.genome
        return genome, curator.score(image, genome), image.resize(size, Image.Resampling.LANCZOS)

    if len(configs) < 2 or configs[0].art.look == "cinema":
        yield from map(render, configs)
        return

    # NumPy and Pillow release the GIL for heavy operations. Bound peak memory,
    # and let cancellation skip the rest of a long sweep.
    pool = ThreadPoolExecutor(max_workers=3)
    try:
        yield from pool.map(render, configs)
    finally:
        pool.shutdown(cancel_futures=True)


def build_seed_gallery(
    config: RenderConfig, *, count: int, thumb_width: int = 220, curator: Curator | None = None,
    progress: Callable[[int], None] | None = None,
) -> SeedGalleryResult:
    if curator is None:
        curator = get_curator()
    seeds = candidate_seeds(config.seed, count)
    thumb_width, thumb_height = config.thumbnail(thumb_width)
    tile_width, tile_height = max(thumb_width, 64), max(thumb_height, 64)
    gutter = 12
    label_height = 46
    columns = min(4, count)
    rows = int(np.ceil(count / columns))
    sheet = Image.new(
        "RGB",
        (columns * tile_width + (columns + 1) * gutter, rows * tile_height + (rows + 1) * gutter + label_height),
        (14, 14, 17),
    )
    draw = ImageDraw.Draw(sheet)
    width = sheet.width - 2 * gutter
    header = "Seed sweep"
    if width > 330:
        header += "     /     " + config.preset.replace("-", " ").title()
    draw.text((gutter, 15), header, font=fit_font(header, width, 17), fill=(240, 240, 242))

    candidates: list[SeedCandidate] = []
    thumbnails: list[Image.Image] = []
    jobs = [config.candidate(seed=seed, preset=config.preset, subject=config.subject) for seed in seeds]
    for genome, score, thumb in score_previews(jobs, curator, (thumb_width, thumb_height)):
        candidates.append(SeedCandidate(seed=genome.seed, score=score.total, reasons=score.reasons))
        thumbnails.append(thumb)
        if progress:
            progress(len(candidates))

    selected = max(candidates, key=lambda candidate: candidate.score)
    if width > 470:
        draw.text((sheet.width - gutter, 18), f"Best in sweep    {selected.seed}", anchor="ra",
                  font=fit_font(str(selected.seed), width - 360, 13), fill=(255, 166, 99))
    for index, (candidate, thumb) in enumerate(zip(candidates, thumbnails, strict=True)):
        row, col = divmod(index, columns)
        x = gutter + col * (tile_width + gutter)
        y = label_height + gutter + row * (tile_height + gutter)
        sheet.paste(thumb, (x + (tile_width - thumb_width)//2, y + (tile_height - thumb_height)//2))
        best = candidate.seed == selected.seed
        outline = (255, 166, 99) if best else (58, 58, 64)
        label = str(candidate.seed) if tile_width < 148 else f"{candidate.seed}   ·   {candidate.score:.1f}"
        font = fit_font(label, tile_width - 16, 12)
        bottom = y + tile_height - 1
        draw.rectangle((x, bottom - 22, x + tile_width - 1, bottom), fill=(25, 25, 30))
        draw.text((x + 7, bottom - 12), label, anchor="lm", font=font, fill=(245, 245, 246))
        draw.rectangle((x, y, x + tile_width - 1, bottom), outline=outline, width=2 if best else 1)

    return SeedGalleryResult(selected_seed=selected.seed, candidates=candidates, image=sheet)


def rerun_command(m: dict, *, sweep: bool) -> str:
    import shlex

    prefix = "" if sweep else "selected_"
    args = ["starforge", "--output", "new-search" if sweep else f"pick-{m['selected_seed']}"]
    for key in ["subject", "preset", "seed"]:
        args += ["--" + key, str(m[prefix + key])]
    for key in ["width", "height", "frames", "fps", "supersample", "curator"]:
        args += ["--" + key, str(m[key])]
    if sweep:
        for key in ["batch", "seed_gallery", "top_k"]:
            if m[key]:
                args += ["--" + key.replace("_", "-"), str(m[key])]
        if m["cross_subject"]:
            args.append("--cross-subject")
        if m["studio"]:
            args.append("--studio")
    if m["format"] != "gif":
        args.append("--" + m["format"])
    for key in ["scale_preview", "clean"]:
        if m[key]:
            args.append("--" + key.replace("_", "-"))
    if m["art"]["look"] == "cinema":
        args += ["--look", "cinema"]
        for key, value in m["art"].items():
            if key != "look":
                # argparse treats a bare negative exponent such as -1e-05 as an option.
                args.append(f"--{key.replace('_', '-')}={value}")
        for key, value in m.get("layers", {}).items():
            flag = "--" + key.replace("_", "-")
            if value is True:
                args.append(flag)
            elif value is not False and value is not None:
                args.append(f"{flag}={value}")
    return shlex.join(args)


def write_lab_page(output: Path, manifest: dict) -> Path:
    """A local proof sheet. No scripts, remote fonts, or duplicate autoplaying loops."""
    path = output / "index.html"
    assets = set(manifest["assets"])
    subject = escape(manifest["selected_subject"].replace("-", " ").title())
    palette = escape(manifest["selected_preset"].replace("-", " ").title())
    look = escape(manifest["art"]["look"].title())
    seed = manifest["selected_seed"]
    poster = f'<img src="starforge_poster.png" alt="{subject}, {palette}, seed {seed}">'
    hero = poster
    specs = f'{manifest["width"]} × {manifest["height"]}'
    if "starforge.mp4" in assets:
        hero = ('<video controls muted loop playsinline preload="none" poster="starforge_poster.png" '
                f'src="starforge.mp4" aria-label="{subject} loop">{poster}</video>')
    if "starforge.mp4" in assets or "starforge.gif" in assets:
        duration = manifest["frames"] / manifest["fps"]
        specs += f' &nbsp;·&nbsp; {duration:g}s at {manifest["fps"]} fps'
    links = [
        ("studio.html", "Review picks →"),
        ("starforge_poster.png", "PNG"),
        ("starforge.mp4", "MP4"),
        ("starforge.webm", "WebM"),
        ("starforge.gif", "GIF"),
        ("manifest.json", "Recipe"),
    ]
    links = "".join(f'<a href="{file}">{label}</a>' for file, label in links
                    if file in assets or file == "manifest.json")
    sheets = "".join(
        f'<details><summary>{label}</summary><a href="{file}"><img loading="lazy" src="{file}" alt="{label}"></a></details>'
        for file, label in [
            ("collection_gallery.png", "Ranked picks"),
            ("seed_gallery.png", "Seed sweep"),
            ("starforge_contact_sheet.png", "Loop frames"),
        ] if file in assets
    )
    reopen = ""
    if look == "Cinema":
        reopen = "<p>In Starforge, choose File → Open Recipe and select this folder’s manifest.json.</p>"
    repeat = ""
    if manifest["batch"] or manifest["seed_gallery"]:
        repeat = f'<h3>Repeat search</h3><code>{escape(rerun_command(manifest, sweep=True))}</code>'
    html = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{subject} · {seed} · Starforge</title>
  <style>
    :root {{ color-scheme:dark; --ink:#0e0e11; --ash:#b5b5bf; --line:#323238; --ember:#ffa663 }}
    * {{ box-sizing:border-box }}
    body {{ margin:0; background:var(--ink); color:#f6f5f3; font:15px/1.5 -apple-system,BlinkMacSystemFont,sans-serif }}
    main {{ width:min(1180px,calc(100% - 40px)); margin:auto; padding:26px 0 54px }}
    header,nav {{ display:flex; flex-wrap:wrap; gap:12px 24px; align-items:center; justify-content:space-between }}
    header {{ margin-bottom:20px }}
    b {{ color:var(--ember); font-size:12px; letter-spacing:.14em; text-transform:uppercase }}
    h1 {{ font:500 clamp(32px,4vw,48px)/1.1 Georgia,serif; letter-spacing:-.035em; margin:8px 0 }}
    p {{ color:var(--ash); margin:0 }}
    nav {{ gap:6px; justify-content:start }}
    a {{ color:inherit }}
    nav a {{ text-decoration:none; padding:8px 14px; border:1px solid var(--line); border-radius:9px; font-weight:600 }}
    nav a:first-child {{ color:var(--ink); background:var(--ember); border-color:transparent }}
    nav a:hover,nav a:focus-visible {{ border-color:var(--ember); filter:brightness(1.15) }}
    img,video {{ background:#070708; width:100%; display:block; object-fit:contain; border-radius:12px }}
    .art :is(img,video) {{ max-height:76vh }}
    .art {{ margin-bottom:20px }}
    details {{ border-top:1px solid var(--line); padding:13px 0 }}
    summary {{ font-weight:600; cursor:pointer }}
    summary:hover {{ color:var(--ember) }}
    details[open] summary {{ margin-bottom:14px }}
    details img {{ width:auto; max-width:100%; margin:auto }}
    h3 {{ font-size:13px; margin:14px 0 6px; color:var(--ash) }}
    code {{ display:block; overflow-wrap:anywhere; color:#f6f5f3; font-size:13px; background:#1b1b20; border-radius:8px; padding:12px }}
  </style>
</head>
<body>
  <main>
    <header>
      <div><b>✦ Starforge &nbsp; / &nbsp; {look}</b>
        <h1>{subject}</h1>
        <p>{palette} &nbsp;·&nbsp; Seed {seed} &nbsp;·&nbsp; {specs}</p>
      </div>
      <nav aria-label="Export files">{links}</nav>
    </header>
    <div class="art">{hero}</div>
    {sheets}
    <details><summary>Recreate this composition</summary>
      {reopen}
      <h3>Render this pick</h3>
      <code>{escape(rerun_command(manifest, sweep=False))}</code>
      {repeat}
    </details>
  </main>
</body>
</html>
"""
    path.write_text(html, encoding="utf-8")
    return path


@lru_cache(maxsize=32)
def _font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    try:
        return ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", size=size)
    except OSError:
        return ImageFont.load_default(size=size)


def fit_font(label: str, width: int, size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    font = _font(size)
    length = font.getlength(label)
    return font if length <= width else _font(max(5, int(size * width / length)))

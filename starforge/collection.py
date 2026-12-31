from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field, replace

import numpy as np
from PIL import Image, ImageDraw

from starforge.cinema import CinemaGenome
from starforge.config import RenderConfig
from starforge.curation import Curator, get_curator
from starforge.gallery import fit_font, score_previews
from starforge.genome import Genome
from starforge.presets import PRESET_NAMES
from starforge.scoring import ScoreResult
from starforge.selection import Ranked, rank


@dataclass(frozen=True)
class CollectionEntry:
    seed: int
    preset: str
    score: ScoreResult
    genome: Genome | CinemaGenome
    image: Image.Image

    def to_manifest(self) -> dict[str, object]:
        return {
            "seed": self.seed,
            "preset": self.preset,
            "score": self.score.to_manifest(),
            "genome": self.genome.to_manifest(),
        }


@dataclass(frozen=True)
class CollectionResult:
    entries: list[CollectionEntry]
    image: Image.Image
    all_entries: list[CollectionEntry] = field(default_factory=list)
    ranking: list[Ranked] = field(default_factory=list)


def build_collection(
    config: RenderConfig,
    *,
    batch_count: int,
    top_k: int,
    thumb_width: int = 220,
    curator: Curator | None = None,
    subjects: list[str] | None = None,
    studio: bool = False,
    progress: Callable[[int], None] | None = None,
) -> CollectionResult:
    if batch_count < 1:
        raise ValueError("batch count must be at least 1")
    if top_k < 1:
        raise ValueError("top-k must be at least 1")

    if curator is None:
        curator = get_curator()
    # default is the single-subject sweep. With one subject the (subject, preset,
    # seed) sequence below is byte-identical to the original preset-only sweep, so
    # existing single-subject collections are unchanged. A multi-subject list
    # interleaves subjects (preset advances once per full subject cycle) to rank a
    # mixed gallery.
    subject_cycle = subjects if subjects else [config.subject]
    thumb_width, thumb_height = config.thumbnail(thumb_width)
    jobs = []
    for index in range(batch_count):
        subject = subject_cycle[index % len(subject_cycle)]
        preset = PRESET_NAMES[(index // len(subject_cycle)) % len(PRESET_NAMES)]
        seed = (config.seed + index * 7919) % (2**53)
        jobs.append(config.candidate(seed=seed, preset=preset, subject=subject))

    entries: list[CollectionEntry] = []
    for genome, score, tile in score_previews(jobs, curator, (thumb_width, thumb_height)):
        entries.append(CollectionEntry(seed=genome.seed, preset=genome.preset, score=score, genome=genome, image=tile))
        if progress:
            progress(len(entries))

    ranking = []
    if studio:
        entries.sort(key=lambda e: (e.genome.subject, e.preset, e.seed))
        scores = rank([e.score.reasons for e in entries], [e.genome.subject for e in entries],
                      raw_totals=[e.score.total for e in entries])
        order = sorted(scores, key=lambda score: (-score.norm_total, -score.raw_total, score.index))
        ranked = [entries[score.index] for score in order]
        ranking = [replace(score, index=i) for i, score in enumerate(order)]
    else:
        ranked = sorted(entries, key=lambda entry: entry.score.total, reverse=True)
    top_entries = ranked[:top_k]
    return CollectionResult(
        entries=top_entries,
        image=_contact_sheet(top_entries, thumb_width, thumb_height, ranking),
        all_entries=ranked,
        ranking=ranking,
    )


def _contact_sheet(entries: list[CollectionEntry], thumb_width: int, thumb_height: int,
                   ranking: list[Ranked]) -> Image.Image:
    gutter = 12
    label_height = 52
    tile_width, tile_height = max(thumb_width, 64), max(thumb_height, 64)
    caption = 42 if len(entries) > 1 and tile_width >= 175 else 22 if len(entries) > 1 else 0
    columns = min(3, len(entries))
    rows = int(np.ceil(len(entries) / columns))
    sheet = Image.new(
        "RGB",
        (columns * tile_width + (columns + 1) * gutter,
         rows * (tile_height + caption) + (rows + 1) * gutter + label_height),
        (14, 14, 17),
    )
    draw = ImageDraw.Draw(sheet)
    accent = (255, 166, 99)
    header = "Studio picks" if ranking else "Ranked picks"
    if not caption:
        header = f"Poster   ·   {entries[0].seed}"
    draw.text((gutter, 20), header, font=fit_font(header, sheet.width - 2 * gutter, 19), fill=(244, 244, 245))
    if sheet.width > 390:
        draw.text((sheet.width - gutter, 23), "Starforge", anchor="ra", font=fit_font("Starforge", 100, 15), fill=accent)

    for index, entry in enumerate(entries):
        row, col = divmod(index, columns)
        x = gutter + col * (tile_width + gutter)
        y = label_height + gutter + row * (tile_height + gutter + caption)
        sheet.paste(entry.image, (x + (tile_width - thumb_width)//2, y + (tile_height - thumb_height)//2))
        base = y + tile_height
        right = x + tile_width - 1
        if caption:
            draw.rectangle((x, base, right, base + caption - 1), fill=(25, 25, 30))
            lead = "Poster" if index == 0 else f"#{index + 1}"
            title = f"{lead}   ·   {entry.seed}" if caption > 22 else str(entry.seed)
            score = f"{ranking[index].norm_total:.2f}" if ranking else f"{entry.score.total:.1f}"
            title_width = tile_width - (64 if caption > 22 else 14)
            draw.text((x + 7, base + 5), title, font=fit_font(title, title_width, 13),
                      fill=accent if index == 0 else (243, 243, 246))
            if caption > 22:
                draw.text((right - 7, base + 5), score, anchor="ra", font=fit_font(score, 45, 12), fill=accent)
                subtitle = f"{entry.genome.subject}   /   {entry.preset}".replace("-", " ").title()
                draw.text((x + 7, base + 22), subtitle, font=fit_font(subtitle, tile_width - 14, 12),
                          fill=(196, 196, 205))
        draw.rectangle((x, y, right, base + caption - 1),
                       outline=accent if index == 0 else (58, 58, 64), width=2 if index == 0 else 1)

    return sheet


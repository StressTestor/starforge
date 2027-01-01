"""Portable render settings. File paths and commands from input documents are never used."""
from __future__ import annotations

import json
from dataclasses import asdict
from pathlib import Path

from starforge.config import ArtDirection, CINEMA_SUBJECTS, SceneLayers
from starforge.genome import SUBJECT_NAMES
from starforge.presets import PRESET_NAMES

SETTINGS = ("width", "height", "frames", "fps", "supersample", "format", "clean", "scale_preview",
            "curator", "art")


def pin_settings(manifest: dict) -> dict:
    settings = {"project": "starforge-pins", "recipe_version": manifest.get("recipe_version", 1),
                **{name: manifest[name] for name in SETTINGS}}
    if "layers" in manifest:
        settings["layers"] = manifest["layers"]
    return settings


def _candidate(rows: list, index: int | None) -> dict:
    if not isinstance(rows, list) or not rows or len(rows) > 512:
        raise ValueError("The document needs 1 to 512 picks.")
    if index is None:
        if len(rows) != 1:
            raise ValueError(f"Choose a pick with --pick 1 through {len(rows)}.")
        index = 1
    if not 1 <= index <= len(rows) or not isinstance(rows[index - 1], dict):
        raise ValueError("Pick number is out of range.")
    return rows[index - 1]


def read_recipe(path: Path, pick: int | None = None) -> dict:
    """Return only validated CLI defaults. A direct replay never starts a new search."""
    if not path.is_file() or path.stat().st_size > 16_000_000:
        raise ValueError("Choose a Starforge JSON file under 16 MB.")
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except (ValueError, RecursionError) as exc:
        raise ValueError("Invalid Starforge JSON.") from exc
    if not isinstance(doc, dict) or type(doc.get("recipe_version", 1)) is not int or doc.get("recipe_version", 1) not in (1, 2):
        raise ValueError("Unsupported Starforge document.")
    if doc.get("project") == "starforge-lab":
        if pick is None:
            chosen = {key: doc.get("selected_" + key) for key in ("subject", "preset", "seed")}
            genome = doc.get("selected_genome")
            if not isinstance(genome, dict) or any(genome.get(k) != v for k, v in chosen.items()):
                raise ValueError("The selected composition and genome disagree.")
        else:
            chosen = _candidate(doc.get("studio"), pick)
    elif doc.get("project") == "starforge-pins" or set(doc) == {"pins"}:
        chosen = _candidate(doc.get("pins"), pick)
        if "project" not in doc:
            # Original Studio pins contained just three fields. They predate Cinema.
            doc.update(width=1600, height=2200, frames=42, format="still")
    else:
        raise ValueError("Expected a Starforge manifest or Studio pins.")

    result = {name: chosen.get(name) for name in ("subject", "seed", "preset")}
    extended = doc.get("recipe_version") == 2
    if result["subject"] not in (CINEMA_SUBJECTS if extended else SUBJECT_NAMES) or result["preset"] not in PRESET_NAMES:
        raise ValueError("Unknown subject or palette.")
    for name in ("width", "height", "frames", "fps", "supersample"):
        result[name] = doc.get(name, {"fps": 24, "supersample": 1}.get(name))
    if any(type(result[key]) is not int for key in ("seed", "width", "height", "frames", "fps", "supersample")):
        raise ValueError("Seed, dimensions, sample factor and timing must be whole numbers.")
    for name in ("scale_preview", "clean"):
        result[name] = doc.get(name, False)
        if type(result[name]) is not bool:
            raise ValueError(f"Invalid {name} setting.")
    result["format"] = doc.get("format", "gif")
    result["curator"] = doc.get("curator", "heuristic")
    if result["format"] not in ("still", "movie", "video", "gif") or result["curator"] not in ("heuristic", "studio"):
        raise ValueError("Unsupported export format or curator.")
    art = doc.get("art", asdict(ArtDirection()))
    if (not isinstance(art, dict) or set(art) != set(asdict(ArtDirection()))
            or any(type(value) not in (int, float) for key, value in art.items() if key != "look")):
        raise ValueError("Invalid camera or lighting settings.")
    result.update(asdict(ArtDirection(**art)))
    if extended:
        fields = doc.get("layers")
        if (result["look"] != "cinema" or not isinstance(fields, dict)
                or not {"form", "amount", "sky", "meteors", "reverse"} <= fields.keys() <= asdict(SceneLayers()).keys()):
            raise ValueError("Expected Cinema layer settings.")
        layers = SceneLayers(**fields)
        layers.validate(result["subject"])
        result.update(asdict(layers))
    elif "layers" in doc:
        raise ValueError("Layers require recipe version 2.")
    return result

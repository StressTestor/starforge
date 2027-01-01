"""Thin CPU/GPU boundary. Only the Mac-specific look needs the local Metal library."""
from __future__ import annotations

import ctypes
import json
import os
from dataclasses import asdict, dataclass
from functools import cache
from pathlib import Path

from PIL import Image

from starforge.config import RenderConfig, SceneLayers
from starforge.genome import SUBJECT_NAMES


@cache
def _library():
    root = Path(__file__).resolve().parents[1]
    path = os.environ.get("STARFORGE_METAL_LIBRARY")
    if not path and (root / "Package.swift").is_file():
        for mode in ("release", "debug"):
            candidate = root / ".build" / mode / "libStarforgeMetal.dylib"
            if candidate.is_file():
                path = str(candidate)
                break
    if not path:
        raise RuntimeError("Cinema needs the Mac renderer. Run swift build --product StarforgeMetal in the checkout.")
    lib = ctypes.CDLL(path)
    lib.starforge_render_bgra.argtypes = [
        ctypes.c_char_p, ctypes.c_int, ctypes.c_int, ctypes.c_double,
        ctypes.c_void_p, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_size_t,
    ]
    lib.starforge_render_bgra.restype = ctypes.c_int
    return lib


@dataclass(frozen=True)
class CinemaGenome:
    seed: int
    subject: str
    preset: str
    center_x: float
    center_y: float
    rotation: float
    scale: float
    field_seed: float

    def to_manifest(self):
        return asdict(self)


class CinemaRenderer:
    def __init__(self, config: RenderConfig):
        self.config = config
        self.recipe = json.dumps({"subject": config.subject, "preset": config.preset,
                                  "seed": config.seed, "art": asdict(config.art),
                                  "layers": asdict(config.layers)}).encode()
        self.lib = _library()
        if config.subject not in SUBJECT_NAMES or config.layers != SceneLayers():
            version = getattr(self.lib, "starforge_cinema_version", None)
            if version is None or version() < 2:
                raise RuntimeError("This recipe needs the new Cinema renderer. Rebuild the StarforgeMetal library.")
        self.error = ctypes.create_string_buffer(4096)
        self.buffer = None

    @property
    def genome(self) -> CinemaGenome:
        metadata = (ctypes.c_float * 5)()
        get_layout = self.lib.starforge_layout
        get_layout.argtypes = [ctypes.c_char_p, ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_float)]
        get_layout.restype = ctypes.c_int
        c = self.config
        if get_layout(self.recipe, c.width, c.height, metadata):
            raise ValueError("Invalid cinema composition")
        return CinemaGenome(c.seed, c.subject, c.preset, *metadata)

    def _frame(self, phase: float, scale: int = 1) -> Image.Image:
        w, h = self.config.width * scale, self.config.height * scale
        length = 4 * w * h
        if self.buffer is None or len(self.buffer) != length:
            self.buffer = ctypes.create_string_buffer(length)
        result = self.lib.starforge_render_bgra(self.recipe, w, h, phase, self.buffer, length,
                                                self.error, len(self.error))
        if result:
            raise RuntimeError(self.error.value.decode(errors="replace"))
        return Image.frombytes("RGB", (w, h), self.buffer, "raw", "BGRX")

    def render_poster(self, *, include_title: bool = False):
        c = self.config
        image = self._frame(c.art.phase, c.supersample)
        return image if c.supersample == 1 else image.resize((c.width, c.height), Image.Resampling.LANCZOS)

    def iter_frames(self):
        for i in range(self.config.frames):
            yield self._frame(self.config.art.phase + i / self.config.frames)

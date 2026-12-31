from __future__ import annotations

from dataclasses import dataclass, replace

from starforge.genome import SUBJECT_NAMES
from starforge.presets import get_preset


@dataclass(frozen=True)
class ArtDirection:
    look: str = "classic"
    exposure: float = 0
    glow: float = 1
    zoom: float = 1
    angle: float = 0
    phase: float = 0.12
    pan_x: float = 0
    pan_y: float = 0

    def __post_init__(self):
        if self.look not in ("classic", "cinema"):
            raise ValueError("unknown look")
        for field, low, high in [
            ("exposure", -2, 2), ("glow", 0, 2), ("zoom", .5, 2.5),
            ("angle", -180, 180), ("phase", 0, 1), ("pan_x", -1, 1), ("pan_y", -1, 1),
        ]:
            if not low <= getattr(self, field) <= high:
                raise ValueError(f"{field} must be between {low} and {high}")


@dataclass(frozen=True)
class RenderConfig:
    """Validated rendering options shared by the poster and animation."""

    width: int = 1600
    height: int = 2200
    seed: int = 260613
    frames: int = 42
    title: str = "STARFORGE"
    preset: str = "neon-collapse"
    subject: str = "black-hole"
    supersample: int = 1
    art: ArtDirection = ArtDirection()

    def __post_init__(self) -> None:
        if not 0 <= self.seed <= 2**53 - 1:
            raise ValueError("seed must be an integer from 0 to 9007199254740991")
        if self.width < 64:
            raise ValueError("width must be at least 64")
        if self.height < 64:
            raise ValueError("height must be at least 64")
        if self.frames < 2:
            raise ValueError("frames must be at least 2")
        if self.width > 5000 or self.height > 5000:
            raise ValueError("width and height must be 5000 or less")
        max_frames = 360 if self.art.look == "cinema" else 180
        if self.frames > max_frames:
            raise ValueError(f"frames must be {max_frames} or less")
        if self.supersample < 1 or self.supersample > 3:
            raise ValueError("supersample must be between 1 and 3")
        if max(self.width, self.height) * self.supersample > 5000:
            raise ValueError("supersampled dimensions exceed 5000 pixels. Reduce the size or sample factor.")
        if self.subject not in SUBJECT_NAMES:
            raise ValueError(f"subject must be one of: {', '.join(SUBJECT_NAMES)}")
        get_preset(self.preset)

    @property
    def aspect(self) -> float:
        return self.width / self.height

    def candidate(self, *, seed: int, subject: str, preset: str) -> RenderConfig:
        """Score a clean render in the requested shape, independently of gallery tile size."""
        # Tiny previews can change the ordering, particularly after normalizing
        # across subjects. Bound analysis work on large canvases.
        # A full HD Metal sweep is inexpensive. Keep its ordering exact through
        # 1920 px, and avoid allocating full-film CPU fields for every Classic seed.
        long_edge = 1920 if self.art.look == "cinema" else 960
        scale = min(1.0, long_edge / max(self.width, self.height))
        scale = max(scale, 64 / min(self.width, self.height))
        return replace(self, width=round(self.width * scale), height=round(self.height * scale),
                       seed=seed, subject=subject, preset=preset, supersample=1)

    def thumbnail(self, width: int) -> tuple[int, int]:
        scale = min(width / self.width, 480 / self.height)
        return max(1, round(self.width * scale)), max(1, round(self.height * scale))

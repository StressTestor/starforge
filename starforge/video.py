from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
from collections.abc import Iterable, Iterator
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import BinaryIO

from PIL import GifImagePlugin, Image


def gif_delays(count: int, fps: int) -> list[int]:
    # GIF stores centiseconds. Round timestamps, not independent frame durations.
    ticks = [round(i * 100 / fps) for i in range(count + 1)]
    return [(b - a) * 10 for a, b in zip(ticks, ticks[1:])]


def _write_frame(gif: BinaryIO, image: Image.Image, delay: int, first: bool) -> None:
    paletted = image.quantize(colors=256)
    if first:
        header, _ = GifImagePlugin.getheader(paletted, info={"loop": 0})
        gif.writelines(header)
    gif.writelines(GifImagePlugin.getdata(paletted, duration=delay, include_color_table=not first))


def write_gif(frames: Iterable[Image.Image], output: Path, *, count: int, fps: int) -> Iterator[Image.Image]:
    """Quantize the previous frame while the renderer makes the next one. Never queue a whole loop."""
    with output.open("xb") as gif, ThreadPoolExecutor(max_workers=1) as writer:
        pending = None
        for index, (image, delay) in enumerate(zip(frames, gif_delays(count, fps), strict=True)):
            if pending is not None:
                pending.result()
            pending = writer.submit(_write_frame, gif, image.copy(), delay, index == 0)
            yield image
        if pending is not None:
            pending.result()
        gif.write(b";")


def _output_options(path: Path, kind: str) -> list[str]:
    # Match the sRGB canvas. Be explicit so color conversion doesn't depend on
    # a player's guess about the source matrix at SD vs HD resolutions.
    filters = ("pad=ceil(iw/2)*2:ceil(ih/2)*2,scale=out_color_matrix=bt709:out_range=tv,"
               "setparams=color_primaries=bt709:color_trc=iec61966-2-1:colorspace=bt709")
    options = ["-vf", filters, "-pix_fmt", "yuv420p"]
    if kind == "mp4":
        return [*options, "-c:v", "libx264", "-preset", "veryfast", "-crf", "15",
                "-movflags", "+faststart", str(path)]
    if kind == "webm":
        return [*options, "-c:v", "libvpx-vp9", "-b:v", "0", "-crf", "28", "-row-mt", "1",
                "-cpu-used", "4", str(path)]
    raise ValueError(f"unknown video kind: {kind}")


def build_ffmpeg_command(frame_pattern: Path, output_path: Path, *, fps: int, kind: str) -> list[str]:
    return ["ffmpeg", "-n", "-v", "error", "-framerate", str(fps), "-i", str(frame_pattern),
            *_output_options(output_path, kind)]


def movie_writer() -> str | None:
    """Only the Mac bundle provides a native writer. Never search PATH for this helper."""
    path = os.environ.get("STARFORGE_MOVIE_WRITER")
    if path and os.path.isabs(path) and os.path.isfile(path) and os.access(path, os.X_OK):
        return path
    return None


def stream_movie(frames: Iterable[Image.Image], output: Path, width: int, height: int, *,
                 fps: int, webm: bool = False) -> None:
    """One pipe feeds all requested encoders. No frame list or intermediate PNGs."""
    targets = [output]
    if webm:
        targets.append(output.with_suffix(".webm"))
    if not webm and not shutil.which("ffmpeg") and (writer := movie_writer()):
        command = [writer, str(width), str(height), str(fps), str(output)]
    else:
        command = [
            "ffmpeg", "-nostdin", "-v", "error", "-n", "-f", "rawvideo", "-pix_fmt", "rgb24",
            "-s", f"{width}x{height}", "-framerate", str(fps), "-i", "-",
        ]
        for target in targets:
            command.extend(_output_options(target, target.suffix[1:]))
    with tempfile.TemporaryFile() as log, subprocess.Popen(command, stdin=subprocess.PIPE, stderr=log) as proc:
        try:
            with proc.stdin:
                for frame in frames:
                    if frame.size != (width, height) or frame.mode != "RGB":
                        raise ValueError("Inconsistent movie frame size or color space")
                    proc.stdin.write(frame.tobytes())
            proc.wait()
        except BrokenPipeError:
            if proc.wait() == 0:
                raise
        except BaseException:
            proc.kill()
            raise
        if proc.returncode or any(not p.is_file() or not p.stat().st_size for p in targets):
            log.seek(0)
            raise RuntimeError("Movie encoding failed. " + log.read().decode(errors="replace")[-600:])


def export_videos(frames: Iterable[Image.Image], output: Path, *, fps: int = 24) -> dict[str, str]:
    if shutil.which("ffmpeg") is None:
        # Consume the stream so the independently requested GIF can still finish.
        for _ in frames:
            pass
        return {"mp4": "skipped: ffmpeg not found", "webm": "skipped: ffmpeg not found"}
    from itertools import chain

    iterator = iter(frames)
    first = next(iterator, None)
    if first is None:
        raise ValueError("Video export needs at least one frame")
    stream_movie(chain([first], iterator), output / "starforge.mp4", *first.size, fps=fps, webm=True)
    return {"mp4": "written", "webm": "written"}

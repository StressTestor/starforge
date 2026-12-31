"""Mac integration checks. Enable with STARFORGE_TEST_METAL=1 after a Swift build."""
from dataclasses import asdict, replace
import html
import json
import os
import re
import shlex

import numpy as np
from PIL import Image
import pytest

from starforge.cinema import CinemaRenderer
from starforge.cli import main
from starforge.config import ArtDirection, RenderConfig
from starforge.genome import SUBJECT_NAMES
from starforge.presets import PRESET_NAMES
from tools.inspect_outputs import main as inspect

pytestmark = pytest.mark.skipif(os.environ.get("STARFORGE_TEST_METAL") != "1", reason="requires a local Metal device")


@pytest.mark.parametrize("subject", SUBJECT_NAMES)
def test_palette_never_moves_camera_or_randomizes_structure(subject):
    art = ArtDirection(look="cinema", angle=-14.5, glow=.84, pan_x=.25, pan_y=.17, zoom=1.12, phase=.3)
    base = RenderConfig(width=384, height=216, seed=29581, subject=subject, art=art)
    layouts = []
    pixels = set()
    for preset in PRESET_NAMES:
        renderer = CinemaRenderer(replace(base, preset=preset))
        metadata = asdict(renderer.genome)
        del metadata["preset"]
        layouts.append(metadata)
        pixels.add(renderer.render_poster().tobytes())
    assert all(layout == layouts[0] for layout in layouts)
    assert len(pixels) == len(PRESET_NAMES)
    other = CinemaRenderer(replace(base, seed=base.seed+1)).genome
    assert other.rotation != layouts[0]["rotation"]
    assert other.field_seed != layouts[0]["field_seed"]


@pytest.mark.parametrize("subject", SUBJECT_NAMES)
def test_motion_is_periodic_without_a_cut(subject):
    config = RenderConfig(width=320, height=180, frames=48, subject=subject, art=ArtDirection(look="cinema"))
    renderer = CinemaRenderer(config)
    poster = renderer.render_poster()
    samples = [np.asarray(frame, dtype=np.float32) for frame in renderer.iter_frames()]
    assert np.array_equal(np.asarray(poster), samples[0])
    assert np.array_equal(samples[0], np.asarray(renderer._frame(config.art.phase + 1)))
    delta = np.array([np.abs(samples[i]-samples[i-1]).mean() for i in range(len(samples))])
    assert delta.mean() > 0.05
    assert delta[0] < delta[1:].max()*1.6


@pytest.mark.parametrize("adjustments", [
    ["--angle", "-12", "--pan-x", "-0.31", "--exposure", "-0.55"],
    ["--angle=-3.7e-6", "--pan-x=-1e-5", "--exposure=-2e-7"],
], ids=["standard", "tiny-negative-moves"])
def test_selected_cinema_replays_all_settings(tmp_path, adjustments):
    first = tmp_path / "first"
    args = ["--look", "cinema", "--output", str(first), "--batch", "8", "--top-k", "3",
            "--studio", "--cross-subject", "--curator", "studio", "--width", "280", "--height", "350",
            "--phase", "0.766", "--glow", "1.11", "--pan-y", "0.1", "--zoom", "1.12",
            *adjustments, "--still", "--supersample", "2"]
    assert main(args) == 0
    assert inspect([str(first)]) == 0
    original = json.loads((first/"manifest.json").read_text())
    assert original["studio"][0]["seed"] == original["selected_seed"]
    assert original["selected_genome"]["subject"] == original["selected_subject"]
    cmds = re.findall(r"<code>([^<]*)</code>", (first/"index.html").read_text())
    assert len(cmds) == 2
    for i, command in enumerate(cmds):
        target = tmp_path / str(i)
        flags = shlex.split(html.unescape(command))[1:]
        flags[flags.index("--output")+1] = str(target)
        assert main(flags) == 0
        assert Image.open(first/"starforge_poster.png").tobytes() == Image.open(target/"starforge_poster.png").tobytes()
        manifest = json.loads((target/"manifest.json").read_text())
        assert original["art"] == manifest["art"]
        assert original["selected_genome"] == manifest["selected_genome"]


def test_movie_timing_round_trips_and_first_frame_matches_poster(tmp_path):
    import shutil
    import subprocess
    if not shutil.which("ffmpeg") or not shutil.which("ffprobe"):
        pytest.skip("Movie checks need the optional codecs")
    target = tmp_path / "movie"
    assert main(["--output", str(target), "--look", "cinema", "--width", "320", "--height", "180",
                 "--frames", "240", "--fps", "60", "--movie", "--phase", "0.4375",
                 "--preset", "event-horizon"]) == 0
    movie = target / "starforge.mp4"
    meta = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-of", "json", "-show_streams", movie]))["streams"][0]
    assert int(meta["nb_frames"]) == 240 and float(meta["duration"]) == 4.0
    assert meta["avg_frame_rate"] == "60/1"
    assert meta["color_space"] == "bt709" and meta["color_transfer"] == "iec61966-2-1"
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", movie, "-frames:v", "1",
                                   "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1"])
    first = np.frombuffer(raw, dtype=np.uint8).reshape((180,320,3))
    png = np.asarray(Image.open(target/"starforge_poster.png"), dtype=float)
    assert np.abs(first-png).mean() < 4


def test_portable_pins_retain_framing_and_movie_settings(tmp_path):
    source = tmp_path / "source"
    assert main(["--look", "cinema", "--output", str(source), "--width", "128", "--height", "192",
                 "--frames", "42", "--fps", "24", "--still", "--curator", "studio",
                 "--pan-x", "0.24", "--angle", "37.5", "--phase", "0.77", "--zoom", "1.2",
                 "--cross-subject", "--batch", "10", "--studio", "--top-k", "2"]) == 0
    m = json.loads((source/"manifest.json").read_text())
    page = (source/"studio.html").read_text()
    pins = json.loads(re.search(r'id="settings">([^<]*)</script>', page)[1])
    pins["pins"] = [{k: row[k] for k in ("seed", "subject", "preset")} for row in m["studio"]]
    file = tmp_path / "starforge_pins.json"
    file.write_text(json.dumps(pins))
    for i, recipe in enumerate((source/"manifest.json", file)):
        out = tmp_path / str(i)
        assert main(["--recipe", str(recipe), "--pick", "9", "--output", str(out)]) == 0
        result = json.loads((out/"manifest.json").read_text())
        for key in ["width", "height", "art", "frames", "fps", "clean", "supersample", "format"]:
            assert result[key] == m[key]
        assert result["selected_seed"] == m["studio"][8]["seed"]
    assert (tmp_path/"0"/"starforge_poster.png").read_bytes() == (tmp_path/"1"/"starforge_poster.png").read_bytes()


def test_scaled_loop_keeps_full_portrait_recipe_and_poster(tmp_path):
    out = tmp_path / "portrait"
    args = ["--look", "cinema", "--output", str(out), "--subject", "neutron-star",
            "--width", "1080", "--height", "1920", "--frames", "4", "--scale-preview", "--gif"]
    assert main(args) == 0
    assert inspect([str(out)]) == 0
    recipe = json.loads((out / "manifest.json").read_text())
    assert (recipe["width"], recipe["height"]) == (1080, 1920)
    assert (recipe["preview_width"], recipe["preview_height"]) == (540, 960)
    with Image.open(out / "starforge_poster.png") as poster, Image.open(out / "starforge.gif") as loop:
        assert poster.size == (1080, 1920) and loop.size == (540, 960)


@pytest.mark.parametrize(("width", "height", "count", "rate"), [
    (320, 180, 240, 60), (191, 107, 42, 24),
])
def test_packaged_movie_without_external_tools(tmp_path, monkeypatch, width, height, count, rate):
    import shutil
    import subprocess
    from pathlib import Path

    writer = Path(os.getenv("STARFORGE_MOVIE_WRITER", ".build/release/StarforgeMovie")).resolve()
    assert writer.is_file(), "Build the full release before testing the packaged movie writer"
    target = tmp_path / "movie with spaces"
    with monkeypatch.context() as clean:
        clean.setenv("STARFORGE_MOVIE_WRITER", str(writer))
        clean.setenv("PATH", "/usr/bin:/bin")
        assert shutil.which("ffmpeg") is None
        assert main(["--output", str(target), "--look", "cinema", "--width", str(width),
                     "--height", str(height), "--frames", str(count), "--fps", str(rate),
                     "--movie", "--phase", "0.4375", "--preset", "event-horizon"]) == 0
    movie = target / "starforge.mp4"
    assert movie.stat().st_size > 0
    manifest = json.loads((target / "manifest.json").read_text())
    assert manifest["dependencies"]["ffmpeg"] == "not found"
    assert {p.name for p in target.iterdir()} == set(manifest["assets"]) | {"manifest.json"}
    assert inspect([str(target)]) == 0
    if shutil.which("ffprobe"):
        stream = json.loads(subprocess.check_output([
            "ffprobe", "-v", "error", "-of", "json", "-show_streams", movie]))["streams"][0]
        assert (stream["width"], stream["height"]) == (width + width % 2, height + height % 2)
        assert stream["codec_name"] == "h264" and stream["avg_frame_rate"] == f"{rate}/1"
        assert int(stream["nb_frames"]) == count and float(stream["duration"]) == count / rate
    if shutil.which("ffmpeg"):
        raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", movie, "-frames:v", "1",
                                       "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1"])
        frame = np.frombuffer(raw, np.uint8).reshape((height + height % 2, width + width % 2, 3))
        png = np.asarray(Image.open(target / "starforge_poster.png"), dtype=float)
        assert np.abs(frame[:height, :width] - png).mean() < 6

    original = movie.read_bytes()
    attempt = subprocess.run([writer, "320", "180", "24", movie], input=b"", capture_output=True)
    assert attempt.returncode and b"already exists" in attempt.stderr and movie.read_bytes() == original
    incomplete = subprocess.run([writer, "320", "180", "24", tmp_path / "partial.mp4"],
                                input=b"short frame", capture_output=True)
    assert incomplete.returncode and b"Incomplete RGB frame" in incomplete.stderr
    assert not (tmp_path / "partial.mp4").exists()
    assert not list(tmp_path.glob(".movie-*"))

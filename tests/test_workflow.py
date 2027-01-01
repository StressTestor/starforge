"""End-to-end checks for the foreground selection and background export."""
import html
import json
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

import pytest
from PIL import Image, ImageSequence

from starforge import RenderConfig
from starforge.cli import main
from starforge.collection import build_collection
from tools.inspect_outputs import main as inspect


def render(folder: Path, *args):
    assert main(["--output", str(folder), "--width", "192", "--height", "108", "--frames", "4", *args]) == 0
    return json.loads((folder / "manifest.json").read_text())


def test_never_replace_existing_data(tmp_path):
    out = tmp_path / "occupied"
    for sub in ["starforge", "tests", ".github", "tools"]:
        (out / sub).mkdir(parents=True)
        (out / sub / "keep").write_text("important")
    (out / "starforge_poster.png").write_text("old")
    with pytest.raises(SystemExit):
        render(out)
    assert (out / "starforge_poster.png").read_text() == "old"
    assert len(list(out.glob("*/keep"))) == 4
    assert not (out / "manifest.json").exists()
    empty = tmp_path / "empty"
    empty.mkdir()
    alias = tmp_path / "alias"
    alias.symlink_to(empty, target_is_directory=True)
    with pytest.raises(SystemExit):
        render(alias)
    assert not list(empty.iterdir())


def test_rollback_after_failed_export(tmp_path, monkeypatch):
    def failed(*args, **kwargs):
        raise OSError("disk full")

    monkeypatch.setattr("starforge.cli.write_lab_page", failed)
    with pytest.raises((SystemExit, OSError)):
        render(tmp_path / "incomplete")
    assert not list(tmp_path.iterdir())


@pytest.mark.parametrize("extra", [
    ["--seed", "-1"], ["--batch", "-2"], ["--studio"], ["--cross-subject"],
    ["--look", "cinema", "--batch", "9", "--cross-subject", "--form", "unknown"],
    ["--top-k", "3"], ["--height", "2200", "--supersample", "3"],
])
def test_bad_inputs_do_not_start(tmp_path, extra):
    with pytest.raises(SystemExit):
        render(tmp_path / "unused", *extra)
    assert not list(tmp_path.iterdir())


@pytest.mark.parametrize("curator", ["studio", "heuristic"])
def test_poster_studio_and_commands_agree(tmp_path, curator):
    out = tmp_path / "first"
    m = render(out, "--batch", "20", "--top-k", "2", "--cross-subject", "--curator", curator, "--studio")
    key = f"{m['selected_subject']}:{m['selected_preset']}:{m['selected_seed']}"
    studio = (out / "studio.html").read_text()
    assert re.search('data-key="([^"]+)"', studio)[1] == key
    assert m["studio"][0]["seed"] == m["selected_seed"] == m["collection"][0]["seed"]
    assert m["studio"][0]["norm_total"] == max(r["norm_total"] for r in m["studio"])
    commands = re.findall(r"<code>([^<]*)</code>", (out / "index.html").read_text())
    assert len(commands) == 2
    for i, command in enumerate(commands):
        args = shlex.split(html.unescape(command))
        assert args[0] == "starforge"
        target = tmp_path / f"again-{i}"
        args[args.index("--output") + 1] = str(target)
        assert main(args[1:]) == 0
        assert (target / "starforge_poster.png").read_bytes() == (out / "starforge_poster.png").read_bytes()
        repeated = json.loads((target / "manifest.json").read_text())
        assert repeated["selected_genome"] == m["selected_genome"]
        assert repeated["batch"] == (20 if i else 0)
        assert "seed_gallery.png" not in repeated["assets"]


def test_wide_and_single_gallery(tmp_path):
    cfg = RenderConfig(width=640, height=360)
    assert build_collection(cfg, batch_count=1, top_k=1).entries[0].image.size == (220, 124)
    out = tmp_path / "one"
    render(out, "--seed-gallery", "1", "--batch", "1", "--top-k", "1")
    assert Image.open(out / "collection_gallery.png").height == 124 + 52 + 24
    assert inspect([str(out)]) == 0
    assert not (out / "starforge").exists()


def test_still_is_an_independent_export(tmp_path):
    out = tmp_path / "still"
    m = render(out, "--still", "--clean", "--subject", "wormhole")
    assert set(m["assets"]) == {"starforge_poster.png", "index.html"}
    assert inspect([str(out)]) == 0
    assert "starforge.gif" not in (out / "index.html").read_text()


@pytest.mark.skipif(not shutil.which("ffmpeg") or not shutil.which("ffprobe"), reason="optional codecs")
def test_loop_durations_match(tmp_path):
    out = tmp_path / "video"
    render(out, "--frames", "42", "--video")
    with Image.open(out / "starforge.gif") as gif:
        seconds = sum(f.info["duration"] for f in ImageSequence.Iterator(gif)) / 1000
    assert seconds == pytest.approx(42 / 24, abs=.005)
    for ext in ["mp4", "webm"]:
        duration = subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                            "-of", "csv=p=0", out / f"starforge.{ext}"], text=True)
        assert float(duration) == pytest.approx(seconds, abs=.011)


def test_directory_is_not_published_on_cancel(tmp_path):
    out = tmp_path / "cancel"
    proc = subprocess.Popen([sys.executable, "-u", "-m", "starforge.cli", "--output", str(out),
                             "--width", "320", "--height", "440", "--frames", "42", "--progress"],
                            stdout=subprocess.PIPE, text=True)
    try:
        assert proc.stdout.readline().startswith("progress ")
        proc.terminate()
        assert proc.wait(timeout=4) != 0
        assert not list(tmp_path.iterdir())
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()


def test_optional_video_reports_missing_encoder(tmp_path, monkeypatch):
    monkeypatch.delenv("STARFORGE_MOVIE_WRITER", raising=False)
    monkeypatch.setenv("PATH", "")
    out = tmp_path / "no-codec"
    manifest = render(out, "--video")
    assert manifest["video"]["mp4"].startswith("skipped")
    assert not (out / "starforge.mp4").exists()
    assert inspect([str(out)]) == 0
    with pytest.raises(SystemExit):
        render(tmp_path / "movie", "--movie")


def test_racing_output_is_left_intact(monkeypatch, tmp_path):
    from starforge import cli

    out = tmp_path / "race"
    real_generate = cli.generate

    def publish_other_job(*args):
        real_generate(*args)
        out.mkdir()
        (out / "poster").write_text("other job")

    monkeypatch.setattr(cli, "generate", publish_other_job)
    with pytest.raises(SystemExit):
        render(out, "--still")
    assert [p.name for p in out.iterdir()] == ["poster"]
    assert (out / "poster").read_text() == "other job"
    assert list(tmp_path.iterdir()) == [out]


@pytest.mark.parametrize("width,height", [(640,360), (360,640), (960,960), (1920,1080), (64,5000)])
def test_analysis_respects_shape_and_is_independent_of_card_size(width, height):
    config = RenderConfig(width=width, height=height)
    draft = config.candidate(seed=17, subject="black-hole", preset="event-horizon")
    assert draft.aspect == pytest.approx(config.aspect, rel=.005)
    assert draft.width >= 64 and draft.height >= 64
    assert draft.width * draft.height <= 960 * 960
    if max(width, height) <= 960:
        assert (draft.width, draft.height) == (width, height)


def test_normalized_selection_is_independent_of_gallery_card_size():
    config = RenderConfig(width=240, height=135)
    args = dict(batch_count=6, top_k=3, subjects=["black-hole","neutron-star"], studio=True)
    small = build_collection(config, thumb_width=96, **args)
    large = build_collection(config, thumb_width=360, **args)
    assert [e.seed for e in small.entries] == [e.seed for e in large.entries]
    assert small.ranking == large.ranking
    assert [s.index for s in small.ranking] == list(range(6))


def test_progress_reports_search_before_rendering_and_format_completion(tmp_path, capsys):
    render(tmp_path/"progress", "--seed-gallery", "3", "--batch", "4", "--studio", "--progress")
    lines = [line.split(maxsplit=2) for line in capsys.readouterr().out.splitlines() if line.startswith("progress")]
    percents = [int(row[1]) for row in lines]
    assert percents == sorted(percents)
    assert "Scoring 7 of 7" in [row[2] for row in lines]
    assert "Frame 4 of 4" in [row[2] for row in lines]
    assert lines[-1][2] == "Saving recipe"


def test_maximum_seed_and_sweep_wrap_safely(tmp_path):
    m = render(tmp_path/"largest", "--seed", str(2**53-1), "--seed-gallery", "2",
               "--batch", "2", "--studio", "--still")
    assert {row["seed"] for row in m["studio"]} == {2**53 - 1, 7918}
    assert {row["seed"] for row in m["seed_candidates"]} == {2**53 - 1, 7918}


def test_bright_spill_can_trigger_penalty():
    from starforge.genome import Genome
    from starforge.scoring import prepare_score_array, score_composition

    image = Image.new("RGB", (640,360), "black")
    genome = Genome.from_seed(1, "neon-collapse")
    assert prepare_score_array(image).shape == (90,160,3)
    assert score_composition(image, genome).reasons["busy_penalty"] == 0
    image.paste("white", (0, 0, 320, 360))
    assert score_composition(image, genome).reasons["busy_penalty"] < 0


def test_streaming_gif_keeps_even_identical_frames(tmp_path):
    from starforge.video import write_gif

    frames = [Image.new("RGB", (96, 96), "navy") for _ in range(7)]
    target = tmp_path / "repeated.gif"
    assert list(write_gif(frames, target, count=7, fps=30)) == frames
    with Image.open(target) as movie:
        assert movie.n_frames == len(frames)
        assert movie.info["loop"] == 0
        assert sum(frame.info["duration"] for frame in ImageSequence.Iterator(movie)) == 230


@pytest.mark.skipif(not shutil.which("ffmpeg") or not shutil.which("ffprobe"), reason="optional codecs")
def test_movie_uses_own_dimensions_and_timing(tmp_path):
    target = tmp_path / "mp4 only"
    m = render(target, "--movie", "--width", "191", "--height", "107", "--frames", "9", "--fps", "30")
    assert set(m["assets"]) == {"starforge_poster.png", "index.html", "starforge.mp4"}
    assert inspect([str(target)]) == 0
    probe = subprocess.check_output(["ffprobe", "-v", "error", "-show_streams",
                                     "-of", "json", target / "starforge.mp4"])
    video = json.loads(probe)["streams"][0]
    assert (video["width"], video["height"]) == (192,108)
    assert int(video["nb_frames"]) == 9
    assert float(video["duration"]) == pytest.approx(0.3, abs=.005)


@pytest.mark.skipif(not shutil.which("ffmpeg"), reason="optional codec")
def test_cancel_mid_movie_removes_only_private_stage(tmp_path):
    sentinel = tmp_path / "previous"
    sentinel.write_text("keep")
    out = tmp_path / "movie"
    cmd = [sys.executable, "-m", "starforge.cli", "--output", str(out), "--width", "360", "--height", "240",
           "--movie", "--frames", "120", "--progress"]
    with subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True) as proc:
        for line in proc.stdout:
            if "Frame 4 of 120" in line:
                proc.terminate()
                break
        assert proc.wait(timeout=8) != 0
    assert list(tmp_path.iterdir()) == [sentinel]
    assert sentinel.read_text() == "keep"


def test_low_ranked_studio_pick_replays_without_repeating_the_search(tmp_path):
    out = tmp_path / "gallery"
    m = render(out, "--batch", "12", "--top-k", "1", "--cross-subject", "--studio", "--still")
    page = (out / "studio.html").read_text()
    assert page.count('class="badge">Poster') == 1
    commands = re.findall(r"<code>([^<]*)</code>", page)
    assert len(commands) == len(m["studio"]) == 12
    for cmd, row in zip(commands, m["studio"], strict=True):
        args = shlex.split(html.unescape(cmd))
        assert "--batch" not in args and "--studio" not in args
        for key in ["preset", "subject", "seed"]:
            assert args[args.index("--" + key) + 1] == str(row[key])
    folder = tmp_path / "last"
    args[args.index("--output") + 1] = str(folder)
    assert main(args[1:]) == 0
    actual = json.loads((folder / "manifest.json").read_text())
    assert actual["selected_seed"] == m["studio"][-1]["seed"] != m["selected_seed"]
    assert actual["batch"] == 0


@pytest.mark.parametrize("width,height", [(5000, 64), (90, 4320), (1600, 2200), (1920, 1080)])
def test_scaled_animation_keeps_the_poster_aspect(width, height):
    from starforge.cli import preview_dimensions

    w, h = preview_dimensions(width, height, True)
    assert (w / h) == pytest.approx(width / height, rel=.005)
    assert min(w, h) >= 64


def test_cinema_analyzes_at_print_resolution_up_to_full_hd():
    from starforge.config import ArtDirection

    for w, h in [(1920, 1080), (1080, 1920), (1440, 1440), (3840, 2160)]:
        config = RenderConfig(width=w, height=h, art=ArtDirection(look="cinema"))
        candidate = config.candidate(seed=100, subject="black-hole", preset="solar-wound")
        assert candidate.aspect == config.aspect
        assert max(candidate.width, candidate.height) == min(1920, max(w, h))


@pytest.mark.parametrize("size", [(192, 108), (640, 360), (64, 64), (192, 256)])
def test_compact_titles_stay_inside_bottom_margin(size):
    from PIL import ImageChops

    from starforge.renderer import StarforgeRenderer

    renderer = StarforgeRenderer(RenderConfig(width=size[0], height=size[1], preset="cold-singularity"))
    clean = Image.new("RGB", size)
    x1, y1, x2, y2 = ImageChops.difference(clean, renderer._add_title(clean)).getbbox()
    assert 0 < x1 < x2 < size[0]
    assert size[1] * .7 < y1 < y2 < size[1]


def test_gif_rejects_movie_only_framerate(tmp_path):
    with pytest.raises(SystemExit):
        render(tmp_path / "bad", "--fps", "60")
    assert not list(tmp_path.iterdir())


def test_recipe_cli_uses_studio_order_and_never_imports_paths(tmp_path):
    source = tmp_path / "source"
    m = render(source, "--batch", "8", "--top-k", "2", "--studio", "--cross-subject", "--still")
    # Extra document fields are data, never executable settings.
    m.update(output=str(source), command="unexpected", batch=123)
    document = tmp_path / "file.json"
    document.write_text(json.dumps(m))
    for rank in (None, 8):
        target = tmp_path / f"replay-{rank}"
        flags = ["--recipe", str(document), "--output", str(target)]
        if rank:
            flags += ["--pick", str(rank)]
        assert main(flags) == 0
        actual = json.loads((target/"manifest.json").read_text())
        assert actual["selected_seed"] == m["studio"][(rank or 1)-1]["seed"]
        assert actual["batch"] == 0 and actual["format"] == "still"
        if rank is None:
            assert (source/"starforge_poster.png").read_bytes() == (target/"starforge_poster.png").read_bytes()
    assert json.loads((source/"manifest.json").read_text())["batch"] == 8


def test_pin_import_needs_explicit_choice_and_supports_v7_pins(tmp_path):
    target = tmp_path / "target"
    file = tmp_path / "old.json"
    file.write_text(json.dumps({"pins": [
        {"seed": 42, "subject": "wormhole", "preset": "deep-field"},
        {"seed": 123, "subject": "black-hole", "preset": "event-horizon"},
    ]}))
    flags = ["--recipe", str(file), "--output", str(target), "--width", "150", "--height", "128"]
    for index in ([], ["--pick", "0"], ["--pick", "3"]):
        with pytest.raises(SystemExit):
            main(flags + index)
        assert not target.exists()
    assert main(flags + ["--pick", "2"]) == 0
    m = json.loads((target/"manifest.json").read_text())
    assert m["selected_seed"] == 123 and m["art"]["look"] == "classic" and m["format"] == "still"


@pytest.mark.parametrize("extra", [
    {"recipe_version": 33}, {"fps": "24"}, {"width": -1}, {"seed": 12, "selected_genome": {}},
    {"art": {"look": "cinema"}}, {"art": []}, {"clean": "False"}, {"format": "unknown"},
])
def test_invalid_document_does_not_publish(tmp_path, extra):
    target = tmp_path/"invalid"
    file = tmp_path/"import.json"
    m = render(tmp_path/"valid", "--still")
    file.write_text(json.dumps({**m, **extra}))
    with pytest.raises(SystemExit):
        main(["--recipe", str(file), "--output", str(target)])
    assert not target.exists()


def test_palette_worker_retains_frame_order_and_input_color(tmp_path):
    from starforge.video import write_gif

    image = Image.new("RGB", (96, 96))
    colors = [(7, 183, 240), (232, 11, 101), (7, 183, 240), (11, 8, 78)]

    def source():
        for color in colors:
            image.paste(color, (0, 0, 96, 96))
            yield image

    target = tmp_path / "order.gif"
    for i, frame in enumerate(write_gif(source(), target, count=len(colors), fps=24)):
        assert frame.getpixel((0, 0)) == colors[i]
        frame.paste("white", (0, 0, 96, 96))
    with Image.open(target) as movie:
        assert [frame.convert("RGB").getpixel((0, 0)) for frame in ImageSequence.Iterator(movie)] == colors


def test_last_palette_error_cannot_publish_an_incomplete_gif(tmp_path, monkeypatch):
    from starforge import video

    original = video._write_frame
    calls = 0

    def write_until_last(*args):
        nonlocal calls
        calls += 1
        if calls == 4:
            raise OSError("no room for final palette")
        return original(*args)

    monkeypatch.setattr(video, "_write_frame", write_until_last)
    with pytest.raises(SystemExit):
        render(tmp_path / "incomplete", "--gif")
    assert calls == 4
    assert not list(tmp_path.iterdir())


def test_parallel_previews_return_original_order_and_pixels():
    from starforge.curation import get_curator
    from starforge.gallery import score_previews

    renders = [
        RenderConfig(width=196, height=128, seed=123 + i, subject=subject)
        for i, subject in enumerate(["black-hole", "wormhole", "neutron-star", "lensed-galaxy"])
    ]
    curator = get_curator("studio")
    first = list(score_previews(renders, curator, (80, 52)))
    sequential = [next(score_previews([job], curator, (80, 52))) for job in renders]
    assert [row[0].seed for row in first] == [job.seed for job in renders]
    for (genome, score, image), (g, s, reference) in zip(first, sequential, strict=True):
        assert genome == g and score == s
        assert image.tobytes() == reference.tobytes()


def test_cancelling_large_sweep_drops_the_pending_work(tmp_path):
    request = [sys.executable, "-m", "starforge.cli", "--output", str(tmp_path / "sweep"),
               "--width", "640", "--height", "360", "--studio", "--batch", "128",
               "--top-k", "6", "--still", "--progress"]
    with subprocess.Popen(request, stdout=subprocess.PIPE, text=True) as worker:
        for line in worker.stdout:
            if "Scoring 1 of 128" in line:
                worker.terminate()
                break
        assert worker.wait(timeout=6) != 0
    assert "Scoring 1 of 128" in line
    assert not list(tmp_path.iterdir())


@pytest.mark.parametrize("bad", [
    {"camera_seed": True}, {"sky_seed": -1}, {"subject_seed": 2**53},
    {"sky": "missing"}, {"form": "twin"}, {"amount": True}, {"amount": -1.01},
    {"amount": float("nan")}, {"reverse": "yes"}, {"meteors": 1}, {"unexpected": 0},
])
def test_invalid_layer_settings_fail_before_creating_an_export(tmp_path, bad):
    from dataclasses import asdict
    from starforge.config import ArtDirection, SceneLayers

    doc = {"project": "starforge-pins", "recipe_version": 2, "width": 192, "height": 108,
           "frames": 48, "fps": 24, "format": "still", "art": asdict(ArtDirection(look="cinema")),
           "layers": {**asdict(SceneLayers()), **bad},
           "pins": [{"seed": 12, "subject": "ringed-planet", "preset": "event-horizon"}]}
    file = tmp_path / "bad.json"
    file.write_text(json.dumps(doc))
    out = tmp_path / "export"
    with pytest.raises(SystemExit):
        main(["--recipe", str(file), "--output", str(out)])
    assert not out.exists()


def test_classic_scope_and_layered_pin_compatibility(tmp_path):
    from dataclasses import asdict
    from starforge.config import ArtDirection, SceneLayers
    from starforge.recipes import read_recipe

    frame = {"project": "starforge-pins", "recipe_version": 2, "width": 192, "height": 108,
             "frames": 48, "fps": 24, "format": "still", "art": asdict(ArtDirection(look="cinema")),
             "layers": {"form": "jets", "sky": "nebula", "meteors": False, "amount": .4, "reverse": True},
             "pins": [{"seed": 4567, "subject": "black-hole", "preset": "neon-collapse"}]}
    file = tmp_path / "pin.json"
    file.write_text(json.dumps(frame))
    valid = read_recipe(file)
    assert valid["form"] == "jets" and valid["camera_seed"] is None
    for override in [{"recipe_version": 1}, {"layers": None}, {"art": asdict(ArtDirection())}]:
        file.write_text(json.dumps({**frame, **override}))
        with pytest.raises(ValueError):
            read_recipe(file)
    with pytest.raises(ValueError):
        RenderConfig(subject="binary-stars")
    with pytest.raises(ValueError):
        RenderConfig(layers=SceneLayers(sky="nebula"))


def test_incompatible_metal_library_cannot_silently_drop_layers(monkeypatch):
    from starforge import cinema
    from starforge.config import ArtDirection, SceneLayers

    monkeypatch.setattr(cinema, "_library", lambda: object())
    config = RenderConfig(art=ArtDirection(look="cinema"), layers=SceneLayers(form="jets"))
    with pytest.raises(RuntimeError, match="new Cinema renderer"):
        cinema.CinemaRenderer(config)

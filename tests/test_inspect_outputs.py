from __future__ import annotations

import importlib.util
import json
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]

_ASSET_FILES = (
    "starforge_poster.png",
    "starforge.gif",
    "starforge_contact_sheet.png",
    "seed_gallery.png",
    "collection_gallery.png",
    "index.html",
)


def _load_inspect():
    spec = importlib.util.spec_from_file_location(
        "inspect_outputs", ROOT / "tools" / "inspect_outputs.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _full_manifest() -> dict[str, object]:
    return {
        "project": "starforge-lab",
        "version": "5.0.0",
        "selected_seed": 1,
        "selected_preset": "neon-collapse",
        "selected_genome": {},
        "preset": "neon-collapse",
        "seed": 1,
        "width": 100,
        "height": 100,
        "frames": 4,
        "seed_candidates": [],
        "collection": [],
        "video": {},
        "assets": [],
        "supersample": 1,
    }


def _write_release(release: Path, manifest: dict[str, object]) -> None:
    # the file-existence gate runs before the manifest-key check, so the asset
    # files only need to exist (they are not opened until after the key check).
    for name in _ASSET_FILES:
        (release / name).write_bytes(b"placeholder")
    (release / "manifest.json").write_text(json.dumps(manifest))


def test_inspect_accepts_a_plain_release_without_galleries(tmp_path) -> None:
    # regression: a plain render (no --seed-gallery/--batch) writes no gallery PNGs,
    # and inspect_outputs used to fail "missing seed_gallery.png" / "collection empty".
    from starforge.cli import main

    out = tmp_path / "plain"
    assert main(["--output", str(out), "--width", "192", "--height", "256", "--frames", "3", "--seed", "260613"]) == 0

    inspect = _load_inspect()
    assert inspect.main([str(out)]) == 0
    assert not (out / "seed_gallery.png").exists()
    assert not (out / "collection_gallery.png").exists()
    # the lab page must not reference assets it doesn't have (no broken <img>)
    assert "seed_gallery.png" not in (out / "index.html").read_text()


@pytest.mark.parametrize("missing", ["width", "height", "frames", "seed"])
def test_inspect_reports_missing_manifest_key_cleanly(tmp_path, capsys, missing) -> None:
    inspect = _load_inspect()
    manifest = _full_manifest()
    del manifest[missing]
    _write_release(tmp_path, manifest)

    code = inspect.main([str(tmp_path)])

    assert code == 1
    err = capsys.readouterr().err
    assert "manifest missing keys" in err
    assert missing in err


@pytest.mark.parametrize("fault,reason", [
    ("poster", "poster differs"), ("pick", "order differs"), ("studio", "full sweep"),
])
def test_inspector_rejects_conflicting_selections(tmp_path, capsys, fault, reason):
    from starforge.cli import main

    out = tmp_path / "search"
    assert main(["--output", str(out), "--width", "192", "--height", "108", "--still",
                 "--batch", "5", "--top-k", "2", "--studio", "--cross-subject"]) == 0
    inspect = _load_inspect()
    assert inspect.main([str(out)]) == 0
    manifest = out / "manifest.json"
    data = json.loads(manifest.read_text())
    if fault == "poster":
        data["collection"].reverse()
    elif fault == "pick":
        data["studio"][1]["seed"] += 1
    else:
        data["studio"].pop()
    manifest.write_text(json.dumps(data))
    assert inspect.main([str(out)]) == 1
    assert reason in capsys.readouterr().err


def test_probe_validates_timing_and_padding(tmp_path, capsys):
    import shutil

    from starforge.cli import main

    if not (shutil.which("ffprobe") and shutil.which("ffmpeg")):
        pytest.skip("requires FFmpeg and ffprobe")
    out = tmp_path / "movie"
    assert main(["--output", str(out), "--width", "195", "--height", "107", "--frames", "11",
                 "--fps", "30", "--movie"]) == 0
    inspect = _load_inspect()
    assert inspect.main([str(out)]) == 0
    manifest = out / "manifest.json"
    data = json.loads(manifest.read_text())
    for key, wrong, error in [("preview_width", 192, "dimensions"), ("fps", 24, "timing"),
                              ("frames", 10, "timing")]:
        manifest.write_text(json.dumps({**data, key: wrong}))
        assert inspect.main([str(out)]) == 1
        assert error in capsys.readouterr().err
    manifest.write_text(json.dumps(data))
    (out / "starforge.mp4").write_bytes(b"broken")
    assert inspect.main([str(out)]) == 1
    assert "unreadable" in capsys.readouterr().err


def test_inspector_handles_damaged_json(tmp_path, capsys):
    (tmp_path / "manifest.json").write_bytes(b"{")
    assert _load_inspect().main([str(tmp_path)]) == 1
    assert "invalid Starforge export" in capsys.readouterr().err

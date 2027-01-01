"""Exercise the local builder using temporary files and no GUI or downloads."""
import subprocess
import sys
from types import SimpleNamespace

import pytest

from script import bundle


@pytest.fixture
def destination(tmp_path, monkeypatch):
    app = tmp_path / "Build with spaces" / "StarforgeLab.app"
    monkeypatch.setattr(bundle, "APP", app)
    monkeypatch.setattr(bundle.subprocess, "run", lambda *args, **kwargs: SimpleNamespace(returncode=1))
    return app


def stamp(app, text):
    file = app / bundle.MARKER
    file.parent.mkdir(parents=True)
    file.write_text(bundle.STAMP)
    (app / "payload").write_text(text)


def test_bundle_refuses_unrecognized_and_linked_destinations(destination, tmp_path):
    destination.mkdir(parents=True)
    keep = destination / "keep"
    keep.write_text("existing")
    with pytest.raises(SystemExit, match="unrecognized"):
        bundle.main("release", "--build-only")
    assert keep.read_text() == "existing"
    moved = tmp_path / "moved"
    destination.rename(moved)
    stamp(moved, "original")
    destination.symlink_to(moved, target_is_directory=True)
    with pytest.raises(SystemExit, match="unrecognized"):
        bundle.main("release", "--build-only")
    assert (destination / "keep").read_text() == "existing"


def test_app_opened_during_staging_is_left_alone(destination, monkeypatch):
    stamp(destination, "original")

    def stage(app, *_):
        stamp(app, "new")
        monkeypatch.setattr(bundle.subprocess, "run", lambda *args, **kwargs: SimpleNamespace(returncode=0))

    monkeypatch.setattr(bundle, "stage", stage)
    with pytest.raises(SystemExit, match="Quit this checkout"):
        bundle.main("release", "--build-only")
    assert (destination / "payload").read_text() == "original"


def test_failed_verification_restores_previous_build(destination, monkeypatch):
    stamp(destination, "previous")
    monkeypatch.setattr(bundle, "stage", lambda app, *_: stamp(app, "different"))

    def fail(_):
        assert (destination / "payload").read_text() == "different"
        raise SystemExit("could not start")

    monkeypatch.setattr(bundle, "verify", fail)
    with pytest.raises(SystemExit, match="could not start"):
        bundle.main("release", "--verify")
    assert (destination / "payload").read_text() == "previous"
    assert list(destination.parent.iterdir()) == [destination]


def test_bundle_and_wheel_share_the_release_version():
    import tomllib
    from starforge import __version__

    metadata = tomllib.loads((bundle.ROOT / "pyproject.toml").read_text())
    assert bundle.version() == metadata["project"]["version"] == __version__


def test_launch_requires_presentation_or_explicit_gpu_completion_while_offscreen():
    prefix = "First drawable callback at 91463.999931 · 0.59 ms after submit · presented "
    assert bundle.verified_frame(prefix + "91463.999700")
    for invalid in ("0.000000", "-1.000000", "nan", "missing", ""):
        assert not bundle.verified_frame(prefix + invalid)
    assert not bundle.verified_frame("unexpected · presented 12.0")
    assert not bundle.verified_frame("GPU frame failed")
    assert not bundle.verified_frame("GPU frame complete")
    assert bundle.verified_frame("GPU frame complete (display asleep)")
    assert bundle.verified_frame("GPU frame complete (window occluded)")
    assert not bundle.verified_frame("GPU frame complete (window hidden)")


def test_launcher_uses_the_app_deployment_target(tmp_path, monkeypatch):
    calls = []
    monkeypatch.setattr(bundle.subprocess, "run", lambda args, check: calls.append(args))
    bundle.build_launcher(tmp_path)
    assert len(calls) == 1
    assert f"-mmacosx-version-min={bundle.MIN_SYSTEM}" in calls[0]
    assert calls[0][-1] == tmp_path / "bin/python3"


@pytest.mark.skipif(sys.platform != "darwin", reason="macOS app bundle and code signing")
def test_staging_seals_the_local_app_and_its_resources(tmp_path, monkeypatch):
    binary = tmp_path / "bin"
    binary.mkdir()
    # Use a fresh Mach-O so this also runs before the first Swift build in CI.
    subprocess.run(["xcrun", "clang", "-x", "c", "-", "-o", binary / "StarforgeLab"],
                   input=b"int main(void) { return 0; }", check=True)
    for name in ("StarforgeMovie", "libStarforgeMetal.dylib"):
        (binary / name).write_bytes(b"fixture")
    monkeypatch.setattr(bundle, "PAYLOAD", tmp_path / "no-runtime")
    app = tmp_path / "Local build.app"
    bundle.stage(app, binary, tmp_path)
    verify = ["/usr/bin/codesign", "--verify", "--deep", "--strict", app]
    subprocess.run(verify, check=True)
    (app / bundle.MARKER).write_text("changed after signing")
    assert subprocess.run(verify, capture_output=True).returncode != 0

"""Exercise the local builder using temporary files and no GUI or downloads."""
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


def test_launcher_uses_the_app_deployment_target(tmp_path, monkeypatch):
    calls = []
    monkeypatch.setattr(bundle.subprocess, "run", lambda args, check: calls.append(args))
    bundle.build_launcher(tmp_path)
    assert len(calls) == 1
    assert f"-mmacosx-version-min={bundle.MIN_SYSTEM}" in calls[0]
    assert calls[0][-1] == tmp_path / "bin/python3"

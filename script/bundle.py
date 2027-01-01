"""Stage a local build using existing resources. No downloads or installation."""
import os
import plistlib
import re
import selectors
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAYLOAD = ROOT / "StarforgeLab/Resources"
APP = ROOT / "dist/StarforgeLab.app"
BINARY = "Contents/MacOS/StarforgeLab"
MARKER = "Contents/Resources/StarforgeBuild"
STAMP = "Local Starforge build"
MIN_SYSTEM = "14.0"


def version():
    text = (ROOT / "starforge/__init__.py").read_text()
    match = re.search(r'^__version__ = "([0-9]+\.[0-9]+\.[0-9]+)"$', text, re.MULTILINE)
    if not match:
        raise ValueError("Missing Starforge release version")
    return match[1]


def build_launcher(resources):
    # A cached launcher can inherit a newer minimum OS from the build host.
    # Compile the tiny helper for the same deployment target as the Swift app.
    frameworks = resources / "Python.xcframework/macos-arm64_x86_64"
    subprocess.run([
        "xcrun", "clang", f"-mmacosx-version-min={MIN_SYSTEM}", "-F", frameworks,
        "-framework", "Python", "-Wl,-rpath,@executable_path/../Python.xcframework/macos-arm64_x86_64",
        ROOT / "StarforgeLab/Support/python_launcher.c", "-o", resources / "bin/python3",
    ], check=True)


def seal_local_build(app):
    # SwiftPM's linker signature covers the executable alone. Bind the final
    # Info.plist and resources before moving the last good build out of the way.
    subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none", app], check=True)
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", app], check=True)


def stage(app, binary, temp):
    resources = app / "Contents/Resources"
    (resources / "bin").mkdir(parents=True)
    (app / BINARY).parent.mkdir()
    shutil.copy2(binary / "StarforgeLab", app / BINARY)
    shutil.copy2(binary / "StarforgeMovie", resources / "bin")
    shutil.copy2(binary / "libStarforgeMetal.dylib", resources / "bin")
    # Reuse the runtime only. Always stage the current engine and shader together.
    shutil.copytree(ROOT / "starforge", resources / "engine/starforge",
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
    if all((PAYLOAD / x).exists() for x in ["bin/python3", "pysite", "Python.xcframework"]):
        for folder in ("pysite", "Python.xcframework"):
            shutil.copytree(PAYLOAD / folder, resources / folder, symlinks=True)
        build_launcher(resources)
        if (PAYLOAD / "BUILDINFO").is_file():
            # Vendor provenance only. An old checkout hash is not the engine version.
            info = (PAYLOAD / "BUILDINFO").read_text().splitlines()
            metadata = [line for line in info if line.startswith(
                ("python_apple_support=", "wheel_platform=", "numpy=", "pillow="))]
            (resources / "BUILDINFO").write_text("\n".join([*metadata, f"starforge={version()}", ""]))
    else:
        print("Development build. Exports need this checkout and its Python dependencies.", file=sys.stderr)

    iconset = temp / "Starforge.iconset"
    subprocess.run(["xcrun", "swift", ROOT / "script/draw_icon.swift", iconset], check=True)
    subprocess.run(["iconutil", "-c", "icns", "-o", resources / "Starforge.icns", iconset], check=True)
    (app / MARKER).write_text(STAMP)
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": "StarforgeLab", "CFBundleIdentifier": "app.starforge.lab",
        "CFBundleName": "Starforge", "CFBundleDisplayName": "Starforge",
        "CFBundleIconFile": "Starforge.icns", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": version(), "CFBundleVersion": "720",
        "NSHighResolutionCapable": True, "LSMinimumSystemVersion": MIN_SYSTEM,
        "NSPrincipalClass": "NSApplication",
    }))
    seal_local_build(app)


def check_destination():
    marker = APP / MARKER
    if APP.is_symlink() or (APP.exists() and
            (not marker.is_file() or marker.is_symlink() or marker.read_text() != STAMP)):
        raise SystemExit(f"Refusing to replace unrecognized app at {APP}")
    process = subprocess.run(["pgrep", "-f", "^" + re.escape(str(APP / BINARY)).replace(r"\ ", " ") + "( |$)"],
                             stdout=subprocess.DEVNULL)
    if process.returncode == 0:
        raise SystemExit("Quit this checkout's Starforge window before rebuilding.")
    if process.returncode != 1:
        raise SystemExit("Could not check whether the Starforge build is in use.")


def verified_frame(message):
    if message in ("GPU frame complete (display asleep)", "GPU frame complete (window occluded)"):
        return True
    stamp = re.search(r" · presented ([0-9]+\.[0-9]+)$", message)
    return message.startswith("First drawable callback at ") and stamp is not None and float(stamp[1]) > 0


def verify(temp):
    env = dict(os.environ, STARFORGE_DATA_HOME=str(temp / "data"), STARFORGE_ENGINE_ROOT=str(ROOT),
               STARFORGE_FRAME_METRICS="1")
    # A running process can still be showing a failed shader or an empty window.
    with subprocess.Popen([APP / BINARY, "-ApplePersistenceIgnoreState", "YES"],
                          env=env, stdout=subprocess.PIPE) as child:
        try:
            with selectors.DefaultSelector() as ready:
                ready.register(child.stdout, selectors.EVENT_READ)
                if not ready.select(timeout=15):
                    raise SystemExit("Starforge did not finish a drawable within 15 seconds.")
                message = child.stdout.readline().decode(errors="replace").strip()
                if not verified_frame(message):
                    raise SystemExit(f"Starforge did not draw its opening canvas ({message or child.poll()})")
                print(message)
        finally:
            if child.poll() is None:
                child.terminate()


def main(mode, action):
    if mode not in ("release", "debug"):
        raise SystemExit("Choose debug or release.")
    check_destination()
    APP.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=APP.parent, prefix=".starforge-build-") as directory:
        temp = Path(directory)
        staged = temp / APP.name
        stage(staged, ROOT / ".build" / mode, temp)
        check_destination()
        previous = temp / "previous.app"
        if APP.exists():
            APP.rename(previous)
        try:
            staged.rename(APP)
            if action == "--verify":
                verify(temp)
        except BaseException:
            if not staged.exists():
                APP.rename(staged)
            if previous.exists():
                previous.rename(APP)
            raise
        print(APP, flush=True)
        if not action:
            subprocess.run(["/usr/bin/open", "-n", APP], check=True)


if __name__ == "__main__":
    main(*sys.argv[1:])

from __future__ import annotations

import json
import math
import shutil
import subprocess
import sys
from fractions import Fraction
from pathlib import Path

import numpy as np
from PIL import Image, ImageSequence


def check_selection(manifest: dict) -> None:
    """Versioned exports use one order. Earlier releases used separate rankings."""
    if manifest.get("recipe_version") is None:
        return
    if manifest["recipe_version"] not in (1, 2):
        raise ValueError("unknown recipe version")
    if manifest["recipe_version"] == 2:
        layers = manifest.get("layers")
        if not isinstance(layers, dict) or not {"form", "amount", "sky", "meteors", "reverse"} <= layers.keys():
            raise ValueError("missing Cinema layers")
    collection = manifest["collection"]
    studio = manifest["studio"]
    batch = manifest["batch"]
    if not (0 <= batch <= 512 and len(collection) == manifest["top_k"] <= batch) or bool(batch) != bool(collection):
        raise ValueError("collection length differs from batch or top-k")
    if bool(batch) != ("collection_gallery.png" in manifest["assets"]):
        raise ValueError("collection gallery does not match batch")
    if bool(studio) != ("studio.html" in manifest["assets"]) or (studio and len(studio) != batch):
        raise ValueError("Studio must contain the full sweep")

    def key(row):
        return row["subject"], row["preset"], row["seed"]

    if collection and key(collection[0]["genome"]) != key(manifest["selected_genome"]):
        raise ValueError("selected poster differs from first pick")
    for i, entry in enumerate(collection):
        genome = entry["genome"]
        if entry["preset"] != genome["preset"] or entry["seed"] != genome["seed"]:
            raise ValueError(f"pick {i + 1} does not match its genome")
        if studio and key(studio[i]) != key(genome):
            raise ValueError(f"Studio order differs from collection at pick {i + 1}")


def check_movie(path: Path, manifest: dict) -> dict:
    if not shutil.which("ffprobe"):
        return {"probe": "ffprobe unavailable"}
    command = ["ffprobe", "-v", "error", "-protocol_whitelist", "file", "-select_streams", "v:0",
               "-count_packets", "-show_entries",
               "stream=width,height,avg_frame_rate,nb_read_packets,codec_name:format=duration",
               "-of", "json", str(path.resolve())]
    result = subprocess.run(command, capture_output=True, text=True, timeout=60)
    if result.returncode:
        raise ValueError(f"{path.name} is unreadable. {result.stderr.strip()[-240:]}")
    info = json.loads(result.stdout)
    stream = info["streams"][0]
    expected = tuple(n + n % 2 for n in (manifest["preview_width"], manifest["preview_height"]))
    if (stream["width"], stream["height"]) != expected:
        raise ValueError(f"{path.name} does not match padded preview dimensions")
    count, duration = int(stream["nb_read_packets"]), float(info["format"]["duration"])
    fps = manifest["fps"]
    if (count != manifest["frames"] or Fraction(stream["avg_frame_rate"]) != fps
            or not math.isclose(duration, count / fps, abs_tol=0.002)):
        raise ValueError(f"{path.name} timing differs from manifest")
    return {"codec": stream["codec_name"], "frames": count, "seconds": duration}


def main(argv: list[str] | None = None) -> int:
    try:
        return inspect(argv)
    except (ValueError, OSError, TypeError, KeyError, IndexError, AttributeError,
            ZeroDivisionError, subprocess.SubprocessError) as error:
        print(f"invalid Starforge export. {error}", file=sys.stderr)
        return 1


def inspect(argv: list[str] | None) -> int:
    args = argv if argv is not None else sys.argv[1:]
    if len(args) != 1:
        print("usage: python3 tools/inspect_outputs.py <release-dir>", file=sys.stderr)
        return 2

    release = Path(args[0])
    manifest_path = release / "manifest.json"
    if not manifest_path.is_file() or manifest_path.is_symlink():
        print(f"missing {manifest_path}", file=sys.stderr)
        return 1

    manifest = json.loads(manifest_path.read_text())
    if manifest.get("project") != "starforge-lab":
        print(f"unexpected project: {manifest.get('project')}", file=sys.stderr)
        return 1

    required_manifest = {
        "selected_seed",
        "selected_preset",
        "selected_genome",
        "preset",
        "seed",
        "width",
        "height",
        "frames",
        "seed_candidates",
        "collection",
        "video",
        "assets",
        "supersample",
    }
    missing = sorted(required_manifest - set(manifest))
    if missing:
        print(f"manifest missing keys: {missing}", file=sys.stderr)
        return 1

    assets = set(manifest["assets"])
    check_selection(manifest)

    # the unconditional assets must always be declared...
    mandatory = ["starforge_poster.png", "index.html"]
    if manifest.get("format") not in ("still", "movie"):
        mandatory += ["starforge.gif", "starforge_contact_sheet.png"]
    if manifest.get("format") == "movie":
        mandatory.append("starforge.mp4")
    for asset in mandatory:
        if asset not in assets:
            print(f"manifest missing asset: {asset}", file=sys.stderr)
            return 1
    # ...and every declared asset (conditional ones included) must exist on disk.
    for asset in manifest["assets"]:
        if Path(asset).name != asset or not (release / asset).is_file() or (release / asset).is_symlink():
            print(f"missing declared asset: {release / asset}", file=sys.stderr)
            return 1

    cinema = manifest.get("art", {}).get("look") == "cinema"
    layout = (("rotation", "scale", "field_seed") if cinema else
              ("disk_tilt", "jet_angle", "horizon_radius", "lensing_strength"))
    for key in ("seed", "subject", "preset"):
        if manifest.get("selected_" + key) != manifest["selected_genome"].get(key):
            print(f"selected {key} does not match genome", file=sys.stderr)
            return 1
    for key in ("center_x", "center_y", *layout):
        if key not in manifest["selected_genome"]:
            print(f"selected genome missing key: {key}", file=sys.stderr)
            return 1

    # a ranked collection only exists with --batch; validate it only when present.
    has_collection = "collection_gallery.png" in assets
    if has_collection:
        if not manifest["collection"]:
            print("collection gallery present but manifest collection is empty", file=sys.stderr)
            return 1
        for entry in manifest["collection"]:
            if "score" not in entry or "reasons" not in entry["score"] or not entry["score"]["reasons"]:
                print("collection entry missing score reasons", file=sys.stderr)
                return 1

    poster = Image.open(release / "starforge_poster.png")
    if poster.size != (manifest["width"], manifest["height"]):
        print(f"poster size mismatch: {poster.size}", file=sys.stderr)
        return 1

    arr = np.asarray(poster.convert("RGB"), dtype=np.float32)
    if float(arr.std()) < 8.0:
        print("poster appears blank or too low-contrast", file=sys.stderr)
        return 1

    frame_count = 0
    contact_size = None
    if "starforge.gif" in assets:
        with Image.open(release / "starforge.gif") as gif:
            if "fps" in manifest and gif.size != (manifest["preview_width"], manifest["preview_height"]):
                raise ValueError("gif dimensions differ from manifest")
            duration = 0
            for frame in ImageSequence.Iterator(gif):
                frame_count += 1
                duration += frame.info.get("duration", 0)
        if frame_count != manifest["frames"]:
            print("gif frame count differs from manifest", file=sys.stderr)
            return 1
        if "fps" in manifest and abs(duration - 1000 * frame_count / manifest["fps"]) > 5.01:
            print("gif duration differs from manifest", file=sys.stderr)
            return 1

    if "starforge_contact_sheet.png" in assets:
        contact = Image.open(release / "starforge_contact_sheet.png")
        contact_size = list(contact.size)
        if contact.width < 400 or contact.height < 140:
            print(f"contact sheet too small: {contact.size}", file=sys.stderr)
            return 1

    gallery_size = None
    if "seed_gallery.png" in assets:
        gallery = Image.open(release / "seed_gallery.png")
        if gallery.width < 88 or gallery.height < 124:
            print(f"seed gallery too small: {gallery.size}", file=sys.stderr)
            return 1
        gallery_size = list(gallery.size)

    collection_size = None
    if has_collection:
        collection = Image.open(release / "collection_gallery.png")
        if collection.width < 88 or collection.height < 140:
            print(f"collection gallery too small: {collection.size}", file=sys.stderr)
            return 1
        collection_size = list(collection.size)

    html = (release / "index.html").read_text()
    html_refs = assets - {"index.html", "manifest.json"}
    if manifest.get("recipe_version") is None:
        # Earlier proof pages exposed only one of the encoded movies.
        html_refs -= {"starforge.mp4", "starforge.webm", "studio.html"}
    for reference in html_refs:
        if reference not in html:
            print(f"index.html missing reference: {reference}", file=sys.stderr)
            return 1

    video = manifest["video"]
    probed = {}
    for kind, filename in (("mp4", "starforge.mp4"), ("webm", "starforge.webm")):
        if manifest.get("recipe_version") and (filename in assets) != (video.get(kind) == "written"):
            raise ValueError(f"{filename} status differs from asset list")
        if video.get(kind) == "written":
            path = release / filename
            if filename not in assets or not path.is_file() or path.stat().st_size == 0:
                print(f"{filename} marked written but missing or empty", file=sys.stderr)
                return 1
            if "fps" in manifest:
                probed[kind] = check_movie(path, manifest)

    summary = {
        "poster": list(poster.size),
        "poster_std": round(float(arr.std()), 2),
        "gif_frames": frame_count,
        "contact_sheet": contact_size,
        "preset": manifest["preset"],
        "seed": manifest["seed"],
        "selected_seed": manifest["selected_seed"],
        "selected_preset": manifest["selected_preset"],
        "top_collection": len(manifest["collection"]),
        "video": video,
    }
    if gallery_size is not None:
        summary["seed_gallery"] = gallery_size
    if collection_size is not None:
        summary["collection_gallery"] = collection_size
    if probed:
        summary["media"] = probed
    print(json.dumps(summary, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

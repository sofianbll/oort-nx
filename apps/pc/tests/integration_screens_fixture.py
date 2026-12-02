#!/usr/bin/env python3
"""Fresh, silent Integrations data and a Steam inventory with three games and one download."""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
import json
import os
from pathlib import Path


def fixture(root, palette):
    root.mkdir(parents=True, exist_ok=False)
    version = (Path(__file__).resolve().parents[3] / "VERSION").read_text().strip()
    (root / "choices.json").write_text(json.dumps({"guideDone": True, "newsFor": version, "steam": True, "online": False}))
    (root / "settings.json").write_text(json.dumps({"colorThemeID": palette, "interfaceSounds": False,
                                                    "soundVolume": 0, "reduceMotion": True, "animatedBackground": False}))
    for i in range(2):
        folder = root / "online" / f"00000000-0000-4000-8000-{i:012d}"
        folder.mkdir(parents=True)
        (folder / "info.json").write_text('{"found":true,"query":"Fiction","language":"fr","fetchedAt":"2027-01-01T00:00:00Z"}')


def inventory(root):
    apps = root / "steamapps"
    for i, (name, flags) in enumerate([("Glass Orchard", 4), ("Quiet Harbour", 4), ("Gilded Grove", 4), ("Slow Tide", 1026)]):
        (apps / "common" / name).mkdir(parents=True, exist_ok=True)
        (apps / f"appmanifest_99000000{i}.acf").write_text(
            f'"AppState" {{ "appid" "99000000{i}" "name" "{name}" "StateFlags" "{flags}" "installdir" "{name}" }}')


def stamp(folder, probes, prefix):
    for probe, names in probes.items():
        for name in names:
            image = folder / f"{prefix}{name}.png"
            moment = datetime.fromtimestamp(image.stat().st_mtime, timezone.utc)
            data = {"commit": os.environ["GITHUB_SHA"], "probe": probe,
                    "captured_at": moment.isoformat(), "sha256": sha256(image.read_bytes()).hexdigest()}
            image.with_suffix(".png.json").write_text(json.dumps(data))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--palette", default="oort")
    parser.add_argument("--steam", type=Path)
    parser.add_argument("--stamp", help="Name of the native renderer")
    parser.add_argument("--engine", action="store_true", help="Stamp the synthetic engine route")
    parser.add_argument("--prefix", default="")
    args = parser.parse_args()
    if args.stamp:
        names = [f"engine-{route}-{stage}" for route in ("firstBuild", "withGame")
                 for stage in ("absent", "detected", "missing", "checking", "ready")] if args.engine else (
                     "settings", "list", "steam", "steam-off", "steam-missing",
                     "programs", "online-off", "online-on", "question", "activity")
        stamp(args.root, {args.stamp: names}, args.prefix)
    else:
        fixture(args.root, args.palette)
        if args.steam:
            inventory(args.steam)

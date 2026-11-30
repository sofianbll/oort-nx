#!/usr/bin/env python3
"""Compare the historical PC probe: 11 Steam and 10 no-Steam screenshots per side."""
import hashlib
import json
import re
import sys
from pathlib import Path

COMMON = {
    "guide-games", "guide-games-flip", "guide-games-flip-back", "guide-games-again",
    "add-off", "activity", "settings", "settings-steam-switched",
    "settings-online-on", "settings-clear-question",
}
UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}", re.I)


def read_run(root, variant):
    expected = COMMON | ({"add-on"} if variant == "steam" else set())
    log = (root / f"{variant}.log").read_text(encoding="utf-8").splitlines()
    if "END 0 failures" not in log or sum(line.startswith("SHOTS ") for line in log) != 1:
        raise ValueError(f"{root}/{variant}: missing successful completion")
    records = []
    for line in log:
        if line.startswith(("SNAPSHOT ", "FACT ")):
            kind, name, payload = line.split(" ", 2)
            records.append((kind, name, json.loads(UUID.sub("<id>", payload))))
    snapshots = {name for kind, name, _ in records if kind == "SNAPSHOT"}
    facts = {name for kind, name, _ in records if kind == "FACT"}
    expected_facts = {"before-continue", "after-continue", "after-continue-off",
                      "settings-switched", "clear-cancelled", "programs-opens", "escape"}
    if variant == "steam":
        expected_facts |= {"after-add", "activity-opens"}
    if snapshots != expected or facts != expected_facts or len(records) != len(expected) + len(expected_facts):
        raise ValueError(f"{root}/{variant}: missing, duplicate or unexpected records")
    shots = json.loads(next(line[6:] for line in log if line.startswith("SHOTS ")))
    if set(shots) != expected or len(shots) != len(expected):
        raise ValueError(f"{root}/{variant}: missing, duplicate or unexpected shots")
    files = {p.stem: p for p in (root / variant).glob("*.png")}
    if set(files) != expected:
        raise ValueError(f"{root}/{variant}: PNG missing or unexpected: {set(files) ^ expected}")
    images = {}
    for name, path in files.items():
        data = path.read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n") or len(data) < 33:
            raise ValueError(f"{path}: invalid PNG")
        images[name] = hashlib.sha256(data).hexdigest()
    return records, images


def main():
    if len(sys.argv) != 3:
        raise SystemExit("usage: compare.py <reference> <candidate>")
    before, after = map(Path, sys.argv[1:])
    failed = False
    for variant in ("steam", "sans-steam"):
        a, ai = read_run(before, variant)
        b, bi = read_run(after, variant)
        if a != b:
            failed = True
            print(f"{variant}: DOM/facts differ")
            for old, new in zip(a, b):
                if old != new:
                    print("  reference:", old)
                    print("  candidate:", new)
        changed = sorted(name for name in ai if ai[name] != bi[name])
        if changed:
            failed = True
        print(f"{variant}: {len(a)} records; {len(ai)} PNG; different PNG: {changed}")
    if failed:
        raise SystemExit(1)
    print("PASS: DOM/facts and exactly 21/21 PNG match")


if __name__ == "__main__":
    main()

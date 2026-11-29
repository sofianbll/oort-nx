#!/usr/bin/env python3
"""Decide which CI areas a change touches.

Reads changed paths on stdin, one per line, and prints `name=true|false` lines
for GITHUB_OUTPUT. An area is switched off when its folder is absent from the
checkout (for example `desktop/` on main before the alpha branch is merged).

Usage:
  git diff --name-only --no-renames -z BASE HEAD | python3 scripts/ci_changed_areas.py --root . --null
  python3 scripts/ci_changed_areas.py --root . --all
"""

import argparse
from pathlib import Path
import sys

# Prefixes end with "/"; "folder/*" is only the files directly in folder; other entries are exact file names.
SWIFT = ("core/", "scripts/", "Package.swift", "Package.resolved", "VERSION")
DESKTOP = ("desktop/", "apps/pc/", "core/", "scripts/", "Package.swift", "Package.resolved", "VERSION",
           "design/*", "design/Selene/palettes.json")
AREAS = {
    "mac": SWIFT + ("engines/", "apps/mac/", "apps/pc/companion/", "design/Brands/", "design/Selene/",
                    "design/SoundPacks/", "design/ThirdPartyLicenses/", "design/Icons/"),
    "linux": SWIFT + ("apps/pc/cli/", "apps/pc/companion/"),
    "linux_desktop": DESKTOP,
    "windows": DESKTOP,
    "mobile": ("mobile/", "core/OortCore/", "Package.swift"),
    "android": ("android/", "scripts/tests/AndroidChecks/", "scripts/generate_oort_android_tokens.py",
                # The tokens and the app mark Android is drawn from.
                "design/*", "design/Icons/AppIcon.icon/"),
}
# An area needs its folder in the checkout; without it the area stays off.
FOLDERS = {
    "linux_desktop": ("desktop", "apps/pc"), "windows": ("desktop", "apps/pc"),
    "mobile": ("mobile",), "android": ("android",),
}
# A change to the workflows themselves exercises every area.
EVERYTHING = (".github/",)
WINDOWS_ONLY = tuple(f"{root}/{path}" for root in ("desktop", "apps/pc") for path in (
    "src-tauri/windows/", "src-tauri/src/session_windows.rs", "scripts/runtime_windows.py", "tests/windows/",
))
LINUX_ONLY = tuple(f"{root}/{path}" for root in ("desktop", "apps/pc") for path in (
    "scripts/licenses_linux.py", "tests/linux/",
))


def matches(path, rules):
    def one(rule):
        if rule.endswith("/*"):
            return path.startswith(rule[:-1]) and "/" not in path[len(rule) - 1:]
        return path.startswith(rule) if rule.endswith("/") else path == rule
    return any(one(rule) for rule in rules)


def decide(paths, root, everything=False):
    paths = [path for path in paths if path]
    result = {}
    for area, rules in AREAS.items():
        exclude = WINDOWS_ONLY if area == "linux_desktop" else LINUX_ONLY if area == "windows" else ()
        on = everything or any(matches(path, rules + EVERYTHING) and not matches(path, exclude) for path in paths)
        if area in FOLDERS and not any((Path(root) / folder).is_dir() for folder in FOLDERS[area]):
            on = False
        result[area] = on
    return result


def main(argv=None, stdin=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", default=".", help="checkout to look for area folders")
    parser.add_argument("--all", action="store_true", help="turn every area on (pushes without a base, manual runs)")
    parser.add_argument("--null", action="store_true", help="read NUL-separated paths from git diff -z")
    args = parser.parse_args(argv)
    data = (stdin if stdin is not None else sys.stdin).read()
    paths = data.split("\0") if args.null else data.splitlines()
    for area, on in decide(paths, args.root, args.all).items():
        print(f"{area}={'true' if on else 'false'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

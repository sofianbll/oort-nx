#!/usr/bin/env python3
"""Decide which CI areas a change touches.

Reads changed paths on stdin, one per line, and prints `name=true|false` lines
for GITHUB_OUTPUT. An area is switched off when its folder is absent from the
checkout (for example `mobile/` before the iPhone app is merged).

Usage:
  git diff --no-renames --name-only -z BASE HEAD | python3 scripts/ci_changed_areas.py --null
  python3 scripts/ci_changed_areas.py --root . --all
"""

import argparse
from pathlib import Path
import sys

# Prefixes end with "/"; "folder/*" is only the files directly in folder; other entries are exact file names.
SWIFT = ("core/", "apps/pc/companion/", "apps/pc/cli/", "apps/pc/tests/companion/",
         "scripts/", "Package.swift", "Package.resolved", "VERSION", "architecture/names.json")
PC = ("apps/pc/", "screens/web/", "core/", "Package.swift", "Package.resolved", "VERSION", "architecture/names.json",
      "design/*", "design/Selene/palettes.json", "design/Selene/Fonts/", "design/Brands/Credits/", "scripts/generate",
      "scripts/generate_pc.py", "scripts/generate_oort_tokens.py", "scripts/generate_credits.py",
      "scripts/ci/install_swift.ps1", "scripts/ci/appimage_tools.py")
WINDOWS_ONLY = ("apps/pc/src-tauri/windows/", "apps/pc/src-tauri/src/session_windows.rs",
                "apps/pc/scripts/runtime_windows.py", "apps/pc/tests/windows/", "scripts/ci/install_swift.ps1")
LINUX_ONLY = ("apps/pc/scripts/licenses_linux.py", "apps/pc/tests/linux/", "scripts/ci/appimage_tools.py")
AREAS = {
    "mac": SWIFT + ("engines/", "apps/mac/", "design/Brands/", "design/Selene/",
                    "design/SoundPacks/", "design/ThirdPartyLicenses/", "design/Icons/"),
    "linux": SWIFT,
    "linux_desktop": PC,
    "windows": PC,
    "mobile": ("mobile/", "core/OortCore/", "Package.swift",
               # What mobile/App/project.yml puts in the app.
               "design/Icons/AppIcon.icon/", "design/Selene/NOTICE.txt", "LICENSE", "NOTICE"),
    "android": ("android/", "scripts/tests/AndroidChecks/", "scripts/generate_oort_android_tokens.py",
                # The tokens and the app mark Android is drawn from.
                "design/*", "design/Icons/AppIcon.icon/"),
}
# Both mobile ports use the same test fixtures.
for mobile_area in ("mobile", "android"):
    AREAS[mobile_area] += ("scripts/tests/PhoneLibrary/",)

# An area needs its folder in the checkout; without it the area stays off.
FOLDER = {"linux_desktop": "apps/pc", "windows": "apps/pc", "mobile": "mobile", "android": "android"}
EXCLUDE = {"mac": WINDOWS_ONLY, "linux": WINDOWS_ONLY, "linux_desktop": WINDOWS_ONLY, "windows": LINUX_ONLY}
# A change to the workflows themselves exercises every area.
EVERYTHING = (".github/",)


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
        on = everything or any(matches(path, rules + EVERYTHING) and not matches(path, EXCLUDE.get(area, ()))
                               for path in paths)
        if area in FOLDER and not (Path(root) / FOLDER[area]).is_dir():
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

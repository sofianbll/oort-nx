#!/usr/bin/env python3
"""Read release inputs, verify a Mac bundle, and enforce R9 and R12."""
import argparse
from datetime import date
import json
import os
import plistlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ENGINE_PIN = "engines/nxnative/release-pin.json"
TOOLCHAIN = "engines/nxnative/NxnativeAdapter/Setup/ToolchainRequirements.swift"
# The one place the app's minimum macOS is written: build_app.sh puts it in Info.plist, and the release notes
# carry it so an older Mac reads it before downloading.
BUILD_SCRIPT = "scripts/build_app.sh"
NUMBER = r"(?:0|[1-9][0-9]*)"
STABLE = rf"{NUMBER}\.{NUMBER}\.{NUMBER}"
VERSION = rf"{STABLE}(?:-(?:alpha|beta|rc)\.[1-9][0-9]*)?"
WRITE_RELEASE = re.compile(
    r"\bgh\s+release\b|/releases(?:/|\b)|\b(?:softprops/action-gh-release|"
    r"actions/(?:create-release|upload-release-asset)|ncipollo/release-action)\b"
)


def read_version(root):
    version = (root / "VERSION").read_text().removesuffix("\n")
    if not re.fullmatch(VERSION, version):
        raise ValueError("VERSION must contain one Oort SemVer, such as 0.6.0")
    return version


def swift_value(root, path, pattern, name):
    matches = re.findall(pattern, (root / path).read_text())
    if len(matches) != 1:
        raise ValueError(f"{path}: expected exactly one valid {name}")
    return matches[0]


def notes_line(root):
    xcode = swift_value(root, TOOLCHAIN, r'minimumXcode: "([0-9.]+)"', "minimumXcode")
    macos = swift_value(root, BUILD_SCRIPT, r'(?m)^MIN_MACOS="([0-9]+(?:\.[0-9]+){0,2})"(?:\s|$)', "MIN_MACOS")
    return f"<!-- nxlibrary-requires xcode={xcode} engine={engine_commit(root)} macos={macos} -->"


def engine_commit(root):
    return engine_pin(root)["commit"]


def engine_repository(root):
    return engine_pin(root)["repository"]


def engine_pin(root):
    pin = json.loads((root / ENGINE_PIN).read_text())
    if not isinstance(pin, dict) or not all(
        isinstance(pin.get(key), str) and re.fullmatch(pattern, pin[key])
        for key, pattern in (("commit", r"[0-9a-f]{40}"),
                             ("repository", r"https://github\.com/[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*"))
    ):
        raise ValueError(f"{ENGINE_PIN}: expected a full SHA in a GitHub HTTPS repository")
    return pin


def check_changelog(root, version):
    text = (root / "CHANGELOG.md").read_text()
    literal = re.escape(version)
    heading = rf"(?m)^## (?:{literal}|\[{literal}\]) +[—–-] +([0-9]{{4}}-[0-9]{{2}}-[0-9]{{2}})[ \t]*$"
    matches = list(re.finditer(heading, text))
    if len(matches) != 1:
        raise ValueError(f"CHANGELOG.md needs one dated section for {version}")
    try:
        date.fromisoformat(matches[0][1])
    except ValueError:
        raise ValueError(f"CHANGELOG.md: invalid date for {version}") from None
    body = re.split(r"(?m)^## ", text[matches[0].end():], maxsplit=1)[0]
    body = re.sub(r"<!--.*?-->", "", body, flags=re.S)
    if not any(line.strip() and not line.lstrip().startswith("#") for line in body.splitlines()):
        raise ValueError(f"CHANGELOG.md: the dated section for {version} has no notes")


def check_version(root, ref):
    version, commit = read_version(root), engine_commit(root)
    if ref.startswith("refs/tags/v"):
        if ref != f"refs/tags/v{version}":
            raise ValueError(f"{ref}: expected v{version} matching VERSION")
        check_changelog(root, version)
    result = subprocess.run(
        ["git", "grep", "--untracked", "-inIE", rf"(^|[^0-9a-f]){commit[:7]}[0-9a-f]{{0,33}}([^0-9a-f]|$)",
         "--", ".", f":(exclude){ENGINE_PIN}", ":(exclude)docs/history/**"],
        cwd=root, text=True, capture_output=True,
    )
    if result.returncode == 0:
        raise ValueError(f"read the release engine pin from {ENGINE_PIN}; stale copies:\n{result.stdout.rstrip()}")
    if result.returncode != 1:
        raise ValueError(f"could not check copies of the engine pin: {result.stderr.strip()}")


def check_release(root):
    local = root / "scripts/release"
    text = local.read_text()
    if WRITE_RELEASE.search(text) or re.search(r"\bgit\s+(?:push|tag)\b", text):
        raise ValueError("scripts/release must not publish or write tags")
    for workflow in sorted((root / ".github").rglob("*.y*ml")):
        if workflow.relative_to(root).as_posix() == ".github/workflows/release.yml":
            continue
        # Actions artifacts are not release assets. A read-only proof may download a public release.
        for line in workflow.read_text().splitlines():
            if (not line.lstrip().startswith("#") and
                    (re.search(r"\b(?:contents:\s*write|permissions:\s*write-all)\b", line) or
                     WRITE_RELEASE.search(re.sub(r"https://[^\s\"']+/releases/download/\S+", "", line)))):
                raise ValueError(f"{workflow.relative_to(root)}: only release.yml may publish")


def verify_app(root, app, public):
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    expected = {"CFBundleShortVersionString": read_version(root), "NXLibraryRelease": True,
                "NXLibraryEngineRepository": engine_repository(root), "NXLibraryEngineCommit": engine_commit(root)}
    for key, value in expected.items():
        if info.get(key) != value:
            raise ValueError(f"{app.name}: {key} must match the release inputs")
    if "NXLibraryDevelopmentProfile" in info:
        raise ValueError(f"{app.name}: a release must not select the development profile")
    if public and {"ArcaneGoogleClientID", "ArcaneGoogleClientSecret"} & info.keys():
        raise ValueError(f"{app.name}: unexpected private Google credentials in release bundle")
    print(f"{app.name}: {expected['CFBundleShortVersionString']} / {expected['NXLibraryEngineCommit']}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("version", "engine-commit", "engine-repository", "notes",
                                            "check-version", "check-release", "verify-app"))
    parser.add_argument("--app", type=Path)
    parser.add_argument("--tag", help="check a proposed Oort release tag before creating it")
    parser.add_argument("--public", action="store_true")
    args = parser.parse_args()
    try:
        if args.command == "check-version":
            if args.tag is not None and not re.fullmatch(rf"v{VERSION}", args.tag):
                parser.error("--tag requires an Oort tag, such as v0.6.0 or v0.6.0-alpha.1")
            ref = f"refs/tags/{args.tag}" if args.tag else os.getenv("GITHUB_REF", "")
            check_version(ROOT, ref)
        elif args.command == "check-release":
            check_release(ROOT)
        elif args.command == "verify-app":
            if args.app is None:
                parser.error("verify-app requires --app")
            verify_app(ROOT, args.app, args.public)
        elif args.command == "notes":
            print(notes_line(ROOT))
        else:
            reader = {"version": read_version, "engine-commit": engine_commit, "engine-repository": engine_repository}
            print(reader[args.command](ROOT))
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"error: {error}\n")


if __name__ == "__main__":
    main()

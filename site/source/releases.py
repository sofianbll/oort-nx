"""Adapt public GitHub releases to the site, starting with the shared version."""
from datetime import date, datetime
import re
import subprocess
from zoneinfo import ZoneInfo


REPO = "sofianbll/oort-nx"
TAG = re.compile(r"v((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:-(?:alpha|beta|rc)\.[1-9]\d*)?)", re.ASCII)
ASSETS = {
    "mac": r"Oort-NX-{v}(?:-(?:arm64|x64))?\.(?:dmg|zip)",
    "windows": r"Oort-NX-Windows-{v}-(?:x64|arm64)-setup\.exe",
    "linux": r"Oort-NX-Linux-{v}-(?:x64|arm64)\.(?:deb|AppImage)",
    "android": r"Oort-NX-Android-{v}\.apk",
    "ios": r"Oort-NX-iOS-{v}(?:-unsigned)?\.ipa",
}
HEADINGS = {
    "added": "new", "nouveautés": "new",
    "changed": "better", "améliorations": "better",
    "fixed": "fixed", "correctifs": "fixed",
}


def git_show(root, tag, name):
    result = subprocess.run(["git", "show", f"refs/tags/{tag}:{name}"], cwd=root, text=True,
                            capture_output=True, timeout=10)
    if result.returncode:
        raise ValueError(f"{tag}: could not read {name} at the release tag")
    return result.stdout


def changes(text):
    # The site renderer escapes text. Keep readers on the GitHub release for rich Markdown.
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    groups, group = {}, "new"
    for line in text.splitlines():
        if heading := re.fullmatch(r"#{1,6} +(.+)", line):
            group = HEADINGS.get(heading[1].strip().lower(), group)
        elif line.strip():
            line = re.sub(r"^\s*[-*] +", "", line).strip()
            line = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", line)
            groups.setdefault(group, []).append(line.replace("**", "").replace("`", ""))
    return groups


def preview_release(version, notes):
    if not TAG.fullmatch(f"v{version}"):
        raise ValueError("Preview version must use Oort SemVer")
    french, divider, english = notes.partition("## In English\n")
    fr, en = changes(french), changes(english)
    if not divider or not fr or not en:
        raise ValueError("The preview needs French and English release notes")
    # Expected names from Mac release packaging and the PC package jobs.
    files = [dict(p=platform, name=f"Oort-NX-{name.format(v=version)}", size=None, sha=None)
             for platform, name in (
                 ("mac", "{v}.dmg"), ("mac", "{v}.zip"),
                 ("windows", "Windows-{v}-x64-setup.exe"), ("windows", "Windows-{v}-arm64-setup.exe"),
                 ("linux", "Linux-{v}-x64.deb"), ("linux", "Linux-{v}-x64.AppImage"),
             )]
    assert all(re.fullmatch(ASSETS[f["p"]].format(v=re.escape(version)), f["name"]) for f in files)
    return dict(v=version, slug=version, date=datetime.now(ZoneInfo("Europe/Paris")).date().isoformat(),
                repo=REPO, tag=f"v{version}", published=False, platforms=["mac", "windows", "linux"],
                title=dict(fr="Notes de version", en="Release notes"), lead=dict(fr="", en=""),
                notes=dict(fr=fr, en=en), files=files)


def read_release(root, release, version):
    tag = release["tag_name"]
    if git_show(root, tag, "VERSION").strip() != version:
        raise ValueError(f"{tag}: VERSION and the release tag disagree")
    changelog = git_show(root, tag, "CHANGELOG.md")
    heading = rf"(?m)^## (?:{re.escape(version)}|\[{re.escape(version)}\]) +[—–-] +(\d{{4}}-\d{{2}}-\d{{2}})[ \t]*$"
    match = re.search(heading, changelog)
    if not match:
        raise ValueError(f"{tag}: CHANGELOG.md needs a dated section for this version")
    date.fromisoformat(match[1])
    en = changes(re.split(r"(?m)^## ", changelog[match.end():], maxsplit=1)[0])
    # Release notes may be French-only, or use the headings of past bilingual releases.
    body = release.get("body") or ""
    french = re.split(r"(?im)^## +En français[ \t]*$", body, maxsplit=1)[-1]
    fr = changes(re.split(r"(?im)^## +In English[ \t]*$", french, maxsplit=1)[0])
    if not en or not fr:
        raise ValueError(f"{tag}: the dated changelog and the French release notes must not be empty")

    files = []
    for platform, pattern in ASSETS.items():
        for asset in sorted(release["assets"], key=lambda a: a["name"]):
            if asset["state"] != "uploaded" or not re.fullmatch(pattern.format(v=re.escape(version)), asset["name"]):
                continue
            digest = re.fullmatch(r"sha256:([a-f0-9]{64})", asset.get("digest") or "")
            if not digest or not isinstance(asset["size"], int) or asset["size"] <= 0:
                raise ValueError(f"{tag}: a public installer has no valid size or SHA-256")
            files.append(dict(p=platform, name=asset["name"], size=asset["size"], sha=digest[1]))
    if not files:
        raise ValueError(f"{tag}: no uploaded Oort NX installers")
    if version == "0.6.0-alpha.1" and any(f["p"] == "windows" for f in files) and not any(
            f["p"] == "windows" and f["name"].endswith("-arm64-setup.exe") for f in files):
        # The tagged changelog predates the decision to keep Windows ARM on the previous alpha.
        for notes, announced, corrected in (
            (en, "Windows x64 and ARM64, and Linux x64", "Windows x64 and Linux x64"),
            (fr, "Windows x64 et ARM64, et Linux x64", "Windows x64 et Linux x64"),
        ):
            for group, lines in notes.items():
                notes[group] = [line.replace(announced, corrected) for line in lines]
        for notes, mention, fallback in (
            (en, "Windows on ARM", "Windows on ARM stays on the previous Windows alpha, 0.1.0-alpha.3."),
            (fr, "Windows sur ARM", "Windows sur ARM reste sur l'alpha Windows précédente, 0.1.0-alpha.3."),
        ):
            if not any(mention in line for lines in notes.values() for line in lines):
                notes.setdefault("new", []).append(fallback)
    # Put the primary DMG and .deb before ZIP and AppImage, and x64 before the alternate architecture.
    files.sort(key=lambda f: (list(ASSETS).index(f["p"]), f["name"].endswith((".zip", ".AppImage")),
                              "arm64" in f["name"]))
    return dict(v=version, slug=version, date=date.fromisoformat(release["published_at"][:10]).isoformat(),
                repo=REPO, tag=tag, published=True, platforms=list(dict.fromkeys(f["p"] for f in files)),
                title=dict(fr="Notes de version", en="Release notes"), lead=dict(fr="", en=""),
                notes=dict(fr=fr, en=en), files=files)


def read_releases(root, data, expect_tag=None):
    releases = []
    for release in data:
        match = TAG.fullmatch(release["tag_name"])
        if (not match or release["draft"] or not release.get("published_at")
                or tuple(map(int, match[1].split("-")[0].split("."))) < (0, 6, 0)):
            continue
        releases.append(read_release(root, release, match[1]))
    if expect_tag and not any(r["tag"] == expect_tag for r in releases):
        raise ValueError("The release that triggered the build is not in the public version list")
    return releases

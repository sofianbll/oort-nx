#!/usr/bin/env python3
"""Print an advisory CI plan and compare it with one attempt's jobs. Never drive routing."""

import argparse
from html import escape
import json
from pathlib import Path
import re
import subprocess

from ci_changed_areas import decide


ROOT = Path(__file__).resolve().parents[1]
SITE_RELEASE = {
    ".github/workflows/site.yml",
    "scripts/site_release.py",
    "scripts/tests/RepoChecks/test_site_release.py",
}
SITE_NOTES = {
    "CHANGELOG.md",
    "docs/how-it-works/flows.md",
    "docs/working-on-it/development.md",
    "docs/working-on-it/file-map.md",
    "docs/working-on-it/validation.md",
}
SHA = re.compile(r"[0-9a-f]{40}\Z")


def changed(base, head):
    if not SHA.fullmatch(base) or not SHA.fullmatch(head):
        raise ValueError("the comparison requires full commit hashes")
    diff = subprocess.check_output(
        ["git", "diff", "--no-renames", "--name-status", "-z", f"{base}...{head}"],
        cwd=ROOT, text=True, encoding="utf-8", errors="surrogateescape",
    )
    fields = diff.split("\0")[:-1]
    return list(zip(fields[0::2], fields[1::2]))


def plans(changes, root):
    if changes is None:
        all_areas = decide([], root, everything=True)
        return all_areas, all_areas, "Diff unavailable; keep all present platforms."

    paths = {path for _, path in changes}
    current = decide(paths, root)
    if (paths & SITE_RELEASE and paths <= SITE_RELEASE | SITE_NOTES
            and all(status == "M" for status, _ in changes)):
        return current, dict.fromkeys(current, False), (
            "Site publishing files only. Keep Rules, the documentation workflow and "
            "both publication rehearsals without deployment; omit app jobs only in this simulation."
        )
    return current, current, "Keep the existing selection; no narrower dependency group has been proved."


def job_area(name):
    if name.startswith("linux / Linux / core"):
        return "linux"
    if name.startswith("linux / Linux x64"):
        return "linux_desktop"
    if name == "linux / Linux verdict":
        return "linux-verdict"
    if name.startswith("mobile"):
        return "mobile"
    return name.split(" / ", 1)[0]


def report(current, proposed, reason, jobs=None):
    # This file is a summary only: no GITHUB_OUTPUT and no downstream condition.
    print("### CI observation — no job was changed\n")
    print(f"{reason}\n")
    print("| Area | Current plan | Simulated plan |")
    print("|---|---|---|")
    for area in current:
        print(f"| {area} | {'keep' if current[area] else 'off'} | {'keep' if proposed[area] else 'off'} |")
    print("\nRules are kept. Documentation site is a separate workflow; its observed verdict is not inferred here.")
    if jobs is None:
        return
    print("\n| Job in this attempt | GitHub result | Simulated plan |")
    print("|---|---|---|")
    for job in jobs:
        name = job["name"]
        area = job_area(name)
        eligible = proposed.get(area)
        if area == "mobile":
            eligible = proposed["mobile"] or proposed["android"]
        elif area == "linux-verdict":
            eligible = proposed["linux"] or proposed["linux_desktop"]
        outcome = job.get("conclusion") or job.get("status", "unknown")
        # Job names are data even if they contain Markdown syntax.
        label = escape(name).replace("|", r"\|").replace("\n", " ")
        suggested = "keep" if eligible else "off in plan" if eligible is False else "unchanged"
        print(f"| {label} | {outcome} | {suggested} |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base")
    parser.add_argument("head")
    parser.add_argument("--jobs", type=Path)
    args = parser.parse_args()
    try:
        changes = changed(args.base, args.head)
    except (ValueError, subprocess.CalledProcessError):
        changes = None
    jobs = None
    if args.jobs:
        try:
            result = json.loads(args.jobs.read_text())
            if result["total_count"] == len(result["jobs"]):
                jobs = [job for job in result["jobs"] if job["name"] != "CI observation"]
        except (OSError, ValueError, TypeError, KeyError):
            pass
    report(*plans(changes, ROOT), jobs)
    if jobs is None:
        print("\nObserved jobs unavailable or incomplete. The two plans above are not proof that tests ran.")


if __name__ == "__main__":
    main()

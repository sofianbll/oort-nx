#!/usr/bin/env python3
"""Clone the pinned Swift packages once, then make every later Git call of the job read that copy.

usage: scripts/ci/mirror_packages.py WORK_FOLDER   (the lines for GITHUB_ENV go to that file, else to stdout)

SwiftPM and Xcode ask GitHub again for each new build folder, even with a full shared cache, and never retry. GitHub
limits anonymous clones by address, and hosted runners share theirs. So a job clones each repository of Package.resolved
here, with a bounded number of attempts, and Git's `url.<copy>.insteadOf` serves the builds. The setting travels in the
environment because several steps build with a HOME of their own. Package.resolved still decides the commits.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
# Seconds before the second, third and fourth attempts.
WAITS = (15, 45, 90)
# A connection that stalls for 30 s counts as a failed attempt.
CLONE = ["git", "-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=30", "clone", "--quiet", "--mirror"]


def mirror(pin, folder, sleep=time.sleep):
    """The local copy of one pinned repository. Only the clone is tried again: a commit it lacks is a wrong pin."""
    location, revision = pin["location"], pin["state"]["revision"]
    copy = folder / f"{pin['identity']}.git"
    for wait in (*WAITS, None):
        shutil.rmtree(copy, ignore_errors=True)
        if subprocess.run([*CLONE, location, str(copy)], env=dict(os.environ, GIT_TERMINAL_PROMPT="0")).returncode == 0:
            break
        if wait is None:
            raise SystemExit(f"{location}: {len(WAITS) + 1} clones failed; this is the network, not the change under test")
        print(f"{location}: the clone failed, trying again in {wait} s", file=sys.stderr, flush=True)
        sleep(wait)
    if subprocess.run(["git", "-C", str(copy), "cat-file", "-e", revision + "^{commit}"]).returncode:
        raise SystemExit(f"{location}: no commit {revision}, pinned by Package.resolved")
    return copy


def settings(pins, folder, sleep=time.sleep):
    """The environment lines that point Git at the copies, after any setting the job already has there."""
    first = int(os.environ.get("GIT_CONFIG_COUNT") or 0)
    lines = [f"GIT_CONFIG_COUNT={first + len(pins)}"]
    for number, pin in enumerate(pins, first):
        lines += [f"GIT_CONFIG_KEY_{number}=url.{mirror(pin, folder, sleep).as_uri()}.insteadOf",
                  f"GIT_CONFIG_VALUE_{number}={pin['location']}"]
    return lines


def main(argv):
    if len(argv) != 1:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    folder = Path(argv[0]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    lines = "\n".join(settings(json.loads((ROOT / "Package.resolved").read_text())["pins"], folder)) + "\n"
    if path := os.environ.get("GITHUB_ENV"):
        with open(path, "a", encoding="utf-8") as out:
            out.write(lines)
    print(lines, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

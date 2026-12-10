#!/usr/bin/env python3
"""Say whether a candidate runs the iPhone and iPad simulators.

The four simulators last as long as the rest of the candidate. They run when the candidate adds to main something the
app is made of (the "mobile" area of ci_changed_areas.py) or a change to the workflows. When that cannot be told, they run.
The app's own tests, its builds and its unsigned IPA stay in every candidate.

Usage: python3 scripts/ci_ios_simulators.py [--root .] [--main origin/main]   prints ios_simulators=true or false
"""

import argparse
import subprocess
import sys

import ci_changed_areas


def needed(root, main):
    diff = subprocess.run(["git", "-C", root, "diff", "--no-renames", "--name-only", "-z", f"{main}...HEAD"],
                          capture_output=True, encoding="utf-8", errors="surrogateescape")
    paths = [path for path in diff.stdout.split("\0") if path]
    if diff.returncode != 0 or not paths:
        print(f"Cannot tell what the candidate adds to {main}: the simulators run. {diff.stderr.strip()}", file=sys.stderr)
        return True
    return ci_changed_areas.decide(paths, root)["mobile"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", default=".", help="the checkout of the candidate")
    parser.add_argument("--main", default="origin/main", help="what the candidate is compared with")
    args = parser.parse_args()
    print(f"ios_simulators={'true' if needed(args.root, args.main) else 'false'}")

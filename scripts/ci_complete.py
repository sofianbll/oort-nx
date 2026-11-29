#!/usr/bin/env python3
"""Give an explicit verdict for the complete CI on an exact candidate ref."""

import argparse
import re


def verify(commit, ref, results):
    if not re.fullmatch(r"[0-9a-f]{40}", commit) or ref != f"refs/heads/ci/candidate/{commit}":
        raise ValueError("Complete CI must check the exact commit named by its candidate branch.")
    missing = [name for name, status in results.items() if status != "success"]
    if missing:
        raise ValueError("Complete CI needs an explicit success from: " + ", ".join(missing))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("commit")
    parser.add_argument("ref")
    for name in ("rules", "mac", "linux", "windows"):
        parser.add_argument(f"--{name}", required=True)
    args = vars(parser.parse_args())
    try:
        verify(args.pop("commit"), args.pop("ref"), args)
    except ValueError as error:
        parser.exit(1, f"{error}\n")
    print("Complete CI: rules, Mac, Linux and Windows are green on the exact candidate.")


if __name__ == "__main__":
    main()

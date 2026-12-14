#!/usr/bin/env python3
"""Give an explicit verdict for the complete CI on an exact candidate ref."""

import argparse
import re


def verify(commit, ref, results, presence, release):
    if not re.fullmatch(r"[0-9a-f]{40}", commit) or ref != f"refs/heads/ci/candidate/{commit}":
        raise ValueError("Complete CI must check the exact commit named by its candidate branch.")
    if any(flag not in ("true", "false") for flag in (*presence.values(), release)):
        raise ValueError("Complete CI needs an explicit inventory of the optional platforms.")
    expected = dict.fromkeys(("rules", "mac", "parcours", "linux"), "success")
    expected["windows"] = "success" if presence["windows"] == "true" else "skipped"
    expected["mobile"] = "success" if "true" in (presence["ios"], presence["android"]) else "skipped"
    expected["packages"] = "success" if release == "true" else "skipped"
    missing = [f"{name} (expected {status})" for name, status in expected.items() if results.get(name) != status]
    if missing:
        raise ValueError("Complete CI has unexpected results: " + ", ".join(missing))
    for platform, flag in presence.items():
        if flag == "false":
            print(f"{platform}: not applicable (port not present in the candidate).")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("commit")
    parser.add_argument("ref")
    for name in ("rules", "mac", "parcours", "linux", "windows", "mobile", "packages", "release"):
        parser.add_argument(f"--{name}", required=True)
    for name in ("windows", "linux-desktop", "ios", "android"):
        parser.add_argument(f"--{name}-present", required=True)
    args = vars(parser.parse_args())
    presence = {name: args.pop(f"{name.replace('-', '_')}_present") for name in ("windows", "linux-desktop", "ios", "android")}
    try:
        verify(args.pop("commit"), args.pop("ref"), args, presence, args.pop("release"))
    except ValueError as error:
        parser.exit(1, f"{error}\n")
    print("Complete CI: rules and every applicable platform are green on the exact candidate.")


if __name__ == "__main__":
    main()

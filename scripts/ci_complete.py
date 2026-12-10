#!/usr/bin/env python3
"""Give an explicit verdict for the complete CI on an exact candidate ref."""

import argparse
import re


def verify(commit, ref, results, presence, release, simulators):
    if not re.fullmatch(r"[0-9a-f]{40}", commit) or ref != f"refs/heads/ci/candidate/{commit}":
        raise ValueError("Complete CI must check the exact commit named by its candidate branch.")
    if any(flag not in ("true", "false") for flag in (*presence.values(), release, simulators)):
        raise ValueError("Complete CI needs an explicit inventory of the optional platforms.")
    expected = dict.fromkeys(("rules", "mac", "linux"), "success")
    expected["windows"] = "success" if presence["windows"] == "true" else "skipped"
    expected["mobile"] = "success" if "true" in (presence["ios"], presence["android"]) else "skipped"
    expected["packages"] = "success" if release == "true" else "skipped"
    missing = [f"{name} (expected {status})" for name, status in expected.items() if results.get(name) != status]
    if missing:
        raise ValueError("Complete CI has unexpected results: " + ", ".join(missing))
    for platform, flag in presence.items():
        if flag == "false":
            print(f"{platform}: not applicable (port not present in the candidate).")
    if presence["ios"] == "true" and simulators == "false":
        print("iPhone and iPad simulators: not run (the candidate leaves the app as it is on main).")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("commit")
    parser.add_argument("ref")
    for name in ("rules", "mac", "linux", "windows", "mobile", "packages", "release"):
        parser.add_argument(f"--{name}", required=True)
    for name in ("windows", "linux-desktop", "ios", "android"):
        parser.add_argument(f"--{name}-present", required=True)
    parser.add_argument("--ios-simulators", required=True, help="whether the iPhone and iPad simulators had to run")
    args = vars(parser.parse_args())
    presence = {name: args.pop(f"{name.replace('-', '_')}_present") for name in ("windows", "linux-desktop", "ios", "android")}
    try:
        verify(args.pop("commit"), args.pop("ref"), args, presence, args.pop("release"), args.pop("ios_simulators"))
    except ValueError as error:
        parser.exit(1, f"{error}\n")
    print("Complete CI: rules and every applicable platform are green on the exact candidate.")


if __name__ == "__main__":
    main()

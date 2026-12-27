#!/usr/bin/env python3
"""Run a command and fail if it leaves something in the account's real Preferences folder.

macOS (cfprefsd) writes a process's preferences in the account's ~/Library/Preferences, whatever HOME says. The folder
is listed before and after the command: a new file, or a change in a domain of the tests, of Oort NX or of its games,
fails the run. Nothing in it is changed here, and only key names are printed, never values.

Another checkout whose tests still write there, or Oort NX in use, during the command counts too: run it again alone.

Usage: preferences_guard.py [--preferences DIR] -- COMMAND...
"""
import argparse
import os
from pathlib import Path
import pwd
import re
import stat
import subprocess
import sys

from ci_catalog_checks import log_preferences_changes, preferences_snapshot

# Domains a test can reach: the xctest tool's, Oort NX's (all its identifiers) and the games'. Never noise.
OURS = re.compile(r"com\.apple\.dt\.xctest|swiftpm-testing-helper|\w+PackageTests|\w+\.([\w-]+\.)*oortnx|local\.nxlibrary"
                  r"|org\.nxnative\.")
# Files macOS creates on its own while any command runs; `.dat.nosync` is cfprefsd's file being written.
SYSTEM = ("com.apple.", ".GlobalPreferences.", ".dat.nosync", "ContextStoreAgent.", "TokenBucketRateLimiter.",
          "diagnostics_agent.")


def observe(folder):
    if sys.platform == "darwin":
        # cfprefsd saves a changed domain up to ten seconds late; reading the domain makes it save now.
        for path in folder.glob("*.plist"):
            if OURS.match(path.name):
                subprocess.run(["/usr/bin/defaults", "export", path.stem, "-"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {path: entry for path, entry in preferences_snapshot(folder).items() if not stat.S_ISDIR(entry[0][1])}


def left(before, after):
    """What the command left. An app that is open saves the settings it already had: only a new file of its kind counts."""
    changed = {path for path in before.keys() | after.keys() if before.get(path) != after.get(path)}
    return {path for path in changed
            if OURS.match(path.name) or (path not in before and not path.name.startswith(SYSTEM))}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preferences", type=Path, default=Path(pwd.getpwuid(os.getuid()).pw_dir) / "Library/Preferences",
                        help="the folder to watch (default: the account's, not HOME's)")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("no command")
    try:
        before = observe(args.preferences)
    except OSError as error:
        print(f"preferences_guard: cannot observe Preferences before the command: {error}", file=sys.stderr)
        return 1
    status = subprocess.run(command).returncode
    try:
        after = observe(args.preferences)
    except OSError as error:
        print(f"preferences_guard: cannot observe Preferences after the command: {error}", file=sys.stderr)
        return 1
    paths = left(before, after)
    if paths:
        log_preferences_changes({path: before[path] for path in paths & before.keys()},
                                {path: after[path] for path in paths & after.keys()}, "preferences_guard")
        print(f"preferences_guard: {len(paths)} file(s) of the account's real Preferences created or changed", file=sys.stderr)
        return 1
    return status


if __name__ == "__main__":
    sys.exit(main())

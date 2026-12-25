#!/usr/bin/env python3
"""Run the CatalogAppChecks glob in bounded CI batches."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import pwd
import signal
import stat
import subprocess
import sys
import tempfile
import time
from xml.parsers.expat import ExpatError

ROOT = Path(__file__).resolve().parents[1]
# A stuck probe would otherwise hold a Mac runner until the job limit, without its name in the log.
# Probes on the shared Debug build stay under about 5 minutes. A standalone probe compiles its package first:
# run_profiles.py has passed in 848 s on a CI runner, so its limit is only just under the 25 minutes of its job.
SHARED_TIMEOUT = 600
STANDALONE_TIMEOUT = 1200


def is_standalone(path):
    """Standalone probes build a temporary package, directly or via the Cloud build helper."""
    source = path.read_text(encoding="utf-8")
    return "--package-path" in source or "build_probe(" in source


def partition(paths):
    debug, standalone = [], []
    for path in paths:
        (standalone if is_standalone(path) else debug).append(path)
    return debug, [standalone[i:i + 2] for i in range(0, len(standalone), 2)]


def preference_keys(path, mode):
    """Keep fingerprints in memory to compare top-level keys; never log values."""
    if path.suffix != ".plist" or not stat.S_ISREG(mode):
        return None
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as stream:
            if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                return None
            values = plistlib.load(stream)
        if isinstance(values, dict):
            return {key: hashlib.sha256(plistlib.dumps(value, fmt=plistlib.FMT_BINARY)).digest()
                    for key, value in values.items()}
    except (OSError, ValueError, TypeError, OverflowError, RecursionError, plistlib.InvalidFileException, ExpatError):
        pass
    return None


def preferences_snapshot(folder, previous=None):
    """Watch entries without following links; reuse fingerprints of untouched plists."""
    try:
        root = folder.lstat()
    except FileNotFoundError:
        return {}
    if not stat.S_ISDIR(root.st_mode):
        raise NotADirectoryError(folder)
    seen = {}
    previous = previous or {}

    def visit(path, info):
        relative = path.relative_to(folder)
        metadata = (info.st_ino, info.st_mode, info.st_size, info.st_mtime_ns, info.st_ctime_ns)
        old = previous.get(relative)
        seen[relative] = old if old is not None and old[0] == metadata else (metadata, preference_keys(path, info.st_mode))
        if stat.S_ISDIR(info.st_mode):
            with os.scandir(path) as children:
                for child in children:
                    visit(Path(child.path), child.stat(follow_symlinks=False))

    visit(folder, root)
    return seen


def log_preferences_changes(before, after, probe):
    changed = {path for path in before.keys() | after.keys() if before.get(path) != after.get(path)}
    # A same-path atomic replacement also changes parent metadata. Only report an unexplained
    # directory change as a possible transient create/delete, not as a second file change.
    # shortcut: short-lived entries can be hidden by a concurrent atomic replacement; use an attributed watcher if needed.
    parents = {path.parent for path in changed if path != Path(".")}
    for path in sorted(changed):
        old, new = before.get(path), after.get(path)
        action = "created" if old is None else "deleted" if new is None else "modified"
        if old and new and stat.S_ISDIR(old[0][1]) and stat.S_ISDIR(new[0][1]):
            if path in parents and old[0][:2] == new[0][:2]:
                continue
            action = "directory metadata changed (possible transient entry)"
        old_keys, new_keys = old[1] if old else {}, new[1] if new else {}
        keys = None if old_keys is None or new_keys is None else {
            "added": sorted(new_keys.keys() - old_keys.keys()),
            "removed": sorted(old_keys.keys() - new_keys.keys()),
            "changed": sorted(key for key in old_keys.keys() & new_keys.keys() if old_keys[key] != new_keys[key]),
        }
        print(f"{probe}: account Preferences (observation) {action} {json.dumps(path.as_posix())}; "
              f"keys {json.dumps(keys) if keys is not None else 'unavailable'}",
              file=sys.stderr, flush=True)


def run_probe(path, env, timeout):
    """Run one probe in its own process group; one that outlives the limit is killed with its children."""
    process = subprocess.Popen([sys.executable, str(path)], cwd=ROOT, env=env, start_new_session=True)
    try:
        return process.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        print(f"{path.name}: stuck for more than {timeout:g}s, killing its process group", file=sys.stderr, flush=True)
        return 124
    finally:
        # Also on an interrupt: a probe in its own session does not receive the runner's Ctrl-C.
        if process.poll() is None:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()


def run(paths, temp, preferences, shared_timeout=SHARED_TIMEOUT, standalone_timeout=STANDALONE_TIMEOUT):
    failed = False
    for path in paths:
        with tempfile.TemporaryDirectory(prefix="oort-home-", dir=temp) as home:
            try:
                before = preferences_snapshot(preferences)
            except OSError:
                print(f"{path.name}: cannot observe the account Preferences directory before the probe", file=sys.stderr)
                before = None
            print(f"Running {path.name}", flush=True)
            start = time.monotonic()
            env = dict(os.environ, HOME=home, CFFIXED_USER_HOME=home, OORT_PROBE_BUILD_HOME=str(Path.home()))
            code = run_probe(path, env, standalone_timeout if is_standalone(path) else shared_timeout)
            elapsed = time.monotonic() - start
            if before is not None:
                try:
                    log_preferences_changes(before, preferences_snapshot(preferences, before), path.name)
                except OSError:
                    print(f"{path.name}: cannot observe the account Preferences directory after the probe", file=sys.stderr)
            print(f"{path.name}: exit {code} in {elapsed:.1f}s", flush=True)
            failed |= code != 0
    return int(failed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("batch", help="matrix, debug, all, or a numbered standalone batch")
    batch = parser.parse_args().batch
    debug, standalone = partition(sorted((ROOT / "apps/mac/Tests/CatalogAppChecks").glob("run_*.py")))
    if not debug or not standalone:
        parser.error("expected both shared-debug and standalone probes")
    if batch == "matrix":
        print(json.dumps(list(range(1, len(standalone) + 1))))
        return 0
    if batch == "debug":
        paths = debug
    elif batch == "all":
        paths = debug + [path for group in standalone for path in group]
    elif batch.isdecimal() and 1 <= int(batch) <= len(standalone):
        paths = standalone[int(batch) - 1]
    else:
        parser.error("unknown batch")
    account_home = Path(pwd.getpwuid(os.getuid()).pw_dir)
    return run(paths, os.environ.get("RUNNER_TEMP"), account_home / "Library/Preferences")


if __name__ == "__main__":
    sys.exit(main())

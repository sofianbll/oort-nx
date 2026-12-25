#!/usr/bin/env python3
"""Give Tauri's AppImage bundler the tools it would otherwise download from GitHub on every run.

usage: scripts/ci/appimage_tools.py STORE   (the lines for GITHUB_ENV go to that file, else to stdout)

STORE is the folder the workflow caches between runs. Each file in it is checked against its SHA-256 here, on every
run, so neither the cache nor a new upload under the same address can change a package: only a commit to this file can.

- Tauri looks for AppRun and linuxdeploy in its cache folder before it downloads them. It gets copies, because it
  rewrites three bytes of linuxdeploy.
- Tauri also downloads linuxdeploy-plugin-appimage, from a release that is replaced in place. linuxdeploy carries that
  plugin already. An empty file satisfies Tauri, and linuxdeploy skips it because it is not executable.
- That plugin downloads the runtime, the program at the head of every AppImage, unless LDAI_RUNTIME_FILE names one.
- Tauri's GitHub mirror is set to a closed port: a tool missing from this list stops the build instead of arriving
  unchecked.
"""

import hashlib
import http.client
import os
from pathlib import Path
import shutil
import sys
import time
import urllib.request

# The names Tauri CLI 2.12.6 looks for (crates/tauri-bundler/src/bundle/linux/appimage/linuxdeploy.rs).
TAURI_TOOLS = {
    "AppRun-x86_64": (
        "https://github.com/tauri-apps/binary-releases/releases/download/apprun-old/AppRun-x86_64",
        "f30140a43a0a59e46db21bdefdf749b9e9f2c6946e92afabbacf98b8ae73fb4f"),
    "linuxdeploy-07333c6-x86_64.AppImage": (
        "https://github.com/tauri-apps/binary-releases/releases/download/linuxdeploy-07333c6/linuxdeploy-x86_64.AppImage",
        "36a2d7e274d12e1050d0e9ecfe11d339ed54720b2bec464c286d53f8b07f5c62"),
}
PLUGIN = "linuxdeploy-plugin-appimage.AppImage"
# type2-runtime commit fedfad5. Its last dated release, 20251108, still extracts into folders every user can read.
RUNTIME = "runtime-x86_64"
RUNTIME_SOURCE = (
    "https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-x86_64",
    "617aa77314d57c8b8e4fae9c3f0b35af7b30d5529cb69e98f64f92510ed98a46")
CLOSED = "http://127.0.0.1:9"
# Seconds before the second, third and fourth attempts.
WAITS = (15, 45, 90)


def read(url):
    with urllib.request.urlopen(url, timeout=60) as answer:
        return answer.read()


def download(url, fetch, sleep):
    for wait in (*WAITS, None):
        try:
            return fetch(url)
        except (OSError, http.client.HTTPException) as error:
            if wait is None:
                raise SystemExit(f"{url}: {len(WAITS) + 1} downloads failed ({error}); "
                                 "this is the network, not the change under test")
            print(f"{url}: {error}, trying again in {wait} s", file=sys.stderr, flush=True)
            sleep(wait)


def keep(name, source, store, fetch=read, sleep=time.sleep):
    """The checked file in the store, downloaded only when it is missing or is not the pinned one."""
    url, expected = source
    path = store / name
    if path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == expected:
        print(f"{name}: from the cache, SHA-256 checked", file=sys.stderr)
        return path
    data = download(url, fetch, sleep)
    found = hashlib.sha256(data).hexdigest()
    if found != expected:
        raise SystemExit(f"{url}: SHA-256 {found}, expected {expected}. The file was replaced there: "
                         "review the new one, then update its pin in scripts/ci/appimage_tools.py")
    path.write_bytes(data)
    print(f"{name}: downloaded, SHA-256 checked", file=sys.stderr)
    return path


def prepare(store, tauri, fetch=read, sleep=time.sleep):
    """Fill Tauri's tools folder from the store and return the environment lines for the build."""
    for folder in (store, tauri):
        folder.mkdir(parents=True, exist_ok=True)
    for name, source in TAURI_TOOLS.items():
        shutil.copyfile(keep(name, source, store, fetch, sleep), tauri / name)
        (tauri / name).chmod(0o755)
    (tauri / PLUGIN).write_bytes(b"")
    (tauri / PLUGIN).chmod(0o644)
    runtime = keep(RUNTIME, RUNTIME_SOURCE, store, fetch, sleep)
    return [f"LDAI_RUNTIME_FILE={runtime}", f"TAURI_BUNDLER_TOOLS_GITHUB_MIRROR={CLOSED}"]


def main(argv):
    if len(argv) != 1:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    lines = "\n".join(prepare(Path(argv[0]).resolve(), cache / "tauri")) + "\n"
    if path := os.environ.get("GITHUB_ENV"):
        with open(path, "a", encoding="utf-8") as out:
            out.write(lines)
    print(lines, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

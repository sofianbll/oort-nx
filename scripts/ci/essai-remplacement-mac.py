"""Verify exact Release DMGs on GitHub's fresh GUI account; swap bundles, never the profile."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time
import uuid

APP = "Oort NX.app"
BUNDLE_ID = "app.oortnx.mac"
OLD_VERSION = "0.6.3"
OLD_DIGEST = "1a40aedc0576a6f39583b0b42ee2682d8c4854746a1744c0e86556b0a8f9be4b"
GAME = "Paper Observatory"
GAME_ID = "00000000-0000-4000-8000-000000000001"
DURATION = 17 * 60
# Opening Collection rather than Spotlight is a visible, non-default setting.
SETTINGS = {"startOn": "collection", "appLanguage": "en", "profileStartup": {"last": {}},
            "interfaceSounds": False, "introAnimation": False, "reduceMotion": True,
            "checkAppUpdatesAtLaunch": False, "checkEngineAtLaunch": False, "refreshLibraryAtLaunch": False}


def run(*args, timeout=60):
    return subprocess.run(args, check=True, timeout=timeout, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT).stdout.strip()


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def seed(support, work):
    # A catalog record only: its target does not exist and has no executable or game content.
    start = int(time.time()) - 978307200 - 3600  # Swift Codable dates are relative to 2001-01-01.
    game = {"id": GAME_ID, "name": GAME, "url": (work / "fixture-source").as_uri(),
            "platform": "mac-app", "sizeBytes": 0, "modificationDate": start,
            "sources": [], "status": "notBuilt", "toolchain": {"verified": False}, "settings": {},
            "isFavorite": True}
    support.mkdir(parents=True)
    write_json(support / "catalog.json", {
        "schemaVersion": 1, "revision": str(uuid.uuid4()), "legacyOrigin": {"kind": "absent"},
        "sources": [{"integration": "nxnative", "isEnabled": True}],
        "games": [{"integration": "nxnative", "data": game,
                   "personalization": {"namespace": "nxnative", "key": GAME}}],
    })
    write_json(support / "settings.json", SETTINGS)
    write_json(support / "play-sessions-state.json", {"totals": [], "sessions": [{
        "id": str(uuid.uuid4()), "gameID": GAME_ID, "titleID": GAME, "startedAt": start,
        "endedAt": start + DURATION, "lastHeartbeatAt": start + DURATION,
    }]})
    for key in ("NXLibrary_SetupCompleted", "OortNX_OnboardingFreshProfile", "OortNX_WhatsNew_0_4"):
        run("/usr/bin/defaults", "write", BUNDLE_ID, key, "-bool", "true")


def snapshot(support):
    def read(name):
        return json.loads((support / name).read_text())

    games = read("catalog.json")["games"]
    require(len(games) == 1, f"Expected one synthetic catalog entry, got {len(games)}")
    game = games[0]["data"]
    settings = read("settings.json")
    history = read("play-sessions-state.json")
    [session] = history["sessions"]
    observed = {"game": {key: game[key] for key in ("id", "name", "isFavorite")},
                "settings": {key: settings[key] for key in SETTINGS},
                "session": session, "seconds": session["endedAt"] - session["startedAt"],
                "totals": history["totals"]}
    require(observed["game"] == {"id": GAME_ID, "name": GAME, "isFavorite": True}
            and observed["settings"] == SETTINGS and session["gameID"] == GAME_ID
            and observed["seconds"] == DURATION and history["totals"] == [], f"Unexpected state: {observed}")
    return observed


def verify_bundle(app, version):
    info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
    require(info["CFBundleShortVersionString"] == version and info["CFBundleIdentifier"] == BUNDLE_ID
            and info.get("NXLibraryRelease") is True and not info.get("NXLibraryDevelopmentProfile"),
            f"Wrong installed bundle profile or version: {app}")
    print(run("/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2", app))
    print(run("/usr/bin/codesign", "-dv", "--verbose=2", app))
    print(f"Installed bundle: {version}, {BUNDLE_ID}, {app}")


def unpack(image, expected_hash, stage, version):
    with image.open("rb") as source:
        actual = hashlib.file_digest(source, "sha256").hexdigest()
    print(f"{image.name}: SHA-256 {actual} (expected {expected_hash})")
    require(actual == expected_hash, f"Digest mismatch: {image}")
    volume = stage / "volume"
    volume.mkdir(parents=True)
    run("/usr/bin/hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", volume, image)
    try:
        run("/usr/bin/ditto", volume / APP, stage / APP)
    finally:
        run("/usr/bin/hdiutil", "detach", volume)
    verify_bundle(stage / APP, version)


def main():
    env = os.environ
    require(env.get("GITHUB_ACTIONS") == "true" and env.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and env.get("GITHUB_REPOSITORY") == "sofianbll/oort-nx"
            and env.get("GITHUB_REF") == "refs/heads/ci/essai-remplacement-mac", "Not the disposable CI runner")
    temp = Path(env["RUNNER_TEMP"]).resolve()
    proof = temp / "oort-replacement-proof"
    require(proof.is_dir() and not proof.is_symlink(), "Missing CI evidence directory")
    work = Path(tempfile.mkdtemp(prefix="oort-replacement-", dir=temp))
    home = Path.home()
    support = home / "Library/Application Support/Oort NX"
    backup = work / "original" / APP
    backup.parent.mkdir()
    installed = work / "installed" / APP
    installed.parent.mkdir()

    version, digest, candidate = (env[key] for key in ("PACKAGE_VERSION", "PACKAGE_SHA256", "PACKAGE_RUN"))
    require(re.fullmatch(r"\d+\.\d+\.\d+", version) and re.fullmatch(r"[a-f0-9]{64}", digest)
            and candidate.isdecimal(), "Invalid package coordinates")
    require(tuple(map(int, version.split("."))) > (0, 6, 3) or (version, digest) == (OLD_VERSION, OLD_DIGEST),
            "Expected a newer package or the exact same-version control")
    stages = []

    def record(label, expected_version):
        verify_bundle(installed, expected_version)
        output = run(driver, installed, expected_version, GAME, str(DURATION // 60), proof / label)
        print(output)
        state = snapshot(support)
        require(state == original, f"{label}: synthetic player state changed")
        write_json(proof / f"{label}.json", state)
        stages.append(f"- {label}: {expected_version}, same catalog, settings and {DURATION} s of history")

    try:
        print(run("/usr/bin/sw_vers"), run("/usr/bin/uname", "-m"), sep="\n")
        print(run("/usr/sbin/spctl", "--status"))
        print(f"Package input: https://github.com/{env['GITHUB_REPOSITORY']}/actions/runs/{candidate}"
              f" at {env['PACKAGE_COMMIT']}")
        require(run("/usr/bin/stat", "-f", "%Su", "/dev/console") == run("/usr/bin/id", "-un"), "No GUI console")
        for root in (support, support.with_name("NXLibrary"), support.with_name("Oort NX Dev")):
            require(not root.exists() and not root.is_symlink(), f"Profile is not fresh: {root}")
        domains = run("/usr/bin/defaults", "domains").split(", ")
        require(not {"local.nxlibrary", "io.github.sofianbll.oortnx", BUNDLE_ID}.intersection(domains),
                "The runner already has Oort preferences")
        old_image = work / f"Oort-NX-{OLD_VERSION}.dmg"
        run("/usr/bin/curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https", "--max-time", "120",
            f"https://github.com/sofianbll/oort-nx/releases/download/v{OLD_VERSION}/{old_image.name}",
            "-o", old_image, timeout=130)
        unpack(old_image, OLD_DIGEST, work / "old", OLD_VERSION)
        unpack(temp / "oort-input" / f"Oort-NX-{version}.dmg", digest, work / "candidate", version)
        driver = work / "driver"
        run("/usr/bin/xcrun", "swiftc", Path(__file__).with_suffix(".swift"), "-o", driver)
        (work / "old" / APP).rename(installed)
        seed(support, work)
        original = snapshot(support)
        record("01-published", OLD_VERSION)
        installed.rename(backup)
        (work / "candidate" / APP).rename(installed)
        record("02-replacement", version)
        installed.rename(work / "candidate" / APP)
        backup.rename(installed)
        record("03-return", OLD_VERSION)
    except subprocess.CalledProcessError as error:
        print(error.stdout)
        raise
    finally:
        mode = "Same-version control (no upgrade proof)" if version == OLD_VERSION else "Newer candidate"
        result = "3/3" if len(stages) == 3 else f"{len(stages)}/3, incomplete; consult the job log"
        verdict = f"# {mode} · {result}\n\n" + "\n".join(stages) + "\n"
        (proof / "verdict.md").write_text(verdict)
        with Path(env["GITHUB_STEP_SUMMARY"]).open("a") as summary:
            summary.write(verdict)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Exercise Settings and render its dialogs offscreen on the shared Debug app."""
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

from audit_probe_host import ROOT, run_host
from screen_host import package_name


def notice_input():
    # The hidden host drives the same handlers without creating the full shell or running its startup tasks.
    shell = ROOT / "apps/mac/OortMac/Views/Shell"
    handlers = []
    for suffix, names in (
        ("Overlays", ("settingsNoticeOverlay", "finishSettingsNotice", "presentLegacyNotice", "settingsNoticeInput")),
        ("Input", ("chooseNotice", "noticeInput")),
    ):
        source = (shell / f"AppShellView+{suffix}.swift").read_text()
        handlers += [re.search(rf"    func {name}\(.*?\n    \}}", source, re.S)[0] for name in names]
    return "\nextension SettingsConfirmationProbe.Input {\n" + "\n".join(handlers) + "\n}\n"


def main():
    work = ROOT / "work"
    work.mkdir(exist_ok=True)
    output = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(tempfile.mkdtemp(prefix="settings-screens-", dir=work))
    here = Path(__file__).parent
    source = (here / "SettingsConfirmationProbe.swift").read_text() + notice_input()
    for key in tuple(os.environ):
        if key.startswith(("GIT_", "RCLONE_")):
            del os.environ[key]
    environment = {"OORT_HEADLESS_INPUT": "1", "GIT_CONFIG_NOSYSTEM": "1", "GIT_ALLOW_PROTOCOL": "file",
                   "RCLONE_CONFIG_PASS": "fixture-only", "RCLONE_PASSWORD_COMMAND": "/usr/bin/false"}
    ocr = os.environ.get("OORT_PROBE_OCR")
    resources = ()
    if ocr:
        reader = Path(ocr).absolute()
        node = shutil.which("node")
        if not node or not reader.is_file() or not (reader.parent / "node_modules").is_dir():
            raise SystemExit("CPU OCR needs Node and the installed locked dependencies beside its reader.")
        resources = (reader.parent, Path(node).absolute())
        environment["OORT_PROBE_OCR"] = str(Path(reader.parent.name) / reader.name)
    elif os.environ.get("GITHUB_ACTIONS") == "true":
        raise SystemExit("Install CPU OCR in the shared Debug job before running Settings.")
    run_host(source, (here / "AttentionsProbe.swift").read_text(), save_model=True, capture=output,
             package_name=package_name(), resources=resources, environment=environment)


if __name__ == "__main__":
    main()

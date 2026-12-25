#!/usr/bin/env python3
"""Check the cloud assistant with a fake Drive on shared Debug, in windows that stay hidden.

  run_cloud_assistant.py [OUTPUT] [--full]
  run_cloud_assistant.py OUTPUT --focus-proof
  run_cloud_assistant.py OUTPUT --settings-accessibility
  run_cloud_assistant.py OUTPUT --modal-accessibility
"""
import os
import sys
import tempfile
from pathlib import Path

from audit_probe_host import ROOT, run_host
from screen_host import package_name


def main():
    args = sys.argv[1:]
    work = ROOT / "work"
    work.mkdir(exist_ok=True)
    capture = Path(args[0] if args and not args[0].startswith("--") else
                   tempfile.mkdtemp(prefix="cloud-assistant-", dir=work)).resolve()
    capture.mkdir(parents=True, exist_ok=True)
    host = Path(__file__).with_name("CloudAssistantProbe.swift").read_text()
    for key in tuple(os.environ):
        if key.startswith(("GIT_", "RCLONE_")):
            del os.environ[key]
    run_host(host, save_model=True, capture=capture, unix_sockets=True, package_name=package_name(),
             resources=("apps/mac/Tests/CatalogAppChecks/fake_rclone.py",),
             environment={"OORT_HEADLESS_INPUT": "1", "RCLONE_PASSWORD_COMMAND": "/usr/bin/false"},
             arguments=tuple(arg for arg in args if arg in {"--full", "--focus-proof", "--settings-accessibility",
                                                           "--modal-accessibility"}))


if __name__ == "__main__":
    main()

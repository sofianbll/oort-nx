#!/usr/bin/env python3
"""Type into real text fields with controller actions, offscreen and on an isolated home."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / "scripts"))
import names  # noqa: E402  architecture/names.json
with tempfile.TemporaryDirectory(prefix="kb-", dir="/private/tmp") as scratch:
    # CI names the folder it keeps as an artifact; by hand, it is the argument.
    output = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("OORT_PLAYERS_CAPTURES")
    output = Path(output).resolve() if output else Path(scratch) / "screens"
    subprocess.run([ROOT / ".build/debug" / names.APP, "--render-keyboard", output], cwd=ROOT, check=True, timeout=300,
                   env=dict(os.environ, HOME=scratch, CFFIXED_USER_HOME=scratch, TMPDIR=scratch,
                            OORT_HEADLESS_INPUT="1"))  # No sound.

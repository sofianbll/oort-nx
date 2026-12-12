#!/usr/bin/env python3
"""Verify the advisory plan on recorded trees and replay a real site regression."""

from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from ci_observe import ROOT, changed, plans, report


TRAIN_BASE = "8a8cb37345ccf4df878f677699a1b59e090347e4"
SITE_BASE = "b1a067859414aa195a2bd7fbe200cb79a866629a"
SITE_HEAD = "beca19b208b5db3da002fc9de93cf33777d9c950"
SITE_TEST = "scripts/tests/RepoChecks/test_site_release.py"
ALL_DESKTOP = {"mac", "linux", "linux_desktop", "windows"}
HISTORY = [
    (100, TRAIN_BASE, "cc30334e134cc8892755092b05fdb6b948e283c1", {"mac"}, {"mac"}),
    (101, TRAIN_BASE, "a2818f8752c5f5a38964a99c140a594ee55b5760", set(), set()),
    (102, TRAIN_BASE, "f39088db95af60a3106e3d18eee59ac75efd386c", ALL_DESKTOP, ALL_DESKTOP),
    (104, SITE_BASE, SITE_HEAD, ALL_DESKTOP, set()),
]


def enabled(plan):
    return {area for area, on in plan.items() if on}


def check_history():
    for number, base, head, expected_current, expected_proposal in HISTORY:
        current, proposal, reason = plans(changed(base, head), ROOT)
        assert enabled(current) == expected_current, (number, current)
        assert enabled(proposal) == expected_proposal, (number, proposal)
        print(f"\n## PR #{number} · {head[:8]}")
        report(current, proposal, reason)

    site_only = changed(SITE_BASE, SITE_HEAD)
    mixed_changes = [
        ("M", "core/OortCore/Catalog.swift"),
        ("M", "apps/mac/OortMac/Services/AppUpdater.swift"),
        ("M", "apps/pc/src-tauri/src/lib.rs"),
        ("M", ".github/workflows/ci-complete.yml"),
        ("A", "scripts/unknown_consumer.py"),
        ("D", "scripts/site_release.py"),
    ]
    for change in mixed_changes:
        current, proposal, _ = plans([*site_only, change], ROOT)
        assert enabled(proposal) == enabled(current) == ALL_DESKTOP, change
    assert enabled(plans(None, ROOT)[1]) == ALL_DESKTOP
    print("\nMixed paths, added/deleted files and missing diff keep the wider plan (7 cases).")


def check_site_regression():
    fixtures = {
        "scripts/site_release.py": None,
        "scripts/site_docs.py": None,
        "scripts/tests/RepoChecks/support.py": SITE_HEAD,
        SITE_TEST: SITE_HEAD,
    }
    for revision in (SITE_BASE, SITE_HEAD):
        with TemporaryDirectory(prefix="oort-ci-site-") as directory:
            for path, ref in fixtures.items():
                target = Path(directory) / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(subprocess.check_output(
                    ["git", "show", f"{ref or revision}:{path}"], cwd=ROOT))
            result = subprocess.run(
                [sys.executable, "-B", "-m", "unittest", "discover",
                 "-s", "scripts/tests/RepoChecks", "-p", "test_site_release.py",
                 "-k", "test_release_updates_atom_and_keeps_the_published_guides", "-v"],
                cwd=directory, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            )
        print(f"\n## Site fixture · {revision[:8]}\n\n```\n{result.stdout}```")
        if revision == SITE_BASE:
            assert "FAIL: test_release_updates_atom_and_keeps_the_published_guides" in result.stdout
            for guide in ("guides/index.html", "en/guides/index.html"):
                assert f"published_doc='{guide}'" in result.stdout
            assert result.returncode == 1 and "AssertionError" in result.stdout
        else:
            assert result.returncode == 0 and "Ran 1 test" in result.stdout
    print("\nThe proposed site proof fails on both published guides before the fix and passes on #104.")


if __name__ == "__main__":
    check_history()
    check_site_regression()

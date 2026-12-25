"""Tests for scripts/ci_changed_areas.py: which CI areas a change turns on."""

import io
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))

import ci_changed_areas as areas  # noqa: E402

ALL_FOLDERS = ("apps/pc", "mobile", "android")


def checkout(*folders):
    """A temporary checkout that contains the given area folders."""
    directory = tempfile.TemporaryDirectory()
    for folder in folders:
        (Path(directory.name) / folder).mkdir(parents=True)
    return directory


class ChangedAreasTests(unittest.TestCase):
    def test_docs_only_turns_no_area_on(self):
        with checkout(*ALL_FOLDERS) as root:
            result = areas.decide(["docs/working-on-it/architecture-map.md", "CONTRIBUTING.md"], root)
        self.assertEqual(set(result.values()), {False})

    def test_core_change_turns_on_swift_and_both_ports_but_not_android(self):
        with checkout(*ALL_FOLDERS) as root:
            result = areas.decide(["core/OortCore/Catalog.swift"], root)
        self.assertEqual({area for area, on in result.items() if on}, {"mac", "linux", "linux_desktop", "windows", "mobile"})

    def test_mac_and_native_pc_changes_route_to_only_the_affected_system(self):
        cases = {
            "apps/mac/OortMac/Main.swift": {"mac"},
            "apps/pc/src-tauri/windows/hooks.nsh": {"windows"},
            "apps/pc/tests/linux/prove.sh": {"linux_desktop"},
            "apps/pc/src-tauri/src/session.rs": {"linux_desktop", "windows"},
        }
        with checkout(*ALL_FOLDERS) as root:
            for path, expected in cases.items():
                with self.subTest(path=path):
                    self.assertEqual({area for area, on in areas.decide([path], root).items() if on}, expected)

    def test_workflow_change_turns_every_area_on(self):
        with checkout(*ALL_FOLDERS) as root:
            result = areas.decide([".github/workflows/ci.yml"], root)
        self.assertEqual(set(result.values()), {True})

    def test_pc_shell_web_and_companion_select_their_consumers(self):
        with checkout("apps/pc") as root:
            for path, expected in (
                ("apps/pc/ui/app.js", {"linux_desktop", "windows"}),
                ("screens/web/nav.js", {"linux_desktop", "windows"}),
                ("apps/pc/tests/companion/CompanionTests.swift", {"mac", "linux", "linux_desktop", "windows"}),
                ("core/CSystem/csystem.c", {"mac", "linux", "linux_desktop", "windows"}),
                ("scripts/ci/install_swift.ps1", {"windows"}),
                ("scripts/ci/appimage_tools.py", {"mac", "linux", "linux_desktop"}),
            ):
                with self.subTest(path=path):
                    self.assertEqual({area for area, on in areas.decide([path], root).items() if on}, expected)

    def test_swift_dependency_lock_runs_swift_checks(self):
        with checkout() as root:
            self.assertEqual({area for area, on in areas.decide(["Package.resolved"], root).items() if on}, {"mac", "linux"})

    def test_shared_design_sources_reach_the_ports_that_read_them(self):
        cases = {
            "design/oort.tokens.json": {"linux_desktop", "windows", "android"},
            "design/Selene/palettes.json": {"mac", "linux_desktop", "windows"},
            "scripts/generate_oort_tokens.py": {"mac", "linux", "linux_desktop", "windows"},
            "design/Icons/AppIcon.icon/Assets/glyph.svg": {"mac", "android", "mobile"},
            "design/Selene/NOTICE.txt": {"mac", "mobile"},
            "design/Selene/Fonts/MaterialIcons-Regular.ttf": {"mac", "linux_desktop", "windows"},
            "design/SoundPacks/oort.oortsound/back.wav": {"mac"},
            "design/Brands/Credits/arcane.png": {"mac", "linux_desktop", "windows"},
        }
        with checkout(*ALL_FOLDERS) as root:
            for path, expected in cases.items():
                with self.subTest(path=path):
                    result = areas.decide([path], root)
                    self.assertEqual({area for area, on in result.items() if on}, expected)

    def test_missing_folder_keeps_its_area_off_even_when_paths_match(self):
        # Without apps/pc, a core change must not start the Windows jobs.
        with checkout("mobile") as root:
            result = areas.decide(["core/OortCore/Catalog.swift"], root)
        self.assertFalse(result["windows"])
        self.assertFalse(result["linux_desktop"])
        self.assertTrue(result["mobile"])

    def test_all_flag_and_empty_input(self):
        with checkout("apps/pc") as root:
            # --all forces the areas whose folder exists; mobile and android have no folder here.
            self.assertEqual(
                areas.decide([], root, everything=True),
                {"mac": True, "linux": True, "linux_desktop": True, "windows": True, "mobile": False, "android": False},
            )
            self.assertFalse(any(areas.decide([], root).values()))

    def test_main_entry_point_prints_one_line_per_area(self):
        output = io.StringIO()
        with checkout("android") as root:
            original = sys.stdout
            sys.stdout = output
            try:
                areas.main(["--root", root], stdin=io.StringIO("android/app/build.gradle.kts\n"))
            finally:
                sys.stdout = original
        self.assertEqual(
            output.getvalue().splitlines(),
            ["mac=false", "linux=false", "linux_desktop=false", "windows=false", "mobile=false", "android=true"],
        )

    def test_null_input_preserves_paths_with_newlines(self):
        output = io.StringIO()
        with checkout("apps/pc") as root:
            original = sys.stdout
            sys.stdout = output
            try:
                areas.main(["--root", root, "--null"], stdin=io.StringIO("apps/pc/tests/windows/a\nscripts/b\0"))
            finally:
                sys.stdout = original
        self.assertEqual({line for line in output.getvalue().splitlines() if line.endswith("=true")}, {"windows=true"})

    def test_phone_library_fixtures_select_both_available_mobile_ports(self):
        cases = {
            (): set(),
            ("mobile",): {"mobile"},
            ("android",): {"android"},
            ("mobile", "android"): {"mobile", "android"},
        }
        for folders, mobile_areas in cases.items():
            with self.subTest(folders=folders), checkout(*folders) as root:
                paths = ["scripts/tests/PhoneLibrary/vectors/download-android.json"]
                result = areas.decide(paths, root)
                self.assertEqual({area for area, on in result.items() if on}, {"mac", "linux"} | mobile_areas)


if __name__ == "__main__":
    unittest.main()

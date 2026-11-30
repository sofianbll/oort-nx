"""Tests for scripts/check_oort_core.py (R3), on synthetic fixtures and on the repository."""

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))

import check_oort_core as core  # noqa: E402
import names  # noqa: E402

LIBRARY = names.path("library")
LIBRARY_TESTS = names.test_path("library")


def write(root, relative, text):
    path = Path(root) / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


class PortableCoreTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        write(self.root, f"{names.path('core')}/Core.swift", "import Foundation\n")

    def tearDown(self):
        self.directory.cleanup()

    def problems(self, relative, text):
        write(self.root, relative, text)
        return core.scan(self.root)[relative]

    def test_portable_file_passes(self):
        text = "import Foundation\nimport Synchronization\nimport Observation\nimport Crypto\n#if DEBUG\nlet a = 1\n#endif\n"
        self.assertEqual(self.problems(f"{LIBRARY}/Clean.swift", text), [])

    def test_an_apple_import_behind_if_is_still_seen(self):
        found = self.problems(f"{LIBRARY}/Hidden.swift", "import Foundation\n#if os(macOS)\nimport AppKit\n#endif\n")
        self.assertIn("imports AppKit", found)
        self.assertIn("branches on the system (os(macOS))", found)

    def test_the_c_library_belongs_to_the_system_folder(self):
        self.assertIn("imports Glibc", self.problems(f"{LIBRARY}/Files.swift", "import Glibc\n"))
        text = "#if canImport(Darwin)\nimport Darwin\n#elseif canImport(Glibc)\nimport Glibc\n#endif\nlet x = renamex_np\n"
        self.assertEqual(self.problems(f"{LIBRARY}/System/Rename.swift", text), [])

    def test_only_system_tests_can_set_up_native_fixtures(self):
        text = "#if os(Windows)\nimport WinSDK\n#endif\n"
        self.assertEqual(self.problems(f"{LIBRARY_TESTS}/System/Fixture.swift", text), [])
        self.assertIn("imports WinSDK", self.problems(f"{LIBRARY_TESTS}/Fixture.swift", text))
        self.assertIn("imports WinSDK", self.problems(f"{names.test_path('core')}/System/Fixture.swift", text))

    def test_an_apple_only_name_is_refused_outside_the_system_folder(self):
        found = self.problems(f"{LIBRARY}/Store.swift", "import Foundation\nfinal class S: ObservableObject {}\n")
        self.assertIn("uses ObservableObject", found)
        found = self.problems(f"{LIBRARY}/Trash.swift", "import Foundation\nfunc f(_ u: URL) throws {\n"
                                                          "    try FileManager.default.trashItem(at: u, resultingItemURL: nil)\n}\n")
        self.assertIn("uses trashItem", found)
        found = self.problems(f"{LIBRARY}/Open.swift", "import Foundation\nlet fd = Darwin.open(\"/\", 0)\n")
        self.assertIn("uses Darwin.open", found)

    def test_an_apple_name_in_a_string_is_text_unless_interpolated(self):
        text = ('import Foundation\nlet a = "NSWorkspace.shared.open(" + "Published"\n'
                'let b = """\n    NSImage\n    """\nlet c = "\\"NSImage\\""\n')
        self.assertEqual(self.problems(f"{LIBRARY}/Message.swift", text), [])
        found = self.problems(f"{LIBRARY}/Hidden.swift", 'import Foundation\nlet a = "\\(NSImage())"\n')
        self.assertIn("uses NSImage", found)
        self.assertIn("uses NSImage", self.problems(f"{LIBRARY}/Call.swift", 'import Foundation\nlet a = NSImage("x")\n'))

    def test_public_geometry_must_not_expose_core_graphics_aggregates(self):
        relative = f"{LIBRARY}/Geometry.swift"
        write(self.root, relative, """import Foundation
public extension Holder {
    var origin: CGPoint { .zero }
}
public let size = CGSize(width: 1, height: 1)
public func identity(
    _ bounds: CGRect
) -> CGRect { bounds }
""")
        found = core.check(self.root)
        for name in ("CGPoint", "CGSize", "CGRect"):
            self.assertTrue(any(f"Core Graphics aggregate {name}" in problem for problem in found), found)
        write(self.root, relative, 'import Foundation\n// CGPoint is not the API.\npublic let scale: CGFloat = 1\n')
        self.assertEqual(core.check(self.root), [])

    @unittest.skipUnless(sys.platform == "darwin", "The Release symbol graph uses the macOS SDK")
    def test_compiled_geometry_rejects_aliases_and_foundation_inference(self):
        source = self.root / "Geometry.swift"
        module = "GeometryFixture"
        source.write_text("""import Foundation
public typealias Bounds = CGRect
public let inferred = NSValue(rect: NSMakeRect(0, 0, 1, 1)).rectValue
public let scale: CGFloat = 1
""")
        def compile_module():
            subprocess.run(["swiftc", "-emit-module", "-module-name", module, str(source),
                            "-emit-module-path", str(self.root / f"{module}.swiftmodule")], check=True)
        compile_module()
        found = core.compiled_geometry(self.root, [module])
        self.assertTrue(any("Bounds" in error for error in found), found)
        self.assertTrue(any("inferred" in error for error in found), found)
        source.write_text("import Foundation\npublic let scale: CGFloat = 1\n")
        compile_module()
        self.assertEqual(core.compiled_geometry(self.root, [module]), [])

    def test_the_core_is_a_folder_except_a_resource_it_copies_as_written(self):
        library = names.MODULES["library"]
        def targets(**library_target):
            return [{"name": core.SYSTEM_SHIM, "type": "regular", "path": names.path("cSystem")},
                    {"name": names.CORE, "type": "regular", "path": names.path("core"), "dependencies": [],
                     "settings": [{"kind": {"swiftLanguageMode": {"_0": "6"}}}]},
                    {"name": library["name"], "type": "regular", "path": library["path"],
                     "dependencies": [{"byName": [names.CORE, None]}],
                     "settings": [{"kind": {"swiftLanguageMode": {"_0": "6"}}}], **library_target}]
        copy = [{"path": "Resources/Strings.xcstrings", "rule": {"copy": {}}}, {"path": "Resources", "rule": {"process": {}}}]
        self.assertEqual(core.check_targets(targets(exclude=["Resources/Strings.xcstrings"], resources=copy)), [])
        refused = f"Package.swift: {library['name']} lists files; the core is a folder"
        self.assertEqual(core.check_targets(targets(exclude=["Legacy/Old.swift"], resources=copy)), [refused])
        hidden = [{"path": "Legacy/Old.swift", "rule": {"copy": {}}}]
        self.assertEqual(core.check_targets(targets(exclude=["Legacy/Old.swift"], resources=hidden)), [refused])
        self.assertEqual(core.check_targets(targets(sources=["A.swift"])), [refused])
        wrong_platform = targets()
        wrong_platform[-1]["dependencies"].append({"byName": [core.SYSTEM_SHIM, None]})
        self.assertEqual(core.check_targets(wrong_platform),
                         [f"Package.swift: {core.SYSTEM_SHIM} is a Linux-only system shim"])

    def test_the_c_shim_is_only_imported_in_the_system_folder(self):
        import_shim = f"import {core.SYSTEM_SHIM}\n"
        self.assertIn(f"imports {core.SYSTEM_SHIM}", self.problems(f"{LIBRARY}/Art.swift", import_shim))
        self.assertEqual(self.problems(f"{LIBRARY}/System/Rename.swift", import_shim), [])

    def test_windows_may_not_hide_a_target_or_its_tests(self):
        for expression in ("os(Windows)", "!os(Windows)", "canImport(WinSDK)", "canImport(ucrt)"):
            with self.subTest(expression=expression):
                self.assertTrue(core.manifest_conditions(f"#if {expression}\n#endif"))
        self.assertEqual(core.manifest_conditions("#if os(macOS)\n#endif\n// #if os(Windows)\n"), [])

    def test_foundation_networking_is_the_only_conditional_import(self):
        text = "import Foundation\n#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\n"
        self.assertEqual(self.problems(f"{LIBRARY}/Net.swift", text), [])
        found = self.problems(f"{LIBRARY}/Other.swift", "#if canImport(UIKit)\nimport UIKit\n#endif\n")
        self.assertIn("imports UIKit", found)

    def test_a_core_test_may_use_xctest_but_not_appkit(self):
        self.assertEqual(self.problems(f"{LIBRARY_TESTS}/ATests.swift", "import XCTest\n@testable import OortLibrary\n"), [])
        self.assertIn("imports AppKit", self.problems(f"{LIBRARY_TESTS}/BTests.swift", "import XCTest\nimport AppKit\n"))

    def test_a_nonportable_import_fails_the_gate(self):
        relative = f"{LIBRARY}/Old.swift"
        write(self.root, relative, "import Combine\n")
        self.assertTrue(any("imports Combine" in line for line in core.check(self.root)))
        write(self.root, relative, "import Foundation\n")
        self.assertEqual(core.check(self.root), [])

    def test_repository_holds_its_core(self):
        self.assertEqual(core.check_manifest(ROOT) + core.check(ROOT), [])


if __name__ == "__main__":
    unittest.main()

"""Exercise update archive and rollback checkpoint validation."""
import hashlib
import os
import pathlib
import plistlib
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
import zlib


SCRIPTS = pathlib.Path(__file__).resolve().parents[2]
SCRIPT = SCRIPTS / "validate_update.py"


class UpdateArchiveTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.archive = pathlib.Path(self.temp.name) / "update.zip"

    def check(self):
        return subprocess.run([sys.executable, "-I", "-B", str(SCRIPT), str(self.archive)],
                              capture_output=True).returncode

    def make_archive(self, extras=()):
        with zipfile.ZipFile(self.archive, "w") as archive:
            archive.writestr("Oort NX.app/Contents/Info.plist", "synthetic")
            archive.writestr("Oort NX.app/Contents/MacOS/Oort NX", "synthetic")
            for name, content in extras:
                archive.writestr(name, content)

    def test_accepts_app_and_internal_runtime_symlink(self):
        link = zipfile.ZipInfo("Oort NX.app/Contents/Resources/Runtime/python/bin/python3")
        link.create_system = 3
        link.external_attr = (0o120777 << 16)
        self.make_archive([(link, "python3.14"),
                           ("Oort NX.app/Contents/Resources/Runtime/python/bin/python3.14", "synthetic")])
        self.assertEqual(self.check(), 0)

    def test_rejects_traversal_absolute_and_other_roots(self):
        for path in ["../escape", "/tmp/escape", "Oort NX.app/../../escape", "Other.app/file"]:
            with self.subTest(path=path):
                self.make_archive([(path, "synthetic")])
                self.assertNotEqual(self.check(), 0)

    def test_rejects_escaping_symlink_and_entries_below_symlink(self):
        link = zipfile.ZipInfo("Oort NX.app/Contents/link")
        link.create_system = 3
        link.external_attr = (0o120777 << 16)
        for target, extras in [("../../outside", []), ("Resources", [("Oort NX.app/Contents/link/file", "data")])]:
            with self.subTest(target=target):
                self.make_archive([(link, target)] + extras)
                self.assertNotEqual(self.check(), 0)

    def test_rejects_case_colliding_entries(self):
        self.make_archive([("Oort NX.app/Contents/info.plist", "collision")])
        self.assertNotEqual(self.check(), 0)

    def test_rejects_unicode_equivalent_entries(self):
        self.make_archive([("Oort NX.app/Contents/caf\u00e9.txt", "first"),
                           ("Oort NX.app/Contents/cafe\u0301.txt", "collision")])
        self.assertNotEqual(self.check(), 0)

    def test_rejects_local_header_with_different_filename(self):
        self.make_archive()
        data = bytearray(self.archive.read_bytes())
        # Change only the local header's filename; the central directory still looks valid.
        offset = data.index(b"Oort NX.app/Contents/Info.plist")
        data[offset] = ord("Z")
        self.archive.write_bytes(data)
        self.assertNotEqual(self.check(), 0)

    def test_rejects_declared_expansion_above_two_gibibytes(self):
        self.make_archive()
        data = bytearray(self.archive.read_bytes())
        offset = data.index(b"PK\x01\x02")
        struct.pack_into("<I", data, offset + 24, 2_147_483_649)
        self.archive.write_bytes(data)
        self.assertNotEqual(self.check(), 0)

    def test_rejects_forged_size_and_prefix_crc(self):
        with zipfile.ZipFile(self.archive, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            archive.writestr("Oort NX.app/Contents/Info.plist", "synthetic")
            archive.writestr("Oort NX.app/Contents/MacOS/Oort NX", "synthetic")
            archive.writestr("Oort NX.app/Contents/big", b"x" * 1_048_576)
        data = bytearray(self.archive.read_bytes())
        with zipfile.ZipFile(self.archive) as archive:
            local = archive.getinfo("Oort NX.app/Contents/big").header_offset
        central = data.index(b"PK\x01\x02", data.index(b"PK\x01\x02") + 1)
        central = data.index(b"PK\x01\x02", central + 1)
        struct.pack_into("<I", data, local + 22, 1)
        struct.pack_into("<I", data, central + 24, 1)
        struct.pack_into("<I", data, local + 14, zlib.crc32(b"x"))
        struct.pack_into("<I", data, central + 16, zlib.crc32(b"x"))
        self.archive.write_bytes(data)
        self.assertNotEqual(self.check(), 0)

    # Update files with corrupted bytes could pass validation when their sizes still match.
    def test_rejects_wrong_crc_with_correct_sizes(self):
        self.make_archive()
        self.assertEqual(self.check(), 0)
        with zipfile.ZipFile(self.archive) as archive:
            entry = archive.getinfo("Oort NX.app/Contents/Info.plist")
        data = bytearray(self.archive.read_bytes())
        central = data.index(b"PK\x01\x02")
        struct.pack_into("<I", data, entry.header_offset + 14, entry.CRC ^ 1)
        struct.pack_into("<I", data, central + 16, entry.CRC ^ 1)
        self.archive.write_bytes(data)
        for args in ((), (str(self.archive.with_name("unpacked")),)):
            with self.subTest(extract=bool(args)):
                result = subprocess.run([sys.executable, "-I", "-B", str(SCRIPT), str(self.archive), *args],
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, 1)
                self.assertIn("The update archive could not be verified.", result.stderr)

    def test_extraction_preserves_executable_and_relative_link(self):
        executable = zipfile.ZipInfo("Oort NX.app/Contents/MacOS/helper")
        executable.create_system = 3
        executable.external_attr = (0o100755 << 16)
        link = zipfile.ZipInfo("Oort NX.app/Contents/MacOS/helper-link")
        link.create_system = 3
        link.external_attr = (0o120777 << 16)
        self.make_archive([(executable, "synthetic helper"), (link, "helper")])
        target = pathlib.Path(self.temp.name) / "unpacked"
        result = subprocess.run([sys.executable, "-I", "-B", str(SCRIPT), str(self.archive), str(target)],
                                capture_output=True)
        self.assertEqual(result.returncode, 0)
        helper = target / "Oort NX.app/Contents/MacOS/helper"
        self.assertTrue(helper.stat().st_mode & 0o100)
        self.assertTrue(helper.with_name("helper-link").is_symlink())

    def test_rejects_invalid_zip(self):
        self.archive.write_bytes(b"not an archive")
        self.assertNotEqual(self.check(), 0)


@unittest.skipUnless(all(hasattr(os, name) for name in ("O_NOFOLLOW", "O_NONBLOCK", "fchmod")),
                     "checkpoint extractor uses POSIX file operations")
class DowngradeCheckpointExtractionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.source = self.root / "checkpoint.plist"
        self.destination = self.root / "extracted"
        content = b"fixture settings"
        self.item = {"data": content, "sha256": hashlib.sha256(content).digest()}

    def extract(self, files):
        self.source.write_bytes(plistlib.dumps({"generation": 1, "files": files}))
        return subprocess.run([sys.executable, "-I", "-B", str(SCRIPTS / "extract_downgrade_checkpoint.py"),
                               str(self.source), str(self.destination)], capture_output=True, text=True)

    # A rollback copy could use a parent path component rather than a canonical file name.
    def test_rejects_parent_component_before_creating_destination(self):
        sentinel = self.root / "settings.json"
        sentinel.write_bytes(b"live settings")
        result = self.extract({"nested/../settings.json": self.item})
        self.assertIn("chemin invalide", result.stderr)
        self.assertEqual(result.returncode, 1)
        self.assertFalse(self.destination.exists())
        self.assertEqual(sentinel.read_bytes(), b"live settings")
        result = self.extract({"nested/settings.json": self.item})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.destination / "nested/settings.json").read_bytes(), self.item["data"])

    # A rollback copy with altered settings could be unpacked as if it were intact.
    def test_rejects_changed_bytes_before_creating_destination(self):
        result = self.extract({"settings.json": self.item | {"data": b"altered settings"}})
        self.assertIn("empreinte invalide", result.stderr)
        self.assertEqual(result.returncode, 1)
        self.assertFalse(self.destination.exists())
        result = self.extract({"settings.json": self.item})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.destination / "settings.json").read_bytes(), self.item["data"])


if __name__ == "__main__":
    unittest.main()

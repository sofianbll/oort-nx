import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("compare", Path(__file__).with_name("compare.py"))
compare = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compare)


class CompareChecks(unittest.TestCase):
    def test_absence_is_not_a_match(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "steam").mkdir()
            (root / "steam.log").write_text("END 0 failures\nSHOTS []\n")
            with self.assertRaises(ValueError):
                compare.read_run(root, "steam")

    def test_missing_png_is_not_a_match(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "sans-steam").mkdir()
            names = sorted(compare.COMMON)
            facts = ["before-continue", "after-continue", "after-continue-off",
                     "settings-switched", "clear-cancelled", "programs-opens", "escape"]
            lines = [f"SNAPSHOT {name} []" for name in names]
            lines += [f"FACT {name} {{}}" for name in facts]
            lines += ["SHOTS " + json.dumps(names), "END 0 failures"]
            (root / "sans-steam.log").write_text("\n".join(lines))
            for name in names[:-1]:
                (root / "sans-steam" / f"{name}.png").write_bytes(b"fixture")
            with self.assertRaises(ValueError):
                compare.read_run(root, "sans-steam")


if __name__ == "__main__":
    unittest.main()

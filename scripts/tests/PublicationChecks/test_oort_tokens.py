import importlib.util
import json
from pathlib import Path
import shutil
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("generate_oort_tokens", ROOT / "scripts/generate_oort_tokens.py")
GEN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(GEN)


class OortTokenTests(unittest.TestCase):
    def copy(self, root):
        for relative in (GEN.SOURCE, GEN.SWIFT, GEN.CSS, GEN.PALETTES):
            target = root / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / relative, target)

    def test_generated_outputs_are_deterministic_and_stale_is_refused(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self.copy(root)
            GEN.generate(root, check=False)
            for relative in (GEN.SWIFT, GEN.CSS, GEN.PALETTES):
                path = root / relative
                self.assertEqual(path.read_bytes(), (ROOT / relative).read_bytes())
                original = path.read_text()
                path.write_text(original.replace('"focus": 16777215', '"focus": 2') if relative == GEN.PALETTES else "stale")
                with self.assertRaisesRegex(ValueError, "Stale output"):
                    GEN.generate(root, check=True)
                self.assertNotEqual(path.read_text(), original)
                path.write_text(original)

    def test_low_contrast_is_refused_before_either_output_is_written(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self.copy(root)
            path = root / GEN.SOURCE
            data = json.loads(path.read_text())
            data["color"]["ink"]["$value"] = "{color.glass}"
            path.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, "Contrast ink / glass: 1.00:1 < 4.5:1"):
                GEN.generate(root, check=False)
            for output in (GEN.SWIFT, GEN.CSS, GEN.PALETTES):
                self.assertEqual((root / output).read_bytes(), (ROOT / output).read_bytes())

    def test_the_css_holds_the_same_values(self):
        resolved = GEN.tokens(json.loads((ROOT / GEN.SOURCE).read_text()))
        text = GEN.css(resolved)
        for line in ("--space-medium: calc(16 * var(--u));", "--radius-card: calc(16 * var(--u));", "--text-text: calc(19 * var(--u));",
                     "--motion-move: 280ms;", "--alpha-muted: 0.6;", "--status-danger: #FF6B6B;", "--effect-panel-blur-points: 10px;"):
            self.assertIn(line, text)

    def test_the_typeface_weights_and_features_are_tokens(self):
        resolved = GEN.tokens(json.loads((ROOT / GEN.SOURCE).read_text()))
        self.assertEqual(resolved["font.sans"], ("fontFamily", ("Geist", "system-ui", "sans-serif")))
        text = GEN.css(resolved)
        for line in ('--font-sans: Geist, system-ui, sans-serif;', '--font-mono: "Geist Mono", ui-monospace, monospace;',
                     "--weight-semibold: 600;", '--feature-figures-tabular: "tnum";', '--feature-slashed-zero: "ss09";', '--feature-distinct-l: "ss03";'):
            self.assertIn(line, text)
        swift = GEN.swift(resolved)
        for line in ('public static let sans: String = "Geist"', "public static let regular: Int = 400",
                     'public static let figuresTabular: String = "tnum"', 'public static let slashedZero: String = "ss09"'):
            self.assertIn(line, swift)

    def test_a_bad_typeface_weight_or_feature_is_refused(self):
        for group, name, value, message in (("font", "sans", [], "font family names"), ("font", "sans", ["Geist;"], "font family names"),
                                           ("weight", "regular", 0, "font weight"), ("weight", "regular", "bold", "font weight"),
                                           ("feature", "fractions", "fraction", "OpenType feature tag")):
            data = json.loads((ROOT / GEN.SOURCE).read_text())
            data[group][name] = {"$value": value}
            with self.assertRaisesRegex(ValueError, message):
                GEN.tokens(data)

    def test_legacy_palettes_remain_untouched(self):
        source = json.loads((ROOT / GEN.SOURCE).read_text())
        actual = (ROOT / GEN.PALETTES).read_text()
        replacement = GEN.palettes(GEN.tokens(source), actual)
        self.assertEqual(json.loads(actual)[1:], json.loads(replacement)[1:])

    def test_shared_screen_key_uses_mac_palette_contrast(self):
        resolved = GEN.tokens(json.loads((ROOT / GEN.SOURCE).read_text()))
        catalog = json.loads((ROOT / GEN.PALETTES).read_text())
        colors = dict(zip((p["id"] for p in catalog), GEN.palette_styles(resolved, catalog)))
        self.assertIn("--screen-key: #286DF5;", colors["catppuccin-latte"])
        self.assertIn("--on-screen-key: #000000;", colors["catppuccin-latte"])
        self.assertIn("--key: #1D62EB;", colors["catppuccin-latte"])


if __name__ == "__main__":
    unittest.main()

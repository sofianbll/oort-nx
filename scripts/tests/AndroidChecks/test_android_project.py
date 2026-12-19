"""What can be checked about the Android project without a compiler or an SDK. None of this replaces a build."""
import json
import re
import runpy
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[3]
ANDROID = ROOT / "android"
MAIN = ANDROID / "app/src/main"
KOTLIN = sorted((ANDROID / "app/src").rglob("*.kt"))
BASE = "io/github/sofianbll/oortnx"


def strings(path):
    return {s.get("name"): s.text for s in ET.parse(path).getroot().iter("string")}


def code_without_text(source):
    """The Kotlin source with comments, strings and character literals blanked, to count brackets."""
    source = re.sub(r'"""(?:.|\n)*?"""', '""', source)
    source = re.sub(r"/\*(?:.|\n)*?\*/", "", source)
    source = re.sub(r"//[^\n]*", "", source)
    source = re.sub(r"'(?:\\.|[^'\\])'", "''", source)
    return re.sub(r'"(?:\\.|\$\{[^}]*\}|[^"\\\n])*"', '""', source)


class AndroidProject(unittest.TestCase):
    def test_touch_targets_exclude_only_the_scroll_viewport_edge(self):
        screen = runpy.run_path(str(ANDROID / "tools/emulator_check.py"))["screen"]
        env = screen.__globals__
        env["shell"] = Mock(return_value="Physical density: 420")
        env["shot"] = Mock()
        env["adb"] = Mock(return_value=f"""
            <hierarchy><node bounds="[0,0][1080,2650]">
              <node scrollable="true" bounds="[52,317][1028,1800]">
                <node package="{env['PACKAGE']}" clickable="true" text="Clipped" bounds="[52,317][1028,440]"/>
                <node package="{env['PACKAGE']}" clickable="true" text="Crosses top" bounds="[52,254][1028,323]"/>
                <node package="{env['PACKAGE']}" clickable="true" text="Too short" bounds="[52,490][1028,613]"/>
                <node package="{env['PACKAGE']}" clickable="true" text="Full size" bounds="[52,650][1028,776]"/>
                <node package="{env['PACKAGE']}" clickable="true" text="Crosses bottom" bounds="[52,1750][1028,1853]"/>
              </node>
            </node></hierarchy>""")
        screen()
        self.assertEqual(env["small"], {"Too short": "372x47 dp"})

    def test_both_languages_have_the_same_strings(self):
        english, french = strings(MAIN / "res/values/strings.xml"), strings(MAIN / "res/values-fr/strings.xml")
        self.assertEqual(sorted(english), sorted(french))

    def test_format_arguments_match_between_languages(self):
        english, french = strings(MAIN / "res/values/strings.xml"), strings(MAIN / "res/values-fr/strings.xml")
        for name in english:
            self.assertEqual(sorted(re.findall(r"%\d\$[sd]", english[name])), sorted(re.findall(r"%\d\$[sd]", french[name])), name)

    def test_every_string_the_code_uses_exists(self):
        known = set(strings(MAIN / "res/values/strings.xml"))
        used = {m for f in KOTLIN for m in re.findall(r"R\.string\.(\w+)", f.read_text())}
        self.assertEqual(used - known, set())

    def test_no_string_is_left_unused(self):
        known = set(strings(MAIN / "res/values/strings.xml"))
        used = {m for f in KOTLIN for m in re.findall(r"R\.string\.(\w+)", f.read_text())}
        self.assertEqual(known - used - {"app_name"}, set(), "remove or use these")

    def test_every_resource_the_xml_names_exists(self):
        colors = set(re.findall(r'name="(\w+)"', (MAIN / "res/values/oort_colors.xml").read_text()))
        drawables = {p.stem for p in (MAIN / "res/drawable").glob("*.xml")}
        mipmaps = {p.stem for p in (MAIN / "res/mipmap-anydpi").glob("*.xml")}
        styles = set(re.findall(r'style name="([\w.]+)"', (MAIN / "res/values/themes.xml").read_text()))
        for path in MAIN.rglob("*.xml"):
            for kind, name in re.findall(r"@(color|drawable|mipmap|style|string)/([\w.]+)", path.read_text()):
                known = {"color": colors, "drawable": drawables, "mipmap": mipmaps, "style": styles,
                         "string": set(strings(MAIN / "res/values/strings.xml"))}[kind]
                self.assertIn(name, known, f"{path.name}: @{kind}/{name}")

    def test_the_launcher_asks_android_for_nothing(self):
        manifest = (MAIN / "AndroidManifest.xml").read_text()
        # The comment says what is absent; only the elements count.
        elements = re.sub(r"<!--(?:.|\n)*?-->", "", manifest)
        self.assertNotIn("uses-permission", elements)
        self.assertNotIn("INTERNET", elements)
        self.assertNotIn("QUERY_ALL_PACKAGES", elements)
        self.assertNotIn("MANAGE_EXTERNAL_STORAGE", elements)
        self.assertIn('android:allowBackup="false"', elements)

    def test_the_code_asks_for_no_network_api(self):
        for f in KOTLIN:
            self.assertNotRegex(f.read_text(), r"java\.net\.|HttpURLConnection|okhttp|android\.net\.http", f.name)

    def test_packages_follow_the_folders(self):
        for f in KOTLIN:
            declared = re.search(r"^package ([\w.]+)", f.read_text(), re.M).group(1)
            self.assertTrue(f.parent.as_posix().endswith(declared.replace(".", "/")), f"{f}: {declared}")

    def test_brackets_balance_in_every_kotlin_file(self):
        for f in KOTLIN:
            code = code_without_text(f.read_text())
            for open_, close in ("()", "{}", "[]"):
                self.assertEqual(code.count(open_), code.count(close), f"{f.name}: {open_}{close}")

    def test_the_manifest_and_the_build_agree_on_the_namespace(self):
        build = (ANDROID / "app/build.gradle.kts").read_text()
        self.assertIn('namespace = "io.github.sofianbll.oortnx"', build)
        self.assertTrue((ANDROID / "app/src/main/kotlin" / BASE / "MainActivity.kt").exists())
        self.assertIn('android:name=".MainActivity"', (MAIN / "AndroidManifest.xml").read_text())

    def test_alpha_2_build_workflow_probe_and_readme_agree(self):
        version = "0.1.0-alpha.2"
        build = (ANDROID / "app/build.gradle.kts").read_text()
        with self.subTest("APK metadata"):
            self.assertRegex(build, r"(?m)^\s*versionCode = 2\s*$")
            self.assertIn(f'versionName = "{version}"', build)
        with self.subTest("CI test APK filename"):
            workflow = (ROOT / ".github/workflows/ci-mobile.yml").read_text()
            filenames = re.findall(r"(?m)^\s+APK:\s+(\S+)$", workflow)
            self.assertEqual(filenames, [f"Oort-NX-Android-{version}-unsigned.apk"])
        with self.subTest("emulator check"):
            emulator = (ANDROID / "tools/emulator_check.py").read_text()
            self.assertIn(f'ALPHA_VERSION = "{version}"', emulator)
            self.assertIn('ALPHA_VERSION_CODE = "2"', emulator)
        with self.subTest("README"):
            self.assertIn(f"`{version}`", (ANDROID / "README.md").read_text())

    def test_the_licences_in_the_app_are_the_repositorys(self):
        texts = MAIN / "assets/licences"
        self.assertEqual((texts / "oort-nx.txt").read_bytes(), (ANDROID.parent / "LICENSE").read_bytes())
        self.assertEqual((texts / "notices.txt").read_bytes(), (ANDROID / "NOTICE.md").read_bytes())
        self.assertIn("Version 2.0, January 2004", (texts / "apache-2.0.txt").read_text())
        named = set(re.findall(r'\w+\("([\w.-]+\.txt)"', (ANDROID / "app/src/main/kotlin" / BASE / "ui/Rows.kt").read_text()))
        self.assertEqual(named, {p.name for p in texts.iterdir()})

    def test_the_credits_are_the_shared_ones(self):
        source = json.loads((ROOT / "design/credits.json").read_text())
        source["credits"] = [credit for credit in source["credits"] if not credit.get("noticeOnly")]
        self.assertEqual(json.loads((MAIN / "assets/credits.json").read_text()), source)
        state = (ANDROID / "app/src/main/kotlin" / BASE / "ui/AppState.kt").read_text()
        for credit in source["credits"]:
            icon = credit.get("icon", {})
            if icon.get("allowed") and ("android" in credit["systems"] or credit["id"] in source["base"]) and icon["asset"] in {"arcane", "selene", "playnite"}:
                self.assertIn(f"R.drawable.credit_{icon['asset']}", state)
                self.assertTrue((MAIN / f"res/drawable-nodpi/credit_{icon['asset']}.png").exists())

    def test_the_icon_is_the_apps_mark(self):
        svg = (ROOT / "design/Icons/AppIcon.icon/Assets/glyph.svg").read_text()
        icon = (MAIN / "res/drawable/ic_launcher_foreground.xml").read_text()
        self.assertEqual(len(re.findall(r"M[-\d.]+,", icon)), svg.count("<circle") + 1)
        self.assertEqual(icon.upper().count("F4CE8E"), 1)

    def test_the_sun_is_gold_in_one_place_in_the_code(self):
        hits = [f.name for f in KOTLIN if "F4CE8E" in f.read_text().upper()]
        self.assertEqual(hits, ["CloudBackdrop.kt"])


class OortCloud(unittest.TestCase):
    MODULE = ANDROID / "cloud/src"

    def test_both_languages_have_the_same_strings_and_french_says_tu(self):
        for root in (self.MODULE / "main/res", MAIN / "res"):
            english, french = strings(root / "values/strings.xml"), strings(root / "values-fr/strings.xml")
            self.assertEqual(sorted(english), sorted(french))
            for name, text in french.items():
                self.assertNotRegex(text, r"(?i)\b(vous|votre|vos)\b|\b(?!chez|assez)\w+ez\b", name)

    def test_only_the_companion_holds_the_network(self):
        self.assertNotIn("project(", re.sub(r"//.*", "", (ANDROID / "app/build.gradle.kts").read_text()))
        self.assertIn("android.permission.INTERNET", (ANDROID / "drive/src/main/AndroidManifest.xml").read_text())
        self.assertNotIn("MANAGE_EXTERNAL_STORAGE", (self.MODULE / "main/AndroidManifest.xml").read_text())

    def test_real_companion_variants_cannot_be_built(self):
        build = (ANDROID / "cloud/build.gradle.kts").read_text()
        self.assertIn('if (variant.buildType != "check") variant.enable = false', build)
        self.assertIn('applicationIdSuffix = ".check"', build)
        package = re.search(r'applicationId = "([^"]+)"', build)[1] + ".check"
        self.assertIn(f'<package android:name="{package}"', (MAIN / "AndroidManifest.xml").read_text())
        self.assertIn(f'MODULE = "{package}"', (MAIN / "kotlin" / BASE / "core/CloudClient.kt").read_text())
        self.assertIn(f'CLOUD = "{package}"', (ANDROID / "tools/cloud_check.py").read_text())
        self.assertIn('android:authorities="${applicationId}"', (self.MODULE / "main/AndroidManifest.xml").read_text())
        for f in (self.MODULE / "check").rglob("*.kt"):
            urls = re.findall(r"https?://([^\"/\s]+)", f.read_text())
            self.assertEqual(urls, ["127.0.0.1:8799"])

    def test_every_exported_door_checks_who_asks(self):
        for name in ("CloudProvider", "StepActivity"):
            self.assertIn("CloudGuard.allows", next((self.MODULE / "main").rglob(name + ".kt")).read_text())
        exported = re.findall(r'android:name="(\.\w+)"[^>]*android:exported="true"', (self.MODULE / "main/AndroidManifest.xml").read_text())
        self.assertEqual(sorted(exported), [".CloudProvider", ".StepActivity"])


if __name__ == "__main__":
    unittest.main()

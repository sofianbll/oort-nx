"""Every rule of check_code_rules.py must find a bad change and accept its good twin, at both levels.

The trees are synthetic; the real tree is checked by `scripts/check code-rules` itself.
"""
import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))
sys.dont_write_bytecode = True
import check_code_rules as rules  # noqa: E402

FILE = "core/OortLibrary/Sample.swift"


class Case(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="oort-code-rules-"))
        self.addCleanup(shutil.rmtree, self.root)
        patched = mock.patch.dict(os.environ)
        patched.start()
        self.addCleanup(patched.stop)
        os.environ.pop("GITHUB_ACTIONS", None)  # the annotation format of CI is not what these tests read
        self.debt({})

    def debt(self, files, level="warning", zero=()):
        path = self.root / rules.DEBT
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"level": level, "zero": list(zero), "files": files}), encoding="utf-8")

    def write(self, text, relative=FILE):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def run_check(self, *args):
        """(exit code, stderr) of the check on the synthetic tree."""
        errors = io.StringIO()
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(errors):
            code = rules.main(["--root", str(self.root), *args])
        return code, errors.getvalue()

    def rules_found(self, text):
        found, _, _ = rules.scan_file(text)
        return sorted({rule for rule, *_ in found})


class Counting(Case):
    def test_each_countable_rule_finds_its_pattern(self):
        for text, rule in [
            ("let a = try? f()", "try-optional"),
            ("let a: [String: Any] = [:]", "any-dictionary"),
            ("let a = try JSONSerialization.data(withJSONObject: x)", "json-serialization"),
            ("class Model {}", "class-not-final"),
            ("@MainActor\nclass Model: NSObject {}", "class-not-final"),
            ("struct Box: @unchecked Sendable {}", "unchecked-sendable"),
            ("let lock = NSLock()", "lock"),
            ("nonisolated(unsafe) var cache = 0", "unsafe-isolation"),
        ]:
            with self.subTest(rule=rule):
                self.assertEqual(self.rules_found(text), [rule])

    def test_the_good_twin_of_each_is_accepted(self):
        for text in [
            "let a = try f()\nlet b = Result { try f() }",
            "final class Model {}\npublic final class Open {}\n@MainActor final class Main {}",
            "struct Box: Sendable {}\nactor Cache {}",
            "class func make() {}\nstatic var x = 0\nlet pair: [String: String] = [:]\nlet decoded = try JSONDecoder().decode(T.self, from: d)",
        ]:
            with self.subTest(text=text):
                self.assertEqual(self.rules_found(text), [])

    def test_comments_and_strings_do_not_count(self):
        self.assertEqual(self.rules_found('// try? f() and NSLock\nlet s = "try? JSONSerialization class X"\n/* NSLock */'), [])

    def test_a_note_with_a_reason_on_the_line_or_above_justifies_the_occurrence(self):
        self.assertEqual(self.rules_found("let a = try? f() // ignored: a missing cache is normal"), [])
        self.assertEqual(self.rules_found("// ignored: a missing cache is normal\nlet a = try? f()"), [])
        self.assertEqual(self.rules_found("// allowed: the engine's C callback needs it\nlet lock = NSLock()"), [])
        self.assertEqual(self.rules_found("// allowed: subclassed by the tile layers\nclass Base {}"), [])

    def test_a_note_without_reason_or_of_the_wrong_kind_does_not(self):
        self.assertEqual(self.rules_found("let a = try? f() // ignored:"), ["try-optional"])
        self.assertEqual(self.rules_found("let a = try? f() // allowed: no"), ["try-optional"])
        self.assertEqual(self.rules_found("// ignored: x because\n\nlet a = try? f()"), ["try-optional"])
        self.assertEqual(self.rules_found("let lock = NSLock() // ignored: the wrong word here"), ["lock"])

    def test_the_notes_are_counted_apart(self):
        _, _, noted = rules.scan_file("// ignored: reason here\nlet a = try? f()\nlet b = try? g()")
        self.assertEqual(noted["try-optional"], 1)


class Advice(Case):
    def advice(self, text):
        return sorted({rule for rule, *_ in rules.scan_file(text)[1]})

    def test_an_optional_flag_and_three_flags_are_reported(self):
        self.assertEqual(self.advice("struct S {\n let ok: Bool?\n}"), ["state-flags"])
        self.assertEqual(self.advice("struct S {\n var a = false\n var b: Bool\n var c: Bool = true\n}"), ["state-flags"])

    def test_two_flags_a_computed_flag_and_local_view_state_are_not(self):
        self.assertEqual(self.advice("struct S {\n var a = false\n var b: Bool\n var c: Bool { a }\n}"), [])
        self.assertEqual(self.advice("struct V: View {\n @State var a = false\n @State var b = false\n @State var c = false\n}"), [])

    def test_a_default_case_is_reported_and_never_counted(self):
        found, advice, _ = rules.scan_file("switch x {\ncase .a: break\ndefault: break\n}")
        self.assertEqual((found, [rule for rule, *_ in advice]), ([], ["default-case"]))


class Levels(Case):
    def test_at_the_warning_level_a_new_occurrence_warns_and_never_fails(self):
        self.write("let a = try? f()")
        code, errors = self.run_check()
        self.assertEqual(code, 0)
        self.assertIn("warning", errors)
        self.assertIn("try-optional", errors)
        self.assertIn(f"{FILE}:1", errors)

    def test_at_the_ratchet_level_the_same_occurrence_fails_on_purpose(self):
        self.write("let a = try? f()")
        self.debt({}, level="ratchet")
        code, errors = self.run_check()
        self.assertEqual(code, 1)
        self.assertIn("error", errors)

    def test_the_level_can_be_forced_from_the_command_line(self):
        self.write("let a = try? f()")
        self.assertEqual(self.run_check("--level", "ratchet")[0], 1)

    def test_known_debt_passes_at_the_ratchet_level(self):
        self.write("let a = try? f()\nlet b = try? g()")
        self.debt({"try-optional": {FILE: 2}}, level="ratchet")
        self.assertEqual(self.run_check(), (0, ""))

    def test_one_more_occurrence_than_the_debt_fails_and_one_fewer_asks_for_a_lower_debt(self):
        self.debt({"try-optional": {FILE: 2}}, level="ratchet")
        self.write("let a = try? f()\nlet b = try? g()\nlet c = try? h()")
        code, errors = self.run_check()
        self.assertEqual(code, 1)
        self.assertIn(f"{FILE}:3", errors)
        self.write("let a = try? f()")
        code, errors = self.run_check()
        self.assertEqual(code, 1)
        self.assertIn("lower the debt", errors)

    def test_a_note_turns_a_new_occurrence_into_a_pass(self):
        self.write("let a = try? f() // ignored: a missing cache is normal")
        self.debt({}, level="ratchet")
        self.assertEqual(self.run_check(), (0, ""))

    def test_a_file_the_debt_does_not_know_starts_at_zero_and_a_zero_module_stays_there(self):
        self.write("let a = try? f()", "core/OortCore/New.swift")
        self.debt({"try-optional": {"core/OortCore/New.swift": 1}}, level="ratchet", zero=["core/OortCore"])
        code, errors = self.run_check()
        self.assertEqual(code, 1)
        self.assertIn("core/OortCore/New.swift:1", errors)

    def test_prune_lowers_the_debt_and_never_raises_it(self):
        self.write("let a = try? f()")
        self.debt({"try-optional": {FILE: 5}, "lock": {FILE: 3}})
        self.assertEqual(self.run_check("--prune")[0], 0)
        self.assertEqual(json.loads((self.root / rules.DEBT).read_text())["files"], {"try-optional": {FILE: 1}})
        self.write("let a = try? f()\nlet b = try? f()")
        self.run_check("--prune")
        self.assertEqual(json.loads((self.root / rules.DEBT).read_text())["files"], {"try-optional": {FILE: 1}})

    def test_freeze_writes_the_debt_once(self):
        self.write("let a = try? f()")
        self.assertEqual(self.run_check("--freeze")[0], 0)
        self.assertEqual(json.loads((self.root / rules.DEBT).read_text())["files"], {"try-optional": {FILE: 1}})
        self.write("let a = try? f()\nlet b = try? f()")
        self.assertEqual(self.run_check("--freeze")[0], 2)

    def test_a_bad_level_is_refused(self):
        self.debt({}, level="soon")
        with self.assertRaises(SystemExit):
            self.run_check()


class Untyped(unittest.TestCase):
    def found(self, path, text):
        return rules.untyped_throws({path: {1: text}})

    def test_a_new_untyped_throws_in_the_core_is_found(self):
        for text in ["func load() throws -> Int {", "    func load() async throws {", "init(data: Data) throws {",
                     "func read() throws", ") throws -> Int {"]:
            with self.subTest(text=text):
                self.assertEqual(len(self.found("core/OortCore/A.swift", text)), 1)

    def test_typed_throws_other_folders_closures_and_comments_are_not(self):
        self.assertEqual(self.found("core/OortLibrary/A.swift", "func load() throws(LoadError) -> Int {"), [])
        self.assertEqual(self.found("core/OortLibrary/A.swift", "func load() async throws(any Error) {"), [])
        self.assertEqual(self.found("apps/mac/OortMac/A.swift", "func load() throws {"), [])
        self.assertEqual(self.found("core/Tests/OortLibraryTests/A.swift", "func load() throws {"), [])
        self.assertEqual(self.found("core/OortCore/A.swift", "let run: () throws -> Void"), [])
        self.assertEqual(self.found("core/OortCore/A.swift", "// func load() throws {"), [])


class Base(Case):
    """The pull-request checks, on a real Git repository."""

    def git(self, *args):
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args], cwd=self.root, check=True,
                       capture_output=True)

    def setUp(self):
        super().setUp()
        self.git("init", "-q", "-b", "main")
        self.write("func old() throws {}\nlet a = try? f()\n")
        self.debt({"try-optional": {FILE: 1}})
        self.git("add", ".")
        self.git("commit", "-q", "-m", "base")

    def test_only_the_lines_a_change_adds_are_judged_for_throws(self):
        self.assertEqual(self.run_check("--base", "HEAD", "--level", "ratchet"), (0, ""))
        self.write("func old() throws {}\nlet a = try? f()\nfunc added() throws -> Int { 1 }\n")
        code, errors = self.run_check("--base", "HEAD", "--level", "ratchet")
        self.assertEqual(code, 1)
        self.assertIn(f"{FILE}:3", errors)
        self.assertNotIn(f"{FILE}:1:", errors)

    def test_debt_that_grows_against_the_base_is_refused(self):
        self.write("func old() throws {}\nlet a = try? f()\nlet b = try? f()\n")
        self.debt({"try-optional": {FILE: 2}})
        code, errors = self.run_check("--base", "HEAD", "--level", "ratchet")
        self.assertEqual(code, 1)
        self.assertIn("grows from 1 to 2", errors)

    def test_debt_that_shrinks_against_the_base_passes(self):
        self.write("func old() throws {}\n")
        self.debt({})
        self.assertEqual(self.run_check("--base", "HEAD", "--level", "ratchet"), (0, ""))

    def test_a_base_without_a_debt_list_starts_the_list(self):
        self.git("rm", "-q", "--cached", rules.DEBT)
        self.git("commit", "-q", "-m", "no list")
        self.assertEqual(self.run_check("--base", "HEAD", "--level", "ratchet")[0], 0)


class RealRepository(unittest.TestCase):
    def test_the_debt_list_is_valid_at_the_level_the_documentation_names(self):
        data = rules.load_debt(ROOT)
        self.assertIn(data["level"], rules.LEVELS)
        self.assertTrue(set(data["files"]) <= set(rules.COUNTED) | {"class-not-final"})
        self.assertIn(data["level"], (ROOT / "docs/working-on-it/code-rules.md").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()

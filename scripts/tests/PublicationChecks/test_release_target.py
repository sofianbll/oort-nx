"""Preserve the old publication safeguards on CI artifact promotion, without writing remotely."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))
import check_release_promotion as promotion
import release_metadata as metadata


class ReleasePromotion(unittest.TestCase):
    tag = "v1.2.3-alpha.1"
    commit = "1" * 40
    repo = "fixture/oort-nx"
    url = f"https://github.com/{repo}.git"

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        (self.root / "VERSION").write_text("1.2.3-alpha.1\n")
        (self.root / "CHANGELOG.md").write_text("## 1.2.3-alpha.1 — 2026-11-29\n- A change.\n")
        pin = self.root / metadata.ENGINE_PIN
        pin.parent.mkdir(parents=True)
        pin.write_text(json.dumps({"commit": "2" * 40, "repository": "https://github.com/fixture/nxnative"}))
        source = self.root / promotion.APP_UPDATE
        source.parent.mkdir(parents=True)
        source.write_text(f'let defaultRepository: String? = "{self.repo}"\n'
                          'let successorRepository: String? = "fixture/successor"\n')
        self.calls = []
        self.push = self.effective = self.url
        self.head = self.main = self.commit
        self.main_tree = self.candidate_tree = "3" * 40
        self.ancestor = True
        self.local_tag = self.remote_tag = self.peeled = ""
        self.canonical = self.repo
        self.existing = ""
        self.release_list_ok = True
        self.dirty = ""
        self.proof = {"headSha": self.commit, "conclusion": "success",
                      "jobs": [{"name": "Verify the six desktop packages", "conclusion": "success"}]}
        proc = patch.object(promotion, "output", side_effect=self.command)
        proc.start()
        self.addCleanup(proc.stop)

    def command(self, root, *args, missing=False):
        self.assertEqual(root, self.root)
        self.calls.append(args)
        git = ("git",)
        if args == git + ("status", "--porcelain", "--untracked-files=all"):
            return self.dirty
        if args == git + ("rev-parse", "HEAD"):
            return self.head
        if args == git + ("remote", "get-url", "--push", "--all", "origin"):
            return self.push
        if args == git + ("ls-remote", "--get-url", self.url):
            return self.effective
        ref = f"refs/tags/{self.tag}"
        if args == git + ("-c", "http.followRedirects=false", "ls-remote", self.url,
                          "refs/heads/main", ref, f"{ref}^{{}}"):
            return "\n".join(f"{sha}\t{key}" for key, sha in
                             (("refs/heads/main", self.main), (ref, self.remote_tag), (f"{ref}^{{}}", self.peeled)) if sha)
        if args == git + ("merge-base", "--is-ancestor", self.commit, self.main):
            if not self.ancestor:
                raise ValueError("candidate is not an ancestor of published main")
            return ""
        if args == git + ("rev-parse", f"{self.commit}^{{tree}}"):
            return self.candidate_tree
        if args == git + ("rev-parse", f"{self.main}^{{tree}}"):
            return self.main_tree
        if args == git + ("rev-parse", "--quiet", "--verify", ref):
            self.assertTrue(missing)
            return self.local_tag
        if args == ("gh", "api", "--hostname", "github.com", f"repos/{self.repo}", "--jq",
                     "select(.private == false and .permissions.push == true) | .full_name"):
            return self.canonical
        if args == ("gh", "api", "--hostname", "github.com", f"repos/{self.repo}/releases",
                    "--paginate", "--jq", ".[].tag_name"):
            if not self.release_list_ok:
                raise ValueError("could not verify releases")
            return self.existing
        if args == ("gh", "run", "view", "42", "--repo", f"github.com/{self.repo}", "--json",
                    "headSha,conclusion,jobs"):
            return json.dumps(self.proof)
        self.fail(f"unexpected external command: {args}")

    def check(self, **env):
        return promotion.check_promotion(self.root, self.tag, self.commit, "42", env)

    def test_rejects_another_push_repository_even_when_both_have_the_candidate(self):
        self.push = "git@github.com:fixture/other.git"
        with self.assertRaisesRegex(ValueError, "origin push URL"):
            self.check()

    def test_rejects_multiple_push_urls(self):
        self.push += "\nhttps://github.com/fixture/other.git"
        with self.assertRaisesRegex(ValueError, "origin push URL"):
            self.check()

    def test_rejects_an_origin_push_or_fetch_rewrite(self):
        for field in ("push", "effective"):
            with self.subTest(field=field), patch.object(self, field, self.url + ".other"):
                with self.assertRaisesRegex(ValueError, "origin push URL|rewrites"):
                    self.check()

    def test_uses_remote_main_not_the_local_tracking_ref(self):
        self.main = "4" * 40
        self.main_tree = "5" * 40
        with self.assertRaisesRegex(ValueError, "tree does not match published main"):
            self.check()
        self.main_tree = self.candidate_tree
        self.ancestor = False
        with self.assertRaisesRegex(ValueError, "not an ancestor"):
            self.check()

    def test_refuses_an_existing_tag_on_the_destination(self):
        self.remote_tag = "4" * 40
        with self.assertRaisesRegex(ValueError, "both be absent or identical"):
            self.check()

    def test_resumes_with_the_identical_tag_and_no_release(self):
        self.local_tag = self.remote_tag = "4" * 40
        self.peeled = self.commit  # annotated tag
        self.assertEqual(self.check(), self.repo)
        self.local_tag = self.remote_tag = self.commit  # lightweight tag
        self.peeled = ""
        self.assertEqual(self.check(), self.repo)

    def test_does_not_resume_with_different_tag_objects_at_the_same_commit(self):
        self.local_tag, self.remote_tag, self.peeled = self.commit, "4" * 40, self.commit
        with self.assertRaisesRegex(ValueError, "both be absent or identical"):
            self.check()

    def test_does_not_resume_with_identical_tags_at_a_different_commit(self):
        self.local_tag = self.remote_tag = "4" * 40
        self.peeled = "5" * 40
        with self.assertRaisesRegex(ValueError, "does not point to the candidate"):
            self.check()

    def test_does_not_resume_when_release_exists_or_cannot_be_checked(self):
        self.existing = f"v1.0.0\n{self.tag}"
        with self.assertRaisesRegex(ValueError, "already exists"):
            self.check()
        self.existing = ""
        self.release_list_ok = False
        with self.assertRaisesRegex(ValueError, "could not verify releases"):
            self.check()

    def test_refuses_dirty_tree_and_local_tag(self):
        self.dirty = "?? leftover"
        with self.assertRaisesRegex(ValueError, "working tree has changes"):
            self.check()
        self.dirty = ""
        self.local_tag = self.commit
        with self.assertRaisesRegex(ValueError, "both be absent or identical"):
            self.check()

    def test_rechecks_destination_and_head_on_a_later_preflight(self):
        self.assertEqual(self.check(), self.repo)
        self.push = "git@github.com:fixture/other.git"
        with self.assertRaisesRegex(ValueError, "origin push URL"):
            self.check()
        self.push = self.url
        self.head = "4" * 40
        with self.assertRaisesRegex(ValueError, "HEAD is not the candidate"):
            self.check()

    def test_uses_only_the_public_canonical_fork_name(self):
        for canonical in (self.repo, "", self.repo.upper(), "fixture/other", "fixture/successor"):
            with self.subTest(canonical=canonical):
                self.canonical = canonical
                if canonical in {self.repo, "fixture/successor"}:
                    self.assertEqual(promotion.canonical_repository(self.root), canonical)
                else:
                    with self.assertRaisesRegex(ValueError, "public, writable and recognized"):
                        promotion.canonical_repository(self.root)

    def test_refuses_each_private_google_variable_even_if_empty(self):
        for key in promotion.GOOGLE_KEYS:
            for value in ("", "synthetic"):
                with self.subTest(key=key, value=value):
                    with self.assertRaisesRegex(ValueError, "unset both"):
                        self.check(**{key: value})
        self.assertEqual(self.calls, [])

    def test_only_exact_verified_artifacts_and_no_tag_or_release_writes(self):
        self.main = "4" * 40  # a merge commit with the candidate's tree
        self.assertEqual(self.check(), self.repo)
        for bad in ({"headSha": self.main}, {"conclusion": "failure"}, {"jobs": []}):
            with self.subTest(bad=bad), patch.object(self, "proof", self.proof | bad):
                with self.assertRaisesRegex(ValueError, "six packages were not verified"):
                    self.check()
        self.assertFalse(any(args[:2] in {("git", "tag"), ("git", "push"), ("gh", "release")} for args in self.calls))


class ReleasePackaging(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.app = self.root / "launcher"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.app.mkdir()
        self.env = {"PATH": f"{self.bin}:{os.defpath}", "HOME": str(self.root),
                    "GIT_CONFIG_NOSYSTEM": "1", "GIT_ALLOW_PROTOCOL": "file",
                    "REAL_GIT": shutil.which("git"), "FIXTURE": str(self.root),
                    "PYTHON": sys.executable}
        self.git("init", "-q", "-b", "main")
        self.write("VERSION", "1.2.3-alpha.1\n")
        self.write(".gitignore", "/work/\n/dist/\n__pycache__/\n")
        self.write("work/Runtime/present", "")
        self.write(metadata.TOOLCHAIN, 'minimumXcode: "27.2"\n')
        for name in ("release", "release_metadata.py"):
            self.write(f"scripts/{name}", (ROOT / "scripts" / name).read_text())
        for name in ("check_publication.py", "check_localizations.py"):
            self.write(f"scripts/{name}", "")
        self.write("scripts/tests/PublicationChecks/test_fixture.py",
                   "from unittest import TestCase\nclass Fixture(TestCase):\n    def test_fixture(self): pass\n")
        self.engine = self.root / "engine"
        self.engine.mkdir()
        self.git("init", "-q", "-b", "test", cwd=self.engine)
        self.commit(cwd=self.engine, empty=True)
        self.pin = self.git("rev-parse", "HEAD", cwd=self.engine)
        self.write_pin(self.pin)
        self.stub("uname", "echo Darwin")
        self.stub("git", """
case "$*" in
  *' clone '*https://github.com/fixture/nxnative*)
    exec "$REAL_GIT" clone --quiet --no-checkout --no-tags "$FIXTURE/engine" checkout ;;
  *' push '*|tag*) exit 99 ;;
  *) exec "$REAL_GIT" "$@" ;;
esac
""")
        self.stub("gh", "exit 99")
        self.stub("codesign", ':')
        self.stub("python3", 'exec "$PYTHON" "$@"')
        self.stub("ditto", 'zip="${@: -1}"; touch "$zip"; mkdir "$(dirname "$zip")/.update-check"; '
                           '/bin/cp -R "$5" "$(dirname "$zip")/.update-check/"')
        self.write("scripts/check", """#!/bin/bash
set -eu
if [ "$1" = swift ]; then
  [[ "$NX_TEST_ENGINE_COMMIT" = "$(python3 scripts/release_metadata.py engine-commit)" ]]
  [[ "$NX_TEST_ENGINE_REQUIRED" = 1 ]]
  "$REAL_GIT" -C "$NX_TEST_ENGINE_REPO" cat-file -e "$NX_TEST_ENGINE_COMMIT^{commit}"
  printf '%s' "$NX_TEST_ENGINE_REPO" > "$FIXTURE/engine-tested"
fi
""").chmod(0o755)
        self.write("scripts/build_app.sh", """python3 - "$1" <<'PY'
import pathlib, plistlib, subprocess, sys
out = pathlib.Path(sys.argv[1]) / "Contents"
runtime = out / "Resources/Runtime/python/bin"
runtime.mkdir(parents=True)
(runtime / "python3").symlink_to("/usr/bin/true")
def read(field):
    return subprocess.check_output(["python3", "scripts/release_metadata.py", field], text=True).strip()
(out / "Info.plist").write_bytes(plistlib.dumps({
    "CFBundleShortVersionString": read("version"), "NXLibraryRelease": True,
    "NXLibraryEngineCommit": read("engine-commit"), "NXLibraryEngineRepository": read("engine-repository"),
}))
PY
""")
        self.write("scripts/build_dmg.sh", 'printf "%s\\n" "$@" > "$FIXTURE/dmg-args"\n'
                                        'mkdir -p dist; touch "dist/Oort NX.dmg"\n')
        self.commit()

    def git(self, *args, cwd=None):
        return subprocess.run([self.env["REAL_GIT"], *args], cwd=cwd or self.app, env=self.env,
                              text=True, capture_output=True, check=True).stdout.strip()

    def commit(self, cwd=None, empty=False):
        self.git("add", ".", cwd=cwd)
        self.git("-c", "commit.gpgsign=false", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                 "commit", "-qm", "Fixture", *(["--allow-empty"] if empty else []), cwd=cwd)

    def write(self, name, text):
        path = self.app / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def write_pin(self, sha):
        self.write(metadata.ENGINE_PIN, json.dumps({"repository": "https://github.com/fixture/nxnative", "commit": sha}))

    def stub(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/bash\nset -e\n" + body + "\n")
        path.chmod(0o755)

    def package(self, *flags, **env):
        return subprocess.run(["/bin/bash", "scripts/release", *flags], cwd=self.app,
                              env=self.env | env, text=True, capture_output=True)

    def test_plain_dmg_is_explicit_and_both_asset_names_follow_version(self):
        for flags, args in (((), []), (("--plain-dmg",), ["--plain"])):
            with self.subTest(flags=flags):
                result = self.package(*flags)
                self.assertEqual(result.returncode, 0, result.stderr)
                out = self.app / "work/release"
                self.assertEqual((self.root / "dmg-args").read_text().splitlines(), args + [str(out / "Oort NX.app")])
                self.assertEqual(sorted(p.name for p in out.glob("Oort-NX-*")),
                                 ["Oort-NX-1.2.3-alpha.1.dmg", "Oort-NX-1.2.3-alpha.1.zip"])
                self.assertEqual(self.git("tag", "--list"), "")

    def test_engine_tag_alone_does_not_count_as_a_public_branch(self):
        tagged = self.git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                          "commit-tree", "HEAD^{tree}", "-p", self.pin, "-m", "Tag only", cwd=self.engine)
        self.git("tag", "tag-only", tagged, cwd=self.engine)
        self.write_pin(tagged)
        self.commit()
        result = self.package()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("must be reachable from a public branch", result.stderr)
        self.assertFalse((self.root / "engine-tested").exists())

    def test_swift_checks_use_the_packaged_engine_instead_of_ambient_settings(self):
        result = self.package(NX_TEST_ENGINE_REPO="/ambient", NX_TEST_ENGINE_COMMIT="f" * 40,
                              NX_TEST_ENGINE_REQUIRED="0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(Path((self.root / "engine-tested").read_text()).exists())
        contents = self.app / "work/release/Oort NX.app/Contents"
        self.assertEqual(plistlib.loads((contents / "Info.plist").read_bytes())["NXLibraryEngineCommit"], self.pin)

    def test_ci_rejects_private_google_variables_before_packaging(self):
        for key in promotion.GOOGLE_KEYS:
            for value in ("", "synthetic"):
                with self.subTest(key=key, value=value):
                    result = self.package("--ci-artifact", GITHUB_ACTIONS="true", **{key: value})
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("must not receive private Google OAuth", result.stderr)
        self.assertFalse((self.root / "engine-tested").exists())

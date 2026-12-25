"""Preserve the old publication safeguards on CI artifact promotion, without writing remotely."""
import hashlib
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
        self.draft = None
        self.release_list_ok = True
        self.job_total = self.manifest = None
        self.dirty = ""
        self.proof = {"head_sha": self.commit, "head_branch": f"ci/candidate/{self.commit}", "event": "push",
                      "conclusion": "success", "path": ".github/workflows/ci-complete.yml"}
        self.jobs = [{"name": name, "head_sha": self.commit, "conclusion": "success"} for name in (
            "Oort CI / Complete", "desktop-packages / Verify the six desktop packages",
            "release-mac / Mac / signed DMG and update ZIP", "windows / Windows x64, installed",
            "linux / Linux x64, installed")]
        self.packages = self.root / "work" / "packages"
        self.packages.mkdir(parents=True)
        v = self.tag[1:]
        self.arm_name = f"Oort-NX-Windows-{v}-arm64-setup.exe"
        self.names = [f"Oort-NX-{v}.dmg", f"Oort-NX-{v}.zip", f"Oort-NX-Windows-{v}-x64-setup.exe",
                      f"Oort-NX-Linux-{v}-x64.AppImage", f"Oort-NX-Linux-{v}-x64.deb"]
        for name in self.names:
            (self.packages / name).write_text(name)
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
        if args == ("gh", "api", "--hostname", "github.com", f"repos/{self.repo}/releases",
                    "--paginate", "--jq", f'.[] | select(.tag_name == "{self.tag}")'):
            return json.dumps(self.draft)
        run = ("gh", "api", "--hostname", "github.com", f"repos/{self.repo}/actions/runs/42")
        if args == run:
            return json.dumps(self.proof)
        if args == (*run[:-1], f"{run[-1]}/jobs?filter=latest&per_page=100"):
            return json.dumps({"total_count": len(self.jobs) if self.job_total is None else self.job_total,
                               "jobs": self.jobs})
        if args[:-1] == ("gh", "run", "download", "42", "--repo", f"github.com/{self.repo}",
                         "--name", "oort-nx-certified-manifest", "--dir"):
            (Path(args[-1]) / "RELEASE-SHA256SUMS").write_text(
                self.manifest if self.manifest is not None else
                "\n".join(f"{hashlib.sha256(name.encode()).hexdigest()}  {name}" for name in [*self.names, self.arm_name]))
            return ""
        self.fail(f"unexpected external command: {args}")

    def check(self, *, draft=False, **env):
        return promotion.check_promotion(self.root, self.tag, self.commit, "42", env, self.packages, draft=draft)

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
        for bad in ({"head_sha": self.main}, {"conclusion": "failure"}, {"event": "workflow_dispatch"}):
            with self.subTest(bad=bad), patch.object(self, "proof", self.proof | bad):
                with self.assertRaisesRegex(ValueError, "successful complete CI"):
                    self.check()
        self.assertFalse(any(args[:2] in {("git", "tag"), ("git", "push"), ("gh", "release")} for args in self.calls))

    # A release could ship packages certified by a different workflow.
    def test_rejects_successful_run_from_another_workflow(self):
        self.assertEqual(self.check(), self.repo)
        self.proof["path"] = ".github/workflows/ci.yml"
        with self.assertRaisesRegex(ValueError, "successful complete CI"):
            self.check()

    # A release could ship packages from a green run outside the exact candidate branch.
    def test_rejects_successful_run_from_another_branch(self):
        self.assertEqual(self.check(), self.repo)
        self.proof["head_branch"] = "main"
        with self.assertRaisesRegex(ValueError, "successful complete CI"):
            self.check()

    # Players could receive an update ZIP with the right name but different bytes from the certified build.
    def test_rejects_changed_mac_zip_even_with_correct_name(self):
        self.assertEqual(self.check(), self.repo)
        name = f"Oort-NX-{self.tag[1:]}.zip"
        (self.packages / name).write_bytes(b"Different bytes at the same path")
        with self.assertRaisesRegex(ValueError, "differs from the verified CI bytes: " + name):
            self.check()

    # A green job of another commit could stand in for the proof of the commit being released.
    def test_ignores_successful_jobs_from_another_commit(self):
        self.assertEqual(self.check(), self.repo)
        self.jobs[0]["head_sha"] = "4" * 40
        with self.assertRaisesRegex(ValueError, "CI proof missing or unsuccessful: Oort CI / Complete"):
            self.check()

    # A job list cut short by paging could hide a failed or missing job.
    def test_refuses_an_incomplete_job_list(self):
        self.assertEqual(self.check(), self.repo)
        self.job_total = len(self.jobs) + 1
        with self.assertRaisesRegex(ValueError, "job list is incomplete"):
            self.check()

    # A symbolic link with the certified bytes could be swapped for other bytes before upload.
    @unittest.skipIf(os.name == "nt", "symbolic links need a privilege on Windows")
    def test_rejects_a_symlinked_package_with_the_certified_bytes(self):
        name = self.names[1]
        target = self.root / "work" / "elsewhere"
        target.write_text(name)
        (self.packages / name).unlink()
        (self.packages / name).symlink_to(target)
        with self.assertRaisesRegex(ValueError, "expected a regular package file: " + name):
            self.check()

    # A missing or extra package file could publish a set CI never certified.
    def test_rejects_a_missing_or_extra_package(self):
        self.assertEqual(self.check(), self.repo)
        extra = self.packages / "Oort-NX-extra.bin"
        extra.write_text("extra")
        with self.assertRaisesRegex(ValueError, "provide the five desktop packages"):
            self.check()
        extra.unlink()
        (self.packages / self.names[0]).unlink()
        with self.assertRaisesRegex(ValueError, "provide the five desktop packages"):
            self.check()

    # A manifest with a repeated or missing entry could certify another set than the one published.
    def test_rejects_a_repeated_or_incomplete_manifest(self):
        self.assertEqual(self.check(), self.repo)
        full = [f"{hashlib.sha256(name.encode()).hexdigest()}  {name}" for name in [*self.names, self.arm_name]]
        for lines, message in ((full + full[:1], "invalid package manifest"), (full[:-1], "incomplete package manifest")):
            with self.subTest(message=message):
                self.manifest = "\n".join(lines)
                with self.assertRaisesRegex(ValueError, message):
                    self.check()

    def test_rejects_rebuilt_bytes_and_requires_real_green_for_selected_arm64(self):
        arm = self.packages / self.arm_name
        arm.write_text(self.arm_name)
        self.jobs.append({"name": "windows / Windows arm64, installed", "head_sha": self.commit, "conclusion": "failure"})
        with self.assertRaisesRegex(ValueError, "Windows arm64, installed"):
            self.check()
        self.jobs[-1]["conclusion"] = "success"
        self.assertEqual(self.check(), self.repo)
        arm.write_text("A different build at the same SHA")
        with self.assertRaisesRegex(ValueError, "differs from the verified CI bytes"):
            self.check()

    def test_checks_the_uploaded_draft_bytes_without_writing(self):
        self.local_tag = self.remote_tag = self.commit
        self.existing = self.tag
        self.draft = {"draft": True, "assets": [
            {"name": name, "digest": "sha256:" + hashlib.sha256(name.encode()).hexdigest()} for name in self.names
        ]}
        self.assertEqual(self.check(draft=True), self.repo)
        self.draft["assets"][0]["digest"] = "sha256:" + "0" * 64
        with self.assertRaisesRegex(ValueError, "draft assets do not match"):
            self.check(draft=True)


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
        self.write("scripts/build_app.sh", """MIN_MACOS="26.0"
python3 - "$1" <<'PY'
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

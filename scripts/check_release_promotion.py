#!/usr/bin/env python3
"""Read-only preflight for publishing the exact packages proved by complete CI."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

from release_metadata import ROOT, VERSION, check_version

APP_UPDATE = "core/OortLibrary/App/AppUpdate.swift"
GOOGLE_KEYS = ("ARCANE_GOOGLE_CLIENT_ID", "ARCANE_GOOGLE_CLIENT_SECRET")


def output(root, *args, missing=False):
    result = subprocess.run(args, cwd=root, text=True, capture_output=True)
    if missing and result.returncode == 1:
        return ""
    if result.returncode:
        raise ValueError(f"could not verify {' '.join(args)}")
    return result.stdout.strip()


def public_environment(env):
    if any(key in env for key in GOOGLE_KEYS):
        raise ValueError("unset both private Google OAuth variables before preparing a public release")


def canonical_repository(root):
    source = (root / APP_UPDATE).read_text()
    names = re.findall(r'(?:default|successor)Repository: String\? = "([\w.-]+/[\w.-]+)"', source)
    if not names:
        raise ValueError("the updater has no public release repository")
    canonical = output(root, "gh", "api", "--hostname", "github.com", f"repos/{names[0]}",
                       "--jq", "select(.private == false and .permissions.push == true) | .full_name")
    if canonical not in names:
        raise ValueError("the release repository must be public, writable and recognized by the updater")
    return canonical


def check_promotion(root, tag, commit, run, env, packages, draft=False):
    public_environment(env)
    if not re.fullmatch(rf"v{VERSION}", tag) or not re.fullmatch(r"[0-9a-f]{40}", commit) or not re.fullmatch(r"[0-9]+", run):
        raise ValueError("expected an Oort tag, a full commit SHA and a numeric CI run ID")
    if output(root, "git", "status", "--porcelain", "--untracked-files=all"):
        raise ValueError("the working tree has changes")
    if output(root, "git", "rev-parse", "HEAD") != commit:
        raise ValueError("HEAD is not the candidate commit")
    check_version(root, f"refs/tags/{tag}")
    repo = canonical_repository(root)
    url = f"https://github.com/{repo}.git"
    push_url = output(root, "git", "remote", "get-url", "--push", "--all", "origin").removesuffix(".git")
    if push_url not in {f"https://github.com/{repo}", f"git@github.com:{repo}", f"ssh://git@github.com/{repo}"}:
        raise ValueError("origin push URL must point only to the canonical release repository")
    if output(root, "git", "ls-remote", "--get-url", url) != url:
        raise ValueError("Git rewrites the canonical release URL")
    tag_ref = f"refs/tags/{tag}"
    refs = {ref: sha for sha, ref in (line.split() for line in output(
        root, "git", "-c", "http.followRedirects=false", "ls-remote", url,
        "refs/heads/main", tag_ref, f"{tag_ref}^{{}}"
    ).splitlines())}
    main = refs.get("refs/heads/main", "")
    if not re.fullmatch(r"[0-9a-f]{40}", main):
        raise ValueError("could not verify published main")
    output(root, "git", "merge-base", "--is-ancestor", commit, main)
    if output(root, "git", "rev-parse", f"{commit}^{{tree}}") != output(root, "git", "rev-parse", f"{main}^{{tree}}"):
        raise ValueError("candidate tree does not match published main")
    local_tag = output(root, "git", "rev-parse", "--quiet", "--verify", tag_ref, missing=True)
    remote_tag = refs.get(tag_ref, "")
    if local_tag != remote_tag:
        raise ValueError("the local and remote tag must both be absent or identical")
    if remote_tag and refs.get(f"{tag_ref}^{{}}", remote_tag) != commit:
        raise ValueError("the existing tag does not point to the candidate commit")
    releases = output(root, "gh", "api", "--hostname", "github.com", f"repos/{repo}/releases",
                      "--paginate", "--jq", ".[].tag_name")
    if not draft and tag in releases.splitlines():
        raise ValueError("a release already exists (possibly a draft)")
    path = f"repos/{repo}/actions/runs/{run}"
    proof = json.loads(output(root, "gh", "api", "--hostname", "github.com", path))
    if (proof.get("head_sha") != commit or proof.get("conclusion") != "success"
            or proof.get("head_branch") != f"ci/candidate/{commit}" or proof.get("event") != "push"
            or proof.get("path") != ".github/workflows/ci-complete.yml"):
        raise ValueError("expected the successful complete CI run on the exact candidate")
    jobs = json.loads(output(root, "gh", "api", "--hostname", "github.com", f"{path}/jobs?filter=latest&per_page=100"))
    if jobs.get("total_count") != len(jobs["jobs"]):
        raise ValueError("the CI job list is incomplete")
    successful = {job["name"] for job in jobs["jobs"] if job["head_sha"] == commit and job["conclusion"] == "success"}
    digests = verify_package_selection(root, repo, run, tag[1:], packages, successful)
    if draft:
        if not remote_tag or tag not in releases.splitlines():
            raise ValueError("expected the exact remote tag and its draft")
        response = output(root, "gh", "api", "--hostname", "github.com", f"repos/{repo}/releases",
                          "--paginate", "--jq", f'.[] | select(.tag_name == "{tag}")')
        release = json.loads(response)
        assets = release["assets"]
        if (release.get("draft") is not True or len(assets) != len(digests)
                or {asset["name"]: asset.get("digest") for asset in assets}
                != {name: f"sha256:{digest}" for name, digest in digests.items()}):
            raise ValueError("the draft assets do not match the verified CI bytes")
    return repo


def verify_package_selection(root, repo, run, version, packages, successful):
    arm64 = f"Oort-NX-Windows-{version}-arm64-setup.exe"
    required = {
        f"Oort-NX-{version}.dmg", f"Oort-NX-{version}.zip", f"Oort-NX-Windows-{version}-x64-setup.exe",
        f"Oort-NX-Linux-{version}-x64.deb", f"Oort-NX-Linux-{version}-x64.AppImage",
    }
    selected = {file.name: file for file in packages.glob("Oort-NX-*")}
    if not required <= selected.keys() <= required | {arm64}:
        raise ValueError("provide the five desktop packages, with ARM64 only if its installed proof passed")
    checks = {
        "Oort CI / Complete", "desktop-packages / Verify the six desktop packages",
        "release-mac / Mac / signed DMG and update ZIP", "windows / Windows x64, installed",
        "linux / Linux x64, installed",
    }
    if arm64 in selected:
        checks.add("windows / Windows arm64, installed")
    if missing := checks - successful:
        raise ValueError("CI proof missing or unsuccessful: " + ", ".join(sorted(missing)))
    with tempfile.TemporaryDirectory(prefix="oort-package-manifest-") as folder:
        output(root, "gh", "run", "download", run, "--repo", f"github.com/{repo}",
               "--name", "oort-nx-certified-manifest", "--dir", folder)
        manifest = {}
        for line in (Path(folder) / "RELEASE-SHA256SUMS").read_text(encoding="ascii").splitlines():
            match = re.fullmatch(r"([0-9a-f]{64})  (Oort-NX-[\w.-]+)", line)
            if not match or match[2] in manifest:
                raise ValueError("invalid package manifest")
            manifest[match[2]] = match[1]
        if manifest.keys() != required | {arm64}:
            raise ValueError("incomplete package manifest")
        for name, file in sorted(selected.items()):
            if not file.is_file() or file.is_symlink():
                raise ValueError(f"expected a regular package file: {name}")
            with file.open("rb") as asset:
                digest = hashlib.file_digest(asset, "sha256").hexdigest()
            if digest != manifest[name]:
                raise ValueError(f"the package differs from the verified CI bytes: {name}")
            print(f"{digest}  {name}")
    return {name: manifest[name] for name in selected}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("commit")
    parser.add_argument("run")
    parser.add_argument("packages", type=Path)
    parser.add_argument("--draft", action="store_true", help="also verify the uploaded draft assets")
    args = parser.parse_args()
    try:
        repo = check_promotion(ROOT, args.tag, args.commit, args.run, os.environ, args.packages, draft=args.draft)
    except (OSError, ValueError, KeyError) as error:
        parser.exit(1, f"error: {error}\n")
    print(f"{repo}: {args.tag} and the selected packages on {args.commit} verified (no release changes)")


if __name__ == "__main__":
    main()

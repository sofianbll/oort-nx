#!/usr/bin/env python3
"""Read-only preflight for promoting the six verified CI packages."""
import argparse
import json
import os
import re
import subprocess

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


def check_promotion(root, tag, commit, run, env):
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
    if tag in releases.splitlines():
        raise ValueError("a release already exists (possibly a draft)")
    proof = json.loads(output(root, "gh", "run", "view", run, "--repo", f"github.com/{repo}",
                              "--json", "headSha,conclusion,jobs"))
    if (proof.get("headSha") != commit or proof.get("conclusion") != "success" or not any(
        job.get("name") == "Verify the six desktop packages" and job.get("conclusion") == "success"
        for job in proof.get("jobs", [])
    )):
        raise ValueError("the six packages were not verified by a successful CI run on the candidate commit")
    return repo


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("commit")
    parser.add_argument("run")
    args = parser.parse_args()
    try:
        repo = check_promotion(ROOT, args.tag, args.commit, args.run, os.environ)
    except (OSError, ValueError) as error:
        parser.exit(1, f"error: {error}\n")
    print(f"{repo}: {args.tag} and the six packages on {args.commit} verified (no writes)")


if __name__ == "__main__":
    main()

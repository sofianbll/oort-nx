"""Build or compare the public site without publishing it."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


SITE = Path(__file__).resolve().parent
ROOT = SITE.parent
sys.path.insert(0, str(SITE / "source"))
from releases import REPO, preview_release, read_releases

# Keep the published image URLs that are no longer linked from a guide.
LEGACY_GUIDE_MEDIA = {"windows/settings-controllers.en.webp", "windows/settings-controllers.fr.webp",
                      "windows/whats-new.fr.webp"}


def stage_public_inputs(output):
    shutil.copytree(SITE / "static", output, symlinks=True, ignore=shutil.ignore_patterns(".DS_Store"))
    media = ROOT / "docs/guides/media"
    guides = json.loads((SITE / "source/guides.json").read_text(encoding="utf-8"))["guides"]
    images = {step["image"] for translated in guides.values() for guide in translated
              for step in guide["steps"] if step["image"]}
    for name in sorted(images | LEGACY_GUIDE_MEDIA):
        path = media / name
        if len(Path(name).parts) != 2 or path.suffix != ".webp" or path.resolve() != path \
                or not path.is_relative_to(media):
            raise ValueError("Invalid guide image path")
        destination = output / "guides/media" / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, destination)


def files(folder):
    return {path.relative_to(folder) for path in folder.rglob("*") if path.is_file() or path.is_symlink()}


def compare(generated, existing):
    left, right = files(generated), files(existing)
    for path in sorted(right - left):
        print(f"Only in existing site: {path}")
    for path in sorted(left - right):
        print(f"Missing from existing site: {path}")
    changed = [path for path in sorted(left & right)
               if (existing / path).is_symlink() or (generated / path).read_bytes() != (existing / path).read_bytes()]
    for path in changed:
        print(f"Different: {path}")
    return left == right and not changed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--github", action="store_true", help="Read the public release list.")
    source.add_argument("--releases", type=Path, help="Read a saved GitHub release list instead.")
    source.add_argument("--preview", nargs=2, metavar=("VERSION", "NOTES"),
                        help="Preview bilingual notes and expected download URLs without a release or a tag.")
    parser.add_argument("--expect-tag", help="Require the newly published release to appear in the site.")
    parser.add_argument("--output", type=Path, default=ROOT / "work/site")
    parser.add_argument("--check", action="store_true", help="Compare a fresh build to --output, without writing it.")
    args = parser.parse_args()
    try:
        output = args.output.absolute()
        if output.is_symlink() or (output.exists() if not args.check else not output.is_dir()):
            raise ValueError("Use a new output folder, or an existing build with --check")
        if args.github:
            pages = subprocess.check_output(
                ["gh", "api", "--paginate", "--slurp", f"repos/{REPO}/releases?per_page=100"],
                text=True, timeout=60,
            )
            raw = [release for page in json.loads(pages) for release in page]
        else:
            raw = json.loads(args.releases.read_text(encoding="utf-8")) if args.releases else []
        releases = read_releases(ROOT, raw, args.expect_tag)
        if args.preview:
            version, notes = args.preview
            releases.append(preview_release(version, Path(notes).read_text(encoding="utf-8")))
        output.parent.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(prefix=".oort-site-", dir=output.parent) as scratch:
            scratch = Path(scratch)
            generated = scratch / "site"
            payload = scratch / "versions.json"
            payload.write_text(json.dumps(releases), encoding="utf-8")
            stage_public_inputs(generated)
            subprocess.run([sys.executable, str(SITE / "source/build.py"), generated, payload],
                           check=True, cwd=ROOT)
            subprocess.run([sys.executable, "scripts/check_publication.py", "--site", generated],
                           check=True, cwd=ROOT)
            if args.check:
                return 0 if compare(generated, output) else 1
            if output.exists():
                raise ValueError("Output folder appeared during the build")
            generated.rename(output)
        print(f"Built {len(files(output))} site files.")
        return 0
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"error: {error}\n")


if __name__ == "__main__":
    sys.exit(main())

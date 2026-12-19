#!/usr/bin/env python3
"""Put the documentation (site/docs, built by Astro) into the public site, and check the result.

usage: site_docs.py put SITE_DIR DIST_DIR   replace the documentation of SITE_DIR (a checkout of gh-pages) by DIST_DIR
       site_docs.py check SITE_DIR          every address of sitemap.xml is served, every internal link and file resolves

The documentation owns guides/, en/guides/, _astro/ and pagefind/ of the site, plus guides.css and guides.js that the
former generator wrote; `put` removes them and copies the build in their place. Everything else (home, versions, help,
feeds, sitemap, 404) belongs to the site and stays as it is. A build file outside what the documentation owns stops
the command before anything changes. Standard library only.
"""
import argparse
import html.parser
import posixpath
import re
import shutil
import sys
import urllib.parse
from pathlib import Path

OWNED_DIRS = ("guides", "en/guides", "_astro", "pagefind")
OWNED_FILES = ("guides.css", "guides.js")
# Written by the build for a standalone site; the public site has its own.
NOT_COPIED = ("404.html", "sitemap-index.xml", "sitemap-0.xml")


def owned(relative):
    return relative in OWNED_FILES or any(relative == d or relative.startswith(d + "/") for d in OWNED_DIRS)


def put(site, dist):
    """Replace what the documentation owns in SITE by DIST. Returns the number of files copied."""
    site, dist = Path(site), Path(dist)
    if not (site / "index.html").is_file():
        raise SystemExit(f"{site} is not the public site: no index.html")
    files = sorted(p for p in dist.rglob("*") if p.is_file() and p.relative_to(dist).as_posix() not in NOT_COPIED)
    if not any(p.relative_to(dist).as_posix() == "guides/index.html" for p in files):
        raise SystemExit(f"{dist} is not a build of the documentation: no guides/index.html")
    strays = [p.relative_to(dist).as_posix() for p in files if not owned(p.relative_to(dist).as_posix())]
    if strays:
        raise SystemExit("the build writes outside the documentation: " + ", ".join(strays[:5]))
    for name in OWNED_DIRS:
        if (site / name).is_dir():
            shutil.rmtree(site / name)
    for name in OWNED_FILES:
        (site / name).unlink(missing_ok=True)
    for source in files:
        target = site / source.relative_to(dist)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    return len(files)


class Links(html.parser.HTMLParser):
    """The addresses a page asks for: links, pictures, scripts, styles, and a meta refresh."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.found = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        for name in ("href", "src"):
            if attrs.get(name) and not (tag == "link" and attrs.get("rel") in ("canonical", "alternate", "preconnect", "dns-prefetch")):
                self.found.append(attrs[name])
        if tag == "meta" and (attrs.get("http-equiv") or "").lower() == "refresh":
            target = re.search(r"url=(.+)$", attrs.get("content") or "", re.I)
            if target:
                self.found.append(target.group(1).strip("'\" "))


def served(site, path):
    """Whether the static site answers PATH (an absolute address path) with a file."""
    path = urllib.parse.unquote(path.split("#")[0].split("?")[0])
    target = site / path.lstrip("/")
    return (target / "index.html").is_file() if path.endswith("/") or target.is_dir() else target.is_file()


def check(site):
    """Problems of SITE: a missing sitemap or address, or a link or address without its file."""
    site = Path(site)
    problems = []
    sitemap = site / "sitemap.xml"
    contents = sitemap.read_text(encoding="utf-8") if sitemap.is_file() else ""
    addresses = re.findall(r"<loc\s*>([^<]*)</loc\s*>|<loc\s*/>", contents)
    if not addresses:
        problems.append("sitemap.xml is missing or empty: no address can be checked")
    for loc in addresses:
        loc = loc.strip()
        if not loc:
            problems.append("sitemap.xml: empty <loc>")
            continue
        path = urllib.parse.urlsplit(loc).path or "/"
        if not served(site, path):
            problems.append(f"sitemap.xml: {loc} has no page")
    for page in sorted(site.rglob("*.html")):
        relative = page.relative_to(site).as_posix()
        if relative.startswith(".git/"):
            continue
        address = "/" + (relative[: -len("index.html")] if relative.endswith("index.html") else relative)
        parser = Links()
        parser.feed(page.read_text(encoding="utf-8", errors="replace"))
        for link in parser.found:
            if re.match(r"^[a-z][a-z0-9+.-]*:|^//|^#", link, re.I) or link.startswith("{"):
                continue
            path = link if link.startswith("/") else posixpath.join(posixpath.dirname(address), link)
            path = posixpath.normpath(path.split("#")[0].split("?")[0]) + ("/" if link.split("#")[0].split("?")[0].endswith("/") else "")
            if not served(site, path):
                problems.append(f"{relative}: {link} leads nowhere")
    return sorted(set(problems))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    one = sub.add_parser("put")
    one.add_argument("site", type=Path)
    one.add_argument("dist", type=Path)
    two = sub.add_parser("check")
    two.add_argument("site", type=Path)
    options = parser.parse_args(argv)
    if options.command == "put":
        print(f"{put(options.site, options.dist)} documentation files in {options.site}")
        return 0
    problems = check(options.site)
    for problem in problems:
        print("error", problem)
    print(f"{len(problems)} problems in {options.site}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

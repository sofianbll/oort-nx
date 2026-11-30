#!/usr/bin/env python3
"""Generate the PC companion, Tauri and Cargo versions from the root VERSION."""
import argparse
import json
import re

from release_metadata import ROOT, read_version

PC = "apps/pc/src-tauri"
COMPANION = "apps/pc/companion/Companion.swift"


def replace_once(text, pattern, version):
    result, count = re.subn(pattern, lambda match: f'{match[1]}"{version}"', text)
    if count != 1:
        raise ValueError("expected exactly one package version field")
    return result


def generate(root, check):
    pc = root / PC
    if not pc.exists():
        return
    version = read_version(root)
    config = pc / "tauri.conf.json"
    cargo = pc / "Cargo.toml"
    lock = pc / "Cargo.lock"
    companion = root / COMPANION
    texts = {path: path.read_text(encoding="utf-8") for path in (companion, config, cargo, lock)}
    if not isinstance(json.loads(texts[config]).get("version"), str):
        raise ValueError(f"{config}: expected a top-level version string")
    package = re.search(r'(?m)^name = "([A-Za-z0-9_-]+)"$', texts[cargo].split("\n[", 1)[0])
    if not package or not texts[cargo].startswith("[package]\n"):
        raise ValueError(f"{cargo}: expected a named [package] first")
    cargo_package, separator, rest = texts[cargo].partition("\n[")
    outputs = {
        companion: replace_once(texts[companion], r'(?m)^(    public static let version = )"[^"\n]*"', version),
        config: replace_once(texts[config], r'(?m)^(  "version": )"[^"\n]*"', version),
        cargo: replace_once(cargo_package, r'(?m)^(version = )"[^"\n]*"', version) + separator + rest,
        lock: replace_once(texts[lock], rf'(?m)^(\[\[package\]\]\nname = "{package[1]}"\nversion = )"[^"\n]*"', version),
    }
    stale = [path for path, value in outputs.items() if value != texts[path]]
    if check and stale:
        raise ValueError(f"run scripts/generate: VERSION does not match {', '.join(str(path.relative_to(root)) for path in stale)}")
    for path in stale:
        path.write_text(outputs[path], encoding="utf-8", newline="\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    try:
        generate(ROOT, parser.parse_args().check)
    except (OSError, ValueError) as error:
        parser.exit(1, f"error: {error}\n")


if __name__ == "__main__":
    main()

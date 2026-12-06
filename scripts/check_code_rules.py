#!/usr/bin/env python3
"""Check the code rules a script can count (docs/working-on-it/code-rules.md), against a debt list that may only shrink.

Counted per file, on Swift code only (comments and string contents are blanked first):

  try-optional        `try?` with no `// ignored: <reason>` on the same line or the line above (rule 3)
  any-dictionary      `[String: Any]` with no `// allowed: <reason>` (rule 6)
  json-serialization  `JSONSerialization` with no `// allowed: <reason>` (rule 6)
  class-not-final     a `class` that is not `final`, with no `// allowed: <reason>` (rule 7)
  unchecked-sendable  `@unchecked Sendable` with no `// allowed: <reason>` (rule 9)
  lock                `NSLock` with no `// allowed: <reason>` (rule 9)
  unsafe-isolation    `nonisolated(unsafe)` with no `// allowed: <reason>` (rule 9)
  untyped-throws      a `throws` that names no error type, on a line a pull request adds under core/ (rule 4);
                      only with --base, never in the debt list

Reported and never counted against the debt (a script cannot tell which type a `switch` is on, or what a state is):

  state-flags         a `Bool?` field, or three or more `Bool` fields, in one struct or class (rule 1)
  default-case        `default:` in a `switch` (rule 2; the compiler already makes `switch` exhaustive)

Levels (`level` in scripts/code-rules-debt.json):

  warning   prints every finding as a warning (a GitHub annotation in CI); never fails. Until 0.6.3 is published.
  ratchet   fails on any occurrence the debt list does not hold, and on debt that is gone but still listed.
            A new file starts at zero; a module under `zero` starts and stays at zero.

  check_code_rules.py                 check the tree at the level of the debt list
  check_code_rules.py --report        also print where each rule's debt sits, by file
  check_code_rules.py --base REV      also compare with REV: the debt list may only shrink, new `throws` are typed
  check_code_rules.py --level ratchet override the level (the tests do)
  check_code_rules.py --prune         lower the debt to what is still there; never raises it
  check_code_rules.py --freeze        write the debt list from the tree, once, when it is empty
"""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_ui_rules import Source  # noqa: E402  blanks comments and strings
from repo_model import renamed  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
DEBT = "scripts/code-rules-debt.json"
FOLDERS = ("apps", "core", "engines", "scripts")
LEVELS = ("warning", "ratchet")
CORE = ("core/OortCore/", "core/OortLibrary/")
# rule -> (what it finds, the note that justifies it, the message). Order: how they are printed.
COUNTED = {
    "try-optional": (re.compile(r"\btry\?"), "ignored", "`try?` without `// ignored: <reason>`: the cause is lost"),
    "any-dictionary": (re.compile(r"\[\s*String\s*:\s*Any\b"), "allowed", "`[String: Any]`: use a Codable type"),
    "json-serialization": (re.compile(r"\bJSONSerialization\b"), "allowed", "`JSONSerialization`: use a Codable type"),
    "unchecked-sendable": (re.compile(r"@unchecked\s+Sendable"), "allowed", "`@unchecked Sendable` needs `// allowed: <reason>`"),
    "lock": (re.compile(r"\bNSLock\b"), "allowed", "`NSLock` needs `// allowed: <reason>`"),
    "unsafe-isolation": (re.compile(r"nonisolated\(unsafe\)"), "allowed", "`nonisolated(unsafe)` needs `// allowed: <reason>`"),
}
CLASS = re.compile(r"^[ \t]*((?:(?:@\w+(?:\([^)\n]*\))?|public|internal|private|fileprivate|open|package|final|nonisolated)\s+)*)"
                   r"class\s+(\w+)", re.MULTILINE)
NOT_A_TYPE = {"func", "var", "let", "subscript", "init", "deinit", "protocol", "enum", "struct", "class", "actor"}
THROWS = re.compile(r"\bthrows\b(?!\s*\()")
DECLARATION = re.compile(r"\b(?:func|init|subscript)\b|^\s*\)\s*(?:async\s+)?throws\b")
FIELD = re.compile(r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|internal|private|fileprivate|package|static|lazy|nonisolated|weak)"
                   r"(?:\([^)]*\))?\s+)*(?:let|var)\s+(\w+)\s*(?::\s*(Bool\??))?\s*(?:=\s*(?:true|false)\b)?\s*$")
# Wrappers of a view's own local state: not a model of the game or the library.
VIEW_STATE = re.compile(r"@(?:State|Binding|FocusState|GestureState|Environment\w*|AppStorage|SceneStorage|Namespace)\b")
ADDED = re.compile(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@")


def note(text, line, word):
    """True when line `line` (1-based) of `text`, or the one above, carries `// word: <reason>`."""
    lines = text.split("\n")
    pattern = re.compile(rf"//[/!]?\s*{word}:\s*\S.{{2,}}")
    here = lines[line - 1] if line <= len(lines) else ""
    above = lines[line - 2].strip() if line >= 2 else ""
    return bool(pattern.search(here)) or (above.startswith("//") and bool(pattern.match(above)))


def swift_files(root):
    for folder in FOLDERS:
        base = Path(root) / folder
        for path in sorted(base.rglob("*.swift")) if base.is_dir() else []:
            relative = path.relative_to(root)
            if not any(part.startswith(".") or part in (".build", "build") for part in relative.parts):
                yield relative.as_posix(), path


def fields(source, start, end):
    """The stored properties declared directly in a type body: (name, type or None, index)."""
    found, depth, index, lines = [], 0, start, source.text.split("\n")
    for line in source.code[start:end].split("\n"):
        if depth == 1 and (match := FIELD.match(line)) and not VIEW_STATE.search(lines[source.line(index) - 1]):
            found.append((match[1], match[2], index))
        depth += line.count("{") - line.count("}")
        index += len(line) + 1
    return found


def scan_file(text):
    """(findings, advisories, noted): findings and advisories are (rule, line, message); `noted` counts, by rule,
    what a note justifies, which is not a finding."""
    source = Source(text)
    code, found, advice, noted = source.code, [], [], Counter()
    for rule, (pattern, word, message) in COUNTED.items():
        for match in pattern.finditer(code):
            line = source.line(match.start())
            if note(text, line, word):
                noted[rule] += 1
            else:
                found.append((rule, line, message))
    for match in CLASS.finditer(code):
        if "final" not in match[1].split() and match[2] not in NOT_A_TYPE:
            line = source.line(match.start() + match[0].rindex("class"))
            if note(text, line, "allowed"):
                noted["class-not-final"] += 1
            else:
                found.append(("class-not-final", line, f"`class {match[2]}` is not final: use a struct, or `final class`"))
    for match in re.finditer(r"^[ \t]*default[ \t]*:", code, re.MULTILINE):
        advice.append(("default-case", source.line(match.start()), "`default:` hides the case a new enum value adds"))
    for match in re.finditer(r"\b(?:struct|class)\s+(\w+)([^{]*)\{", code):
        if re.search(r"\bView\b", match[2]):
            continue
        start = match.end() - 1
        stored = fields(source, start, source.close(start))
        for name, kind, index in stored:
            if kind == "Bool?":
                advice.append(("state-flags", source.line(index), f"`{name}: Bool?` in {match[1]}: an enum says it better"))
        flags = [name for name, kind, _ in stored if kind != "Bool?"]
        if len(flags) >= 3:
            advice.append(("state-flags", source.line(match.start()), f"{match[1]} holds {len(flags)} flags ({', '.join(flags[:4])}): one enum?"))
    return found, advice, noted


def scan(root):
    """(findings, advisories, noted): findings are (rule, path, line, message)."""
    found, advice, noted = [], [], Counter()
    for relative, path in swift_files(root):
        own, hints, kept = scan_file(path.read_text(encoding="utf-8", errors="replace"))
        found += [(rule, relative, line, message) for rule, line, message in own]
        advice += [(rule, relative, line, message) for rule, line, message in hints]
        noted += kept
    return found, advice, noted


def added_lines(root, base):
    """path -> {line number: text} of the lines `git diff base` adds to Swift files."""
    diff = subprocess.run(["git", "diff", "--unified=0", "--no-color", "--no-ext-diff", base, "--", "*.swift"],
                          cwd=root, capture_output=True, text=True)
    if diff.returncode:
        raise SystemExit(f"git diff {base} failed: {diff.stderr.strip()}")
    added, path, number = {}, None, 0
    for row in diff.stdout.split("\n"):
        if row.startswith("+++ "):
            path = row[6:] if row.startswith("+++ b/") else None
        elif (match := ADDED.match(row)):
            number = int(match[1])
        elif row.startswith("+") and path:
            added.setdefault(path, {})[number] = row[1:]
            number += 1
    return added


def untyped_throws(added):
    """Findings for `throws` with no error type on the lines a change adds under core/ (rule 4)."""
    found = []
    for path, lines in sorted(added.items()):
        if not path.startswith(CORE):
            continue
        for number, text in sorted(lines.items()):
            code = text.split("//")[0]
            if THROWS.search(code) and DECLARATION.search(code):
                found.append(("untyped-throws", path, number, "new `throws` without an error type: write `throws(MyError)`"))
    return found


def counts(found):
    return Counter((rule, path) for rule, path, *_ in found)


def load_debt(root):
    data = json.loads((Path(root) / DEBT).read_text(encoding="utf-8"))
    if data.get("level") not in LEVELS:
        raise SystemExit(f"{DEBT}: level must be one of {', '.join(LEVELS)}")
    return data


def debt_counts(data):
    return Counter({(rule, path): count for rule, paths in data["files"].items() for path, count in paths.items()})


def write_debt(root, data, current):
    data["files"] = {}
    for (rule, path), count in sorted(current.items()):
        data["files"].setdefault(rule, {})[path] = count
    (Path(root) / DEBT).write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")


def judge(found, data):
    """(new, stale): `new` are the findings past each file's debt (the last ones of the file, so the newest lines),
    `stale` the (rule, path, count) of debt that is gone."""
    allowed, zero = debt_counts(data), tuple(data.get("zero", []))
    seen, new = Counter(), []
    for item in found:
        rule, path = item[0], item[1]
        seen[rule, path] += 1
    skipped = Counter()
    for item in found:
        key = (item[0], item[1])
        limit = 0 if path_in(item[1], zero) else allowed[key]
        skipped[key] += 1
        if skipped[key] > limit:
            new.append(item)
    stale = [(rule, path, allowed[rule, path] - seen[rule, path]) for (rule, path) in sorted(allowed)
             if allowed[rule, path] > seen[rule, path]]
    return new, stale


def path_in(path, folders):
    return any(path == folder or path.startswith(folder.rstrip("/") + "/") for folder in folders)


def grown(root, base, data):
    """Debt lines that the debt list holds above what REF held, as (rule, path, before, now)."""
    shown = subprocess.run(["git", "show", f"{base}:{DEBT}"], cwd=root, capture_output=True, text=True)
    if shown.returncode:
        return []  # REF has no list yet: this one starts it
    before, moved = debt_counts(json.loads(shown.stdout)), renamed(Path(root), base)
    before = Counter({(rule, moved.get(path, path)): count for (rule, path), count in before.items()})
    return [(rule, path, before[rule, path], count) for (rule, path), count in sorted(debt_counts(data).items())
            if count > before[rule, path]]


def annotate(kind, path, line, message):
    text = f"{path}:{line}: {message}"
    print(f"::{kind} file={path},line={line}::{message}" if os.environ.get("GITHUB_ACTIONS") else f"{kind}: {text}", file=sys.stderr)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=ROOT, help="another checkout to read")
    parser.add_argument("--base", metavar="REV")
    parser.add_argument("--level", choices=LEVELS)
    parser.add_argument("--report", action="store_true")
    parser.add_argument("--prune", action="store_true")
    parser.add_argument("--freeze", action="store_true")
    args = parser.parse_args(argv)
    root = args.root
    data = load_debt(root)
    found, advice, noted = scan(root)
    if args.freeze:
        if debt_counts(data):
            print(f"{DEBT} already holds debt: it is frozen, only --prune changes it.", file=sys.stderr)
            return 2
        write_debt(root, data, counts(found))
        data = load_debt(root)
    if args.prune:
        current = counts(found)
        write_debt(root, data, Counter({key: min(count, current[key]) for key, count in debt_counts(data).items() if current[key]}))
        data = load_debt(root)
    level = args.level or data["level"]
    new, stale = judge(found, data)
    problems = []
    if args.base:
        added = added_lines(root, args.base)
        extra = untyped_throws(added)
        found, new = found + extra, new + extra
        # A line a pull request adds is where a new finding most likely is: point there first.
        adds = lambda item: item[2] in added.get(item[1], {})
        new.sort(key=lambda item: not adds(item))
        for rule, path, before, now in grown(root, args.base, data):
            problems.append((path, 1, f"code-rules debt for {rule} grows from {before} to {now}"))
    for rule, path, line, message in new:
        problems.append((path, line, f"{rule}: {message}"))
    for rule, path, gone in stale:
        problems.append((path, 1, f"{rule}: {gone} gone, lower the debt (scripts/check_code_rules.py --prune)"))
    kind = "error" if level == "ratchet" else "warning"
    for path, line, message in problems:
        annotate(kind, path, line, message)
    allowed, current = debt_counts(data), counts(found)
    print(f"Code rules ({level}): count, known debt, without note → new")
    for rule in list(COUNTED) + ["class-not-final"]:
        total = sum(count for (name, _), count in current.items() if name == rule)
        known = sum(count for (name, _), count in allowed.items() if name == rule)
        print(f"  {rule:<19} {total:>5} found, {known:>5} known, {noted[rule]:>4} noted, "
              f"{sum(1 for item in new if item[0] == rule)} new")
    if args.base:
        print(f"  {'untyped-throws':<19} {sum(1 for item in found if item[0] == 'untyped-throws'):>5} on added lines of core/")
    for rule in ("state-flags", "default-case"):
        hits = [item for item in advice if item[0] == rule]
        print(f"  {rule:<19} {len(hits):>5} reported in {len({item[1] for item in hits})} files (informative, not in the debt)")
    if args.report:
        for rule in list(COUNTED) + ["class-not-final"]:
            top = sorted(((count, path) for (name, path), count in allowed.items() if name == rule), reverse=True)[:8]
            print(f"\n{rule}: largest debts")
            for count, path in top:
                print(f"  {count:>4}  {path}")
        for item in advice:
            if item[0] == "state-flags":
                print(f"info: {item[1]}:{item[2]}: {item[3]}")
    if problems and level == "warning":
        print(f"{len(problems)} warning(s). Not blocking before the ratchet (docs/working-on-it/code-rules.md).")
    elif problems:
        print(f"{len(problems)} problem(s) above.")
    else:
        print("Nothing new, no debt gone.")
    return int(bool(problems) and level == "ratchet")


if __name__ == "__main__":
    sys.exit(main())

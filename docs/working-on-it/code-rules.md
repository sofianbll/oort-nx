# Code rules

Ten rules for the Swift code of Oort NX, decided by the maintainer on 2026-12-05. They apply to **new code**. What was there before is counted once in [code-rules-debt.json](../../scripts/code-rules-debt.json); the count may only go down.

Run the check with `scripts/check code-rules` (it is part of `scripts/check`). On a branch, add `--base main`: the debt list may then only shrink against `main`, and new `throws` in `core/` must be typed.

## The rules

| # | Rule | Checked by |
|---|---|---|
| 1 | **One state, one `enum`.** No `Bool?` field, no three flags that describe one state. One place computes the state; screens read it. | Reported (`state-flags`), never blocking: a script cannot tell a state from a set of settings. Review decides. |
| 2 | **No `default:` on an enum of ours.** `switch` stays exhaustive, so a new case is a compile error where it matters. | Reported (`default-case`), never blocking: without types, text cannot tell which `switch` is on our enum. The compiler already enforces exhaustiveness. |
| 3 | **No `try?` without a reason.** A cause that matters goes up to the screen; one that does not is ignored in writing. | Counted (`try-optional`). Note: `// ignored: <reason>`. |
| 4 | **Typed errors at the core's edges.** `throws(MyError)` in `core/`. An error has a stable code and a player-facing text, kept apart. | Counted on **added lines** of `core/OortCore` and `core/OortLibrary` only (`untyped-throws`, needs `--base`). |
| 5 | **A contract before an implementation.** A new provider or engine goes behind a `protocol`, with conformance tests shared by all implementations. | Review. |
| 6 | **No free-form JSON at the edges.** Use a `Codable` type, not `[String: Any]` or `JSONSerialization`. | Counted (`any-dictionary`, `json-serialization`). Note: `// allowed: <reason>`. |
| 7 | **Composition before inheritance.** A `class` is `final`, or says why it is not. | Counted (`class-not-final`). Note: `// allowed: <reason>`. |
| 8 | **Types that forbid the impossible.** Distinct identifiers (`Ref<Role>`), checked states (`VerifiedCopy`), no `String` for a path or an identifier. | Review. |
| 9 | **Concurrency: `actor` and `Sendable` by default.** `@unchecked Sendable`, `NSLock` and `nonisolated(unsafe)` only with a reason. | Counted (`unchecked-sendable`, `lock`, `unsafe-isolation`). Note: `// allowed: <reason>`. |
| 10 | **Every rule can be verified.** | `scripts/check --list` names the check; each rule has a test that makes it fail on purpose ([test_code_rules.py](../../scripts/tests/CodeRulesChecks/test_code_rules.py)). |

## Notes

A note is a comment with a keyword, a colon and a reason of at least three characters, on the line of the occurrence or the line right above it:

~~~swift
let size = try? FileManager.default.attributesOfItem(atPath: path) // ignored: a missing file has no size to show
// allowed: the C callback of the engine cannot await
let lock = NSLock()
~~~

`ignored:` goes with `try?`, `allowed:` with the others. A note without a reason, or with the other keyword, does not count. A noted occurrence is not debt; the summary prints how many there are.

The check reads Swift code only: comments and string contents are blanked first, so a `try?` in a comment or a text is not counted. A false positive is fixed in `scripts/check_code_rules.py`, never by a note in the app.

## Three levels

1. **Warning** (now, until 0.6.3 is published). The check runs, prints the counts and one warning per occurrence the debt list does not hold (a GitHub annotation in a pull request), and **never fails**. `"level": "warning"` in the debt list.
2. **Ratchet** (from 0.7.0). The same check **fails** on any new occurrence, on a debt list that grew, and on debt that is gone but still listed (`scripts/check_code_rules.py --prune` lowers it). A file the list does not know starts at zero; a file can only lose debt. New `throws` in `core/` must be typed. Switching is one word: set `"level": "ratchet"` in the debt list.
3. **Zero**, module by module, once a module is clean: `core/OortCore` first, then `core/OortLibrary`, then the adapter. Add the module's folder to `"zero"` in the debt list; any occurrence under it then fails, whatever the list says, and its entries are removed.

The path from one level to the next is a change of the debt list and of this page, in a pull request of its own.

## Reading the result

~~~text
Code rules (warning): count, known debt, without note → new
  try-optional         1325 found,  1325 known,    0 noted, 0 new
  ...
~~~

`found` is what the code holds without a note, `known` what the debt list allows, `noted` what a note justifies. `new` is what is past the debt of its file: in a pull request, the occurrences on added lines come first. The two reported rules print how many cases they see and where; they are not in the debt list.

## What this does not prove

The check counts text. It does not know the type a `switch` is on (rule 2), whether three flags are one state (rule 1), or whether a reason is a good one. It does not read Rust. When the Rust pilot exists, the same rules are checked by `cargo clippy -- -D warnings` (`unwrap_used`, `expect_used`, `panic`, `wildcard_enum_match_arm`, `let_underscore_must_use`) and `cargo fmt --check` in `scripts/check`.

## Measuring the debt

Each release states the counts of the debt list in the `CHANGELOG` section "Internal", from start to end of the version. Targets: `try?` halved before 0.7.0, down 90 % (outside previews and artwork) before 0.8.0. A file touched by a pull request is a file cleaned: its `try?` are replaced by `try` with a typed `catch`, or noted.

---
name: oort-release
description: Prepare an Oort NX release for the maintainer: clean tree, checks, pinned engine, French notes, CHANGELOG move and artifact digests. Use when the maintainer asks for a release candidate or a package check. Never publishes, tags or pushes without an explicit request for that exact step.
---

# Prepare an Oort NX release

## When to use

- The maintainer asks to prepare, verify or describe a release.
- Do not use it to publish. Publishing is a separate, explicit action by the maintainer.

## Steps

1. Read [development.md, Release packaging](../../../docs/working-on-it/development.md#release-packaging) and [branch rules](../../../docs/working-on-it/branch-rules.md).
2. Check that `git status --short` is empty. Rehearse on the authorized branch; use `main` for an approved release tag.
3. Check the version in `VERSION` matches the intended release, and that the engine pin is an exact commit of a tested fork, never a branch.
4. Run `scripts/check` and `scripts/check swift` under [test isolation](../oort-change/SKILL.md#test-isolation). Record each result.
5. Keep rehearsal notes under **Unreleased**. Before creating an approved tag, move the release notes into a dated section in [CHANGELOG.md](../../../CHANGELOG.md), commit them with `VERSION`, and run `scripts/release --check-tag` with the proposed tag. The site reads these files from the tag.
6. Draft the French and English notes from [perso-release-notes.md](../../../docs/working-on-it/perso-release-notes.md). Each language opens with its short summary, **En bref** and **In short**: the app's update dialogs show only that. Link the engine commit and the known limits.
7. Build with `scripts/release` or rehearse with the release workflow's manual dispatch. Record the read-back version and SHA-256 of each artifact.
8. List what remains for the maintainer: manual checks, notarisation, the release decision.

## Proof

- Tree state, version, engine pin and each check with its result.
- SHA-256 digests of the local artifacts.
- The draft notes, in French.

## Stop

- Never publish, tag or push without an explicit request for that step.
- Publish an approved draft from the maintainer's account or an authorized GitHub App, never with `GITHUB_TOKEN`. The site's deployment secret belongs only to the site workflow.
- A check that fails blocks the release. Report it with its output; do not skip it.
- Changing the engine pin or the signing identity is the maintainer's decision.

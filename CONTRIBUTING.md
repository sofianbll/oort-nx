# Contributing to Oort NX

Thank you for helping. Oort NX is an independent app that organizes and launches Switch games through the nxnative engine. It is derived from [Arcane by Bium23](https://github.com/Bium23/NxLibrary) and is maintained on its own. Participation follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Start here

1. Read the [README](README.md) to know what the app does today.
2. Search the [issues](https://github.com/sofianbll/oort-nx/issues) for your problem or idea before you open one.
3. Choose the form that fits:

| You have… | Use |
|---|---|
| A bug on macOS, Windows, Linux, Android or iPhone/iPad | The bug form for that system |
| An idea or a need | The idea form. Describe the need before the solution |
| A game that starts, plays or fails | The game form (no game files) |
| A controller that does not work as expected | The controller form |
| A wrong or unclear translation | An issue with the language, current wording and a suggested correction |
| A security problem or a possible leak | [SECURITY.md](SECURITY.md), privately. Never in a public issue |

Keep a first pull request small: one behaviour, one reason. For a change that touches data, access, the engine or releases, open an issue first and agree on the scope.

## Pick your system

| System | Where the code is | Status |
|---|---|---|
| macOS | `main`: `apps/mac/OortMac` (app), `core/OortLibrary`, `engines/nxnative/NxnativeAdapter`, `core/OortCore` | Main product |
| Windows and Linux | `main` (`apps/pc/`) | See the [PC build and test guide](docs/working-on-it/pc.md) |
| Android | `alpha/android` branch (`android/`) | Alpha. Ask in an issue before a pull request |
| iPhone and iPad | `alpha/ios` branch (`mobile/`) | Alpha. Ask in an issue before a pull request |

The core rules for every system live in `core/OortCore` (Foundation only) and `core/OortLibrary`. The allowed dependencies between modules are in the [architecture map](docs/working-on-it/architecture-map.md). Check them with `python3 scripts/check_module_boundaries.py`.

Read before you change code:

1. [AGENTS.md](AGENTS.md): the project rules.
2. [Architecture](docs/how-it-works/architecture.md) and [architecture map](docs/working-on-it/architecture-map.md).
3. [Conventions](docs/working-on-it/conventions.md): where new code goes, with one recipe per kind of change.
4. [File map](docs/working-on-it/file-map.md): one row per file. Update it in the same change.

## Set up

- macOS with Xcode 27.2. Use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for Swift commands.
- Python 3 for the scripts in `scripts/`. No package install is needed for the checks.
- Never patch the engine checkout on your Mac. The engine is pinned by URL and commit. See the [development guide](docs/working-on-it/development.md).

## Test before you open a pull request

Start any change with the [oort-change](.agents/skills/oort-change/SKILL.md) list: it picks the [criteria](docs/working-on-it/change-criteria.md) that apply. Then run what CI runs:

~~~sh
scripts/check               # every rule; add --base main on a branch: debt lists only shrink
scripts/check swift         # every Swift test
~~~

`scripts/check --list` shows each rule, the commands behind it and the tests that make it fail on purpose.

New Swift code follows the [code rules](docs/working-on-it/code-rules.md) (no unexplained `try?`, no free-form JSON, `final` classes, typed errors in `core/`…). `scripts/check code-rules` counts them against a debt list that only shrinks; it is a warning until the ratchet level, and the page says how each rule is justified in writing.

Passing checks prove the code builds and that the automated rules hold. They do not replace a manual check of the app, a controller or a real game. Say which checks you ran and which manual check is still needed.

Use synthetic fixtures in tests. Never commit a game, a key, a save, an extracted file or a personal path.

## Screenshots

- Use synthetic data only: the headless harness and the fixtures in `Tests/`.
- Crop to the changed screen. Remove personal paths, account names, serial numbers and notifications.
- For a visual change, show each changed screen before and after, in French and in English when the text changed.
- Prepare publishable images as described in [docs/media](docs/media/README.md). Do not commit a screenshot unless it illustrates the documentation.

## Credits and licences

- The code is under the [MIT licence](LICENSE). Your contribution is under the same licence.
- Keep the notices in [NOTICE](NOTICE) and each licence of the code you reuse.
- Credit [Arcane by Bium23](https://github.com/Bium23/NxLibrary) for work it contains, and [Selene by Matthew Silva](https://github.com/mattxslv/Selene) for the design system. Credit [Josef Nemec and Playnite](https://github.com/JosefNemec/Playnite) for any picker work taken from Playnite.
- A licence on code is not permission to use branding or other assets.
- Every project, service, font or symbol in use has its entry in [design/credits.json](design/credits.json), the only list: run `scripts/generate` after editing it.
- A new dependency needs a compatible licence, an entry in `design/credits.json` and `NOTICE` and, for the engine runtime, an entry in `engines/nxnative/runtime.lock`.

### Importing from Arcane

Oort NX does not merge or follow Arcane automatically. Start from an Oort NX need, then check the Arcane commit, its author, its licence, its dependencies and a test that shows the benefit.

- Import one commit at a time with `git cherry-pick -x` when it applies cleanly.
- For an adaptation, keep the original author, link the full source commit and explain the changes.
- If an import takes more than half a day, discuss it in an issue first.
- Offer reusable fixes upstream, following [Arcane's guide](https://github.com/Bium23/NxLibrary/blob/main/CONTRIBUTING.md).

## Interface translations

The shared source is `core/OortLibrary/Resources/Localizable.xcstrings`. It covers en, it, fr, de, es, pt-BR and zh-Hans.

- Keep keys stable and every typed placeholder.
- Provide quantity variants where the text counts things.
- Leave product names, technical identifiers and user content unchanged.
- Record the language in the pull request and whether a fluent speaker reviewed it.

English is the primary language. Every new text is written in English first and is the source of truth; French and the other languages translate it. Write code, comments, commits, issues and pull requests in English too; French is welcome in discussions.

A machine translation is allowed, but it is marked `needs_review` in the catalogue until a fluent speaker has read it and sets it to `translated`. The pull request that adds it states the language, the number of strings and a sample for the reviewer. English and French are never left in `needs_review`.

Run `scripts/check strings` after any edit. It lists how many strings each language still has waiting for review.

## What we refuse

- Games, ROMs, dumps, firmware, extracted game content and other people's save files.
- Keys, tokens, passwords, certificates and any credential. Do not paste them in issues or commits.
- Personal paths, raw diagnostic files and logs that were not reviewed.
- Nintendo artwork, except the two reviewed platform marks listed in `scripts/check_publication.py`.
- Code that bypasses the compatibility gate, patches a user's engine checkout or follows an engine branch without a pin.
- Circumvention of copy protection, or instructions for it.
- Data collection or telemetry without a clear opt-in and a review.
- Harassment, personal attacks or sharing someone else's private information.

## Pull requests

- Name the branch `feat/`, `fix/`, `docs/` or `chore/` followed by the topic.
- Use the [pull request template](.github/PULL_REQUEST_TEMPLATE.md), criteria list included. French or English is fine.
- State the problem, the change, the checks you ran and the manual check that remains.
- Record a user-visible change under **Unreleased** in [CHANGELOG.md](CHANGELOG.md), focused on the resulting behaviour.
- The maintainer reviews, decides and merges. Passing checks are not approval to publish or install.
- Build packages with `scripts/release`. Only the maintainer authorizes a release. See [branch rules](docs/working-on-it/branch-rules.md).

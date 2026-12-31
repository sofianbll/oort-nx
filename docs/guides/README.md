# Player guides

One guide per system and subject, in French and English, with a picture per step. The site reads these files; nothing is written twice. A guide `docs/guides/fr/<system>/<topic>.md` is the page `https://oortnx.app/guides/<system>/<topic>/`, and `en/` is under `/en/guides/`. [features.json](../features.json) says what each system can do. [writing-rules.md](writing-rules.md) says how a guide is written and kept true.

```
docs/features.json                     the matrix: feature, system, state, version, proof
docs/guides/<fr|en>/<system>/<topic>.md
docs/guides/media/<system>/<name>.<fr|en>.webp    or <name>.webp when one picture serves both languages
```

Systems: `mac`, `windows`, `linux`, `android`, `ios`. Topics: `install`, `first-launch`, `add-…` (one per kind of game), `play`, `controls`, `settings`, `cloud`, `saves`, `updates`, `uninstall`, `troubleshooting`, `data`. Every system answers all of them, except `cloud`.

## A guide

```
---
title: Installer
system: windows
topic: install
order: 1
minutes: 5
tried: One sentence: what was tried, and what was not.
captures: first-empty, missing:smartscreen
---

## Step title
<!-- step open checked f18e2119:desktop/tests/windows/prove.ps1 -->
One to three short sentences. In French, say “tu”. The app's own words are in bold.

![What the picture shows](../../media/windows/first-empty.fr.webp)
```

| Part | Rule |
|---|---|
| `captures` | The picture of each step, in order, the same in both languages. `missing:id` when there is none yet; the step then has `<!-- missing id: what it must show -->` instead of a picture. |
| `step id state proofs…` | The same in both languages. |
| `played` | A person did it on a real machine. |
| `checked` | An automatic check did it with invented games, or drew the screen. |
| `code` | Read in the published code or guide, not tried. |
| `elsewhere` | Another project's page, never tried by us. Needs its https address. |
| A proof | `commit:path` (eight letters, the published commit), a file of this repository, or an https address. |

## Pictures

Invented games only: no real cover, name, account, key or personal path. WebP, at most 200 KB, a stable name. Crop nothing that changes the meaning.

| Pictures | From |
|---|---|
| `mac/` | The probes of `apps/mac/Tests/CatalogAppChecks` at `v0.6.2` (`d3a0758f`: the tour, the save question, Settings › Appearance, Cloud library and About, Home in French); Settings › Controllers, Players, the question « Who is playing with this controller? » and the card « Who plays…? » at `d822c152`; the others at `bf0c3410`, in a throwaway home. In the copies that drew them, the probe's test gradient was replaced by the app's own night colours, and the tour and the save question were drawn a second time in English. `dmg` is a Finder picture of an earlier trial of the same window. |
| `windows/`, `linux/` | The proofs that CI keeps of `apps/pc/tests` (artifacts `proof-windows-x64` and `proof-linux-x64`), at `a030c930`, whose PC interface is the one of 0.6.2. The ones that had not changed are still those of `desktop/tests` at `f18e2119`. Linux steps without a picture of their own use the Windows one, and say so. |
| `android/` | `android/tools/emulator_check.py` at `4dcee186` (0.1.0-alpha.2), Android 16. The ones that had not changed are still those of `1aaff5c0`. |
| `ios/` | `mobile/UITests` at `e3cd6df1`, simulator. |

The version a guide describes is separate from the version in its screenshots. The Mac About pictures show **Version ?**, the engine reference `a8251bb` and manual checks only: they come from a development probe and do not show the release’s version, engine pin, Permissions entry or update states. The Windows About pictures, also used in Linux guides, display **0.6.2**. The Android Settings pictures display **0.1.0-alpha.2**.

## The site

[site/docs](../../site/docs) builds these pages with Astro and Starlight, from these files. To see them: `npm ci && npm run dev` in that folder (Node 26), or `npm run build` for `site/docs/dist`. Only a separate, manual `site.yml` run with `docs_only` replaces the guides on the public site. Each `<!-- step -->` line becomes a folded line under its step title: how the step is known, and its proofs. A `<!-- missing -->` picture is not shown.

## After a release

A guide has no version of its own: it shows its system's version in `features.json`, and so does each cell of the matrix. Mac, Windows and Linux are set to `"release"` and follow the `VERSION` file. Android and iPhone keep a version written by hand, as their releases are separate.

1. Android or iPhone: change the version, commit and release address of the system in `features.json`. Mac, Windows and Linux follow `VERSION`.
2. Look at the guides of the system again. When you replace screenshots, update their provenance here and the note in [`site/docs/src/data.ts`](../../site/docs/src/data.ts). The guide version alone does not date a screenshot.
3. Run `python3 scripts/check_guides.py --strict`. `--json <file>` writes everything the site needs.

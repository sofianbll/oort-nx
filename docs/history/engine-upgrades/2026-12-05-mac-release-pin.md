# 2026-12-05: Mac release pin — 29f84a30 → 72ada8e7

The Mac release pin moves from `29f84a30876f1516bd1dc3c92fcf93ae900785e7` to `72ada8e7efc886063d5ebbae651eba6d4f15a96f` on the same nxnative fork, branch `perso-nextendo`. The range holds two commits. The upstream fallback used by Dev builds is separate and stays unchanged.

[Engine comparison](https://github.com/sofianbll/nxnative/compare/29f84a30...72ada8e7)

| Area | Adoption |
|---|---|
| Nextendo never blocks (`d6505497`) | A build goes on without Nextendo when it does not answer. The Nextendo game patch and Nextendo services stages end with `ok` and `warn` instead of failing, and the launch checks wait 1 to 5 seconds. Oort already handles this: the warned stages show a short translated warning, and an app without Online mode plays offline (pull request #12). |
| Mario Kart World boats (`72ada8e7`) | Engine only: small GPU-written sparse textures share tiles, so rideable boats in Free Roam no longer destroy themselves. Used on the next compilation. |
| Build and setup | The CLI flags used by Oort are unchanged: no change to `scripts/build_ipa_from_nsp.py` options, `docs/env_switches.tsv` or `dmsh_chain.lock`. Metal 32023.922 and the Xcode 27.2 minimum stay the same. Installed game apps keep their bundled engine. |

The only `Front-ends:` line in the range is the Nextendo one: stages can end with `warn true`, and an app has no Nextendo mode when `nextendo_build` returns no routes. Oort's `BuildEventParser`, `BuildWarningCopy`, `PortingFailureClassifier` and the launch fallback cover both.

The maintainer asked for adoption without a real-game pilot. Checks: the repository checks only. No game was built or launched, so this note does not certify gameplay on any title.

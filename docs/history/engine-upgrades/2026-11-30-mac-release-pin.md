# 2026-11-30: Mac release pin — 46612553 → 29f84a30

The Mac release pin moves from `46612553ee409a7f42549d0533cb76655e72cd77` to `29f84a30876f1516bd1dc3c92fcf93ae900785e7` on the same nxnative fork. The new commit is published on `perso-nextendo`. It incorporates upstream through `108ce101`, keeping the fork's Nextendo, local multiplayer, controllers and overlays. The upstream fallback used by Dev builds is separate and stays unchanged.

[Engine comparison](https://github.com/sofianbll/nxnative/compare/46612553...29f84a30) · [Generated shader tables](https://github.com/seedds/nxnative/commit/fa07c09f) · [Joy-Con rejoin](https://github.com/seedds/nxnative/commit/31cbdf1f)

| Area | Adoption |
|---|---|
| Rendering and shaders | Engine only: updated translation chain and shader tables generated during compilation. Metal 32023.922 and the Xcode 27.2 minimum stay the same. |
| Runtime, input, display and game profiles | Engine only: supported profiles and fixes are used on the next compilation. Existing game apps continue to use their bundled engine. |
| Save sync | The existing cloud archive remains readable by both engine versions; capacity records stay local. A synthetic old/new round trip verified the save data. |
| Build and setup | The CLI flags used by Oort are still present. The packaged runtime already includes the required build dependencies. No new controls or diagnostic switches are exposed. |

The checked Xcode 27.2 and Metal 32023.922 match Oort's compatibility requirements and the engine lock. The maintainer explicitly chose adoption without a real-game pilot. Engine verification used host tests, synthetic save and rendering fixtures, and Mac and iOS compilation. This pin does not certify gameplay on any title or replace a game app or an Oort release.

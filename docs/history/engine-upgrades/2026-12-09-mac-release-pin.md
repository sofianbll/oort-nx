# 2026-12-09: Mac release pin — 72ada8e7 → a12c1928

The Mac release pin moves from `72ada8e7efc886063d5ebbae651eba6d4f15a96f` to `a12c19288b79f4dac7c0410f16a1c872d862c1a6` on the same nxnative fork, branch `perso-nextendo`. The range holds five commits, each a cherry-pick of an upstream commit made with `-x`. The upstream fallback used by Dev builds is separate and stays unchanged.

[Engine comparison](https://github.com/sofianbll/nxnative/compare/72ada8e7...a12c1928)

| Area | Upstream commit | Adoption |
|---|---|---|
| Controllers | `6499442b4` | Engine only: a missing external controller bus no longer stops the host; adds the NES Classics profile. |
| Controllers | `c93492cbb` | Engine only: Stadia controllers rumble through the shared HID report. |
| Controllers | `86077cd35` | Engine only: fixes a crash with a statically linked JCMS. |
| Display | `0f65c9d07` | New setting **TV resolution** (`DM_DISPLAY_RES`, 720p to 4K): the picture size announced to Switch 2 games in TV mode. Oort lists it under Picture, with its text in all seven languages. It appears only for apps built with this engine whose game asks for the resolution. |
| Display | `0da66bdbc` | Engine only: the presentation follows the real refresh period on slower screens. |

The only `Front-ends:` line in the range is `DM_DISPLAY_RES`: a choice row in the Game section, default Automatic, shown only in TV mode (`needs=DM_OPMODE=1`). Oort already reads `needs`, so the row needs no code; only its place in `game-settings-nxnative.json` and its translations are added. The CLI flags, the build stages and Metal 32023.922 with the Xcode 27.2 minimum are unchanged. Installed game apps keep their bundled engine.

Not adopted: the soft keyboard fix `6802c2935`, deferred. The other upstream work stays for later stages of the engine merge.

The maintainer asked for adoption without a real-game pilot. Checks: the repository checks only. No game was built or launched, so this note does not certify gameplay on any title.

# 2026-12-10: Mac release pin — a12c1928 → 959ed067

The Mac release pin moves from `a12c19288b79f4dac7c0410f16a1c872d862c1a6` to `959ed0672f7dc4db31b41e14825d0576fff1b8be` on the same nxnative fork, branch `perso-nextendo`. The range holds four commits on top of the published one, with no rewrite. The upstream fallback used by Dev builds is separate and stays unchanged.

[Engine comparison](https://github.com/sofianbll/nxnative/compare/a12c1928...959ed067)

| Area | Commit | Adoption |
|---|---|---|
| Nextendo | `adc375bc7` | Engine only: a missing or damaged Nextendo service profile starts the game offline instead of showing an alert and exiting. The launcher logs one line starting with `launcher: Nextendo:`. |
| Offline start | `e510a607e` | Engine only: creating an SSL context offline now succeeds, which some games need at launch. |
| Window and keyboard | `188b1591d` | Engine only: `DM_WINDOW_SIZE` (1x, 1.5x, 2x, fill, `<W>x<H>`) and `DM_WINDOW_REMEMBER`, Mac only. The window size is kept per game, and the keyboard help names keys as the Mac's layout prints them. |
| Window and keyboard | `959ed0672` | Engine only: the menus' ⌘1 to ⌘4 and ⌘/ work without Shift on an AZERTY keyboard. |

Two `Front-ends:` lines carry a contract. `DM_WINDOW_SIZE` and `DM_WINDOW_REMEMBER` are not in `settings.tsv`, and Oort never sets them, so no setting row is added and the engine's own saved size applies. If Oort sets `DM_WINDOW_SIZE` one day, a value different from the last one replaces the size the player had picked. A bad Nextendo profile now starts offline: Oort's offline fallback from the earlier pins already covers it, and the CLI flags, the build stages and Metal 32023.922 with the Xcode 27.2 minimum are unchanged. Installed game apps keep their bundled engine.

The maintainer asked for adoption without a real-game pilot. Checks: the repository checks only here. The engine side ran its host tests, an iOS compile check and its test suite; no game was built or launched, so this note does not certify gameplay on any title.

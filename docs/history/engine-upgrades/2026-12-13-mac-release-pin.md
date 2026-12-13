# Mac release engine: `959ed0672` → `0afea1b58`

The Mac release pin moves from `959ed0672f7dc4db31b41e14825d0576fff1b8be` to [`0afea1b58d6454c8015ec9365d1f9bc8c58fac27`](https://github.com/sofianbll/nxnative/commit/0afea1b58d6454c8015ec9365d1f9bc8c58fac27) on `sofianbll/nxnative:perso-nextendo`. The range contains 474 commits, including 451 from upstream through `442acc377`. The Dev fallback is independent.

## What changes for a player

| Area | Effect and adoption |
|---|---|
| Saves | **Interface and engine.** Play explains a save held by another program, before changing game files. Back closes the notice; Try again checks again. The engine refuses a second mount (`0xE02`). When the previous launch is sending to the cloud, the engine can wait up to 12 seconds. The cloud archive format stays readable by older builds. Old game apps still have their old engine; they do not take this lock. |
| Shaders and frame pacing | **Engine only.** The new shader chain invalidates old shader libraries; the first rebuild translates them all. The Metal requirement stays `32023.922` on macOS and iOS. Games stuck at 30 fps can return to 60; keeping GPU work ready can cost more power. Frame interpolation stays off. |
| Logs and screenshots | **Engine only.** New logs use `0600`; typed text and the Nextendo account name are no longer logged. Some network and crash information can still be present. The Window menu and ⌘⇧S save in-game screenshots; the controller's Capture button keeps its existing system action. |
| Input, display, microphone | **Engine only.** Single Joy-Con SL/SR support and legacy microphone input improvements. Microphone and background controller input stay off by default. TV resolution already has a setting in Oort. |
| Game profiles | **Engine only.** More profiles and revisions are recognised. Mario Kart World gets pipeline prewarm seeds (`bb865c46`) and a sparse-texture fix (`4d256070`) reviewed for disappearing boats in 1.8. Neither establishes the behaviour of the base version on a specific Mac. |
| Network | **Engine only.** The fork keeps its existing modes and Nextendo routing. Bonjour discovery is available in the engine, off by default; no new Oort option or peer list. |
| Build and extraction | **Existing Oort workflow.** Build-time `--exefs-patches` / `DM_EXEFS_PATCHES` accepts patch folders; Oort's switchable code mods still use `DM_CODE_MODS`. The engine rejects this new build-time flag with `--nextendo`. Oort does not send the flag. The README installation list and `.github/requirements/tools.txt` are unchanged; no new Python wheel or Metal asset is required. |

## Front-end contract

| Commit | Decision |
|---|---|
| `00a3a009` | Engine only: private log fields and file permissions. |
| `c34de136` | Engine only: Bonjour declarations; `DM_LAN_DISCOVERY` stays off, no `DM_LAN_PEERS` control. |
| `768b44c3` | Interface: save lock refusal. Engine defaults retained for `DM_GPU_KEEP` and `DM_NVN_UB_SNAP`. No Oort controls for `DM_FRAMEGEN`, `DM_PAD_BACKGROUND`, `DM_AOC_OVERLAY_<n>` or `DM_SDCARD`. |
| `1f3cd98d` | Engine only: rebuild shader libraries. The integrated translator's source fingerprint is `2c203d795f14ab87`. |
| `a841a80c` | Not adopted: `--default-gpu` / `DM_PSO_DEFAULT_GPU` selects an iOS pipeline target, outside this Mac pin. |
| `0da979e9`, `76d2d9c9` | Not adopted: separate DLC overlays, SD-card mounts and baked ExeFS patches are not part of Oort's mod flow. |
| `037c9f69` | Engine only: Mac screenshot menu and shortcut, no capture-button override. |
| `dc9d8284` | Not adopted: the iOS Photos prompt and menu text contract do not change this Mac release. |
| `0f65c9d0` | Already in the interface: `DM_DISPLAY_RES`, Auto by default in TV mode. |
| `e99010f4` | Engine only: `DM_MIC` now applies to legacy AudioIn as well, off by default. |
| `145a51ae` | Engine only: preserve the engine's Joy-Con inputs; no new Oort controller action. |
| `40cb5847` | Not adopted: Oort keeps its existing launch receipts and does not subscribe to `DM_EVENTS`. |
| `5c8e97be` | Not adopted: no Oort amiibo picker or launch setting. |

All 43 switches named in `game-settings-nxnative.json` are present in both revisions' `docs/env_switches.tsv`. All 29 also present in `dm/games/settings.tsv` have identical rows. Among the 43 documented entries, only `DM_MIC` changes description, keeping its default. This includes the fork's `DM_PICTURE_FIT` and the existing default for `DM_NVN_ENC_THREAD`.

## Verification and rollback

The launch preflight is advisory. It never creates or takes a lock, and the engine still decides if a save becomes busy after the check or the game starts outside Oort. Custom save paths, unknown results and cloud sends do not cause Oort to refuse Play. A title may continue playing after a mount refusal; an in-game indication alone does not establish that it saved progress.

The engine integration compiled the Mario Kart World host profile without running the game. It reported 319/320 tool tests and 179/185 graphics checks; the remaining failures also occur upstream. Real saves, the cloud handoff, the first shader rebuild and in-game behaviour still need the maintainer's check. No real-game pilot accompanies this pin.

To roll back the scope of the release, restore the previous Oort pin; do not revert the upstream merges. A game already rebuilt keeps its embedded engine until its app is replaced or rebuilt again. Before the first rebuild, copy the current save with the game closed.

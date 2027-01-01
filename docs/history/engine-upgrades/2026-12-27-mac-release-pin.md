# Mac release engine: `0afea1b58` → `db3c9f1f5`

The Mac release pin moves from `0afea1b58d6454c8015ec9365d1f9bc8c58fac27` to [`db3c9f1f5e69d03411afbe126e8b9ccd97863d17`](https://github.com/sofianbll/nxnative/commit/db3c9f1f5e69d03411afbe126e8b9ccd97863d17) on `sofianbll/nxnative:perso-nextendo`. The [range](https://github.com/sofianbll/nxnative/compare/0afea1b58d6454c8015ec9365d1f9bc8c58fac27...db3c9f1f5e69d03411afbe126e8b9ccd97863d17) has 1,326 commits, 1,298 of them from upstream through `67b5e6d21`. It passes through `9c8e8f91c`, which was published on the fork but never pinned here. The Dev fallback is independent.

The maintainer asked for this update because of texture glitches in games. The range has upstream fixes for such glitches. The maintainer built Mario Kart World with this engine on 1 January 2027, from a Dev build of Oort and with Metal `32023.928`, not the tested `32023.922`. What it does to the textures is not reported yet, so the effect on a given game is not proved.

## What changes after a game is rebuilt

| Area | Effect |
|---|---|
| Textures | Upstream fixes for textures that stay on an older image (`565c8cbd7`), games that use several texture pools (`97ea6e6f0`), textures replaced by nothing when memory is full (`54f7b9011`), Switch 2 texture flicker (`82bf71f7a`), and flickering scenery in Mario Kart World (`bb2600836`, `e7946ec1f`). The previous pin has the change that brought that scenery flicker back (`583949827`), not its fix. |
| Shaders | The chain changes from `b31301353e1c` to `a1dafbb747a1`: the first rebuild of each game translates all its shaders again. Metal `32023.922` stays the exact requirement; the fork keeps its strict check where upstream now accepts newer compilers. |
| Engine program | One engine program now serves every game and reads `game_profile.tsv`, which the engine's packer puts beside it. Oort already builds through that packer. |
| Frame rate | Eleven profiles that both engines have now default to 60 fps. Ten had no frame-rate row; Romancing SaGa 3 moves from 30. A choice the player saved still wins. |
| Single Joy-Con | When a game accepts a pair but not a single Joy-Con, it now sees half a pair and the stick is not turned, as on the console (`65df253d0`). The fork used to turn it. |
| Saves | The lock files that Oort reads before Play keep the same names and meaning. The engine now also releases the lock before it closes the file. |

## Front-end contract

Every commit in the range with a `Front-ends:` line has a decision.

### From `9c8e8f91c` to `db3c9f1f5`

| Commit | Decision |
|---|---|
| `32bfd410e`, `9308ed8e6` | Interface: `DM_WINDOW_TOP` joins General, off by default. Only `1` works: the fork left out upstream's `spaces` value, which its engine reads as off. |
| `62c68eb7e` | Interface, no code change: the pipeline archive reports a render step, then a compute step, each with its own count. Under **Archiving pipelines** the player reads `4 / 4 batches (100%)`, then `0 / 3 batches (0%)`: the count replaces the step's name at once, so only the log says render or compute. The overall percentage does not move back; it stands still during the second count. `PipelineArchiveProgress` does not know the new lines; the screen uses the engine's count, as before. |
| `383aca015` | Interface, already so: Oort asks a game to quit through `NSRunningApplication` and forces it after five seconds. |
| `bb79c84af` | Half in the fork: the programs of one game share their cloud title, but `.sync` still holds only a hash. See [Not in the fork's engine](#not-in-the-forks-engine). Oort never reads that file's content. |
| `2c53cfb8e`, `85304c10e`, `2d7e4d5e3`, `8082699f8` | Engine only: rendering, no front-end effect. |
| `4130f469f` | Not adopted: Oort passes mod folders at launch with `DM_ROMFS_OVERLAY` and never bakes them in with `--romfs-overlay`. |
| `f7e37e30a` | Not adopted: `--default-gpu` is gone, and Oort never sent it. Metal 4 pipelines become the default on iOS; they already were on the Mac. |
| `e5eb05748`, `d2ea0e6bb` | Not adopted: iOS menu text and RomFS image names, outside the Mac pin. |
| `a64f76d41` | Not adopted: the fork left DualShock 3 support out. |

### From `0afea1b58` to `9c8e8f91c`

| Commit | Decision |
|---|---|
| `fdeb84af8`, `1596a6d93` | Interface: `DM_PAD_BACKGROUND` joins Controls and `DM_VARIABLE_STEP` joins Picture, both off by default. |
| `632039888` | Engine only: the display identifier and Fill stay as they are. |
| `290cd2759`, `581c73cc4`, `08bc51d23`, `bc517ec91`, `fd4d438ac` | Engine only: shader libraries are rebuilt together with their host. |
| `17ec7e55b`, `9ad6b1e9c` | Engine only: cheat files are read again while the game runs; Oort's cheat flow is the same. |
| `690d0d573` | Engine only: Oort gives its own output and work folders and ignores the added `game.build` field. |
| `06ae23e6c` | Engine only: the dead zone variables work, but the fork offers no row for them. |
| `6a9f64439`, `c1ee242c0` | Engine only: new game profiles. |
| `5272afa21`, `5566510f2`, `1d7db133d`, `ba97cd07c`, `62999dad7` | Not adopted: the fork keeps its own key and button mapping. GL and GR cannot be remapped; upstream's modifier keys, Xbox letters and Steam Controller driver are left out. |
| `2a0dddc7c`, `625606ffe`, `e1512c455` | Not adopted: pause on focus loss, the prewarm list command and native error windows are left out of the fork or not called by Oort. |
| `2589dfc53` | Not adopted: the fork keeps its account registry and its cloud save path. |
| `6c602ce0d`, `ff041591a`, `12c5b2626`, `a9a797fbc`, `6e416dc75` | Not adopted: iOS packing, stereo sound, touch menus and viewport, outside the Mac pin. |

### Not in the fork's engine

These upstream commits are in the range, but the fork's code does not have their fix. The previous pin does not have it either. The effects are the ones upstream describes. Only the first was reproduced, on invented saves.

| Commit | What still happens |
|---|---|
| `bb79c84af`, half | After the player changes the cloud folder, the engine can put an older save from that folder in place of the Mac's, without asking. The replaced save stays in the backups. |
| `d36f4a171`, `44cce21c1` | On Mac, quitting a game does not wait for it to finish writing its save (upstream saw it on Kingdom Hearts II Final Mix). |
| `0c6afb0e5` | On macOS 27.3, some controllers made to work like a Switch Pro Controller connect but send nothing. |
| `3bb518f05` | In local network play, a game can believe that the Internet is there and try again without end (upstream saw it on FC 27). |
| `655b3eb86`, half | On iPhone only, outside the Mac pin: iOS can close a game left in the background, because its save lock is still held. |

## Settings

All 43 settings that Oort already listed exist in both engines. None disappeared.

| Settings | State |
|---|---|
| 41 of 43 | Kept: same row in the engine's table, or same variable where the table has none. `DM_PICTURE_FIT` and `DM_SCREEN_ASPECT`, which upstream removed, are among them. `DM_DISPLAY_RES` keeps its default and now also reaches Switch 2 games that use Vulkan. |
| `DM_RUMBLE_GAIN` | Changed: the range goes from 0–3 to 0–16 in steps of 0.5; the default stays 1. Oort's shortcut keeps its four whole values. |
| `DM_PSO_MTL4` | Changed on iOS only, where it is now on by default. On the Mac it already was. |

Five rows are new, all off by default. Oort shows four of them, sorted and in its seven languages, with help that says what the player gets:

| Setting | Category | Offered | What the engine does |
|---|---|---|---|
| `DM_WINDOW_TOP` | General | Every Mac game | `1` keeps the game window above other windows; the green button still opens fullscreen. |
| `DM_VARIABLE_STEP` | Picture | Zelda: Breath of the Wild and Tears of the Kingdom, at 60 fps | `1` lets a heavy scene run between 30 and 60 fps, instead of 30. |
| `DM_PAD_BACKGROUND` | Controls | Every Mac game | `1` keeps the controllers on while another app is in front. The game is still told that it lost the focus, so some games pause. |
| `DM_AUDIO_MUTE` | Sound | Every game | `1` silences the game. |

`DM_PSO_WARM_MAX`, the startup shader limit, stays in the engine only. While **Metal 4 pipelines** is on, its default, the engine ignores the limit, and its text promises a faster start that would not come. `engineOnly` in `game-settings-nxnative.json` keeps it out of every list; a line in `env.txt` still reaches the engine.

A game app built with an older engine does not have these rows. They were looked at on off-screen captures, in French and English, with an invented game and the settings list that this engine writes.

## Verification and rollback

The README `pip install` line and `.github/requirements/tools.txt` are the same in both engines, so `engines/nxnative/runtime.lock` does not change. The build script still accepts every flag that Oort sends, and the fixed messages that Oort reads in a failed build are all still in the engine.

The engine integration ran its own tests without a game. Host and tool tests passed. 272 of 278 off-screen graphics checks passed; four of the six failures already happen with the engine published before it, and the other two come and go, upstream too.

On Oort's side, the Swift tests for the settings, the porting progress, the failure messages and `EngineRuntimeRequirementsTests` passed against this exact engine commit.

No result yet for: a certified build, a first start with rebuilt shaders, a save, a single Joy-Con, an iPhone, multiplayer and cloud. No completed real-game pilot accompanies this pin.

To go back, restore the previous commit in `engines/nxnative/release-pin.json`; do not revert the upstream merges. A game already rebuilt keeps its engine until its app is replaced or rebuilt. Copy its save, with the game closed, before the first rebuild.

# oort-core, the companion

`oort-core` (Swift 6, `apps/pc/companion`, `apps/pc/cli`) holds the desktop app's logic. The window starts it and talks over its standard input and output: one JSON request per line, one JSON reply per line, in order. It ends when its input closes.

```
→ {"id":7,"method":"game","params":{"id":"…"}}
← {"id":7,"result":{…}}          or  {"id":7,"error":"inputs-missing"}
```

An `error` is a short code the window puts into words, never the system's own text; `disk` comes with a `detail`. The host's own codes: `already-playing`, `already-preparing`, `already-open` (another Oort holds this data folder), `core-start`, `core-lost`, and for a program that did not start `program-missing`, `start-denied`, `start-elevation` (Windows error 740) or `start`. The companion opens no connection and starts no process: when information online is on, it says which address to read, and the host reads it. It writes in `--data`, and in the settings files a game's manifest declares (`Places.mayWrite`).

`hello.version` comes from the root `VERSION`, like the Rust host's User-Agent. The guide uses it to show What's New once per version without reopening the first steps.

| Methods | What they do |
|---|---|
| `hello`, `view` | What the window needs to draw itself; `hello` takes the system's `languages`, and gives `onlineQuestion`: the question asked before information online is on (`title`, `text`, `no`, `yes`, as `[key, count?, args…]`), in the first steps and from a game's details, and `gameSources`: a program, a folder of games, as rows (`id`, `title`, `sub`, `icon`, `open`) for the first steps and Add game |
| `library`, `library.rescan` | Games of a tab, searched and sorted (`LibraryQuery`), and `missing`: the game folders that are not there (a drive unplugged), which give no games until they are back |
| `folders`, `folders.add`, `folders.remove`, `programs.add`, `programs.remove`, `programs.rename`, `programs.relink`, `programs.about` | Where games are; what a program says of itself. `programs.relink` points a moved program at its new file and keeps its key, so the game keeps its play time, favorite and pictures; the options a shortcut gave are replaced by the new one's, and the player's own stay. `folders` gives each program's game `id` and whether its file is `found`. A program can be a `.desktop` entry: its command, options and `Path` are kept, never read by a shell. On Windows a program can be a `.lnk`: the host reads it (`shortcut.rs`) and gives `link: {program, args, directory}`, in place of whatever the page sent; a program on the network stops there (`shortcut-network`), and a shortcut kept by Windows Installer does not read, for its path can be an icon's. A file named by those options is never looked at. A `.url` is accepted for `steam://rungameid/<number>` only; for it, and for an entry that starts such an address, `added` is then the game Steam installed (`steam-off` while Steam is not turned on, `steam-link` for anything else). `programs.about` refuses with the same codes |
| `game`, `game.favorite`, `game.input`, `game.setting`, `game.option`, `game.folder`, `game.link` | One game: its files, settings, setup choices and checks for its HTTPS links. Its `state` says what its main button does: `ready`, `inputs` (files to choose), `prepare`, `unsupported` (files to copy into its folder, or a file its project downloads; `reason` and `unsupported` say which), `missing` (its program moved) or `broken` (its manifest cannot be read). An input the player copies has `place`: the folder, the names the manifest gives and whether they are `found`; `game.folder` with `input:<id>` names that folder, or the nearest one that is there. `game` supplies `information.pictures` (the subtitle for Pictures and information) and `information.online` (the row whose `open` leads to the consent question or the match page). |
| `game.art`* | The path of one of a game's pictures (`cover`, `icon`, `hero`, `logo`, and `mark`, its program's icon) |
| `game.picture` | A picture the player chose, copied into the app's folder, or put away |
| `guide` | The first steps: open or not, at which page, done; `steam`: Steam's row of the games page before it is read, while it is looked for (`looking`) and if the core does not answer (`unanswered`), drawn like the rows of `integrations` |
| `steam`, `steam.set`, `steam.where`*, `steam.updating`* | The games Steam installed. A launch plan of one is `{steam, folder}`: the host hands Steam the number |
| `online`, `online.set`, `online.clear`, `online.none` | Information online: on, off, put away, none for this game |
| `integrations` (or `at: settings`) | `screens` holds the shared `Screen` list and all its details. `hints` holds the ordered bars by screen and focused node (`""` for initial focus); `tokens` holds request tokens by screen and node. No round trip is needed to open a detail. |
| `integrations {at: guide / add / activity}` | The other flows get their `entries`: `title`, `value`, `sub`, `help` as `[key, count?, args…]`, `checked` for a switch, `open` for a route and a `token` for an immediate request. Activity also has `working` while information is still being looked up. |
| `integrations.act {at?, screen?, id, token}` | Settings actions name the screen and node; Add game names the row. The companion rebuilds the screen or row and matches the request, question and turn against the token. Returns the updated payload with `rescan` when the library changes. Errors: `entry-missing`, `not-a-request`, `stale`, `settings-draft` or `place-missing`. |
| `integrations.keep {on}` | On continuing the first steps, keep the Steam choice as shown if Steam is here. `rescan` says whether it changed; `on-missing` is an invalid request. |
| `online.start`*, `online.answer`* | One lookup: `{get, save?, limit}` for each address, then `{done}`. A picture is left at `save` + `.part`; the companion checks it before it is kept |
| `launch.plan`*, `prepare.plan`*, `prepare.line`*, `prepare.end`* | What to start, what a setup step prints, how it ended; `prepare.end` names what a step that ended well did not leave (`missing`). The host adds `cancelled` when the player stopped the step |
| `session.start`*, `session.beat`*, `session.end`* | Play time, per profile. A `session.start` that cannot be saved gives `disk` and leaves no session; the game runs all the same, and the host adds that code to the `session` event of its end as `uncounted`: the page says that this session is not counted. A `session.end` that cannot be saved gives `disk`: the file keeps the last beat, and the page says that the end may not be counted. Neither gives a time |
| `session.ending`* | How the game ended (`crashed`, `message`), without its time. The host asks it when `session.end` fails, so a crash is still said, with its log |
| `settings`, `settings.set`, `settings.save`, `settings.discard`, `settings.reset`, `settings.remember` | The Mac app's settings (`AppSettings`), tried then saved |
| `profiles`, `profiles.add`, `profiles.select`, `profiles.rename`, `profiles.pin` | Local profiles |
| `files.places` | The places at the side of the file picker, in order: `{kind, path, name?}`. The host gives `--desktop`, `--downloads`, `--documents` and `--shared` (Windows' ProgramData); on Linux drives come from `/proc/self/mounts`, where a network drive is listed without looking at its folder: a server that is off would hold every other question. A place that is not on this computer is left out |
| `files` | One folder for the file picker: `{path, extensions?, folders?, programs?, hidden?, search?}`. Without `path`: the player's folder on Linux, the list of drives on Windows, where `path` is empty and `search` does nothing. Folders first, 4,000 `entries` at most; `limit` is there when names are left out, and `search` (no accent, no case, this folder only) looks through all of them. `empty` tells a folder without names from one without a match. `problem` is `folder-missing`, `folder-closed` or `drive-missing`, with `parent` the nearest folder still there. A menu of programs (Start menu, applications) lists the player's folder and everybody's as one, and has `place`. With `programs`, shortcuts show by name and have `link`: `{kind: shortcut\|app\|flatpak, found, opens?}`; a link to anything but a game of Steam's is left out. For a `.lnk`, the host fills `found` and `opens`, and does not look for a program on the network. Only those small files are read, and nothing is started |
| `sound`, `prompts`, `pad` | A WAV (OortSynth), button names, the controller in hand |

\* Asked by the host only; the page cannot.

While a game runs, the page has three commands of the host's own, none of which names a window or a process:

| Command | What it does |
|---|---|
| `stay` | The player went back to the library: the window no longer steps aside for this launch |
| `resume_game` | Brings forward the largest window of the session's own processes, restored if it was minimized (`front.rs`). On Windows those are the ones `close_game` would ask, held while the window is chosen; the window's owner is checked again before it is touched. Under Wayland, on a system without that request or for a game without a window, Oort is minimized instead. `not-playing` once the game ended |
| `close_game` | Asks the game to close, then ends it |

`abilities` leaves `resume` out in Steam Deck's game mode, which changes windows itself.

## What of recomplauncher.json is read

Format 1, from the RecompLauncher SDK (Ripalda, MIT): `inputs` (and the older `game`), `start`, `prepare` with its options and progress, `config` (TOML, INI, JSON), `settings` with choices and sliders, `games`, `folders`, `exit_codes`, `actions` that open a folder. Not done for the player, but checked on the disk: files to place or unpack in the game's folder (`into`, `destination`, `extract`) are copied by the player, and count once every name the manifest gives (`destination`, `name`, `contains`) is there, or, without names, once the `into` folder holds something; a place outside the game's folder never counts. A file to download (`nvidia.dlss`) counts once the player chose it or it is at its `destination`. Until then the game is `unsupported` and refuses to start or prepare. Not done: checks by disc serial, build ID or CRC32 (said beside the file), `saves` copies, `bindings`, `looks`, `mods`, actions that clear a folder.

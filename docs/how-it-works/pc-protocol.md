# oort-core, the companion

`oort-core` (Swift 6, `apps/pc/companion`, `apps/pc/cli`) holds the desktop app's logic. The window starts it and talks over its standard input and output: one JSON request per line, one JSON reply per line, in order. It ends when its input closes.

```
→ {"id":7,"method":"game","params":{"id":"…"}}
← {"id":7,"result":{…}}          or  {"id":7,"error":"inputs-missing"}
```

An `error` is a short code the window puts into words; `disk` comes with a `detail`. The companion opens no connection and starts no process: when information online is on, it says which address to read, and the host reads it. It writes in `--data`, and in the settings files a game's manifest declares (`Places.mayWrite`).

`hello.version` comes from the root `VERSION`, like the Rust host's User-Agent. The guide uses it to show What's New once per version without reopening the first steps.

| Methods | What they do |
|---|---|
| `hello`, `view` | What the window needs to draw itself; `hello` takes the system's `languages`, and gives `onlineQuestion`: the question asked before information online is on (`title`, `text`, `no`, `yes`, as `[key, count?, args…]`), in the first steps and from a game's details, and `gameSources`: a program, a folder of games, as rows (`id`, `title`, `sub`, `icon`, `open`) for the first steps and Add game |
| `library`, `library.rescan` | Games of a tab, searched and sorted (`LibraryQuery`) |
| `folders`, `folders.add`, `folders.remove`, `programs.add`, `programs.remove`, `programs.rename`, `programs.about` | Where games are; what a program says of itself |
| `game`, `game.favorite`, `game.input`, `game.setting`, `game.option`, `game.folder`, `game.link` | One game: its files, settings, setup choices and checks for its HTTPS links. `game` supplies `information.pictures` (the subtitle for Pictures and information) and `information.online` (the row whose `open` leads to the consent question or the match page). |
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
| `launch.plan`*, `prepare.plan`*, `prepare.line`*, `prepare.end`* | What to start, what a setup step prints, how it ended |
| `session.start`*, `session.beat`*, `session.end`* | Play time, per profile |
| `settings`, `settings.set`, `settings.save`, `settings.discard`, `settings.reset`, `settings.remember` | The Mac app's settings (`AppSettings`), tried then saved |
| `profiles`, `profiles.add`, `profiles.select`, `profiles.rename`, `profiles.pin` | Local profiles |
| `files`, `sound`, `prompts`, `pad` | Names in a folder, a WAV (OortSynth), button names, the controller in hand |

\* Asked by the host only; the page cannot.

## What of recomplauncher.json is read

Format 1, from the RecompLauncher SDK (Ripalda, MIT): `inputs` (and the older `game`), `start`, `prepare` with its options and progress, `config` (TOML, INI, JSON), `settings` with choices and sliders, `games`, `folders`, `exit_codes`, `actions` that open a folder. Refused with a reason, not half done: files to place or unpack in the game's folder (`into`, `destination`, `extract`) and files to download (`nvidia.dlss`). Not done: checks by disc serial, build ID or CRC32 (said beside the file), `saves` copies, `bindings`, `looks`, `mods`, actions that clear a folder.

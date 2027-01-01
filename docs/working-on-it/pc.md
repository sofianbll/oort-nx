# Oort NX for Windows and Linux

The same library as on the Mac, for games that already run on these systems: recompilations with a `recomplauncher.json`, any program with its arguments, and the games Steam installed. It downloads and installs no game and has no account. It sends nothing unless the player turns on game information online.

An empty library starts on **Add game**. Choose **A folder of games** for a folder that contains recompiled games, each with its own `recomplauncher.json`. You do not need to add those folders again when updating from alpha.2.

The Windows installer removes the obsolete bundled project list on update. It does not touch the player's library.

| Part | Where | What |
|---|---|---|
| Logic | `apps/pc/companion`, `apps/pc/cli` (Swift 6) | PC facts, launch plans and manifests, using the Swift package's common library and settings. See [the JSON protocol](../how-it-works/pc-protocol.md). |
| Host | `apps/pc/src-tauri` (Rust, Tauri 2) | The window, the controller, starting and following processes (`steam.rs` for what Steam starts), reading public addresses when asked (`online.rs`), packaging |
| Interface | `apps/pc/ui`, `screens/web` (no framework) | The shell and reusable browser pieces |
| Generated | `apps/pc/ui/gen` | Shared tokens, fonts, palette, texts and game-setting vocabulary, staged by `scripts/generate` |

`scripts/generate_pc.py` projects `Localizable.xcstrings` into `apps/pc/ui/gen/strings.js`. The PC interface ships English and French. The `PC: ` entries override shared keys. They have seven languages in the source catalogue; German, Spanish, Italian, Brazilian Portuguese and Simplified Chinese drafts carry `needs_review` and stay out of the web bundle pending fluent review. The language setting offers Automatic, English and French. The page uses English if the companion returns a language without a web dictionary.

See the [catalogue checks and locale gaps](../history/reviews/2026-12-19-pc-localizations.md) and the [validation list](validation.md).

Settings and game-option sliders expose their name, bounds and formatted value alongside the same visual row. Left and Right adjust it with keyboard or controller; Home and End reach its bounds on the keyboard. Up and Down still move between rows. A game's preparation exposes its progress and announces stage changes without moving focus. A modal alert associates its message with its title and keeps the background inert.

```
python3 scripts/generate
apps/pc/scripts/core.sh
node --test apps/pc/tests/nav.test.mjs
swift test --filter OortCompanionTests
(cd apps/pc/src-tauri && cargo run)
```

The Windows build jobs select MSVC 14.44 explicitly: the newer 14.52 C++ standard library requires a newer Clang than the pinned Swift toolchain ships.

For a Windows core change on a work branch, `gh workflow run ci.yml --ref <branch> -f windows_core_only=true` runs the native Swift suites on Windows x64 and ARM64 only. It does not check installed packages or replace a full run at the final commit.

Use `-f swift_core_only=true` instead to run Swift tests on Mac, Linux and Windows in parallel before full CI. The Mac job skips probes. Add `-f linux_installed=true` to also build and run the installed Linux proof, including both migrations.

The SwiftPM resource bundle ships beside `oort-core` in NSIS, the `.deb` and AppImage. The installed proof checks for the catalogue there, so a resource left in the build folder cannot satisfy it. The final AppImage's bundled licence text is checked against the libraries actually present.

The desktop jobs of [CI](../../.github/workflows/ci.yml) build the packages, then prove them on machines without Swift or Rust:

| Where | What |
|---|---|
| `tests/windows/prove.ps1` | Silent install, the installed app driven through WebView2 (`drive.mjs` and `windows.js`), the real window and keys (`Desk.cs`), games made of `FakeGame.cs`, updates from the published alphas (alpha.2 on x64, alpha.3 on x64 and ARM64), invented Steam and network services, a second install and uninstall |
| `tests/linux/prove.sh` | The .deb and the AppImage on a virtual screen, real keys, the first steps, a followed game, a game an invented Steam starts, the library kept across the updates from alpha.2 and alpha.3, then read by each of them again after the candidate wrote its files (`tests/upgrade.py`) |
| `scripts/runtime_windows.py` | The libraries that travel with the core, and a check that none is missing |
| `scripts/licenses.py --texts`, `scripts/licenses_linux.py` | Licence texts of the Rust libraries of each package, and of the Debian libraries an AppImage carries |

The Windows proof checks the first launch before reloading the page: the news dialog opens for a changed version and stays closed for a reinstall of the same version. Both cases check that the library is kept. The invented games write when they were created, shown and gone. Lunar Observatory, without a window, and Winter Lantern, with one, compare the play time Oort records with that life. They also keep fixed bounds on the recorded time and on the life itself (2 to 6 s for Lunar Observatory, 4 to 8 s for Winter Lantern), and 6 s at most between the request and the game: a failure tells a wrong count from a slow game. Coast Runner, a stub that starts its game and leaves, must end within a second of that game, and within 8 s in all on x64 or 9 s on ARM64, where a loaded runner takes seconds to start each of the two programs. The log shows the times of the games, and for Lunar Observatory the start and end seen by Windows and those of the recorded session. Winter Lantern also checks the real window stepping aside and coming back. On a GitHub-hosted runner, the agent's own `wsl.exe` launches are sent to `systray.exe`, those already running are ended, and `Desk.exe watch-wsl` closes a WSL prompt already open: that prompt takes the foreground when Oort leaves full screen ([runner-images#14264](https://github.com/actions/runner-images/issues/14264)). The proof can also click Oort's visible title bar during test setup if Start keeps the foreground. Once a scenario has started, Oort must keep the foreground by itself. A controller button or a real key that finds another window there fails and names that window; the proof then takes the foreground back so that the rest of the scenario still reports.

`apps/pc/tests/*.js` also walk the real window on a Mac (debug build) with invented games made by `apps/pc/scripts/fixtures.py`: `OORT_RUN=<folder> OORT_APP=<binary> apps/pc/tests/run.sh walk.js <pictures> 1440x900`.

`tests/headless.mjs` runs the same scripts, and `input.js` (mouse, keyboard, controller, finger, the menu, the controls), without any window: Chromium's headless shell, the real `oort-core`, and a stand-in for the host. What the host itself does (games, the window, the network) stays with the proofs above.

Both installed proofs capture the French Integrations catalog, details and delete confirmation in dark and light palettes. The fixture has three invented Steam games, two synthetic metadata records, no sound and no external service. Windows checks the DOM and focus against the frozen trees, whose Mac-only words are injected by `generate_pc.py --screen-bank` instead of shipped in the app. Linux checks the text of each native WebKitGTK capture before stamping it. The PNG sidecars record the exact CI commit and each image's SHA-256.

The shared page probes check that an alert keeps its covered controls inert, puts focus on the safe action and restores it on dismissal. The play probe checks that a refused start emits no session event or history entry. It also checks the preparation fraction and stage, focus during stage changes and the status region used to announce the result. The preparation panel is inline: its start action is disabled while it runs, and its Cancel action remains available.

The installed Linux proof confirms the refusal on screen before sending library shortcuts, checks that the alert stays visible and that Details opens for the same game after dismissal, and compares `sessions.json` before and after the refusal on both packages. On the `.deb`, `X` opens the preparation game's detail and `Ctrl+Enter` invokes its main action. The proof saves frames until the synthetic output file appears, captures the completion message, then reads the progress frames. The progress check requires at least one readable frame before the output appears. These observations do not expose WebKitGTK's DOM focus, inert state or accessibility tree, and do not establish what Orca announces.

On macOS, `swift apps/pc/tests/measure-integration-screens.swift <Mac> <WebView2 pictures> <WebKitGTK> [max error in px]` compares the top and height of the text ink in ten French views at 1440×900, in both palettes. In Settings it measures the shared heading and shortcut, outside the platform-specific navigation rail.

The PC import branch also has a source parity check against the alpha.3 tag: the same headless harness records DOM, protocol facts and 21 screenshots in both builds. The candidate also exercises integration rows, focus, and consent using `tests/integrations.js`. These checks do not replace the installed proofs.

The companion refuses a save if another writer changed or created the JSON file since it was read. A profile switch checks both files before writing either. On Linux, a linked game config can be read if its target is inside an allowed folder; saving replaces the link entry, not the target.

One Oort NX runs per data folder: the host holds `oort.lock` there while it runs (the system lets it go however the process ends). A second one opens a page that says so, with Try again and Quit, and never starts its core; a restart lets the lock go first. When the core cannot start or stops answering at launch, the same page names the cause with Try again, Logs and Quit. `OORT_DATA=<folder>` keeps everything the app writes in one folder. Otherwise the folder is the app's own, named by its identifier `app.oortnx.desktop`; the first start under it copies the folder of the previous identifier (`PREVIOUS_IDENTIFIER` in `lib.rs`), checks the copy, then moves it in, and leaves the previous folder as it was. If the copy fails, that start opens the previous folder if it still exists. On Linux, a `WebKitCache` directory created in the new folder on that start does not stop the next attempt. The host sets the cache aside to move in the verified copy, then puts it back if its place is free. If it cannot put the cache back, it leaves it in the sibling directory named in the log. `OORT_ONLINE=http://127.0.0.1:<port>` answers online questions from this computer, and only from it; the proofs never use a network.

On Windows, a session is the game's own processes (`session_windows.rs`); where a program runs from never makes it the session's. *Why:* the folder of a program the player added may hold other programs, or a second copy of the same one.

- **A game Oort starts** runs in a job object, with every process it starts in turn. A second job inside the first allows a launcher to break away, as some ask to, and the outer job keeps that game: the session lasts as long as it does.
- **A game Steam starts** has no job. Its processes are those created after Play and run from the game's folder, compared as the disk names it: `Game` and `game` are two folders in a case-sensitive directory. Each is held by an open handle from the moment it is seen, so a later request reaches that process and no other.
- **Close game** sends the X button's message to the windows of those processes, waits eight seconds, then ends what is left. A program that was already open, or that only shares the folder, the name or the look of a window, is neither asked nor ended.

A game that hands over to a program outside the session, which then starts it again (a store's launcher), leaves the session when it was added as a program: Oort returns as soon as the first process ends. A program started from a Steam game's folder after Play counts as that game: Steam is asked by the game's number and hands no process back, so the folder and the moment are all that tell its game from another program. A Steam game that was already running before Play is not followed, since it is not what this Play started: Oort waits for a game that does not come, until the player cancels.

Where Windows refuses to put a game in a job, the session is the one process Oort started.

Credits: [NOTICE](../../NOTICE) and the [PC packaging notices](../../apps/pc/NOTICE). Padwake by ddoinn (MIT) for following a game's processes on Windows; RecompLauncher SDK by Ripalda (MIT) for the format.

## What is read, written and sent

| | |
|---|---|
| Read | The folders and programs the player added: manifests, a program's own icon and name (`ProgramFile.swift`, the file is never run for it). Steam's folder when it is on: `libraryfolders.vdf`, `appmanifest_*.acf`, `appinfo.vdf`, its picture cache |
| Written | The app's own folder; the settings files games declare inside the allowed folders. On Windows, junctions are refused in those paths. Never in Steam's folders |
| Sent | Nothing, until the player turns on game information online. Then the game's name or its Steam number, and the language, to the Steam store, Wikidata and Wikipedia (https, no key, no cookie). Wikipedia and Wikidata are also told the project's public page, as the Mac app tells them (`identity` in `online.rs`): `Online.swift` names the addresses, `online.rs` checks them again, one at a time, with limits of time and size |

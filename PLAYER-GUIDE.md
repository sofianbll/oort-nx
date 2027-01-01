# Oort NX player guide

[Home](README.md) · [Français](PLAYER-GUIDE.fr.md)

## Overview

Oort NX is an independent game library and launcher for Apple silicon Macs. It brings installed Steam games for Mac and games ported with nxnative into the same interface, inspired by [Selene](https://github.com/mattxslv/Selene). The integrated porting workflow uses [nxnative](https://github.com/seedds/nxnative) to build compatible Mac apps from your own Switch game files.

| Area | What you can do |
|---|---|
| **Library** | Browse Spotlight and Collection, search, favourite, hide and reorder games. |
| **Steam** | Launch installed games for Mac and browse playtime, achievements and related games. |
| **Game options** | Keep each title's launch settings, artwork and metadata together. |
| **Personalisation** | Choose palettes, wallpapers, live backgrounds, interface sounds and controller prompts. |
| **Porting** | Build compatible Switch titles with nxnative, review updates and DLC, and follow build progress. |
| **Ported games** | Manage compatible mods and cheats, back up local saves and preview save imports. |
| **Cloud library** | Archive ported apps and their build caches separately from saves. |

Game files, keys and firmware are not provided. See [Legal and third-party notices](#legal-and-third-party-notices).

### Project status

Get the latest version from [Releases](https://github.com/sofianbll/oort-nx/releases), or [build this version from source](#building-from-source).

Send Oort NX bugs to this fork's maintainer, not to Bium23. Use [Contributing](CONTRIBUTING.md) for the reporting routes. Report a bug upstream only if you can reproduce it in unmodified Arcane.

Automated checks cover the application code, publication inputs, compilation and development-app packaging. They do not certify game compatibility. Changes are recorded in the [changelog](CHANGELOG.md).

Porting uses nxnative commit `99224562` with Xcode 27.2 and Metal 32023.922. Porting Setup retrieves that commit. Installed game apps use the engine they were built with. See the [engine upgrade notes](docs/history/engine-upgrades/README.md).


## Getting started

### Requirements

| Requirement | Details |
|---|---|
| **Arcane library** | Apple silicon, macOS 26 or later. Steam and each game can require a newer macOS version. |
| **Porting and nxnative game apps** | macOS 26.6 or later for the Mac hosts built by the pinned engine. This is separate from Arcane's own minimum. |
| **Xcode for porting** | 27.2 or later, with the Metal compiler certified for the pinned engine. Browsing the library and using Steam do not require Xcode. |
| **Porting engine** | nxnative at the pinned commit. Setup can prepare the checkout. To select an existing folder, use **Settings → Switch → Engine**. |
| **Porting inputs** | Your own supported game sources and keys, with the rights and permissions needed to use them. |

A packaged app includes Python and its required packages, `zstd` and `glslangValidator`. Homebrew is used to prepare that runtime during development; it is not needed to use a packaged copy. A source build without the bundled runtime uses the engine's virtual environment and tools on `PATH`.

### Building from source

With the [development prerequisites](docs/working-on-it/development.md#development-prerequisites) installed:

~~~bash
git clone https://github.com/sofianbll/oort-nx.git
cd oort-nx

bash scripts/bundle_runtime.sh
bash scripts/build_app.sh
open "$HOME/Applications/Oort NX Dev.app"
~~~

Run `bundle_runtime.sh` once, and again when `engines/nxnative/runtime.lock` changes. `build_app.sh` prepares, signs and verifies the app before installing it atomically in `~/Applications`.

Build options, runtime dependencies, debug builds and release packaging are documented in the [development guide](docs/working-on-it/development.md).

### Installing a packaged release

1. Download the DMG from [Releases](https://github.com/sofianbll/oort-nx/releases).
2. Open it and drag **Oort NX** to Applications.
3. Open Oort NX, choose which detected sources to use, and select **Open library**.

The current alpha is ad-hoc signed and not notarised. If macOS blocks first opening, use **System Settings → Privacy & Security → Open Anyway** only for a copy you built or obtained from a source you trust.

Oort NX checks this repository for updates; no GitHub account is needed. Versions up to 0.3.0 used the earlier NxLibrary fork: install this DMG once. Your library is copied to Oort NX's own folder and the earlier one stays unchanged. Choose **Update** to download, verify, install and reopen Oort NX while keeping your library and preferences. An existing `Arcane.app` is updated in place and keeps its filename. Automatic checks run at most once every 24 hours; **Oort NX → Check for Updates…** in the macOS menu bar and **Settings → About → Check now** check immediately. Both open the same app-style dialog, with scrollable release notes and a visible result even when no update is available. Updates wait while a build, a running game or a save operation requires the app. Development builds can check public releases manually but never replace themselves.

### First-run setup

On first launch, Oort NX offers a short, skippable tour. Choose your language, check your controller, keep or edit your local profile, and review the games on this Mac. It lists detected nxnative apps and the files in a folder you choose. Add recognised games without moving their files or building anything. Unidentified files remain in the chosen folder for **Add Game**.

Steam, Google Drive, Nextendo and cloud saves are optional. Choose a service to open its settings, or leave it for later. **Settings → General → Welcome setup** reopens the tour without resetting anything. If you quit, the first-run tour resumes on its saved step. Existing players see **What’s new** once for 0.5.0 rather than repeating the tour.

To link an app already on your Mac, choose **Add an app…** in Sources or the macOS Game menu, or drop one `.app` on Spotlight or Collection. **Play** hands it to macOS without tracking time or changing the app. Use **Tile options** to pick an image from a file or remove just the tile. If the app moves, use **Locate the app…** when prompted.

**Tools for building Switch games** shows the engine, build tools and keys when you need to compile. The nxnative and Metal actions each ask for confirmation and show the destination first. You can continue without installing them. Games that are already built do not depend on this setup.

The default Game apps folder is `~/Applications`; first use can prepare this default without an extra picker. Remembered or custom unavailable folders are never recreated automatically. Changing folders does not move installed apps, and a rebuild updates an existing app in its current location. A read-only folder still allows discovery and Play; installing new builds needs write access.

Discovery includes subfolders of **Game apps**, skips app contents and limits the search depth. **Settings → Switch → Library refresh** reports search limits and unreadable folders. If several builds of a title are found, Arcane keeps the registered app while it exists. For a newly discovered title, it uses the most recently modified build.

**Game files** is a separate optional folder choice in **Settings → Switch**. Selecting individual files leaves that choice in place. **Reset group** preserves both folders; the **Game apps** row has its own **Reset** button.

Import your `prod.keys` when prompted. Arcane keeps a private copy with mode `0600` and leaves the original file unchanged. Key values are not displayed or logged.

Open this tools panel from **Settings → Switch → Engine → Open Setup**. Oort NX never runs `sudo`, accepts the Xcode licence for you or changes `xcode-select`.

To discover existing nxnative game apps, choose **Settings → Switch → Library refresh → Refresh**. Play works with the installed app. To rebuild it, attach the original sources.

If an installed app is moved or removed, its library entry stays and shows **App not found**. When the game files are still on this Mac, the main button reads **Build** and makes the app again; when the app is in your cloud library, it reads **Download app**. With neither, the button reads **Attach sources…**: choose the game files, or restore the app to its folder or change **Game apps**, then refresh the library. Arcane does not search elsewhere for it. Missing build inputs show **Game files not found** when there is no app to play. An existing app still plays when its source files are missing; only rebuilding is unavailable. To reconnect a game's moved inputs, use **Game options → All settings → Mac app → Attach sources…**.

## Using Oort NX

### Cloud library for ported games

In **Settings → Cloud library**, Oort NX uses an existing rclone or asks before downloading the verified macOS arm64 release directly from [rclone.org](https://rclone.org/downloads/). No copy ships in the app. **Advanced** lets you choose an executable; turning off Drive can move only Oort NX’s own copy to the Trash. If you update from a version with a bundled rclone, your saved connection and transfer queue stay in place while you choose a replacement.

Keep an existing connection or choose **Sign in**. If the build does not include a Google client, enter your own desktop OAuth client ID and secret. rclone opens your browser to ask for full Drive access and stores the credentials in its encrypted configuration; on this Mac, the configuration password is held in the login keychain. **Test connection** verifies access to the approved Drive account and folders without importing or changing files.

On first setup, Oort looks under `Games` and proposes a **game library** for apps and build caches and a **ROM library** for the files you bring. It prefers your previous choices for the same Drive account and explains when a folder contains something other than what it expects. You can choose a folder elsewhere in Drive. Nothing is created or moved without your confirmation. Once access is verified, **See my games** turns on the library and opens **Collection → Cloud**.

After activation, Oort lists games from the selected libraries without downloading their apps or game files. A game can be listed with just its original files: Oort needs an unambiguous title ID in the folder or file name and reports folders it cannot read or identify. It checks again at launch; use **Import games from the cloud** under **On this Mac** to check on demand. Removing an online-only game forgets its entry without touching Drive and prevents reimport.

Choose **Cloud** beside **Options** on a ported game's Details page to manage the app and its build cache. For a newly imported game, **Download** restores the app to your **Game apps** folder and becomes **Play** once it is ready, without the original game files or a rebuild. Transfer progress remains visible in Details when you close the Cloud panel. **Disconnect** removes only the local rclone connection, which may also be used by other tools. It does not remove cloud files or affect game saves.

If only the game files are online, the tile is softened with a cloud icon. You can open Details and choose artwork before downloading. **Download game files** restores the files on this Mac; the tile returns to colour with **Build**, then **Play** after a successful build. In Spotlight and Collection, use **Cloud** to show games without an app or complete game files on this Mac. If Drive does not respond, Arcane keeps the last known cloud indication without claiming that copies match.

To follow a library from another Google account you own, share its Drive folder with your second account as **Viewer** in Google Drive. On the other Mac, paste the folder link or ID under **Cloud library → Advanced → Followed library**. Arcane imports source-only games from this library too. It uses the account already connected, never changes sharing permissions and sends only to your own library. The Cloud panel identifies reference copies and shows how much a newer copy needs to download. File-based copies reuse matching local files; a legacy archive downloads in full. **Unfollow** removes only reference entries without a local copy and leaves all files in place.

If you download a ported `.app` folder through Google Drive in your browser, unzip it and choose **Add Game → Add ported app**. Arcane repairs its own copy and keeps the original signature if it verifies. Otherwise, it checks the files against available cloud manifests for the title and refuses versions that match none. With no per-file manifest or cloud connection, it can sign the copy ad hoc and shows **Content not verified** in the import result. Only import ports from a source you trust.

### Your library

**Spotlight** places your games in a row of square tiles, with Play, Options and Favourite beside the selected title. **Collection** offers a cover-based view. Both use the same library and support a controller, keyboard or mouse.

Scroll down for screenshots, the game description and **More like this** when matching titles are in your library. Steam games can show playtime and an **Achievements** card with rarity, unlocked items and crystal tiers. Completing every achievement reveals the animated Arcane tier.

Use **Find a game** for search, **Search everywhere** (`⌘K`) to reach any game, setting or action by name, **Game Options** for title-specific actions, and the menu for themes, Settings and running-game controls. In **Game Options**, choose **All settings** for the game’s full settings page. Hidden ported apps can be restored under **Settings → Library → Hidden game apps**.

When you quit a game, Arcane comes back to the front, unless you had moved to another app or another game is still open. A **session card** in the top right shows how long you played this time and in total; sessions under 10 seconds show none. Turn it off in **Settings → Library → Session card**.

### Language and region

Arcane is available in **English, Italiano, Français, Deutsch, Español, Português (Brasil) and 简体中文**. **Settings → General → Language & region** follows the Mac automatically or lets you choose the app language and region separately. Changes apply immediately and are remembered. **Regional formats** controls dates, numbers and sizes. **Game options → Language** controls each supported game's language.

Choose a language directly from its list. Known catalog genres are translated locally, without changing the saved metadata. Descriptions from Nlib are requested in the app language when supported, with cached descriptions shared between regions using the same language. Switching language reuses available artwork and credits; when those are fresh, only the localized description is requested. When the store has no description in your language, **About this game** shows the game's Wikipedia introduction in that language instead, credited with a link to the article (CC BY-SA). Without one, the English text stays with a note. Nothing is machine-translated, and a description you chose is always kept. Personal names, metadata choices, artwork and game settings are preserved.

### Critic scores

The last row in **Details** shows five stars, the original score out of 100 and its source. Public ratings via Wikidata work without a key; games without a verified match or usable score show **Rating unavailable**. Critic scores take priority. When neither IGDB nor Wikidata supplies one, a configured IGDB connection can show its community average, clearly labelled **User score · Users · IGDB**. Community and critic scores are never mixed.

Optional **Settings → Online services → IGDB** accepts your own Twitch application's **Client ID** and **Client Secret**. The dialog includes five short setup steps and a direct link to register an application. **Check and save** verifies access before keeping the credentials in a private file on this Mac. The secret is hidden, and credentials are separate from ordinary settings and the Dev-profile import. **Remove** returns to the keyless source. With IGDB configured, its critic average takes priority, followed by public critic scores via Wikidata and finally the explicitly labelled IGDB user average. Cached scores remain available offline. The same general settings page contains the SteamGridDB key for game artwork; API connections are optional.

The same optional connection adds **IGDB** proposals to **Game options → All settings → Details and artwork → Change metadata** for Switch, Switch 2 and Steam games. Preview descriptions, genres, developers, publishers and platform-specific release dates, then choose each field individually. Automatic and manual choices remain available. Saved proposals work offline, and IGDB descriptions keep their original language.

**LaunchBox** and **TheGamesDB** also provide optional proposals without an API key, based on the game's title and platform. The picker explains missing or ambiguous data and allows a retry. Native Mac entries take priority, and PC alternatives are labelled.

Use the dialog's **Developer portal** and **Setup guide** links to create your credentials.

### Add or rebuild a game

Use this workflow for games you want to port with nxnative. Arcane discovers installed Steam games through **Settings → Integrations**.

1. Open **Add game** and choose or drop a supported file or folder.
2. Review the detected base game, update and DLC. Arcane accepts NSP, XCI, NSZ, XCZ and Switch 2 NUP packages, plus supported source folders.
3. Check the destination, disk estimate and game options.
4. Choose **Add and port** to build, or **Add to library only** to keep the entry for later. While another game builds, **Add and port** joins the queue.

For a title already in the library, Review opens with that game's saved options and offers **Rebuild** or **Save changes**.

Rebuild always needs the original game files. With Cloud library enabled, Arcane checks the remote manifest before preparing a workspace. If the cloud cache has no verified local copy, choose **Download cache**, then retry Rebuild. **Rebuild without cache** requires confirmation and uses a fresh temporary cache without deleting the existing one.

Sources stay in place; staged workspaces use symbolic links. New game apps install in the chosen **Game apps** folder. Builds run on the drive the app goes to: with the folder on an external APFS or Mac OS Extended drive, the extracted game, shader cache and new app stay on that drive in a hidden `.nxlibrary-build` folder, so the Mac's disk needs no space for the build and the app is moved into place, not copied. On an exFAT drive or a network share builds keep using the Mac's disk: exFAT keeps Mac file attributes in separate `._` files, which break a built app's signature. Review shows the actual destination, including any filename needed to avoid an unrelated app. Build stages, progress, estimated time and a live log remain available while the operation runs. The first build of a game after an engine update can first move its shader cache into the engine's new format: that shows **Updating shader cache** instead of an ETA and takes longer on a large cache or an external drive. Closing the porting screen leaves the operation running; cancellation is a separate action.

A rebuild of a running game waits to replace its app until it closes. If compilation finishes but installation fails, **Retry** installs the preserved result without compiling again. If the destination folder disconnects, reconnect it before retrying: the ready build keeps its original destination. A library refresh preserves pending installations and failure information.

### Know which settings apply

| Where | Scope | When it applies |
|---|---|---|
| **Settings → Switch → Defaults** | Starting values for titles added later. | When a new title is added. Existing titles keep their choices. |
| **Game Options → Next launch** | The selected game. | Its next launch. |
| **Game Options → Use new game defaults** | Copies the current defaults into that game once. | Its next launch. |
| **Add game → Review** | The title being added or rebuilt. | That operation, including its saved language. |
| **Settings → Saves** | Library-wide preference, subject to advanced game configuration overrides. | Reapplied before each launch, including when Off. |
| **Settings → Appearance** | The library's presentation. | The app interface; game artwork and launch-screen style have their own controls. |

For games built with nxnative, options can include fullscreen, FPS target, docked mode, language, rumble, render scale, MetalFX upscaling and Metal HUD. **MetalFX upscaling** enlarges the finished picture, including the HUD, to your window or screen. **Game's upscaler** is offered for games that upscale inside the frame, such as Donkey Kong Bananza. Available options depend on the installed build and game.

Arcane groups Settings into **General**, **Library**, **Porting** and **System**. Use **Search** to find a setting and **Changed** to review values you’ve adjusted. Group resets retain the cloud-sync choice and selected sources folder.

### Saves: back up, import, restore

For a ported game, open **Game Options → Saves**. Keep the game closed during backup, import or restore.

| Button | What it does |
|---|---|
| **Open folder** | Opens the current local save in Finder. |
| **Back up now** | Creates a dated, verified copy of all local users, their registry and the device save. |
| **Save type** | Selects the import destination. **User save** is the usual choice; **Device save** is for a separate device save. |
| **Import save…** | Previews an exported save folder or a dated Arcane backup before replacing anything. |
| **Refresh** | Reads save and backup information again. If recovery is needed, offers **Retry recovery**. |
| **Backup folder** | Opens this game's backups in Finder. The row shows the latest backup's date and time. |

**To import:** choose the folder, review the centred **From → To** preview, then confirm. Arcane backs up existing progress first and verifies the result. A successful import shows **Imported successfully**, which disappears after three seconds.

For Ryujinx, choose the numbered game folder under `bis/user/save/`. A folder selected inside that tree is recognised too; Arcane checks its title metadata and imports the complete committed save, including all slots. For other exports, choose the folder containing the complete save.

**To restore:** choose a dated backup folder through **Import save…**. A current backup restores the complete local user group, including missing destinations. Older backups restore only the primary user and device save, preserving additional users. An ordinary folder import replaces only the selected primary-user or device destination.

**Cloud sync and backups have different purposes.** Cloud sync can replace local files, so import and restore require it to be off in the effective configuration. Cloud sync covers only the primary user and device save; additional local users are protected by local backups, not by cloud sync. A backup is a dated copy you manage in Finder. Save compatibility still depends on the game, platform and version; recognising the folder does not guarantee compatibility.

Interrupted replacements must recover before Play. The Saves panel reports what is blocking an operation and keeps the backup folder accessible.

### Cheats

For a ported game, open **Game Options → Cheats**, then choose or drop a matching cheat file. Arcane checks the title and build information. Newly imported cheats start off. Enable the master switch and the individual cheats you want, then launch the game.

Changes apply at the next Play and are written only while the game is closed. An older or unrecognised engine build may require **Rebuild**. The engine's in-game panel, `⌘⇧C`, reads the same files.

Cheats change values while you play, for one game version only. New items, looks or gameplay are mods.

### Multiplayer

Open **Settings → Multiplayer** to choose a default: **Offline**, **Local** or **Online**. In **Game Options**, the **Play together** row below **Play** overrides it for that game. Older builds without network settings do not show the row. Existing per-game network choices carry over.

- **Local** uses your local network or your selected VPN: ZeroTier, Tailscale or NetBird. If Arcane cannot select an adapter, it asks before starting on the local network instead. Use **Advanced** to select an adapter, or to force LAN or local wireless. Automatic uses both local modes on builds without Nextendo and local wireless on Nextendo builds, where the engine's automatic mode also enables online services. For a VPN that does not carry room discovery, `DM_NET_DISCOVERY_PEER` in the player's `env.txt` can point to the host's VPN IPv4 address.
- **Online** requires a Nextendo-enabled game build and an account. Nextendo is a free community service, not a Nintendo service. Sign in from **Play together**. Use **Friends** to add by code, manage requests or add recent players when their code is available. Building does not require signing in: a compatible engine needs a public client ID from **Advanced** or the Arcane bundle. Rebuild a game that does not offer Online. The engine pin does not change.
- **Mods in Online:** Arcane leaves code mods off for the session. **Turn off for online play** disables enabled RomFS mods that are not clearly textures or models, without uninstalling them. Switch them back on in **Mods**.

### Mods

Arcane manages RomFS mods and, with an nxnative checkout that supports `--mods`, ExeFS code patches for Mac builds.

- **Mod store.** The **Mods** card in Spotlight opens a store of the GameBanana mods that work with your games: a featured banner, the most popular, a row per category and a row per game, sorted by Popular, Most liked, Newest or Recently updated. Hide the card in **Settings → Spotlight**.
- **A game's Mods band.** Each game page lists popular compatible GameBanana mods and the ones you installed. Choose **Search mods** to enter a name or paste a GameBanana mod link, or **Show more** to browse the next batch of popular mods. Open a mod for its images, author, version and requirements, then press **Install**; **Update** appears when the author replaces the file. If the game's GameBanana page is uncertain, the band asks once, and **Wrong game?** picks another.
- **Your own mods.** Put RomFS mods into the game's mods folder. For a folder with `exefs` containing `.pchtxt` or `.ips` patches, use **Game Options → Mods → Import code mod** to copy it. The original stays in place. Switch mods independently and reorder them within **File mods** or **Code mods**; **Remove** moves an installed copy to the Trash.

RomFS changes apply at the next launch, with the top mod winning when two change the same file. nxnative puts all selected ExeFS patches into one copy of the game code. When playing from Arcane, turn them all off or turn the same set back on without rebuilding. A different non-empty selection or changed patch files show **Rebuild**. Patches must match the game version, and overlapping patches fail the build.

GameBanana archives can contain RomFS, ExeFS, or both side by side under one root for this game. Arcane rejects archives with multiple variants in different roots, replacement modules and mods that require external loaders or tools (exlaunch, Skyline, ARCropolis, mod managers). Install code mods only from sources you trust.

### Artwork, themes and sound

- **Game options → All settings → Details and artwork** changes one game's artwork or metadata. Manual artwork choices take priority over automatic images. After choosing an Icon in **Change artwork**, choose **Only here** to keep it inside Arcane or **Use on the Mac** to show it in Finder and the Dock too. This choice is available for every game, including apps with no original icon, and survives restarts and rebuilds. **Only here** restores the original app icon (or its absence) if a custom one was already applied. **Automatic** removes the personal image and uses the game's own icon, then available online artwork, while keeping your location choice. On the Icon tab, **Icon location** changes **Only here** / **Use on the Mac** at any time, including with Automatic selected. If no image is found, the app keeps the standard macOS icon and remains playable; Change artwork explains that no icon is available. The finished build log records the separate icon result.
- **Menu → Theme** opens colors first, then backgrounds. **Oort** is the default; **Arcane** keeps the original blue moonlight. Optional **Arcane Crystal** and **Arcane Flow** offer fine moving light threads, with barely visible ambient light. Background choices include local images, muted looping videos and optional online sources; source credits appear in the picker.
- **Settings → Appearance** controls wallpaper placement, sizing, brightness, game backgrounds, Reduce Motion and the Halftone/Particles app icon.
- **Settings → Sound** controls interface cues, volume and the sound pack. **Sound pack** offers Oort, three moods made by the app, Frost (lively and crisp), Mist (wide and soft) and Nucleus (low and clean), and **Other**. Under Other, the **Other pack** row holds Selene, Pollen, Umbra, Impulsion and the packs you imported. Four interface sounds are bundled; additional sounds and wallpapers can be imported from a Selene theme folder you own.

Online artwork and wallpapers require their providers to be available. Their content and service terms remain those of the respective owners.

### Controls

**Settings → General → Start in fullscreen** chooses the launcher window mode at the next opening. It is separate from each game’s Fullscreen option.

The macOS **Game** menu follows the current selection. **Game Details** opens the existing game page in Spotlight or the selected cover’s details in Collection; **Game Options…** opens the same options as the in-app button. Unavailable commands are disabled.

In fullscreen, the pointer hides after three seconds without movement. Moving the mouse reveals it; keyboard/controller navigation, clicks and scrolling do not. Leaving fullscreen, switching apps or opening a native system panel restores it.

| Action | Keyboard | Controller |
|---|---|---|
| Navigate | Arrow keys | D-pad / left stick |
| Select | Return / Space | Confirm button |
| Back | Escape | Back button |
| Search everywhere | `⌘K` | Y in Find a game |
| Control center | `⇧⌘K` | Tap Menu / `+` / Options |
| Settings | `⌘,` | Hold Menu / `+` / Options for 0.5 s |
| Find a game | `⌘F` | Hold View / `−` / touchpad click for 0.5 s |
| Switch library view | `V` | View / `−` / touchpad click |
| Switch tabs / filters | Q / E where shown | LB / RB |

Home has no action in Arcane. Prompts follow the connected controller and supported system remapping. The PowerA **Lic Pro Controller** can use a direct HID fallback with Nintendo prompts when it isn't available through GameController. **Settings → Controllers** shows a card per connected controller, with its player, battery and **Identify**; choose a card to change its player. **All controllers on player 1** gives every controller to one character, and **Reset players** forgets who plays with which controller. **Keys and buttons** there separates **Library** navigation from **In game** defaults; the game keys are named as your Mac's keyboard prints them (Z Q S D on an AZERTY Mac). **The keyboard plays** sets the keyboard with player 1, or as player 1 on its own. Game inputs are handled by the engine and can differ in older builds. See the [launcher keymap](docs/how-it-works/keymap.md) for screen-specific bindings.

### Several controllers

From the second controller on, Oort asks **Who is playing with this controller?** when you turn one on. Choose a profile, **New profile** or **Guest**. The number under a name is the one that player will have. Choose yourself to change controllers. You keep your number, and the controller you put down becomes **Nobody** in **Players**. **Later** changes nothing. To stop asking, set **Settings → Controllers → Ask who is playing** to **Never**.

**Players** shows one card per connected controller, with the same number and name as **Settings → Controllers**. Turn on a controller to add a player, up to eight. **Change player**, on a card, says who plays with it.

Before a Switch game with two players or more, **Who plays…?** shows each player's controller and tells player 1 what to do, for example **Alex, press a button first in the game to be player 1.** In the game, the first to press is player 1, even if Oort shows another number. We read this in the engine's code and have not tried it in a game. A game built with an older engine may not wait for that press. The card then asks nothing.

**All controllers on player 1** is off by default. While it is on, Oort does not ask who is playing when a controller connects or before a game.

## Troubleshooting

| What you see | What to do |
|---|---|
| **A Steam game is missing** | Open **Settings → Integrations**, verify the Steam folder, then choose **Refresh Steam**. Arcane lists supported titles installed as Mac apps. |
| **Play works, Rebuild is blocked** | Open **Settings → Switch → Engine** and check Compatibility. Existing apps and new builds have separate requirements. |
| **Sources detached / missing** | Use **Attach Sources…** or locate the original files. The installed app remains usable. |
| **Ready build waiting to install** | Close the running game or finish the save operation, then retry the installation if prompted. |
| **Import is unavailable** | Close the game, finish any active operation and follow the cloud-sync or recovery action shown in Saves. |
| **Import fails** | Read the error message, check that the folder contains a complete save and inspect the preview before retrying. |
| **A setting cannot be saved** | Use the dialog's **Retry**. Unreadable preferences are preserved before defaults are written. |
| **Porting fails** | Use the explained failure and its suggested action. Console contains the build log and **Copy diagnostics**. |

Before reporting a problem, review copied diagnostics and remove anything personal. Include your app/macOS versions, the operation and steps to reproduce. Read [SECURITY.md](SECURITY.md) before sharing a suspected vulnerability.

### Compatibility and limitations

- Arcane uses a manually pinned engine and checks its commit, working tree, CLI contract and Metal compiler before new builds. It does not follow upstream `main` automatically. **Settings → Switch → Engine → Newest engine** lets you choose `main` yourself before Arcane has tested it: an orange dot marks it, builds are recorded as untested, **Update** moves to a newer `main` when there is one, **Back to tested** returns to the pinned engine, and it is not offered when `main` needs a different Metal compiler.
- The current engine is `99224562` and certifies Metal `32023.922`. **Build anyway with an untested toolchain** requires explicit confirmation and marks the resulting build as untested. A successful launch does not turn it into a certified combination.
- Game compatibility depends on nxnative, the game version and the toolchain.
- Output follows the window/display; native 1440p/4K internal rendering is not supported. Render scale is 50–100% where the build supports it. MetalFX is spatial upscaling.
- Builds run one at a time. iOS/IPA output, automatic engine updates and notarisation are not currently provided.

The [upgrade notes](docs/history/engine-upgrades/README.md) record each engine review and its toolchain requirements.

### Data and cleanup

App data lives in `~/Library/Application Support/NXLibrary/`. Local game data uses `~/Library/Application Support/nxnative/<title ID>/`: RomFS-only mods use `mods/<name>/romfs`, and code or mixed mods use `code-mods/<name>/exefs` (and `romfs` beside it for mixed mods). Backups are stored under `NXLibrary/SaveBackups/<title ID>/`.

**Settings → Storage → Porting storage** shows app, build cache and log sizes for ported games, including hidden ones, with the largest caches first. **Move to Trash** moves one game's build cache or all build caches after confirmation. Apps, original game files, saves and logs stay in place. The next rebuild may take longer. Shared cache confirmations list the other affected entries.

**Settings → Storage** can recalculate sizes, clear logs and open the shared backups folder. **Remove Sources & Build Cache** also moves selected original source files to the Trash, while retaining the installed app and saves. Read that confirmation carefully; it differs from clearing a cache.

## Documentation and development

| Document | Contents |
|---|---|
| [Documentation index](docs/README.md) | What each docs folder holds and where to start. |
| [Changelog](CHANGELOG.md) | User-visible changes and release history. |
| [Development guide](docs/working-on-it/development.md) | Runtime preparation, debug builds, tests, packaging and releases. |
| [Media guidelines](docs/media/README.md) | How to prepare publishable illustrations. |
| [Contributing](CONTRIBUTING.md) | Change and verification guidelines. |
| [Security](SECURITY.md) | Private vulnerability reporting and handling sensitive files. |
| [Technical guide](docs/how-it-works/architecture.md) | How each area works today, in Italian. |
| [How to build](docs/working-on-it/conventions.md) | Where new code goes and the recipes to follow, in Italian. |
| [Flows](docs/how-it-works/flows.md) | End-to-end flows with diagrams, in Italian. |
| [File catalog](docs/working-on-it/file-map.md) | Responsibility of every project file, in Italian. |
| [Steam](docs/how-it-works/steam.md) | Steam integration: files read, game states, launch, playtime, achievements, limits; in Italian. |
| [Engine upgrade notes](docs/history/engine-upgrades/README.md) | Pin changes and their evidence. |

## Credits and licences

Oort NX builds on [Arcane by Bium23](https://github.com/Bium23/NxLibrary).

Arcane is MIT licensed. It uses upstream [nxnative](https://github.com/seedds/nxnative). It began from the MIT nxnative_Launcher codebase, which has been rewritten since; that repository is no longer available and its notice stays in [NOTICE](NOTICE). Adaptations from [NX2Apple](https://github.com/LNPANDY/NX2Apple) cover key checks, failure explanations, diagnostics and updates.

The interface draws from the MIT [Selene](https://github.com/mattxslv/Selene) theme. Bundled fonts, sounds, palettes and runtime components retain their own licences; see [NOTICE](NOTICE), [media notices](design/Selene/NOTICE.txt) and [palette notices](design/Selene/NOTICE-palettes.txt).

The app icon uses original artwork. See the [generation notes](design/Icons/IconArtwork.md).

## Legal and third-party notices

**Project scope.** Arcane is an independent macOS game library and launcher. It supports installed Steam games for Mac and provides guided setup and local game builds through nxnative.

**Games and keys.** The project does not provide games, firmware, cryptographic keys or downloadable game packages. Users must supply their own game files and keys and have the rights and permissions required to use them. Do not submit these files through issues, pull requests or support requests.

**Local processing and external services.** Game preparation uses locally supplied files and keys. Arcane checks encrypted game headers using the supplied keys and invokes nxnative to perform the build. Setup, updates and optional artwork features may contact third-party services.

**Permitted use.** Owning a game or console does not necessarily authorise every form of copying, decryption or conversion. Applicable rules vary by jurisdiction. This project does not grant permission to circumvent technological protections or infringe third-party rights. Do not use it to distribute game files, keys or generated packages without the necessary authorisation.

**Third-party software and content.** Arcane does not distribute proprietary Nintendo game code, game assets, firmware or cryptographic keys. Open-source dependencies and bundled resources remain subject to their respective licences and notices. Artwork retrieved from external services remains subject to its owners’ rights and the applicable service terms.

**Trademarks.** Arcane is not affiliated with, sponsored by or endorsed by Nintendo or any other game publisher or platform provider. Product names, game titles and trademarks belong to their respective owners.

**Rights concerns.** If you believe material distributed by this project infringes your rights, contact the maintainer with the relevant material, your rights claim and sufficient information to assess it. Substantiated concerns will be reviewed promptly and addressed as appropriate.

**No warranty.** Arcane is provided “as is”, without warranty, as described in LICENSE. Third-party components are governed by their own licences. See NOTICE for acknowledgements.
